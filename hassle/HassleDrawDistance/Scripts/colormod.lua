local ColorMod = {}
ColorMod.__index = ColorMod

local fields = {
    color = {enable = {1, 0, 1}, chroma = {1, 0, 8}},
    bloom = {enable = {0, 0, 1}, darkness = {0, 0, 8}, power = {0.66, 0, 8}, size = {5.26, 0, 64}},
}
for _, channel in ipairs({"r", "g", "b"}) do
    fields.color["gamma" .. channel] = {1, 0.05, 20}
    fields.color["contrast" .. channel] = {1, 0, 8}
    fields.color["brightness" .. channel] = {0, -1, 1}
end

local function vector(x, y, z, w)
    return {X = x, Y = y, Z = z, W = w}
end

local function channels(out, property, x, y, z, neutral)
    if x ~= neutral or y ~= neutral or z ~= neutral then
        out[property] = vector(x, y, z, neutral)
    end
end

local function loadProfile(path)
    local file <close> = io.open(path, "rb")
    if not file then return nil, "Не найден config/colormod.ini." end
    local values = {color = {}, bloom = {}}
    for section, keys in pairs(fields) do
        for key, range in pairs(keys) do values[section][key] = range[1] end
    end

    local section, found, count = nil, false, 0
    for line in file:lines() do
        count = count + 1
        if count == 1 then line = line:gsub("^\239\187\191", "") end
        line = line:gsub("[;#].*$", "")
        local heading = line:match("^%s*%[([^%]]+)%]%s*$")
        if heading then
            section = heading:match("^%s*(.-)%s*$"):lower()
            if fields[section] then found = true end
        else
            local key, raw = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
            key = key and key:lower()
            local range = fields[section] and fields[section][key]
            if range then
                local value = tonumber((raw:gsub(",", ".")))
                if not value or not (value >= range[2] and value <= range[3]) or
                    (key == "enable" and value ~= 0 and value ~= 1) then
                    return nil, ("Ошибка в colormod.ini, строка %d · %s."):format(count, key)
                end
                values[section][key] = value
            end
        end
    end
    if not found then return nil, "В colormod.ini нужна секция [COLOR] или [BLOOM]." end

    local color, bloom = values.color, values.bloom
    local overrides = {}
    if color.enable == 1 then
        channels(overrides, "ColorSaturation", color.chroma, color.chroma, color.chroma, 1)
        channels(overrides, "ColorGamma", 1 / color.gammar, 1 / color.gammag, 1 / color.gammab, 1)
        channels(overrides, "ColorContrast", color.contrastr, color.contrastg, color.contrastb, 1)
        channels(overrides, "ColorOffset", color.brightnessr, color.brightnessg, color.brightnessb, 0)
    end
    if bloom.enable == 1 then
        overrides.BloomIntensity = bloom.power
        overrides.BloomThreshold = bloom.darkness
        overrides.BloomSizeScale = bloom.size
        overrides.BloomMethod = 0
    end
    return {overrides = overrides, chroma = color.enable == 1 and color.chroma}
end

local function same(actual, expected)
    if type(expected) == "table" then
        for channel, value in pairs(expected) do
            if math.abs(actual[channel] - value) > 1e-5 then return false end
        end
        return true
    end
    return expected ~= nil and math.abs(actual - expected) <= 1e-5
end

function ColorMod.new(root, logger, game, enabled)
    local self = setmetatable({path = root .. "config/colormod.ini", logger = logger, game = game}, ColorMod)
    if enabled == false then return self end
    local profile, reason = loadProfile(self.path)
    self.profile, self.failure = profile, reason
    if reason then logger.write("COLOR", reason) end
    return self
end

function ColorMod:volume()
    local game = self.game
    local selected, priority
    for _, volume in ipairs(game.find("PostProcessVolume", 64)) do
        if game.inWorld(volume, self.worldId) and game.get(volume, "bEnabled") == true and
            game.get(volume, "bUnbound") == true and (game.get(volume, "BlendWeight") or 0) > 0 then
            local candidate = game.get(volume, "Priority") or 0
            if not selected or candidate > priority then selected, priority = volume, candidate end
        end
    end
    return selected
