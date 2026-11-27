local Geometry = require("encosted.domain.geometry")

local Teleports = {}
Teleports.__index = Teleports

local function key_of(id)
    return tostring(id):lower()
end

function Teleports.new(data)
    local self = setmetatable({ points = {}, bases = {}, by_key = {}, states = nil, rules = {} }, Teleports)
    for _, source in ipairs(data and data.points or {}) do
        local point = {
            id = source.id,
            key = key_of(source.id),
            name = source.name,
            map = source.map,
            x = source.x,
            y = source.y,
            z = source.z,
        }
        self.points[#self.points + 1] = point
        self.by_key[point.key] = point
    end
    return self
end

function Teleports:find(id)
    if id == nil then
        return nil
    end
    return self.by_key[key_of(id)]
end

function Teleports:update(states)
    if states == nil then
        self.states = nil
        return
    end
    local normalized = {}
    for id, value in pairs(states) do
        normalized[key_of(id)] = value == true
    end
    self.states = normalized
end

function Teleports:set_bases(bases)
    self.bases = {}
    for index, source in ipairs(bases or {}) do
        local name = source.name
        if name == nil or name == "" then
            name = "Base " .. index
        end
        self.bases[index] = { id = "base:" .. index, name = name, x = source.x, y = source.y, z = source.z, base = true }
    end
end

function Teleports:set_rules(rules)
    self.rules = rules or {}
end

function Teleports:known()
    return self.states ~= nil
end

function Teleports:unlocked(point)
    if point.base then
        return true
    end
    if not self.states then
        return nil
    end
    return self.states[point.key] == true
end

function Teleports:unlocked_count()
    local count = 0
    if self.states then
        for _, point in ipairs(self.points) do
            if self.states[point.key] then
                count = count + 1
            end
        end
    end
    return count
end

function Teleports:allowed()
    return self.rules.enabled ~= false
end

function Teleports:can_depart(point)
    if not self:allowed() then
        return false
    end
    return point.base == true or self.rules.only_bases ~= true
end

function Teleports:can_arrive(point)
    return self:can_depart(point) and self:unlocked(point) == true
end

function Teleports:nearest_few(x, y, limit, accept)
    local found = {}
    for _, list in ipairs({ self.points, self.bases }) do
        for _, point in ipairs(list) do
            if not accept or accept(point) then
                found[#found + 1] = { point = point, distance = Geometry.distance(x, y, point.x, point.y) }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.distance == b.distance then
            return a.point.id < b.point.id
        end
        return a.distance < b.distance
    end)
    for position = #found, (limit or #found) + 1, -1 do
        found[position] = nil
    end
    return found
end

function Teleports:nearest(x, y, accept)
    local first = self:nearest_few(x, y, 1, accept)[1]
    if not first then
        return nil
    end
    return first.point, first.distance
end

return Teleports
