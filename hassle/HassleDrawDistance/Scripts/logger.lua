local Logger = {}

function Logger.new(root, settings)
    local path = root .. "logs/HassleDrawDistance.log"
    local fallback = root .. "HassleDrawDistance.log"
    local last = {}
    local fileErrorReported = false
    local logger = {}

    function logger.write(section, message, key)
        if key and last[key] == message then
            return
        end
        if key then
            last[key] = message
        end
        local entry = ("[%s] %s"):format(section, message)
        print("[HassleDrawDistance] " .. entry .. "\n")
        if not settings.logging then
            return
        end
        local file, err = io.open(path, "ab")
        if not file and path ~= fallback then
            file, err = io.open(fallback, "ab")
            if file then
                path = fallback
            end
        end
        local written
        if file then
            written, err = file:write(os.date("!%Y-%m-%dT%H:%M:%SZ ") .. entry .. "\n")
            local closed, closeError = file:close()
            if not closed then
                written, err = nil, closeError
            end
        end
        if not written and not fileErrorReported then
            fileErrorReported = true
            print("[HassleDrawDistance] [ERROR] " .. tostring(err) .. "\n")
        end
    end

    function logger.debug(section, message)
        if settings.debugMode then
            logger.write(section, message)
        end
    end

    return logger
end

return Logger
