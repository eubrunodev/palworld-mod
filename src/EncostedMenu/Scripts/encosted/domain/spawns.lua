local Geometry = require("encosted.domain.geometry")

local Spawns = {}
Spawns.__index = Spawns

local CATEGORY, LABEL = "pal", "Pal"
local ID_PATTERN = "^pal:([%w_]+):(%w+)$"

Spawns.CATEGORY = CATEGORY
Spawns.LABEL = LABEL

local function by_name(a, b)
    local left, right = a.name:lower(), b.name:lower()
    if left == right then
        return a.code < b.code
    end
    return left < right
end

function Spawns.new(data, paldex)
    local self = setmetatable({ species = {}, by_key = {}, listed = {} }, Spawns)
    for _, source in ipairs(data and data.species or {}) do
        local name = paldex and paldex:name(source.code) or source.code
        self.species[#self.species + 1] = {
            code = source.code,
            key = source.code:lower(),
            name = name,
            letter = name:sub(1, 1):upper(),
            icon = paldex and paldex:icon(source.code) or nil,
            areas = source.areas or {},
            alphas = source.alphas or {},
        }
    end
    table.sort(self.species, by_name)
    for position, item in ipairs(self.species) do
        item.position = position
        self.by_key[item.key] = item
    end
    return self
end

function Spawns:count()
    return #self.species
end

function Spawns:known(code)
    return self.by_key[tostring(code or ""):lower()]
end

function Spawns:resolve(code)
    return self:known(code) or self.species[1]
end

function Spawns:step(code, step)
    local current = self:resolve(code)
    if not current then
        return nil
    end
    return self.species[(current.position - 1 + step) % #self.species + 1]
end

function Spawns:jump(code, step)
    local current = self:resolve(code)
    if not current then
        return nil
    end
    local count, position = #self.species, current.position
    local direction = step < 0 and -1 or 1
    for _ = 1, count do
        position = (position - 1 + direction) % count + 1
        if self.species[position].letter ~= current.letter then
            break
        end
    end
    local landed = self.species[position]
    while direction < 0 do
        local before = self.species[(position - 2) % count + 1]
        if before.letter ~= landed.letter or before == landed then
            break
        end
        position = before.position
    end
    return self.species[position]
end

local function entry(item, suffix, name, x, y, note)
    local map_x, map_y = Geometry.world_to_map(x, y)
    return {
        id = CATEGORY .. ":" .. item.code .. ":" .. suffix,
        name = name,
        category = CATEGORY,
        category_label = LABEL,
        icon = item.icon,
        species = item.code,
        map_x = map_x,
        map_y = map_y,
        x = x,
        y = y,
        verified = true,
        note = note,
    }
end

function Spawns:entries(code)
    local item = self:resolve(code)
    if not item then
        return {}
    end
    local listed = self.listed[item.key]
    if listed then
        return listed
    end
    listed = {}
    for start = 1, #item.alphas, 3 do
        local level = item.alphas[start + 2]
        local name = level > 0 and string.format("Alpha %s Lv %d", item.name, level) or ("Alpha " .. item.name)
        listed[#listed + 1] = entry(item, "a" .. (start + 2) // 3, name, item.alphas[start], item.alphas[start + 1], "Alpha boss")
    end
    for start = 1, #item.areas, 3 do
        local count = item.areas[start + 2]
        local note = count == 1 and "1 spawn point" or (count .. " spawn points")
        listed[#listed + 1] = entry(item, tostring((start + 2) // 3), item.name, item.areas[start], item.areas[start + 1], note)
    end
    self.listed[item.key] = listed
    return listed
end

function Spawns:find(id)
    if type(id) ~= "string" then
        return nil
    end
    local code = id:match(ID_PATTERN)
    if not (code and self:known(code)) then
        return nil
    end
    for _, candidate in ipairs(self:entries(code)) do
        if candidate.id == id then
            return candidate
        end
    end
    return nil
end

return Spawns
