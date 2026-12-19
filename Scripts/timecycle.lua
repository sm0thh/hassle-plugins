local Timecycle = {}
Timecycle.__index = Timecycle

function Timecycle.hour(value)
    local hour, minute = value:match("^(%d%d):(%d%d)$")
    hour, minute = tonumber(hour), tonumber(minute)
    if hour and hour < 24 and minute < 60 then return hour + minute / 60 end
end

function Timecycle.new(root, game, toColor)
    return setmetatable({path = root .. "config/timecycle.txt", game = game, toColor = toColor}, Timecycle)
end

function Timecycle:load()
    local file <close> = io.open(self.path, "rb")
    if not file then return nil, "Не найден config/timecycle.txt." end
    local keys, number = {}, 0
    for line in file:lines() do
        number = number + 1
        if number == 1 then line = line:gsub("^\239\187\191", "") end
        local data = line:gsub(";.*$", "")
        if data:match("%S") then
            local time, hex, sun, ambient = data:match("^%s*(%S+)%s+(#%x%x%x%x%x%x)%s+(%S+)%s+(%S+)%s*$")
            local hour = time and Timecycle.hour(time)
            sun, ambient = tonumber(sun), tonumber(ambient)
            if not hour or not (sun and sun >= 0 and sun <= 20 and ambient and ambient >= 0 and ambient <= 20)
                or (keys[#keys] and hour <= keys[#keys].hour) then
                return nil, ("Ошибка в config/timecycle.txt, строка %d."):format(number)
            end
            keys[#keys + 1] = {hour = hour, sky = self.toColor(hex), sun = sun, ambient = ambient}
        end
    end
    if #keys < 2 then return nil, "В config/timecycle.txt нужны хотя бы две строки времени." end
    return keys
end

function Timecycle.sample(keys, hour)
    hour = hour % 24
    local before, after = keys[#keys], keys[1]
    for index = 2, #keys do
        if hour >= keys[index - 1].hour and hour < keys[index].hour then
            before, after = keys[index - 1], keys[index]
            break
        end
    end
    local weight = ((hour - before.hour) % 24) / ((after.hour - before.hour) % 24)
    return {
        sky = {R = before.sky.R + (after.sky.R - before.sky.R) * weight,
            G = before.sky.G + (after.sky.G - before.sky.G) * weight,
            B = before.sky.B + (after.sky.B - before.sky.B) * weight, A = 1},
        sun = before.sun + (after.sun - before.sun) * weight,
        ambient = before.ambient + (after.ambient - before.ambient) * weight,
    }
end

local function sameIntensity(first, second)
    return type(first) == "number" and type(second) == "number" and math.abs(first - second) <= 1e-5
end

function Timecycle:applyLight(entry, target)
    local game = self.game
    local object = entry.object
    if not game.valid(object) then return true end
    local current = game.get(object, "Intensity")
    if type(current) ~= "number" then return false end
    if not sameIntensity(current, entry.written) then
        entry.original, entry.written = current, nil
    end
    local nextValue = target or entry.original
    if not sameIntensity(current, nextValue) then
        game.call(object, "SetIntensity", nextValue)
        local written = game.get(object, "Intensity")
        if not sameIntensity(written, nextValue) then return false end
        entry.written = target and written or nil
    end
    return true
end

function Timecycle:restoreLights(state)
    if not state.cycleLights then return true end
    local restored = true
    for key, entry in pairs(state.cycleLights) do
        if self:applyLight(entry, nil) then
            state.cycleLights[key] = nil
        else
            restored = false
        end
    end
    if restored then state.cycleLights = nil end
    return restored
end

function Timecycle:bindLights(state, owner, ambient)
    local game = self.game
    local lights = state.cycleLights or {}
    state.cycleLights = lights
    if not lights.sun or not game.valid(lights.sun.object) then
        local ownerId = game.id(owner)
        for _, light in ipairs(game.find("DirectionalLightComponent", 32)) do
            local name = game.name(light)
            if name and name:match("%.Sun$") and game.id(game.call(light, "GetOwner")) == ownerId then
                lights.sun = {object = light}
                break
            end
        end
    end
    if game.id(ambient) ~= game.id(lights.ambient and lights.ambient.object) then
        if not lights.ambient or self:applyLight(lights.ambient, nil) then
            lights.ambient = ambient and {object = ambient}
        end
    end
end

function Timecycle:maintainLights(state, frame)
    if not state.cycleLights then return true end
    for key, entry in pairs(state.cycleLights) do
        if not self:applyLight(entry, frame[key]) then return false end
    end
    return true
end

return Timecycle
