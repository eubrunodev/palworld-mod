local Elements = {}
Elements.__index = Elements

local ORDER = { "neutral", "fire", "water", "grass", "electric", "ice", "ground", "dark", "dragon" }
local LABELS = {
    neutral = "Neutral",
    fire = "Fire",
    water = "Water",
    grass = "Grass",
    electric = "Electric",
    ice = "Ice",
    ground = "Ground",
    dark = "Dark",
    dragon = "Dragon",
}
local STRONG_AGAINST = {
    fire = { grass = true, ice = true },
    water = { fire = true },
    grass = { ground = true },
    electric = { water = true },
    ice = { dragon = true },
    ground = { electric = true },
    dark = { neutral = true },
    dragon = { dark = true },
}
local STRONG, RESISTED, NORMAL = 2.0, 0.5, 1.0
local HIGHEST_TRUSTED = 8.0
local TOLERANCE = 0.01

Elements.ORDER = ORDER

local function builtin(attack, defence)
    local strong = STRONG_AGAINST[attack]
    if strong and strong[defence] then
        return STRONG
    end
    if attack == "neutral" then
        return NORMAL
    end
    local resists = STRONG_AGAINST[defence]
    if attack == defence or (resists and resists[attack]) then
        return RESISTED
    end
    return NORMAL
end

function Elements.new(lookup)
    return setmetatable({ lookup = lookup, known = {} }, Elements)
end

function Elements.is_element(id)
    return LABELS[id] ~= nil
end

function Elements.label(id)
    return LABELS[id] or "Unknown"
end

function Elements.labels(ids)
    local labels = {}
    for _, id in ipairs(ids or {}) do
        labels[#labels + 1] = Elements.label(id)
    end
    return labels
end

function Elements:multiplier(attack, first, second)
    if not (LABELS[attack] and LABELS[first]) then
        return NORMAL
    end
    if second == first or not LABELS[second] then
        second = nil
    end
    local key = attack .. ">" .. first .. "/" .. (second or "")
    local known = self.known[key]
    if known then
        return known
    end
    if self.lookup then
        local value = self.lookup(attack, first, second)
        if type(value) == "number" and value > 0.0 and value <= HIGHEST_TRUSTED then
            self.known[key] = value
            return value
        end
    end
    local value = builtin(attack, first)
    if second then
        value = value * builtin(attack, second)
    end
    return value
end

function Elements:against(attack, defender)
    return self:multiplier(attack, defender[1], defender[2])
end

local function matching(chart, defender, wanted)
    local list = {}
    if not (defender and LABELS[defender[1]]) then
        return list
    end
    for _, attack in ipairs(ORDER) do
        if wanted(chart:against(attack, defender)) then
            list[#list + 1] = attack
        end
    end
    return list
end

function Elements:weaknesses(defender)
    return matching(self, defender, function(value) return value > NORMAL + TOLERANCE end)
end

function Elements:resistances(defender)
    return matching(self, defender, function(value) return value < NORMAL - TOLERANCE end)
end

return Elements
