local Fog = {}
Fog.__index = Fog

local densityLimit = 0.15
local properties = {
    "FogDensity", "StartDistance", "FogMaxOpacity", "FogHeightFalloff", "FogCutoffDistance",
    "VolumetricFogStartDistance", "VolumetricFogNearFadeInDistance", "VolumetricFogExtinctionScale",
}

local function close(first, second)
    return math.abs(first - second) <= math.max(1e-8, math.abs(second) * 1e-6)
end

function Fog.new(settings, logger, game, savedLevel)
    return setmetatable({
        settings = settings,
        logger = logger,
        game = game,
        level = settings.enabled and (savedLevel or settings.intensity) or 0,
        entries = {},
        pendingRestores = {},
    }, Fog)
end

function Fog:read(object, property)
    local value = self.game.get(object, property)
    if type(value) == "number" and value >= 0 and value < math.huge then
        return value
    end
end

function Fog:snapshot(object, id)
    local entry = {object = object, id = id, name = self.game.name(object), values = {}}
    local detail = {}
    for _, property in ipairs(properties) do
        local value = self:read(object, property)
        local setter = "Set" .. property
        if value and self.game.get(object, setter) then
            entry.values[property] = {original = value, setter = setter}
            detail[#detail + 1] = ("%s=%.9g"):format(property, value)
        else
            self.logger.debug("FOG", property .. " недоступно · " .. entry.name)
        end
    end
    if not next(entry.values) then
        self.logger.write("ERROR", "Свойства тумана недоступны · " .. id, "fog-read:" .. id)
        return nil
    end
    detail[#detail + 1] = "bEnableVolumetricFog=" .. tostring(self.game.get(object, "bEnableVolumetricFog"))
    self.logger.write("FOG", "Сохранён исходный туман " .. entry.name .. " · " .. table.concat(detail, ", "))
    return entry
end

function Fog:observe(entry, property, state)
    local current = self:read(entry.object, property)
    if current and state.written and not close(current, state.written) then
        state.written = nil
        state.applied = false
        state.original = current
        state.externalChange = true
        self.logger.write("FOG", property .. " изменено извне · " .. entry.name, "fog-external:" .. entry.id .. property)
    end
    return current
end

function Fog:write(entry, property, state, before, target, quiet)
    local ok, err = pcall(function()
        entry.object[state.setter](entry.object, target)
    end)
    local current = self:read(entry.object, property)
    if current then
        if close(current, state.original) then
            state.written = nil
        else
            state.written = current
        end
    elseif ok and not close(target, state.original) then
        state.written = target
    end
    if ok and current and close(current, target) then
        if not quiet and not close(before, current) then
            self.logger.write("FOG", ("%s %.9g → %.9g · %s"):format(property, before, current, entry.name))
        end
        return true
    end
    local detail = ok and ("ожидалось %.9g, считано %s"):format(target, tostring(current)) or tostring(err)
    self.logger.write("ERROR", state.setter .. " · " .. entry.name .. " · " .. detail, "fog-write:" .. entry.id .. property)
    return false
end

function Fog:target(property, original, factor)
    local boundary = self.settings.referenceDistance
    local fullStart = math.min(boundary * 0.92, math.max(self.settings.minStartDistance, boundary * 0.42))
    if property == "FogDensity" then
        local base = math.max(original, self.settings.minimumDensity)
        local delta = math.min(self.settings.maxDensityDelta, math.max(0, densityLimit - base))
        local normal = base + delta * factor
        local dense = math.min(self.settings.peakDensity, 6000 / (boundary - fullStart))
        return normal + math.max(0, dense - normal) * factor ^ 3
    elseif property == "StartDistance" or property == "VolumetricFogStartDistance" then
        return original + (fullStart - original) * factor
    elseif property == "FogMaxOpacity" then
        return math.min(1, (factor / 0.95) ^ 1.5)
    elseif property == "FogHeightFalloff" then
        return original * (1 - factor ^ 2)
    end
    return original
end

function Fog:apply(entry, property, state, current, target, quiet)
    if close(target, current) then
        state.applied = state.written ~= nil
        return
    end
    state.applied = self:write(entry, property, state, current, target, quiet) and state.written ~= nil
end

function Fog:skyCutoffFor(entry, property)
    return property == "FogCutoffDistance" and entry.id == self.skyFogId and self.skyCutoff
end

function Fog:maintainSkyCutoff()
    local entry = self.entries[self.skyFogId]
    local property = "FogCutoffDistance"
    local state = entry and entry.values[property]
    if state and self.game.id(entry.object) == entry.id then
        local current = self:observe(entry, property, state)
        if current then
            if not state.written then
                state.original = current
            end
            local target = state.original > 0 and math.min(state.original, self.skyCutoff) or self.skyCutoff
            self:apply(entry, property, state, current, target, true)
        end
    end
end

function Fog:setSkyCutoff(component, distance)
    local id = distance and self.game.id(component)
    if id ~= self.skyFogId or distance ~= self.skyCutoff then
        self.skyFogId, self.skyCutoff = id, id and distance
        self:refresh(false)
    end
end

function Fog:updateEntry(entry, announce)
    local volumetric = self.game.get(entry.object, "bEnableVolumetricFog") == true
    local factor = self.level / 100
    for _, property in ipairs(properties) do
        local state = entry.values[property]
        if self:skyCutoffFor(entry, property) then
            self:maintainSkyCutoff()
        elseif state then
            local current = self:observe(entry, property, state)
            if current and (volumetric or not property:match("^Volumetric")) then
                if not state.written then
                    state.original = current
                end
                local target = self:target(property, state.original, factor)
                self:apply(entry, property, state, current, target, not announce)
            end
        end
    end
end

function Fog:restoreEntry(entry, retainSkyCutoff)
    if self.game.id(entry.object) ~= entry.id then
        return true
    end
    local restored = true
    for _, property in ipairs(properties) do
        local state = entry.values[property]
        if retainSkyCutoff and self:skyCutoffFor(entry, property) then
            self:maintainSkyCutoff()
        elseif state then
            state.applied = false
            local current = state.written and self:observe(entry, property, state)
            if state.written and (not current or not self:write(entry, property, state, current, state.original)) then
                restored = false
            end
        end
    end
    return restored
end

function Fog:retryRestores()
    for id, entry in pairs(self.pendingRestores) do
        if self:restoreEntry(entry) then
            self.pendingRestores[id] = nil
        end
    end
end

function Fog:setWorld(worldId)
    if worldId ~= self.worldId then
        local failures = 0
        for id, entry in pairs(self.entries) do
            if not self:restoreEntry(entry) then
                self.pendingRestores[id] = entry
                failures = failures + 1
            end
        end
        if failures > 0 then
            self.logger.write("ERROR", ("При смене карты осталось ошибок восстановления тумана: %d"):format(failures))
        end
        self.entries = {}
        self.skyFogId, self.skyCutoff = nil, nil
        self.worldId = worldId
    end
end

function Fog:maintain(announce)
    for id, entry in pairs(self.entries) do
        if self.game.id(entry.object) ~= id then
            self.entries[id] = nil
        elseif self.level == 0 then
            self:restoreEntry(entry, true)
        else
            self:updateEntry(entry, announce)
        end
    end
end

function Fog:refresh(announce)
    self:retryRestores()
    if not self.worldId or (not self.settings.enabled and not self.skyFogId and not next(self.entries)) then
        return
    end
    self:maintain(announce)
    if self.level == 0 and next(self.entries) and (not self.skyFogId or self.entries[self.skyFogId]) then
        return
    end
    local components, err = self.game.find("ExponentialHeightFogComponent", 128)
    if err then
        self.logger.write("ERROR", "Поиск ExponentialHeightFogComponent · " .. err, "fog-find")
        return
    end
    for _, object in ipairs(components) do
        local id = self.game.id(object)
        if id and not self.entries[id] and not self.pendingRestores[id] and self.game.inWorld(object, self.worldId) then
            local entry = self:snapshot(object, id)
            if entry then
                self.entries[id] = entry
                if self.level > 0 then
                    self:updateEntry(entry, true)
                elseif id == self.skyFogId then
                    self:maintainSkyCutoff()
                end
            end
        end
    end
    if not next(self.entries) then
        self.logger.write("FOG", "Ожидание ExponentialHeightFogComponent · " .. self.worldId, "fog-wait")
    end
end

function Fog:status()
    local applied, total, external, pendingRestore = 0, 0, 0, 0
    for _, entry in pairs(self.entries) do
        total = total + 1
        local active, changed, written = false, false, false
        for property, state in pairs(entry.values) do
            if not self:skyCutoffFor(entry, property) then
                active = active or state.applied
                changed = changed or (state.externalChange and state.applied)
                written = written or state.written ~= nil
            end
        end
        applied = active and applied + 1 or applied
        external = changed and external + 1 or external
        pendingRestore = written and pendingRestore + 1 or pendingRestore
    end
    if self.level == 0 then
        for _ in pairs(self.pendingRestores) do
            pendingRestore = pendingRestore + 1
        end
        if pendingRestore > 0 then
            return ("Уровень тумана 0%%, ошибка восстановления на %d компонентах"):format(pendingRestore)
        end
        return "Плотность тумана: 0% · настройки игры"
    end
    if total == 0 then
        return ("Уровень тумана %g%% ожидает компонент на текущей карте"):format(self.level)
    end
    local status = ("Плотность тумана: %g%% · применено к %d из %d компонентов"):format(self.level, applied, total)
    if external > 0 then
        status = status .. (" · повторно применено после обновления игры: %d"):format(external)
    end
    return status
end

function Fog:command(action, level)
    if action == "help" then
        return "/fd — состояние · /fd 0–100 — уровень · /fd 0 или /fd reset — восстановление"
    end
    if not self.settings.enabled then
        return "Fog Controller отключён в settings.json"
    end
    if action == "set" then
        self.level = level
        if level == 0 then
            self:maintain(false)
            self:retryRestores()
        else
            self:refresh(true)
        end
    else
        self:refresh(false)
    end
    local status = self:status()
    local renderFog = self.level > 0 and self.game:cvar("r.Fog")
    if renderFog and tonumber(renderFog) == 0 then
        status = status .. " · рендеринг тумана выключен (r.Fog=0)"
    end
    return status, action == "set" and level or nil
end

return Fog
