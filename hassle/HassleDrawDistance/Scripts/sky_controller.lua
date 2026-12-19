local Sky = {}
Sky.__index = Sky

local fogColors = {
    {"FogInscatteringLuminance", "SetFogInscatteringColor"},
    {"DirectionalInscatteringLuminance", "SetDirectionalInscatteringColor"},
    {"VolumetricFogEmissive", "SetVolumetricFogEmissive"},
    {"SkyAtmosphereAmbientContributionColorScale", "SetSkyAtmosphereAmbientContributionColorScale", true},
}
local skyLayers = {"SkyAtmosphereComponent", "VolumetricCloudComponent"}
local builtinTextures = {gray = "gray.png", stars = "stars.png", blue = "blue.png", cycle = "cycle.png"}
local skyRadius = 200000
local skyFogCutoff = 199000
local blueGain = 0.19
local blueHorizon = "#8B8FC1"
local channels = {"R", "G", "B", "A"}
local engineSphere = "StaticMesh /Engine/EngineSky/SM_SkySphere.SM_SkySphere"
local textureMaterial = "/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque"

local function readColor(game, value)
    local color = {}
    for _, channel in ipairs(channels) do
        local number = game.get(value, channel)
        if type(number) ~= "number" or number ~= number or math.abs(number) == math.huge then
            return nil
        end
        color[channel] = number
    end
    return color
end

local function sameColor(first, second)
    if not first or not second then
        return false
    end
    for _, channel in ipairs(channels) do
        if math.abs(first[channel] - second[channel]) > math.max(1e-7, math.abs(second[channel]) * 1e-6) then
            return false
        end
    end
    return true
end

local function srgb(value)
    value = value / 255
    return value <= 0.04045 and value / 12.92 or ((value + 0.055) / 1.055) ^ 2.4
end

local gray = srgb(128)

local function flatColor(hex)
    if not hex then
        return {R = gray, G = gray, B = gray, A = 1}
    end
    return {R = srgb(tonumber(hex:sub(2, 3), 16)), G = srgb(tonumber(hex:sub(4, 5), 16)),
        B = srgb(tonumber(hex:sub(6, 7), 16)), A = 1}
end

function Sky.new(logger, game, profiles, fogController, Timecycle)
    local mode, selection = profiles:load()
    return setmetatable({
        logger = logger, game = game, profiles = profiles, fogController = fogController,
        timecycle = Timecycle.new(profiles.root, game, flatColor),
        mode = mode, selection = selection,
    }, Sky)
end

function Sky:setWorld(world, id)
    self.world, self.worldId = world, id
    self.failure = nil
    self:refresh()
end

function Sky:environment()
    for _, actor in ipairs(self.game.find("WorldEnvironmentActor", 16)) do
        if self.game.inWorld(actor, self.worldId) then
            return actor
        end
    end
end

function Sky:component(owner, property)
    local direct = self.game.get(owner, property)
    if self.game.inWorld(direct, self.worldId) then
        return direct
    end
    for _, component in ipairs(self.game.find(property, 16)) do
        if self.game.inWorld(component, self.worldId) then
            return component
        end
    end
end

function Sky:setColor(component, spec, target)
    local setter = self.game.get(component, spec[2])
    if setter and pcall(setter, component, target) then
        return readColor(self.game, self.game.get(component, spec[1]))
    end
end

function Sky:restoreFog(state)
    local fog = state.fog
    local restored = self:updateVolumetricFog(state, false)
    if self.game.valid(fog) then
        for _, spec in ipairs(fogColors) do
            local property = spec[1]
            local values = state.colors[property]
            if values then
                local current = readColor(self.game, self.game.get(fog, property))
                if current and not sameColor(current, values.written) then
                    state.colors[property] = nil
                elseif sameColor(self:setColor(fog, spec, values.original), values.original) then
                    state.colors[property] = nil
                else
                    restored = false
                end
            end
        end
    else
        state.colors = {}
    end
    return restored
end