end

function ColorMod:restore()
    local entry = self.entry
    if not entry then return true end
    if self.game.id(entry.volume) == entry.id then
        local ok = pcall(function()
            local settings = entry.volume.Settings
            for property, field in pairs(entry.fields) do
                local flag = "bOverride_" .. property
                if same(settings[property], field.written) then
                    settings[property] = field.original
                    assert(same(settings[property], field.original), property)
                end
                if settings[flag] == true then
                    settings[flag] = field.originalFlag
                    assert(settings[flag] == field.originalFlag, flag)
                end
            end
        end)
        if not ok then return nil, "Не удалось восстановить цветокоррекцию игры." end
    end
    self.entry = nil
    return true
end

function ColorMod:apply()
    local entry = self.entry
    local settings = entry.volume.Settings
    for property, value in pairs(self.profile.overrides) do
        local flag = "bOverride_" .. property
        local field = entry.fields[property] or {}
        local current, enabled = settings[property], settings[flag]
        if not same(current, field.written) then
            field.original = type(value) == "table" and vector(current.X, current.Y, current.Z, current.W) or current
        end
        if field.originalFlag == nil or enabled ~= true then field.originalFlag = enabled end
        entry.fields[property] = field
        field.written = value
        if not same(current, value) then settings[property] = value end
        if enabled ~= true then settings[flag] = true end
        assert(same(settings[property], value) and settings[flag] == true, property)
    end
end

function ColorMod:setWorld(worldId)
    if self.worldId ~= worldId then
        self.worldId = worldId
        self:refresh()
    end
end

function ColorMod:refresh()
    if not self.profile or not next(self.profile.overrides) then return true end
    self.failure = nil
    local volume = self.worldId and self:volume()
    local id = self.game.id(volume)
    if self.entry and self.entry.id ~= id then
        local restored, reason = self:restore()
        if not restored then
            self.failure = reason
            return nil
        end
    end
    if not id then return true end
    if not self.entry then self.entry = {id = id, volume = volume, fields = {}} end
    local ok, reason = pcall(self.apply, self)
    if ok then return true end
    self.failure = "Движок не подтвердил цветокоррекцию · " .. tostring(reason)
    self.logger.write("COLOR", self.failure, "color-apply")
    return nil
end

function ColorMod:select(profile)
    local restored, reason = self:restore()
    if not restored then return nil, reason end
    local previous, previousFailure = self.profile, self.failure
    self.profile, self.failure = profile, nil
    if self:refresh() then return true end
    reason = self.failure
    if self:restore() then
        self.profile, self.failure = previous, previousFailure
        self:refresh()
    end
    return nil, reason
end

function ColorMod:command(action)
    if action == "help" then
        return "/colormod — статус · /colormod reload — прочитать config/colormod.ini · /colormod off — отключить"
    end
    local enabled
    if action == "reload" then
        local profile, reason = loadProfile(self.path)
        if not profile then return reason end
        local ok
        ok, reason = self:select(profile)
        if not ok then return reason end
        enabled = true
    elseif action == "off" then
        local ok, reason = self:select()
        if not ok then return reason end
        enabled = false
    end

    if self.failure then return self.failure end
    if not self.profile or not next(self.profile.overrides) then return "ColorMod выключен.", enabled end
    if not self.game.valid(self.entry and self.entry.volume) then
        return "ColorMod ожидает активный PostProcessVolume.", enabled
    end
    local grading = self.game:cvar("r.Color.Grading")
    if self.profile.chroma and tonumber(grading) == 0 then
        return "Цветокоррекция движка выключена (r.Color.Grading=0).", enabled
    end
    local chroma = self.profile.chroma
    return chroma and ("ColorMod включён · Chroma=%g"):format(chroma) or "ColorMod включён · Bloom.", enabled
end

return ColorMod
