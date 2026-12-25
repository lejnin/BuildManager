-- Goblin Manager. Only the avatar's own skill list is persisted.
Global("GMSkills", {})

local section = "GoblinManagerSkills"
local unavailable = "Не удалось получить список общих способностей"
local changed = "Список способностей изменился. Выберите умение заново"

local function natural(n)
    return type(n) == "number" and n >= 0 and n % 1 == 0
end

-- Don't silently lose an active skill if a damaged array has a hole.
local function array(t)
    if type(t) ~= "table" then return false end
    local count = 0
    for i in pairs(t) do
        if not natural(i) or i == 0 then return false end
        count = count + 1
    end
    for i = 1, count do
        if t[i] == nil then return false end
    end
    return true
end

local function sameId(a, b)
    if a == b then return true end
    local t = type(a)
    return (t == "userdata" or t == "table") and a.IsEqual and a:IsEqual(b)
end

local function find(list, entry)
    for i, current in ipairs(list) do
        if current.kind == entry.kind and sameId(current.id, entry.id) then
            return current, i
        end
    end
end

-- The snapshot contains only serializable resources, never textures or labels.
-- A pending click keeps this snapshot even if another event rebuilds the menu.
local function render(snapshot, existing)
    local data = { list = {}, selected = {}, limit = snapshot.limit }
    if not natural(data.limit) or not array(snapshot.list) then return nil end
    for i, row in ipairs(snapshot.list) do
        if not row.id or type(row.selected) ~= "boolean" or find(data.list, row) then return nil end
        local name, icon
        if existing then
            name, icon = existing[i].name, existing[i].icon
        else
            local info
            if row.kind == "ability" then
                info = avatar.GetAbilityInfo(row.id)
                icon = info and info.texture
            elseif row.kind == "spell" then
                info = spellLib.GetDescription(row.id)
                icon = spellLib.GetIcon(row.id)
            end
            if not info or not info.name then return nil end
            name = userMods.FromWString(info.name)
        end
        if type(name) ~= "string" or name == "" then return nil end
        local entry = {
            id = row.id, kind = row.kind, selected = row.selected,
            name = name, icon = icon, snapshot = snapshot
        }
        data.list[i] = entry
        if entry.selected then data.selected[#data.selected + 1] = entry end
    end
    if #data.selected > data.limit then return nil end
    return data
end

function GMSkills.cached()
    local ok, data = pcall(function()
        local saved = userMods.GetAvatarConfigSection(section)
        return saved and render(saved)
    end)
    if ok and data then return data end
    return { list = {}, selected = {}, limit = 0 }
end

-- Call only on EVENT_REMORT_ABILITY_SHARING_REQUEST. Replace cache atomically.
function GMSkills.refresh()
    local ok, data = pcall(function()
        local rows = remort.GetAbilitiesForSharing()
        if not array(rows) then return nil end
        local snapshot = { list = {}, limit = remort.GetSharedAbilitiesCount() }
        for i, row in ipairs(rows) do
            if row.abilityId and row.spellId then return nil end
            snapshot.list[i] = {
                id = row.abilityId or row.spellId,
                kind = row.abilityId and "ability" or "spell",
                selected = row.isSelected
            }
        end
        local result = render(snapshot)
        if result then userMods.SetAvatarConfigSection(section, snapshot) end
        return result
    end)
    if not ok or not data then return nil, unavailable end
    return data
end

-- The server may reorder entries. Compare the set and selection, not the indexes.
local function matches(data, entry)
    local previous = entry.snapshot
    if not previous or previous.limit ~= data.limit or #previous.list ~= #data.list then return false end
    for _, old in ipairs(previous.list) do
        local current = find(data.list, old)
        if not current or current.selected ~= old.selected then return false end
    end
    return true
end

local function validSelection(data)
    if not natural(data.limit) or not array(data.list) or not array(data.selected)
        or #data.selected > data.limit then return false end
    local count = 0
    for i, row in ipairs(data.list) do
        local _, first = find(data.list, row)
        if first ~= i or not row.id or type(row.selected) ~= "boolean" then return false end
        if row.selected then
            count = count + 1
            if data.selected[count] ~= row then return false end
        end
    end
    return count == #data.selected
end

local function plan(data, wanted, replaced)
    if not validSelection(data) or not matches(data, wanted) or (replaced and not matches(data, replaced)) then
        return nil, changed
    end
    local target = find(data.list, wanted)
    if not target then return nil, changed end
    if target.selected then return nil, "Умение уже выбрано" end
    if data.limit == 0 then return nil, "Нет доступных ячеек" end

    local slot
    if replaced then
        local _, index = find(data.selected, replaced)
        if not index then return nil, changed end
        slot = index
    elseif #data.selected < data.limit then
        slot = #data.selected + 1
    elseif data.limit == 1 then
        slot = 1
    else
        return nil, "Выберите, какое умение заменить"
    end

    local ids = {}
    for i, active in ipairs(data.selected) do ids[i] = active.id end
    ids[slot] = target.id
    return ids
end

function GMSkills.plan(data, wanted, replaced)
    local ok, ids, reason = pcall(plan, data, wanted, replaced)
    if not ok then return nil, changed end
    return ids, reason
end

-- A submitted change is provisional. Do not mark the saved selection as confirmed.
function GMSkills.preview(data, ids)
    local ok, preview = pcall(function()
        if not validSelection(data) or not array(ids) or #ids == 0 or #ids > data.limit then return nil end
        local snapshot = { list = {}, limit = data.limit }
        for i, row in ipairs(data.list) do
            snapshot.list[i] = { id = row.id, kind = row.kind, selected = false }
        end
        for _, id in ipairs(ids) do
            local match
            for _, row in ipairs(snapshot.list) do
                if sameId(row.id, id) then
                    if match or row.selected then return nil end
                    match = row
                end
            end
            if not match then return nil end
            match.selected = true
        end
        return render(snapshot, data.list)
    end)
    if not ok or not preview then return nil, changed end
    return preview
end
