local Distance = {}
Distance.__index = Distance

local cvars = {
    "r.HLOD", "r.HLOD.DistanceScale", "r.HLOD.DistanceOverride",
    "r.HLOD.DistanceOverrideScale", "r.HLOD.MaximumLevel",
    "wp.Runtime.HLOD", "wp.Runtime.MaxLoadingStreamingCells",
    "r.ViewDistanceScale", "r.StaticMeshLODDistanceScale", "r.SkeletalMeshLODBias",
    "r.LandscapeLOD0DistributionScale", "r.LandscapeLODDistributionScale", "r.AllowOcclusionQueries",
    "r.Streaming.MipBias", "r.Streaming.PoolSize", "r.Streaming.LimitPoolSizeToVRAM",
    "r.Fog", "r.VolumetricFog", "r.SkyAtmosphere",
}

local sampleLimit = 32
local minNearbyRadius = 12000
local baseline = "Дальность прорисовки: 0% · параметры игры"
local runtimeArrays = {
    WorldPartitionRuntimeSpatialHash = {"StreamingGrids", "GridName"},
    WorldPartitionRuntimeHashSet = {"RuntimeStreamingData", "Name"},
}
local samples = {
    {"WorldPartitionHLOD", "LODLevel", "MinVisibleDistance"},
    {"WorldPartitionCustomHLOD"},
    {"LODActor", "LODLevel", "LODDrawDistance"},
    {"WorldPartitionRuntimeCell", "bIsHLOD", "bIsAlwaysLoaded"},
    {"LandscapeProxy", "LOD0DistributionSetting", "LODDistributionSetting"},
    {"CullDistanceVolume", "bEnabled"},
    {"StaticMeshActor", "LDMaxDrawDistance", "CachedMaxDrawDistance", "bNeverDistanceCull"},
}

function Distance.new(settings, logger, game, savedLevel)
    local level = settings.enabled and math.min(savedLevel or 0, settings.maxLevel) or 0
    return setmetatable({settings = settings, logger = logger, game = game, level = level}, Distance)
end

function Distance:setWorld(world, id)
    self.world, self.worldId = world, id
    self.nearestGridRange = nil
    self.runtimeHash, self.inspected, self.attempted = nil, false, nil
    self:restoreSource()
end

function Distance:partition()
    local level = self.game.get(self.world, "PersistentLevel")
    local worldSettings = self.game.get(level, "WorldSettings")
    local partition = self.game.get(worldSettings, "WorldPartition")
    if self.game.inWorld(partition, self.worldId) then
        return partition
    end
    for _, candidate in ipairs(self.game.find("WorldPartition", sampleLimit)) do
        if self.game.inWorld(candidate, self.worldId) then
            return candidate
        end
    end
end

function Distance:inspectHash()
    local partition = self:partition()
    if not partition then
        self.logger.write("DIST", "World Partition для текущего мира не найден", "partition")
        return
    end
    local hash = self.game.get(partition, "RuntimeHash")
    if self.game.valid(hash) then
        local className = self.game.name(self.game.call(hash, "GetClass"))
        self.runtimeHash = className and className:match("([%w_]+)$")
    end
    self.logger.write("DIST", "World Partition: " .. self.game.name(partition) ..
        " · Runtime Hash: " .. (self.runtimeHash or "недоступен через Lua"), "partition")
    local layout = runtimeArrays[self.runtimeHash]
    if not layout then
        return
    end
    local field, nameField = layout[1], layout[2]
    local array = self.game.get(hash, field)
    local size = self.game.call(array, "GetArrayNum")
    if type(size) ~= "number" then
        self.logger.write("DIST", field .. " недоступен через Lua", "runtime-array")
        return
    end
    self.logger.write("DIST", ("%s: %d"):format(field, size), "runtime-array")
    self.nearestGridRange = nil
    for i = 1, math.min(size, sampleLimit) do
        local grid = self.game.get(array, i)
        local range = self.game.get(grid, "LoadingRange")
        if type(range) == "number" and range > 0 and range < (self.nearestGridRange or math.huge) then
            self.nearestGridRange = range
        end
        local entry = ("%s[%d]"):format(field, i)
        local name = self.game.call(self.game.get(grid, nameField), "ToString")
        if name then
            entry = entry .. " (" .. name .. ")"
        end
        local value = type(range) == "number" and ("%.9g см"):format(range) or "недоступна через Lua"
        self.logger.write("DIST", entry .. " · LoadingRange: " .. value, "runtime-grid:" .. i)
    end
end

