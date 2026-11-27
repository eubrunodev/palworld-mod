local Paldex = {}
Paldex.__index = Paldex

local VARIANT_PREFIXES = { "boss_", "gym_", "raid_", "predator_", "summon_", "quest_" }
local ICON_PATH = "/Game/Pal/Texture/PalIcon/Normal/T_%s_icon_normal.T_%s_icon_normal"

function Paldex.new(data)
    local self = setmetatable({ names = {}, codes = {} }, Paldex)
    for code, name in pairs(data and data.names or {}) do
        local key = code:lower()
        self.names[key] = name
        self.codes[key] = code
    end
    return self
end

function Paldex.species(id)
    local base = tostring(id or "")
    local stripped = true
    while stripped do
        stripped = false
        local lowered = base:lower()
        for _, prefix in ipairs(VARIANT_PREFIXES) do
            if lowered:sub(1, #prefix) == prefix then
                base = base:sub(#prefix + 1)
                stripped = true
                break
            end
        end
    end
    return base
end

function Paldex:key(id)
    local base = Paldex.species(id):lower()
    if self.names[base] then
        return base
    end
    local trimmed = base:gsub("_%d+$", "")
    if self.names[trimmed] then
        return trimmed
    end
    return nil
end

function Paldex:name(id)
    local key = self:key(id)
    if key then
        return self.names[key]
    end
    local base, variant = Paldex.species(id):match("^(.+)_(%a+)$")
    local known = base and self.names[base:lower()]
    if known then
        return known .. " " .. variant
    end
    local readable = Paldex.species(id):gsub("_", " ")
    if readable == "" then
        return "Unknown"
    end
    return readable
end

function Paldex:icon(id)
    local key = self:key(id)
    if not key then
        return nil
    end
    local code = self.codes[key]
    return ICON_PATH:format(code, code)
end

return Paldex
