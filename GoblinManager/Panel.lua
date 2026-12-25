-- Save stable slot identities alongside BM's unmodified native layout.
-- The original string is passed back to the client unchanged.
Global("GMPanel", {})

local manual = "Не удалось прочитать раскладку"
local unavailable = "Панель ещё не готова"
local incomplete = "Панель восстановлена не полностью"

local function compatible(build)
    if type(build) ~= "table" or not avatar.IsExist() or build.class ~= avatar.GetClass() then
        return nil, "Персонаж или класс изменился"
    end
    -- GetActionInfo only sees the active form. A multi-form layout needs the
    -- original client operation so that inactive forms are preserved as well.
    if build.class == "WARLOCK" or type(build.binding_ng) ~= "string" or build.binding_ng == "" then
        return nil, manual
    end
    local face = avatar.GetActiveBuild()
    if face == nil or face ~= avatar.GetViewedBuild() then return nil, "Откройте активную грань" end
    if object.IsInCombat(avatar.GetId()) ~= false then return nil, "Расстановка вне боя" end
    local size = avatar.GetMaxActionCount()
    if not size or size < 1 then return nil, unavailable end
    return size, face
end

-- Read just the action records in v1 layouts saved by BuildManager.
-- Never change binding_ng. Other versions and multi-form panels use the client.
function GMPanel.readSlots(layout, class, size)
    if type(layout) ~= "string" or type(size) ~= "number" or size < 1 or class == "WARLOCK" then return end
    local owner, count, pos = layout:match("^1;([A-Z_]+);;(%d+);;;;()")
    if not pos or owner ~= class or tonumber(count) ~= size then return end
    local slots, filled = {}, 0
    for i=0,size-1 do
        local last = layout:find(";",pos,true)
        if not last then return end
        local cell = layout:sub(pos,last-1)
        pos = last+1
        if cell ~= "0" then
            local spell = cell:match("^1,(%-?%d+)$")
            local item = cell:match("^2,(%-?%d+)$")
            local skin = cell:match("^3,(%-?%d+,%-?%d+)$")
            local emote = cell:match("^4,([%w_]+)$")
            if spell then slots[i]="S"..spell
            elseif item then slots[i]="I"..item
            elseif skin then slots[i]="T"..skin
            elseif emote then slots[i]="E"..emote
            elseif cell == "5" then slots[i]="X"
            else return end
            filled=filled+1
        end
    end
    if filled > 0 then return slots, filled end
end

local function resourceKey(prefix, resource)
    local n = resource and common.GetIntIdFromResource(resource)
    -- Numeric resource IDs are signed int32. Only nil means no numeric ID.
    if n ~= nil then return prefix .. n end
    if not resource then return end
    local info
    if prefix == "S" and spellLib.GetDescription then info = spellLib.GetDescription(resource)
    elseif prefix == "I" and resource.GetInfo then info = resource:GetInfo() end
    if info and info.name then
        local name = userMods.FromWString(info.name)
        if name ~= "" then return prefix.."@"..name end
    end
end

local function skinKey(id)
    local skin = mount.GetSkinInfo(id)
    if not skin then
        local animal = mount.GetInfo(id)
        if animal and animal.name then return "R"..userMods.FromWString(animal.name) end
        return
    end
    local animal = skin.enabled ~= false and mount.GetInfo(skin.mountId)
    if not animal or not animal.name then return end
    local name = userMods.FromWString(animal.name)
    local color = skin.name and userMods.FromWString(skin.name) or ""
    if name ~= "" then return "M" .. #name .. ":" .. name .. color end
end

local function emoteKey(id)
    local info = avatar.GetEmoteInfo(id)
    if info and info.sysName and info.sysName ~= "" then return "E" .. info.sysName end
    if info and info.name then return "E@" .. userMods.FromWString(info.name) end
end

