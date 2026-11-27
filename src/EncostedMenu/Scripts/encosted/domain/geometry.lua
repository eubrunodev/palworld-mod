local Geometry = {}

local WORLD_UNITS_PER_MAP_UNIT = 459.0
local WORLD_OFFSET_X = 123888.0
local WORLD_OFFSET_Y = 158000.0
local CARDINALS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

Geometry.WORLD_UNITS_PER_METER = 100.0

function Geometry.map_to_world(map_x, map_y)
    return map_y * WORLD_UNITS_PER_MAP_UNIT - WORLD_OFFSET_X, map_x * WORLD_UNITS_PER_MAP_UNIT + WORLD_OFFSET_Y
end

function Geometry.world_to_map(world_x, world_y)
    return (world_y - WORLD_OFFSET_Y) / WORLD_UNITS_PER_MAP_UNIT, (world_x + WORLD_OFFSET_X) / WORLD_UNITS_PER_MAP_UNIT
end

function Geometry.distance(ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    return math.sqrt(dx * dx + dy * dy)
end

function Geometry.normalize_angle(degrees)
    local angle = (degrees + 180.0) % 360.0 - 180.0
    if angle == -180.0 then
        return 180.0
    end
    return angle
end

function Geometry.yaw_to(ax, ay, bx, by)
    return math.deg(math.atan(by - ay, bx - ax))
end

function Geometry.step_angle(current, target, max_step)
    local delta = Geometry.normalize_angle(target - current)
    if delta > max_step then
        delta = max_step
    elseif delta < -max_step then
        delta = -max_step
    end
    return current + delta
end

function Geometry.cardinal(yaw)
    return CARDINALS[math.floor((yaw % 360.0 + 22.5) / 45.0) % 8 + 1]
end

return Geometry
