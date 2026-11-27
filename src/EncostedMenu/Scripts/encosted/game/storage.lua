local Storage = {}
Storage.__index = Storage

function Storage.new(path)
    return setmetatable({ path = path }, Storage)
end

function Storage:read()
    if not self.path then
        return nil
    end
    local file = io.open(self.path, "r")
    if not file then
        return nil
    end
    local text = file:read("a")
    file:close()
    return text
end

function Storage:write(text)
    if not self.path then
        return false
    end
    local file = io.open(self.path, "w")
    if not file then
        return false
    end
    file:write(text)
    file:close()
    return true
end

return Storage
