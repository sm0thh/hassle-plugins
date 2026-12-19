local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])[^\\/]+$"),
    "HassleDrawDistance: не определён путь Scripts")
local root = scripts .. "../"

local function import(file)
    return assert(loadfile(scripts .. file .. ".lua", "t", _ENV))()
end

local Config = import("config")
local settings, settingsError = Config.load(root .. "config/settings.json")
local logger = import("logger").new(root, settings.General)
if settingsError then
    logger.write("ERROR", "settings.json · " .. tostring(settingsError))
end

if not EngineTickAvailable or type(LoopInGameThreadWithDelay) ~= "function" or type(FindObjects) ~= "function" then
    logger.write("ERROR", "Для работы нужны EngineTick, отложенные действия и FindObjects из UE4SS 4.0")
    return
end

local Game = import("game_detector")
local game = Game.new()
local runtimePath = root .. "visual-settings.txt"
local runtime = Config.loadRuntime(runtimePath)
local fog = import("fog_controller").new(settings.Fog, logger, game, runtime["/fd"])
local distance = import("distance_controller").new(settings.Distance, logger, game, runtime["/dist"])
local profiles = import("sky_profiles").new(root, logger, Config.writeSelection)
local sky = import("sky_controller").new(logger, game, profiles, fog, import("timecycle"))
local color = import("colormod").new(root, logger, game, runtime["/colormod"])
local controllers = {["/fd"] = fog, ["/dist"] = distance, ["/sky"] = sky, ["/colormod"] = color}
local worldId, worldName, readyHudId
local startupNoticeSent = false

local function syncWorld()
    local world = game:world()
    local id = Game.id(world)
    if worldId ~= id then
        worldId = id
        worldName = id and Game.name(world)
        readyHudId = nil
        logger.write("INIT", worldName or "Ожидание игрового мира")
        fog:setWorld(id)
        distance:setWorld(world, id)
        sky:setWorld(world, id)
        color:setWorld(id)
    end
end

local function chatHud()
    if worldName ~= "World /Game/Maps/Main.Main" then return end
    local interface = Game.find("UserInterface", 1)[1]
    local hud = Game.valid(interface) and Game.get(interface, "CohtmlHUD") or nil
    if Game.valid(hud) and Game.call(hud, "IsReadyForBindings") == true then return hud end
end

local function chatReply(message, hud)
    hud = hud or chatHud()
    local event = Game.call(hud, "CreateJSEvent")
    if not Game.valid(event) then
        return
    end
    local ok, err = pcall(function()
        event:AddString(message)
        event:AddString("BEBEBE")
        hud:TriggerJSEvent("ChatMessageAdded", event)
    end)
    if not ok then logger.write("ERROR", "Ответ в игровом чате · " .. tostring(err), "chat-reply") end
    return ok
end

local commands = import("command_handler").new(root .. "control/", logger, function(name, action, level)
    syncWorld()
    if name == "/hudedit" then
        local hud = chatHud()
        local event = hud and Game.call(hud, "CreateJSEvent") or nil
        if not Game.valid(event) then
            return "HUD-конструктор пока недоступен."
        end
        local ok, err = pcall(function() hud:TriggerJSEvent("HassleHudOpenEditor", event) end)
        if not ok then
            logger.write("ERROR", "Открытие HUD-конструктора · " .. tostring(err), "hud-editor")
            return "Не удалось открыть HUD-конструктор."
        end
        return "HUD-конструктор открыт."
    end
    local message, value = controllers[name]:command(action, level)
    if value ~= nil and name ~= "/sky" then
        runtime[name] = value
        local saved, reason = Config.saveRuntime(runtimePath, runtime)
        if not saved then
            logger.write("ERROR", "visual-settings.txt · " .. tostring(reason), "visual-settings-save")
            return message .. " · Не удалось сохранить выбор между запусками."
        end
    end
    return message
end)

local function announceLoaded()
    local hud = chatHud()
    local hudId = Game.id(hud)
    if not hudId or hudId ~= readyHudId then
        readyHudId = hudId
        return
    end
    local input = commands.chatActive and "в чате F6 и через control.cmd" or "через control.cmd"
    local message = "[Hassle Mod] Скрипт загружен. Команды /fd, /dist, /sky, /colormod и /hudedit доступны " .. input .. "."
    if not startupNoticeSent and chatReply(message, hud) then
        startupNoticeSent = true
        logger.write("INIT", "Событие загрузки передано в игровой чат")
    end
end

local period = 500
local elapsed = settings.General.scanIntervalMs
local function update()
    commands:poll()
    commands:pollChat(chatReply)
    elapsed = elapsed + period
    if elapsed >= settings.General.scanIntervalMs then
        elapsed = 0
        syncWorld()
        if not commands.chatLog then commands:openChatLog(game:logPath()) end
        announceLoaded()
        distance:inspect(false)
        distance:refresh(false)
        fog:refresh(false)
        sky:refresh()
        color:refresh()
    else
        if sky.mode ~= "reset" then
            syncWorld()
            if not sky.active and not sky.failure then
                sky:refresh()
            elseif sky.mode == "cycle" then
                sky:advanceCycle()
            end
        end
        fog:maintain(false)
    end
end

local versionOk, version = pcall(Game.version, root)
logger.write("INIT", "Загружен · UE4SS " .. (versionOk and version or "версия недоступна"))
logger.write("FOG", settings.Fog.enabled and "Контроллер включён" or "Контроллер выключен")
logger.write("DIST", settings.Distance.enabled and "Контроллер включён" or "Контроллер выключен")
LoopInGameThreadWithDelay(period, function()
    local ok, err = pcall(update)
    if not ok then
        logger.write("ERROR", tostring(err), "update")
    end
end)

local function maintainSky()
    local ok, err = pcall(sky.maintain, sky)
    if not ok then
        logger.write("ERROR", tostring(err), "sky-maintain")
    end
end

if EngineTickAvailable and type(LoopInGameThreadAfterFrames) == "function" then
    LoopInGameThreadAfterFrames(1, maintainSky)
else
    LoopInGameThreadWithDelay(10, maintainSky)
end