function Sky:updateVolumetricFog(state, flat)
    local game = self.game
    if not game.valid(state.fog) then
        state.disabledVolumetricFog = nil
    elseif flat and game.get(state.fog, "bEnableVolumetricFog") == true then
        game.call(state.fog, "SetVolumetricFog", false)
        if game.get(state.fog, "bEnableVolumetricFog") ~= false then return false end
        state.disabledVolumetricFog = true
    elseif not flat and state.disabledVolumetricFog then
        game.call(state.fog, "SetVolumetricFog", true)
        if game.get(state.fog, "bEnableVolumetricFog") ~= true then return false end
        state.disabledVolumetricFog = nil
    end
    return true
end

function Sky:neutralFog(state)
    local fog = state.fog
    if not self.game.valid(fog) then
        return
    end
    for _, spec in ipairs(fogColors) do
        local property = spec[1]
        local current = readColor(self.game, self.game.get(fog, property))
        local previous = state.colors[property]
        if current then
            local owned = previous and sameColor(current, previous.written)
            local original = owned and previous.original or current
            if not owned then state.colors[property] = nil end
            local target
            if state.fogTint and (property == "FogInscatteringLuminance" or property == "VolumetricFogEmissive") then
                target = {R = state.fogTint.R, G = state.fogTint.G, B = state.fogTint.B, A = current.A}
            else
                local luminance = (spec[3] or state.fogTint) and 0 or
                    0.2126 * original.R + 0.7152 * original.G + 0.0722 * original.B
                target = {R = luminance, G = luminance, B = luminance, A = current.A}
            end
            if not sameColor(current, target) then
                local written = self:setColor(fog, spec, target)
                if written and not sameColor(written, current) then
                    state.colors[property] = {original = original, written = written}
                end
            end
        end
    end
end

function Sky:restoreLayer(state, name)
    local layer = state.layers[name]
    local component = layer and layer.component
    if self.game.valid(component) and layer.changed then
        if self.game.get(component, "bRenderInMainPass") ~= true then
            self.game.call(component, "SetRenderInMainPass", true)
        end
        if self.game.get(component, "bRenderInMainPass") ~= true then
            return false
        end
    end
    state.layers[name] = nil
    return true
end