local function identify(action)
    if action.type == ACTION_TYPE_SPELL then
        return resourceKey("S", spellLib.GetObjectSpell(action.id))
    elseif action.type == ACTION_TYPE_ITEM then
        return resourceKey("I", itemLib.GetResourceId(action.id))
    elseif action.type == ACTION_TYPE_MOUNT then
        return skinKey(action.id)
    elseif action.type == ACTION_TYPE_EMOTE then
        return emoteKey(action.id)
    elseif action.type == ACTION_TYPE_MOUNT_METAMORPH then
        return "X"
    end
end

-- A permanently unidentifiable action must never be treated as an empty slot.
-- Preserve the cell in place. If its type changes, require a manual load.
local function slotKey(action)
    local ok, key = pcall(identify,action)
    if ok and key then return key end
    return "?" .. tostring(action.type)
end

local function snapshot(size)
    local slots, filled = {}, 0
    for i = 0, size - 1 do
        local action = avatar.GetActionInfo(i)
        if action then
            local key = slotKey(action)
            slots[i], filled = key, filled + 1
        end
    end
    return slots, filled
end

-- Mount records use resource IDs, whereas the stable API binds a skin object.
-- Learn that correspondence from the current panel and earlier observations.
-- A skin with no reliable match is never replaced with an arbitrary mount.
function GMPanel.fromTemplate(build, live, maps)
    local size = compatible(build)
    if not size then return end
    local slots, filled = GMPanel.readSlots(build.binding_ng,build.class,size)
    if not slots then return end
    local names, active, seen = {}, GMPanel.readSlots(live,build.class,size), nil
    local function add(source, observed)
        if not source or not observed then return end
        for i,key in pairs(source) do
            local value = observed[i]
            if key:sub(1,1)=="T" and type(value)=="string" and value:match("^[MR]") then
                if names[key] == nil then names[key]=value
                elseif names[key] ~= value then names[key]=false end
            end
        end
    end
    if active then
        seen=snapshot(size)
        add(active,seen)
    end
    for _, row in ipairs(maps or {}) do
        if row.version == 1 and row.size == size and row.class == build.class and type(row.slots) == "table" then
            add(GMPanel.readSlots(row.source,build.class,size),row.slots)
        end
    end
    for i, key in pairs(slots) do
        if key:sub(1,1) == "T" then
            if active and active[i] == key and seen[i] and seen[i]:match("^[MR?]") then
                slots[i] = seen[i]
            elseif names[key] then slots[i]=names[key] end
        end
    end
    return {version=1,class=build.class,source=build.binding_ng,size=size,filled=filled,slots=slots,imported=true}
end

local function capture(build)
    local size, reason = compatible(build)
    if not size then return nil, reason end
    local slots, filled = snapshot(size)
    if not slots then return nil, filled end
    local recognized = false
    for _, key in pairs(slots) do if key:sub(1,1) ~= "?" then recognized=true break end end
    if not recognized then return nil, unavailable end
    build.gmPanel = {
        version = 1, class = build.class, source = build.binding_ng,
        size = size, filled = filled, slots = slots
    }
    return true
end

function GMPanel.capture(build)
    local ok, saved, reason = pcall(capture, build)
    if not ok then return nil, unavailable end
    return saved, reason
end

-- Prefer the actual item this character previously had on the bar. Keep
-- object IDs in session memory only and recheck them against the inventory.
local itemOwner, lastItems = nil, {}
function GMPanel.observeItems()
    if not avatar.IsExist() then return end
    local id = avatar.GetId()
    if itemOwner ~= id then itemOwner,lastItems = id,{} end
    for i=0,avatar.GetMaxActionCount()-1 do
        local action = avatar.GetActionInfo(i)
        if action and action.type==ACTION_TYPE_ITEM then
            local key=slotKey(action)
            if key:sub(1,1)=="I" then lastItems[key]=action.id end
        end
    end
end
local function chooseItem(group)
    local prior = itemOwner == avatar.GetId() and lastItems[group.key]
    if prior and group.ids[prior] then return prior end
    if not group.inBag or not group.first then return end
    -- GetItems already enumerated all inventory slots. Use the lowest bag
    -- index for identical stacks. Distinct gear needs an observed instance.
    local stack = itemLib.GetStackInfo and itemLib.GetStackInfo(group.first)
    if stack and stack.limit and stack.limit > 1 then return group.first end
