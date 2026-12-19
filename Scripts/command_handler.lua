local Commands = {}
Commands.__index = Commands
local chatCommands = {["/fd"] = true, ["/dist"] = true, ["/sky"] = true, ["/colormod"] = true, ["/hudedit"] = true}

function Commands.parse(line)
    local name, argument = line:match("^%s*(/%S+)%s*(.-)%s*$")
    if name then
        name = name:lower()
        local action = argument:lower()
        if name == "/hudedit" then
            if action == "" or action == "open" then return name, "open" end
            return nil, "Для /hudedit доступно open."
        end
        if name == "/colormod" then
            if action == "" then return name, "status" end
            if action == "reset" then return name, "off" end
            if action == "reload" or action == "off" or action == "help" then return name, action end
            return nil, "Для /colormod доступны reload, off и help."
        end
        if name == "/sky" then
            if action == "" then
                return name, "status"
            end
            if action == "gray" or action == "blue" or action == "stars" or action == "cycle" or action == "reset" or action == "help" then
                return name, action
            end
            local verb, value = argument:match("^(%S+)%s+(.+)$")
            verb = verb and verb:lower()
            if verb == "use" then
                return name, verb, value:match('^"([^"]+)"$') or value
            end
            if verb == "color" or verb == "cycle" then
                return name, verb, value
            end
            return nil, "Для /sky доступны gray, blue, color #RRGGBB, stars, cycle [ЧЧ:ММ], use <имя PNG>, reset и help."
        end
        argument = action
        if name == "/fd" or name == "/dist" then
            if argument == "" then
                return name, "status"
            end
            if argument == "help" then
                return name, "help"
            end
            if argument == "reset" then
                return name, "set", 0
            end
            local level = argument:match("^%d+$") or argument:match("^%d+%.%d+$")
            level = tonumber(level)
            if level and level >= 0 and level <= 100 then
                return name, "set", level
            end
            return nil, "Введите число от 0 до 100, reset или help."
        end
    end
    return nil, "Доступны /fd и /dist, а также /sky, /colormod и /hudedit."
end

function Commands.new(directory, logger, dispatch)
    local self = setmetatable({directory = directory, logger = logger, dispatch = dispatch}, Commands)
    self.request = directory .. "request.txt"
    os.remove(self.request)
    return self
end

function Commands:execute(line)
    local name, action, argument = Commands.parse(line)
    local ok, result = true, action
    if name then ok, result = pcall(self.dispatch, name, action, argument) end
    if not ok then
        self.logger.write("ERROR", tostring(result), "command:" .. name)
        result = "Ошибка команды. Подробности в HassleDrawDistance.log."
    end
    local message = "[Hassle Mod] " .. result
    self.logger.write("CMD", message)
    return message
end

function Commands:openChatLog(path)
    if self.chatLog or not path then return end
    local file <close> = io.open(path, "rb")
    if not file then return end
    local size = file:seek("end")
    if not size then return end
    self.chatOffset, self.chatLog = size, path
    file:seek("set", math.max(0, size - 65536))
    local tail = file:read(65536) or ""
    self.chatActive = tail:find("LogGameface: Error: [HDDREADY]", 1, true) ~= nil
end

function Commands:pollChat(reply)
    if not self.chatLog then return end
    local file <close> = io.open(self.chatLog, "rb")
    if not file then return end
    local size = file:seek("end")
    if not size then return end
    local offset = size < self.chatOffset and 0 or self.chatOffset
    if offset == size or not file:seek("set", offset) then return end
    local block = file:read(65536) or ""
    local last = block:match(".*()\n")
    if not last then
        if #block == 65536 then self.chatOffset = offset + #block end
        return
    end
    self.chatOffset = offset + last
    for row in block:sub(1, last):gmatch("[^\r\n]+") do
        local message = row:gsub("^%[.-%]%[%s*%d+%]", "", 1)
        local event, line = message:match("^LogGameface: Error: %[HDD(%u+)%]%s*(.-)%s*$")
        if event == "READY" and not self.chatActive then
            self.chatActive = true
            self.logger.write("CHAT", "Мост HMC для команд F6 подключён.")
        elseif event == "CMD" then
            local name = line:match("^%s*(/%S+)")
            if name and chatCommands[name:lower()] then reply(self:execute(line)) end
        end
    end
end

function Commands:reply(id, message)
    local destination = self.directory .. id .. ".result"
    local temporary = destination .. ".tmp"
    local file, err = io.open(temporary, "wb")
    if not file then
        return nil, err
    end
    local written, writeError = file:write(message .. "\n")
    local closed, closeError = file:close()
    if not written or not closed then
        os.remove(temporary)
        return nil, writeError or closeError
    end
    local moved, moveError = os.rename(temporary, destination)
    if not moved then
        os.remove(temporary)
    end
    return moved, moveError
end

function Commands:poll()
    local file = io.open(self.request, "rb")
    if not file then
        return
    end
    local input = file:read(257) or ""
    file:close()
    local id, line = input:match("^([0-9a-f]+)\r?\n([^\r\n]+)\r?\n?$")
    if #input > 256 or not id or #id ~= 32 then
        self.logger.write("ERROR", "Некорректный локальный запрос", "command-invalid")
    elseif self.lastId ~= id then
        self.lastId = id
        self.lastMessage = self:execute(line)
        self.replied = false
    end
    if id and #id == 32 and self.lastId == id and not self.replied then
        local replied, err = self:reply(id, self.lastMessage)
        if not replied then
            self.logger.write("ERROR", "Ответ локальной команды · " .. tostring(err), "command-reply")
            return
        end
        self.replied = true
    end
    os.remove(self.request)
end

return Commands
