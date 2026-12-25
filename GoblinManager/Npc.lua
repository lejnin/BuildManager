-- Localized names of the service goblin and the seven known cosmetic variants.
Global("GMNpc", {})
local names = {
    "Уважаемый Гоблин", "Очень Уважаемый Гоблин", "Очень горячий Гоблин",
    "Очень Хозяйственный Гоблин", "Слишком Сладкий Гоблин", "Весьма Естественный Гоблин",
    "Очень Уважаемая Гоблинша", "Очень Грозный Гоблин", "Очень умный Гоблин"
}
GMNpc.skillCue = "Изучить общие способности"
GMNpc.resetCue = "Перераспределить умения с помощью Концентрата Мёртвой воды."

local function lower(text)
    -- Lua's string.lower() need not handle Cyrillic in the client locale.
    return (text:lower():gsub("[А-Я]", function(c) return string.char(c:byte()+32) end):gsub("Ё","ё"))
end
local known = {}
for _, name in ipairs(names) do known[lower(name)] = true end
local function services(info)
    if not info then return false end
    local count = 0
    for _, key in ipairs({"isAuction","isMailBox","isDepositeBoxAccessor","isCurrencyExchanger",
                           "isTeleportMaster","isRemortMaster","isTrainer"}) do
        if info[key] then count = count+1 end
    end
    return count >= 2
end
function GMNpc.speaker()
    if not avatar.IsTalking() then return nil end
    local id = avatar.GetInterlocutor()
    if id then return id end
    local info = avatar.GetInteractorInfo()
    return info and info.interactorId
end
function GMNpc.identify(id)
    if not id or not object.IsExist(id) then return nil end
    if object.IsUnit(id) then
        if unit.IsPlayer(id) then return nil end
    elseif not object.IsDevice(id) then
        return nil
    end
    local raw = object.GetName(id)
    if not raw then return nil end
    local name = userMods.FromWString(raw):gsub("%s+", " "):match("^%s*(.-)%s*$")
    local folded = lower(name)
    if known[folded] then return name end
    if not folded:find("гоблин",1,true) then return nil end
    -- Do not confuse hostile mobs or ordinary quest NPCs with a new skin.
    if services(object.GetInteractorInfo(id)) then return name end
    if GMNpc.speaker() == id and services(avatar.GetInteractorInfo()) then return name end
end
function GMNpc.range(id, talking)
    if not id or not object.IsExist(id) then return nil end
    local d = object.GetDistance(id)
    if d and d <= 8 then return d end
    if talking == id or object.IsInUsageRange(id) then return d or 0 end
end
function GMNpc.cue(wanted)
    local result
    for i, cue in pairs(avatar.GetInteractorNextCues() or {}) do
        if cue.name and userMods.FromWString(cue.name) == wanted then
            if result ~= nil then return nil end
            for _, item in pairs(cue.data or {}) do
                if item.itemId or (item.money and item.money > 0) then return nil end
            end
            result = i
        end
    end
    return result
end