end

-- Resolve only changed categories. GetActionInfo returns an ObjectId,
-- whereas BindSpell takes a SpellId.
local function resolve(needed)
    local candidates = {}
    local function add(key, id, bind)
        if not key or not needed[key] or not id then return end
        local prev = candidates[key]
        if prev == nil then
            candidates[key] = { id = id, bind = bind }
        elseif prev and prev.id ~= id then
            candidates[key] = false
        end
    end
    if needed.S then
        for _, spell in pairs(avatar.GetSpellBook()) do
            add(resourceKey("S", spell), spell, avatar.BindSpellToActionPanel)
        end
    end
    if needed.I then
        local groups = {}
        local function collect(items,bag)
            for index, item in pairs(items or {}) do
                local resource=itemLib.GetResourceId(item)
                local key=resourceKey("I",resource)
                if key and needed[key] then
                    local g=groups[key] or {key=key,ids={},inBag=true}
                    groups[key]=g
                    g.ids[item]=true
                    if not bag then g.inBag=false
                    elseif not g.index or index<g.index then g.index,g.first=index,item end
                    add(key,item,avatar.BindItemToActionPanel)
                end
            end
        end
        collect(containerLib.GetItems(ITEM_CONT_INVENTORY),true)
        collect(unit.GetEquipmentItemIds(avatar.GetId(), ITEM_CONT_EQUIPMENT))
        collect(unit.GetEquipmentItemIds(avatar.GetId(), ITEM_CONT_EQUIPMENT_RITUAL))
        for key,group in pairs(groups) do
            if candidates[key]==false then
                local ok,item=pcall(chooseItem,group)
                if ok and item then candidates[key]={id=item,bind=avatar.BindItemToActionPanel} end
            end
        end
    end
    if needed.M or needed.R then
        for _, animal in pairs(mount.GetMounts()) do
            if needed.R then
                local info = mount.GetInfo(animal)
                if info and info.name then add("R"..userMods.FromWString(info.name), animal, avatar.BindMountToActionPanel) end
            end
            if needed.M then
                for _, skin in pairs(mount.GetMountSkins(animal)) do
                    add(skinKey(skin), skin, avatar.BindMountSkinToActionPanel)
                end
            end
        end
    end
    if needed.E then
        for _, emote in pairs(avatar.GetEmotes()) do
            add(emoteKey(emote), emote, avatar.BindEmoteToActionPanel)
        end
    end
    if needed.X then add("X", mount.GetMetamorph(), avatar.BindMountMetamorphToActionPanel) end
    return candidates
end

