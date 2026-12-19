local Config = {}

-- Ограничения для чисел в settings.json, включая защиту от NaN и переполнения.
local schema = {
    Fog = {
        enabled = {true},
        intensity = {0, 0, 100},
        maxDensityDelta = {0.05, 0, 0.1},
        minimumDensity = {0.002, 0, 0.1},
        minStartDistance = {1000, 0, 100000},
        referenceDistance = {12000, 3000, 100000},
        peakDensity = {20, 0.15, 30},
    },
    Distance = {
        enabled = {true},
        maxLevel = {100, 1, 100},
        minRangeScale = {0.1, 0.05, 1},
        maxRangeScale = {1.5, 1, 1.5},
    },
    General = {
        logging = {true},
        debugMode = {false},
        scanIntervalMs = {4000, 2000, 30000},
    },
}

-- В схеме есть объекты, числа и флаги, а имена полей состоят из ASCII.
local function decode(source)
    local cursor = 1

    local function skipSpace()
        cursor = source:match("^[ \t\r\n]*()", cursor)
    end

    local function take(token)
        skipSpace()
        if source:sub(cursor, cursor + #token - 1) == token then
            cursor = cursor + #token
            return true
        end
        return false
    end

    local function expect(token)
        assert(take(token), ("ожидается %q у байта %d"):format(token, cursor))
    end

    local function readNumber()
        skipSpace()
        local start = cursor
        local _, stop = source:find("^-?%d+", cursor)
        assert(stop, ("ожидается число у байта %d"):format(cursor))
        local integer = source:sub(cursor, stop):gsub("^-", "")
        assert(#integer == 1 or integer:sub(1, 1) ~= "0", "ведущий ноль в числе")
        cursor = stop + 1
        if source:sub(cursor, cursor) == "." then
            _, stop = source:find("^%.%d+", cursor)
            assert(stop, "ожидаются цифры после точки")
            cursor = stop + 1
        end
        if source:sub(cursor, cursor):match("[eE]") then
            _, stop = source:find("^[eE][+-]?%d+", cursor)
            assert(stop, "ожидается показатель степени")
            cursor = stop + 1
        end
        return assert(tonumber(source:sub(start, cursor - 1)), "неверное число")
    end

    local function readObject(depth)
        expect("{")
        local values = {}
        if take("}") then
            return values
        end
        repeat
            skipSpace()
            local key, nextCursor = source:match('^"([%a][%w]*)"()', cursor)
            assert(key, ("ожидается имя поля у байта %d"):format(cursor))
            assert(values[key] == nil, "повторное поле " .. key)
            cursor = nextCursor
            expect(":")
            if depth == 0 then
                values[key] = readObject(1)
            elseif take("true") then
                values[key] = true
            elseif take("false") then
                values[key] = false
            else
                values[key] = readNumber()
            end
        until not take(",")
        expect("}")
        return values
    end

    local values = readObject(0)
    skipSpace()
    assert(cursor > #source, "лишние данные после JSON-объекта")
    return values
end

local function validate(values)
    for section, fields in pairs(values) do
        assert(schema[section], "неизвестный раздел " .. section)
        for field in pairs(fields) do
            assert(schema[section][field], "неизвестная настройка " .. section .. "." .. field)
        end
    end
    local settings = {}
    for section, fields in pairs(schema) do
        settings[section] = {}
        for field, spec in pairs(fields) do
            local default, minimum, maximum = table.unpack(spec)
            local value = values[section] and values[section][field]
            if value == nil then
                value = default
            end
            local name = section .. "." .. field
            assert(type(value) == type(default), "неверный тип " .. name)
            if minimum then
                assert(value >= minimum and value <= maximum,
                    ("%s вне диапазона %s–%s"):format(name, minimum, maximum))
            end
            settings[section][field] = value
        end
    end
    return settings
end

function Config.load(path)
    local ok, settings = pcall(function()
        local file <close> = assert(io.open(path, "rb"))
        local content = assert(file:read(16385), "пустой settings.json")
        assert(#content <= 16384, "settings.json больше 16 КБ")
        return validate(decode((content:gsub("^\239\187\191", ""))))
    end)
    if ok then
        return settings
    end
    return validate({Fog = {enabled = false}, Distance = {enabled = false}}), settings
end

function Config.writeSelection(path, content)
    local backup = path .. ".bak"
    local suffix = ("%d-%s"):format(os.time(), (tostring({}):gsub("[^A-Za-z0-9]", "")))
    local temporary = path .. ".tmp-" .. suffix
    local file, reason = io.open(temporary, "wb")
    if not file then return nil, reason end
    local written, writeError = file:write(content)
    local closed, closeError = file:close()
    if not written or not closed then
        os.remove(temporary)
        return nil, writeError or closeError
    end

    local saved, saveError = os.rename(temporary, path)
    if not saved then
        -- Windows rename requires a vacant destination.
        local current = io.open(path, "rb")
        if current then
            current:close()
            os.remove(backup)
            local moved, moveError = os.rename(path, backup)
            if moved then
                saved, saveError = os.rename(temporary, path)
                if not saved then os.rename(backup, path) end
            else
                saveError = moveError
            end
        end
    end
    if saved then os.remove(backup) else os.remove(temporary) end
    return saved, saveError
end

local function readRuntime(path)
    local file <close> = io.open(path, "rb")
    if not file then return nil end
    local data = file:read(513) or ""
    if #data > 512 or data:sub(-1) ~= "\n" then return nil end
    local state = {}
    for line in data:gmatch("[^\r\n]+") do
        local key, raw = line:match("^(%a+)=([^%s]+)$")
        local value = tonumber(raw)
        if (key == "fd" or key == "dist") and value and value >= 0 and value <= 100 then
            state["/" .. key] = value
        elseif key == "colormod" and (raw == "on" or raw == "off") then
            state["/colormod"] = raw == "on"
        else
            return nil
        end
    end
    return next(state) and state or nil
end

function Config.loadRuntime(path)
    return readRuntime(path) or readRuntime(path .. ".bak") or {}
end

function Config.saveRuntime(path, state)
    local lines = {}
    for _, key in ipairs({"/fd", "/dist", "/colormod"}) do
        local value = state[key]
        if type(value) == "boolean" then value = value and "on" or "off" end
        if value ~= nil then lines[#lines + 1] = key:sub(2) .. "=" .. tostring(value) .. "\n" end
    end
    return Config.writeSelection(path, table.concat(lines))
end

return Config
