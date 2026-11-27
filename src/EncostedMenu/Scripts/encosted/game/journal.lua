local Journal = {}

local pending, noted = {}, {}

function Journal.note(scope, key, message)
    local id = scope .. ":" .. key
    if noted[id] == message then
        return
    end
    noted[id] = message
    pending[#pending + 1] = scope .. ": " .. message
end

function Journal.drain()
    if #pending == 0 then
        return nil
    end
    local lines = pending
    pending = {}
    return lines
end

return Journal