local function restore(build, allowPartial, finalPass, guard)
    local size, face = compatible(build)
    if not size then return nil, face end
    local map = build.gmPanel
    if not map or map.version ~= 1 or map.class ~= build.class or map.source ~= build.binding_ng
        or map.size ~= size or type(map.slots) ~= "table" then return nil, manual end

    local before, reason = snapshot(size)
    if not before then return nil, reason end
    local needed, filled = {}, 0
    for i, key in pairs(map.slots) do
        if type(i) ~= "number" or i < 0 or i >= size or i % 1 ~= 0
            or type(key) ~= "string" or key == "" then return nil, manual end
        filled = filled + 1
        if before[i] ~= key then needed[key], needed[key:sub(1, 1)] = true, true end
    end
    if filled == 0 or filled ~= map.filled then return nil, manual end

    local protected, skipped, missing, inactive = {}, {}, {}, {}
    local original, current
    local function sameMount(i)
        if original==nil then
            original=GMPanel.readSlots(build.binding_ng,build.class,size) or {}
            local live=next(original) and avatar.SaveActionPanel and avatar.SaveActionPanel(build.class,face)
            current=GMPanel.readSlots(live,build.class,size) or {}
        end
        local token=original[i]
        return token and token:sub(1,1)=="T" and token==current[i]
    end
    local function skip(i)
        if not skipped[i] then missing[#missing+1]=tostring(i+1) end
        skipped[i]=true
    end
    for i = 0,size-1 do
        local key, old = map.slots[i], before[i]
        if (key and key:sub(1,1) == "?") or (old and old:sub(1,1) == "?") then
            if key ~= old then
                if not allowPartial then return nil, "Проверьте ячейку "..(i+1) end
                skip(i)
            elseif not sameMount(i) then
                protected[#protected+1] = tostring(i+1)
            end
        end
    end
    local candidates = resolve(needed)
    local writes, removals = {}, {}
    for i = 0, size - 1 do
        local key = map.slots[i]
        if not skipped[i] and key ~= before[i] then
            if key then
                local entry = candidates[key]
                if not entry or type(entry.bind) ~= "function" then
                    if not allowPartial then
                        if entry == false then return nil, "Несколько вариантов для слота " .. (i + 1) end
                        return nil, "Недоступно действие в слоте " .. (i + 1)
                    end
                    -- A saved spell can be inactive in the new build. The native
                    -- loader also hides these. Never erase an occupied cell here.
                    if finalPass~=false and map.imported and entry==nil and key:sub(1,1)=="S" and not before[i] then
                        skipped[i]=true
                        inactive[#inactive+1]=tostring(i+1)
                    else
                        if finalPass~=false and common.LogInfo then
                            common.LogInfo("GoblinManager","GM slot "..(i+1).." "..key:sub(1,1)..
                                (entry==false and " ambiguous" or " unavailable"))
                        end
                        skip(i)
                    end
                else
                    writes[#writes + 1] = { index = i, key = key, entry = entry }
                end
            else
                if not avatar.UnBindFromActionPanel then return nil, manual end
                removals[#removals + 1] = i
            end
        end
    end

    if #inactive >= filled then return nil, unavailable end
    -- All targets are known before the first write. Check the context again
    -- on each operation because action-panel updates can trigger other addons.
    local player = avatar.GetId()
    local function ready()
        return (not guard or guard()) and avatar.IsExist() and avatar.GetId() == player and avatar.GetClass() == map.class
            and avatar.GetActiveBuild() == face and avatar.GetViewedBuild() == face
            and object.IsInCombat(player) == false
    end
    local function apply()
        for _, op in ipairs(writes) do
            if not ready() then return false end
            local result
            if op.key == "X" then result = op.entry.bind(op.index)
            else result = op.entry.bind(op.entry.id, op.index) end
            if result == false then return false end
        end
        -- Do not remove any extra action until the requested slots are visible.
        for i, key in pairs(map.slots) do
            if not skipped[i] then
                local action = avatar.GetActionInfo(i)
                if not action or slotKey(action) ~= key then return false end
            end
        end
        -- Missing actions can be temporary. Leave all extra cells alone.
        if #missing > 0 then return ready() end
        for _, i in ipairs(removals) do
            local action = avatar.GetActionInfo(i)
            if action and (not ready() or slotKey(action) ~= before[i]
                or avatar.UnBindFromActionPanel(i) == false) then return false end
        end
        if not ready() then return false end
        local after, total = snapshot(size)
        if not after or total ~= filled-#inactive then return false end
        for i, key in pairs(map.slots) do if not skipped[i] and after[i] ~= key then return false end end
        return true
    end
    local ok, done = pcall(apply)
    if not ok or not done then return nil, incomplete end
    if #missing>0 then return nil, "Пропущены ячейки "..table.concat(missing,", ") end
    if #inactive>0 then return true, "Нет в книге умений "..table.concat(inactive,", ") end
    if #protected>0 then return true, "Проверьте ячейки "..table.concat(protected,", ") end
    return true
end

function GMPanel.restore(build, allowPartial, finalPass, guard)
    local ok, done, reason = pcall(restore, build, allowPartial, finalPass, guard)
    if not ok then return nil, unavailable end
    return done, reason
end