function Sky:createMesh(owner, material)
    local game = self.game
    local class = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
    if not game.valid(class) then return nil end
    local vertices, triangles, uvs, colors = {}, {}, {}, {}
    local columns, rows = 64, 32
    for row = 0, rows do
        local v = row / rows
        local latitude = v * math.pi
        local elevation = skyRadius * math.cos(latitude)
        local ring = skyRadius * math.sin(latitude)
        for column = 0, columns do
            local u = column / columns
            local azimuth = u * 2 * math.pi
            vertices[#vertices + 1] = {X = ring * math.cos(azimuth), Y = ring * math.sin(azimuth), Z = elevation}
            uvs[#uvs + 1] = {X = u, Y = v}
            colors[#colors + 1] = {R = 1, G = 1, B = 1, A = 1}
            if row < rows and column < columns then
                local first = row * (columns + 1) + column
                local below = first + columns + 1
                triangles[#triangles + 1] = first
                triangles[#triangles + 1] = below
                triangles[#triangles + 1] = first + 1
                triangles[#triangles + 1] = first + 1
                triangles[#triangles + 1] = below
                triangles[#triangles + 1] = below + 1
            end
        end
    end
    local transform = {
        Translation = {X = 0, Y = 0, Z = 0},
        Rotation = {X = 0, Y = 0, Z = 0, W = 1},
        Scale3D = {X = 1, Y = 1, Z = 1},
    }
    local mesh = game.call(owner, "AddComponentByClass", class, true, transform, false)
    if not game.valid(mesh) then return nil end
    game.call(mesh, "SetCastShadow", false)
    game.call(mesh, "SetCollisionEnabled", 0)
    game.call(mesh, "CreateMeshSection_LinearColor", 0, vertices, triangles, {}, uvs, {}, {}, {}, colors, {}, false, false)
    game.call(mesh, "SetMaterial", 0, material)
    if game.call(mesh, "GetNumSections") == 1 and game.id(game.call(mesh, "GetMaterial", 0)) == game.id(material) then
        return mesh
    end
    game.call(mesh, "K2_DestroyComponent", owner)
end

function Sky:centerMesh(state)
    local position = self.game.call(state.camera, "GetCameraLocation")
    if not position then return end
    local old = state.center
    if not old or math.abs(old.X - position.X) + math.abs(old.Y - position.Y) + math.abs(old.Z - position.Z) >= 500 then
        local center = {X = position.X, Y = position.Y, Z = position.Z}
        self.game.call(state.mesh, "K2_SetWorldLocation", center, false, {}, true)
        state.center = center
    end
end

function Sky:rememberEnvironment(state, owner)
    for _, property in ipairs(skyLayers) do
        local component = self:component(owner, property)
        local previous = state.layers[property]
        if (not previous or self.game.id(component) ~= self.game.id(previous.component)) and
            self:restoreLayer(state, property) and component then
            state.layers[property] = {component = component}
        end
    end
    local fog = self:component(owner, "ExponentialHeightFogComponent")
    if self.game.id(fog) ~= self.game.id(state.fog) and self:restoreFog(state) then
        state.fog = fog
    end
    if state.frame then
        self.timecycle:bindLights(state, owner, self:component(owner, "SkyLightComponent"))
    end
    local controller = self.game:localController(self.worldId)
    state.camera = self.game.get(controller, "PlayerCameraManager")
    self.fogController:setSkyCutoff(state.fog, skyFogCutoff)
end

function Sky:hideLayers(state)
    local game = self.game
    for _, property in ipairs(skyLayers) do
        local layer = state.layers[property]
        local component = layer and layer.component
        if game.valid(component) and game.get(component, "bRenderInMainPass") == true then
            game.call(component, "SetRenderInMainPass", false)
            if game.get(component, "bRenderInMainPass") == false then
                layer.changed = true
            elseif property == "SkyAtmosphereComponent" then
                return false
            end
        end
    end
    return true
end

function Sky:maintain()
    local state = self.active
    if not state or self.mode == "reset" or state.worldId ~= self.worldId then
        return
    end
    local game = self.game
    if game.id(state.dome) ~= state.domeId then
        return
    end
    if game.get(state.dome, "bVisible") == true then
        game.call(state.dome, "SetVisibility", false, false)
        if game.get(state.dome, "bVisible") ~= false then return false end
        state.hiddenDome = true
    end
    self:centerMesh(state)
    if not self:hideLayers(state) or not self:updateVolumetricFog(state, true) then
        return false
    end
    self:neutralFog(state)
    self.fogController:maintainSkyCutoff()
    if state.frame then return self.timecycle:maintainLights(state, state.frame) end
    return self.timecycle:restoreLights(state)
end

function Sky:assignTexture(instance, texture)
    local game = self.game
    local parameter = FName("SlateUI")
    local original = game.call(instance, "K2_GetTextureParameterValue", parameter)
    local textureId = game.id(texture)
    if not textureId then
        return false
    end
    game.call(instance, "SetTextureParameterValue", parameter, texture)
    if game.id(game.call(instance, "K2_GetTextureParameterValue", parameter)) == textureId then
        return true
    end
    if game.valid(original) then
        game.call(instance, "SetTextureParameterValue", parameter, original)
    end
    return false
end

function Sky:setTint(instance, color, gain)
    local target = color and {R = color.R / gray, G = color.G / gray, B = color.B / gray, A = 1}
        or {R = gain or 1, G = gain or 1, B = gain or 1, A = 1}
    local parameter = FName("TintColorAndOpacity")
    self.game.call(instance, "SetVectorParameterValue", parameter, target)
    return sameColor(readColor(self.game, self.game.call(instance, "K2_GetVectorParameterValue", parameter)), target)
end

function Sky:cycleFrame(owner, reload)
    if not self.cycleKeys or reload then
        local keys, reason = self.timecycle:load()
        if not keys then return nil, reason end
        self.cycleKeys = keys
    end
    local hour = self.selection and self.timecycle.hour(self.selection) or self.game.call(owner, "GetTimeOfDay")
    if type(hour) ~= "number" or hour ~= hour or math.abs(hour) == math.huge then
        return nil, "Игровое время пока недоступно."
    end
    return self.timecycle.sample(self.cycleKeys, hour)
end

function Sky:advanceCycle(frame)
    local state = self.active
    if not state or not state.frame or self.mode ~= "cycle" then return true end
    frame = frame or self:cycleFrame(state.owner)
    if not frame then return false end
    if not sameColor(state.fogTint, frame.sky) then
        local material = self.game.call(state.mesh, "GetMaterial", 0)
        if not self:setTint(material, frame.sky) then return false end
    end
    state.frame, state.fogTint, state.materialTint = frame, frame.sky, frame.sky
    return true
end

function Sky:applyPanorama(owner, dome, filename, reload, hex, frame)
    local game = self.game
    local id = game.id(dome)
    local state = self.active
    local sameDome = state and state.domeId == id and game.valid(state.mesh)
    local layerError = "Движок не подтвердил переключение неба."
    if sameDome and state.filename == filename and state.hex == hex and not reload then
        self:rememberEnvironment(state, owner)
        return self:advanceCycle(frame) and self:maintain(), layerError
    end
    local preset = filename:lower()
    local materialTint = frame and frame.sky or (preset == builtinTextures.gray and flatColor(hex))
    local gain = preset == builtinTextures.blue and blueGain or nil
    local fogTint = materialTint
    if gain then
        fogTint = flatColor(blueHorizon)
        fogTint.R, fogTint.G, fogTint.B = fogTint.R * gain, fogTint.G * gain, fogTint.B * gain
    end

    local resolved, path = self.profiles:resolve(filename)
    if not resolved then
        return false, path
    end
    local renderer = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local texture = game.call(renderer, "ImportFileAsTexture2D", self.world, path)
    if not game.valid(texture) then
        return false, "Движок не смог загрузить " .. filename .. "."
    end
    if sameDome then
        self:rememberEnvironment(state, owner)
        if not self:maintain() then
            return false, layerError
        end
        local instance = game.call(state.mesh, "GetMaterial", 0)
        if not self:setTint(instance, materialTint, gain) or not self:assignTexture(instance, texture) then
            self:setTint(instance, state.materialTint, state.gain)
            return false, "Движок не подтвердил новую панораму."
        end
        state.filename, state.hex, state.fogTint, state.frame = filename, hex, fogTint, frame
        state.materialTint, state.gain = materialTint, gain
        self:rememberEnvironment(state, owner)
        self:neutralFog(state)
        if frame then
            self.timecycle:maintainLights(state, frame)
        else
            self.timecycle:restoreLights(state)
        end
        self.logger.write("SKY", "Панорама применена · " .. filename)
        return true
    end

    if state and not self:restore() then
        return false, "Не удалось восстановить предыдущий материал неба."
    end
    local mesh = game.call(dome, "GetStaticMesh") or game.get(dome, "StaticMesh")
    if game.name(mesh) ~= engineSphere then
        return false, "Совместимый купол не найден на текущей карте."
    end
    local base = StaticFindObject(textureMaterial)
    if not game.valid(base) then
        return false, "Штатный материал для панорамы не найден."
    end
    local library = StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
    local instance = game.call(library, "CreateDynamicMaterialInstance", dome, base, FName("None"), 0)
    local materialId = game.id(instance)
    if not materialId then
        return false, "Движок не создал материал панорамы."
    end
    if not self:assignTexture(instance, texture) then
        return false, "Движок не подтвердил текстуру панорамы."
    end
    if not self:setTint(instance, materialTint, gain) then
        return false, "Движок не подтвердил цвет неба."
    end
    local customMesh = self:createMesh(owner, instance)
    if not customMesh then return false, "Движок не создал купол панорамы." end
    self.active = {
        owner = owner, mesh = customMesh, dome = dome, domeId = id, worldId = self.worldId,
        colors = {}, layers = {}, filename = filename, hex = hex, fogTint = fogTint,
        materialTint = materialTint, gain = gain, frame = frame,
    }
    self:rememberEnvironment(self.active, owner)
    if not self:maintain() then
        self:restore()
        return false, layerError
    end
    self.logger.write("SKY", "Панорама применена · " .. filename)
    return true
end

function Sky:restore()
    local state = self.active
    if not state then
        return true
    end
    local game = self.game
    self.fogController:setSkyCutoff()
    local restored = self:restoreFog(state)
    if not self.timecycle:restoreLights(state) then restored = false end
    for _, property in ipairs(skyLayers) do
        if not self:restoreLayer(state, property) then
            restored = false
        end
    end
    if state.hiddenDome and game.id(state.dome) == state.domeId then
        game.call(state.dome, "SetVisibility", true, false)
        if game.get(state.dome, "bVisible") ~= true then restored = false end
    end
    if game.valid(state.mesh) then
        game.call(state.mesh, "SetVisibility", false, false)
        local destroy = game.get(state.mesh, "K2_DestroyComponent")
        if not destroy or not pcall(destroy, state.mesh, state.owner) then restored = false end
    end
    if restored then
        self.active = nil
    end
    return restored
end

function Sky:refresh(reload)
    if self.active and (self.mode == "reset" or self.active.worldId ~= self.worldId) and not self:restore() then
        return "Не удалось восстановить небо. Сброс будет повторён.", false
    end
    if self.mode == "reset" then
        return "Небо игры.", true
    end
    if not self.worldId then
        return "Ожидание игровой карты."
    end
    local owner = self:environment()
    local dome = self.game.get(owner, "SkySphereComponent")
    if not self.game.inWorld(dome, self.worldId) then
        return "Ожидание совместимого купола на игровой карте."
    end
    local hex = self.mode == "color" and self.selection or nil
    local filename = hex and builtinTextures.gray or builtinTextures[self.mode] or self.selection
    local id = self.game.id(dome)
    if self.failure and self.failure.id == id and self.failure.filename == filename then
        return self.failure.reason, false
    end
    local frame
    if self.mode == "cycle" then
        local reason
        frame, reason = self:cycleFrame(owner, reload)
        if not frame then return reason, false end
    end
    local applied, reason = self:applyPanorama(owner, dome, filename, reload, hex, frame)
    if applied then
        if self.mode == "gray" then
            return "Серая атмосфера включена.", true
        elseif self.mode == "stars" then
            return "Серое небо со звёздами включено.", true
        elseif self.mode == "blue" then
            return "Синее ночное небо включено.", true
        elseif frame then
            return "Таймцикл · " .. (self.selection or "игровое время"), true
        elseif hex then
            return "Цвет неба · " .. hex, true
        end
        return "Скайбокс активен · " .. filename, true
    end
    self.failure = {id = id, reason = reason, filename = filename}
    self.logger.write("SKY", reason, "sky-panorama")
    return reason, false
end

function Sky:command(action, name)
    if action == "help" then
        return "/sky gray — серое небо · /sky blue — синяя ночь · /sky color #RRGGBB — свой цвет · /sky cycle [ЧЧ:ММ] — таймцикл · /sky stars — звёзды · /sky use имя.png — свой скайбокс · /sky reset — небо игры"
    end
    if action == "status" then
        return self:refresh()
    end

    local selection
    if action == "color" then
        selection = self.profiles.normalizeColor(name)
        if not selection then return "Введите цвет в формате #RRGGBB." end
    elseif action == "cycle" then
        if name and not self.timecycle.hour(name) then return "Введите время в формате ЧЧ:ММ, от 00:00 до 23:59." end
        selection = name
    elseif action ~= "reset" then
        local reason
        selection, reason = self.profiles:resolve(builtinTextures[action] or name)
        if not selection then
            return reason
        end
    end
    local previousMode, previousSelection, previousFailure, previousKeys =
        self.mode, self.selection, self.failure, self.cycleKeys
    self.mode, self.selection, self.failure = action, selection, nil
    local message, applied = self:refresh(true)
    if applied == false and action ~= "reset" then
        self.mode, self.selection, self.failure, self.cycleKeys = previousMode, previousSelection, previousFailure, previousKeys
        return message
    end
    local saved, reason = self.profiles:save(action, selection)
    if not saved then
        return message .. " · " .. reason
    end
    return message
end

return Sky
