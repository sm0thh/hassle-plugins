local Profiles = {}
Profiles.__index = Profiles

local preset = {gray = true, blue = true, stars = true, cycle = true, reset = true}
local reserved = {CON = true, PRN = true, AUX = true, NUL = true}

local function filename(name)
    if type(name) ~= "string" then
        return nil
    end
    local hasExtension = name:sub(-4):lower() == ".png"
    local stem = hasExtension and name:sub(1, -5) or name
    if #stem > 120 or not stem:match("^[A-Za-z0-9_%-][A-Za-z0-9_ %-]*$") or stem:sub(-1) == " " then
        return nil
    end
    local upper = stem:upper()
    if reserved[upper] or upper:match("^COM[1-9]$") or upper:match("^LPT[1-9]$") then
        return nil
    end
    return hasExtension and name or name .. ".png"
end

local function loadSelection(path)
    local file <close> = io.open(path, "rb")
    if not file then
        return nil, nil, false
    end
    local data = file:read(160) or ""
    local entry = data:match("^([^\r\n]+)\r?\n?$")
    if preset[entry] then
        return entry, nil, true
    end
    local name = filename(entry and entry:match("^use (.+)$"))
    if name then
        return "use", name, true
    end
    local color = Profiles.normalizeColor(entry and entry:match("^color (.+)$"))
    if color then
        return "color", color, true
    end
    local time = entry and entry:match("^cycle (%d%d:%d%d)$")
    if time then return "cycle", time, true end
    return nil, nil, true
end

function Profiles.normalizeColor(value)
    local hex = value and value:match("^#?(%x%x%x%x%x%x)$")
    return hex and ("#" .. hex:upper())
end

function Profiles.new(root, logger, writeSelection)
    return setmetatable({root = root, logger = logger, selection = root .. "sky-selection.txt",
        writeSelection = writeSelection}, Profiles)
end

function Profiles:load()
    local mode, name, exists = loadSelection(self.selection)
    if mode then
        return mode, name
    end
    local backupMode, backupName = loadSelection(self.selection .. ".bak")
    if backupMode then
        return backupMode, backupName
    end
    if exists then
        self.logger.write("SKY", "Не удалось прочитать sky-selection.txt.", "sky-selection-read")
    end
    return "reset"
end

function Profiles:resolve(name)
    local normalized = filename(name)
    if not normalized then
        return nil, "Укажите имя PNG в assets/sky. Допустимы латинские буквы, цифры, пробел, дефис и подчёркивание."
    end
    local path = self.root .. "assets/sky/" .. normalized
    local file <close> = io.open(path, "rb")
    if not file then
        return nil, "Файл assets/sky/" .. normalized .. " не найден."
    end
    local header = file:read(24)
    if not header or #header < 24 or header:sub(1, 16) ~= "\137PNG\r\n\26\n\0\0\0\13IHDR" then
        return nil, "Файл " .. normalized .. " не является PNG."
    end
    local width, height = string.unpack(">I4I4", header, 17)
    if height == 0 or width ~= height * 2 then
        return nil, "Для панорамы " .. normalized .. " нужна PNG с пропорциями 2:1."
    end
    return normalized, path
end

function Profiles:save(mode, name)
    local entry = preset[mode] and mode
    if mode == "use" then
        local normalized = filename(name)
        entry = normalized and ("use " .. normalized)
    elseif mode == "color" then
        local normalized = Profiles.normalizeColor(name)
        entry = normalized and ("color " .. normalized)
    elseif mode == "cycle" and name then
        entry = name:match("^%d%d:%d%d$") and ("cycle " .. name)
    end
    if not entry then
        return nil, "неизвестный профиль"
    end

    return self.writeSelection(self.selection, entry .. "\n")
end

return Profiles
