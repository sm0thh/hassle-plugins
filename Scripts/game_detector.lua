local Game = {}
Game.__index = Game

local banned = EObjectFlags.RF_ClassDefaultObject | EObjectFlags.RF_ArchetypeObject |
    EObjectFlags.RF_BeginDestroyed | EObjectFlags.RF_FinishDestroyed

function Game.valid(object)
    if not object then
        return false
    end
    local ok, valid = pcall(function()
        return object:IsValid() and not object:HasAnyFlags(banned)
    end)
    return ok and valid
end

function Game.get(object, member)
    local ok, result = pcall(function()
        return object[member]
    end)
    if ok then
        return result
    end
end

function Game.call(object, method, ...)
    local member = Game.get(object, method)
    if member then
        local ok, result = pcall(member, object, ...)
        if ok then
            return result
        end
    end
end

function Game.name(object)
    return Game.call(object, "GetFullName")
end

function Game.id(object)
    if not Game.valid(object) then
        return nil
    end
    local address = Game.call(object, "GetAddress")
    local name = Game.name(object)
    return address and name and ("%x:%s"):format(address, name)
end

function Game.find(class, limit)
    local ok, objects = pcall(FindObjects, limit, class, nil, EObjectFlags.RF_NoFlags, banned, false)
    if not ok then
        return {}, tostring(objects)
    end
    return objects or {}
end

function Game.inWorld(object, worldId)
    if not worldId or not Game.valid(object) then
        return false
    end
    local objectWorld = Game.id(Game.call(object, "GetWorld"))
    if objectWorld then
        return objectWorld == worldId
    end
    for _ = 1, 8 do
        object = Game.call(object, "GetOuter")
        local id = Game.id(object)
        if not id then
            break
        end
        if id == worldId then
            return true
        end
    end
    return false
end

function Game.new()
    return setmetatable({}, Game)
end

function Game:localController(worldId)
    local controller = Game.get(self.localPlayer, "PlayerController")
    if (not worldId and Game.valid(controller)) or Game.inWorld(controller, worldId) then
        return controller
    end
    for _, player in ipairs(Game.find("LocalPlayer", 8)) do
        controller = Game.get(player, "PlayerController")
        if (not worldId and Game.valid(controller)) or Game.inWorld(controller, worldId) then
            self.localPlayer = player
            return controller
        end
    end
end

function Game:world()
    if not Game.valid(self.viewport) then
        self.viewport = Game.find("GameViewportClient", 1)[1]
    end
    local world = Game.call(self.viewport, "GetWorld")
    if not Game.valid(world) then
        world = Game.get(self.viewport, "World")
    end
    if Game.valid(world) then
        return world
    end
    world = Game.call(self:localController(), "GetWorld")
    if Game.valid(world) then
        return world
    end
end

function Game:cvar(name)
    if not self.kismet then
        local default = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if default and default:IsValid() then
            self.kismet = default
        end
    end
    local read = Game.get(self.kismet, "GetConsoleVariableStringValue")
    if not read then
        return nil, "функция чтения недоступна"
    end
    local ok, value = pcall(read, self.kismet, name)
    if not ok then
        return nil, tostring(value)
    end
    if type(value) ~= "string" then
        value = Game.call(value, "ToString")
    end
    if type(value) ~= "string" then
        return nil, "результат чтения недоступен"
    end
    if value == "" then
        return nil, "переменная не найдена или значение пусто"
    end
    return value
end

function Game:logPath()
    local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local commandLine = Game.call(system, "GetCommandLine")
    if type(commandLine) ~= "string" then commandLine = Game.call(commandLine, "ToString") end
    if commandLine then
        local first, last = commandLine:lower():find("-abslog=", 1, true)
        if first then
            local value = commandLine:sub(last + 1)
            local quoted = commandLine:sub(first - 1, first - 1) == '"'
            local path = value:match('^"([^"]+)"') or (quoted and value:match('^([^"]+)"')) or value:match("^(%S+)")
            if path then return path end
        end
    end
    local saved = Game.call(system, "GetProjectSavedDirectory")
    if type(saved) ~= "string" then saved = Game.call(saved, "ToString") end
    if type(saved) == "string" and saved ~= "" then return saved .. "/Logs/HassleOnline.log" end
    local localAppData = os.getenv("LOCALAPPDATA")
    return localAppData and localAppData .. "/HassleOnline/Saved/Logs/HassleOnline.log"
end

function Game.version(root)
    local major, minor, patch = UE4SS.GetVersion()
    local version = ("%d.%d.%d / UE %d.%d / %s"):format(major, minor, patch,
        UnrealVersion.GetMajor(), UnrealVersion.GetMinor(), _VERSION)
    local file <close> = io.open(root .. "../../../../../../.hassle-patcher/installed.json", "rb")
    if file then
        local metadata = file:read(4096) or ""
        local gameVersion = metadata:match('"version"%s*:%s*"(%d[%d.]+)"')
        if gameVersion then
            version = version .. " / Hassle Online " .. gameVersion
        end
    end
    return version
end

return Game
