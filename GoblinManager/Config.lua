-- One switch for the whole addon, independent of the build storage mode.
-- A missing setting must not create a config entry on startup.
local key = "GoblinDebug"
Global("GMConfig", {debug=GetConfig(key) == true})

function GMConfig.log(...)
    if GMConfig.debug then common.LogInfo("GoblinManager", ...) end
end

function GMConfig.command(command)
    if command == "/goblin debug on" or command == "/goblin debug off" then
        local enabled = command == "/goblin debug on"
        if enabled ~= GMConfig.debug then
            SetConfig(key, enabled)
            GMConfig.debug = enabled
        end
    elseif command ~= "/goblin debug" then
        return false
    end
    Chat(userMods.ToWString(GMConfig.debug and "Отладочный лог гоблина включён" or "Отладочный лог гоблина отключён"))
    return true
end