function Distance:inspectObjects(spec)
    local class = spec[1]
    local objects, err = self.game.find(class, sampleLimit)
    if err then
        self.logger.write("ERROR", class .. " · " .. err, "distance-class:" .. class)
        return
    end
    local count, examples = 0, {}
    for _, object in ipairs(objects) do
        if self.game.inWorld(object, self.worldId) then
            count = count + 1
            if #examples < 3 then
                local component = class == "StaticMeshActor" and self.game.get(object, "StaticMeshComponent") or object
                local fields = {}
                for i = 2, #spec do
                    local value = self.game.get(component, spec[i])
                    if type(value) == "number" or type(value) == "boolean" then
                        fields[#fields + 1] = spec[i] .. "=" .. tostring(value)
                    end
                end
                local name = self.game.name(object)
                if #fields > 0 then
                    name = name .. " · " .. table.concat(fields, ", ")
                end
                examples[#examples + 1] = name
            end
        end
    end
    local summary = ("%s: %d в выборке из %d"):format(class, count, #objects)
    if #examples > 0 then
        summary = summary .. " · " .. table.concat(examples, " | ")
    end
    self.logger.write("DIST", summary, "distance-class:" .. class)
end

function Distance:inspect(force)
    if not self.settings.enabled or not self.worldId or (self.inspected and not force) then
        return
    end
    self.logger.write("DIST", "Проверка прорисовки · " .. self.game.name(self.world), "distance-world")
    self.runtimeHash = nil
    self:inspectHash()
    for _, spec in ipairs(samples) do
        self:inspectObjects(spec)
    end
    for _, cvar in ipairs(cvars) do
        local value, reason = self.game:cvar(cvar)
        local detail = value and " = " .. value or " · " .. reason
        self.logger.write("DIST", cvar .. detail, "cvar:" .. cvar)
    end
    self.inspected = true
end

local function positive(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

local function same(first, second)
    return type(first) == "number" and (first == second or
        (first < math.huge and second < math.huge and math.abs(first - second) <= math.max(1e-7, second * 1e-6)))
end

local function shapes(game, controller)
    local array = game.get(controller, "StreamingSourceShapes")
    return array, game.call(array, "GetArrayNum"), game.call(array, "GetArrayDataAddress")
end

function Distance:restoreSource()
    local source = self.source
    if not source then return true end
    local game = self.game
    if game.id(source.controller) ~= source.id then
        self.source = nil
        return true
    end
    local array, count, address = shapes(game, source.controller)
    if count == nil or (source.address and count > 0 and not address) then
        self.logger.write("ERROR", "Не прочитан источник World Partition для восстановления", "distance-restore-read")
        return false
    end
    if count == source.count and address == source.address then
        local restored = true
        for index, field in ipairs(source.fields) do
            local shape = game.get(array, index)
            local current = game.get(shape, field.name)
            local gridBound = game.get(shape, "bUseGridLoadingRange")
            if field.written and gridBound == nil then
                restored = false
            elseif field.written and gridBound == field.gridBound and (current == nil or same(current, field.written)) then
                local ok = pcall(function() shape[field.name] = field.original end)
                if ok and same(game.get(shape, field.name), field.original) then
                    field.written = nil
                else
                    restored = false
                end
            else
                field.written = nil
            end
        end
        if not restored then
            self.logger.write("ERROR", "Не восстановлен радиус источника World Partition", "distance-restore")
            return false
        end
    end
    self.source = nil
    return true
end

function Distance:sourceFor(controller, id)
    local game = self.game
    if game.get(controller, "bEnableStreamingSource") ~= true or
        game.get(controller, "bStreamingSourceShouldActivate") ~= true then
        return nil, "источник локального игрока не активирует ячейки"
    end
    local array, count, address = shapes(game, controller)
    if type(count) ~= "number" or count < 1 or count > sampleLimit then
        return nil, "настроенная форма источника World Partition недоступна"
    end
    local fields = {}
    for index = 1, count do
        local shape = game.get(array, index)
        local gridBound = game.get(shape, "bUseGridLoadingRange")
        local name = gridBound and "LoadingRangeScale" or "Radius"
        local original = game.get(shape, name)
        if type(gridBound) ~= "boolean" or not positive(original) then
            return nil, "не удалось прочитать радиус формы источника"
        end
        fields[index] = {name = name, original = original, gridBound = gridBound}
    end
    return {controller = controller, id = id, worldId = self.worldId, count = count, address = address, fields = fields}
end

function Distance:ownsSource(source)
    local game = self.game
    if game.get(source.controller, "bEnableStreamingSource") ~= true or
        game.get(source.controller, "bStreamingSourceShouldActivate") ~= true then return false end
    local array, count, address = shapes(game, source.controller)
    if count ~= source.count or address ~= source.address then return false end
    for index, field in ipairs(source.fields) do
        local shape = game.get(array, index)
        if game.get(shape, "bUseGridLoadingRange") ~= field.gridBound or
            not same(game.get(shape, field.name), field.written or field.original) then return false end
    end
    return true
end

function Distance:applySource(source, intensity)
    local game = self.game
    local array = shapes(game, source.controller)
    local radius, targets = nil, {}
    local ok, err = pcall(function()
        for index, field in ipairs(source.fields) do
            local shape = array[index]
            local units = field.gridBound and self.nearestGridRange or (not field.gridBound and 1 or nil)
            local minimum = field.original * self.settings.minRangeScale
            if units then
                minimum = math.max(minimum, math.min(field.original, minNearbyRadius / units))
            elseif field.gridBound then
                minimum = math.max(minimum, field.original * 0.35)
            end
            local maximum = field.original * self.settings.maxRangeScale
            local target = minimum + (maximum - minimum) * intensity
            targets[index] = target
            if units then radius = math.min(radius or math.huge, target * units) end
            local current = shape[field.name]
            if not same(current, target) then
                local written, writeError = pcall(function() shape[field.name] = target end)
                current = game.get(shape, field.name)
                if type(current) == "number" then
                    field.written = not same(current, field.original) and current or nil
                elseif written then
                    field.written = target
                end
                assert(written, writeError)
            end
            assert(same(current, target), "записанный радиус не совпадает")
        end
        local output = {}
        source.controller:GetStreamingSourceShapes(output)
        local selected = output.OutShapes or output
        for index, field in ipairs(source.fields) do
            local shape = game.get(selected, index)
            local current = game.get(shape, field.name)
            if current == nil then current = game.get(game.call(shape, "get"), field.name) end
            assert(same(current, targets[index]), "движок вернул другой радиус")
        end
    end)
    if not ok then
        self.logger.write("ERROR", "GetStreamingSourceShapes · " .. tostring(err), "distance-source")
        return false
    end
    source.radius = radius
    return true
end

function Distance:refresh(explicit)
    if not self.settings.enabled then return end
    if self.level == 0 or (self.source and self.source.worldId ~= self.worldId) then
        if not self:restoreSource() then
            self.message = "Ошибка восстановления радиуса World Partition."
            return
        end
        self.message = nil
        if self.level == 0 then return end
    end
    if not self.worldId then
        self.message = "Дальность ожидает загрузку игрового мира."
        return
    end
    if not runtimeArrays[self.runtimeHash] then
        self.message = "Дальность недоступна · World Partition текущей карты не подтверждён. См. HassleDrawDistance.log."
        return
    end
    local controller = self.game:localController(self.worldId)
    local id = self.game.id(controller)
    if self.source and (self.source.id ~= id or not self:ownsSource(self.source)) then
        local sameController = self.source.id == id
        if not self:restoreSource() then
            self.message = "Ошибка восстановления радиуса World Partition."
            return
        end
        if sameController and not explicit then
            self.message = "Дальность прорисовки изменена извне."
        end
    end
    if not id then
        self.attempted = nil
        self.message = "Дальность ожидает локального игрока."
        return
    end
    if self.attempted == id and not explicit and self.source then return end
    local source, reason = self.source, nil
    if not source then source, reason = self:sourceFor(controller, id) end
    if not source then
        self.message = "Дальность недоступна · " .. reason .. "."
        return
    end
    self.attempted, self.source = id, source
    local intensity = (math.max(1, self.level) - 1) / 99
    if self:applySource(source, intensity) then
        self.message = ("Дальность прорисовки: %g%%"):format(self.level)
        if source.radius then
            self.message = self.message .. (" · ближайшая граница ≈ %.0f м"):format(source.radius / 100)
        end
        self.logger.write("DIST", self.message .. " · " .. self.runtimeHash)
    elseif self:restoreSource() then
        self.message = "Дальность недоступна · движок не подтвердил радиус. См. HassleDrawDistance.log."
    else
        self.message = "Ошибка восстановления радиуса World Partition."
    end
end

function Distance:command(action, level)
    if action == "help" then
        return "/dist — текущий уровень и диагностика · /dist 1–100 — от ближней до дальней загрузки World Partition · /dist 0 или /dist reset — параметры игры"
    end
    if not self.settings.enabled then
        return "Distance Controller отключён в settings.json"
    end
    if action == "set" and level > self.settings.maxLevel then
        return ("Предел уровня в settings.json — %g%%"):format(self.settings.maxLevel)
    end
    if action == "set" then
        self.level = level
    end
    if action == "status" or self.level > 0 then self:inspect(action == "status" or not self.runtimeHash) end
    self:refresh(action == "set" and self.level > 0)
    local message = self.message or baseline .. (action == "status" and " · диагностика в HassleDrawDistance.log" or "")
    return message, action == "set" and level or nil
end

return Distance
