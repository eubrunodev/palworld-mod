local Keys = {}

local function resolve(names)
    for _, name in ipairs(names) do
        local code = Key and Key[name]
        if code ~= nil then
            return code
        end
    end
    return nil
end

function Keys.bind(names, callback)
    local code = resolve(names)
    if code == nil then
        return false
    end
    return (pcall(RegisterKeyBind, code, {}, callback))
end

return Keys
