local Rarity = {}

local PREFIXES = {
    { "boss_", "alpha" },
    { "predator_", "predator" },
}

function Rarity.of(id, lucky)
    if lucky then
        return "lucky"
    end
    local lowered = tostring(id or ""):lower()
    for _, prefix in ipairs(PREFIXES) do
        if lowered:sub(1, #prefix[1]) == prefix[1] then
            return prefix[2]
        end
    end
    return nil
end

return Rarity
