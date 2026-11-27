local Targeting = {}

local WORLD_UNITS_PER_METER = 100.0
local MAX_DISTANCE = 60.0 * WORLD_UNITS_PER_METER
local MAX_ANGLE = 20.0
local DEGREES_PER_METER = 0.1

function Targeting.direction(yaw, pitch)
    local yaw_radians, pitch_radians = math.rad(yaw), math.rad(pitch or 0.0)
    local flat = math.cos(pitch_radians)
    return { x = flat * math.cos(yaw_radians), y = flat * math.sin(yaw_radians), z = math.sin(pitch_radians) }
end

function Targeting.offset(origin, forward, point)
    local dx, dy, dz = point.x - origin.x, point.y - origin.y, point.z - origin.z
    local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
    if distance <= 0.0 then
        return 0.0, 0.0
    end
    local cosine = (dx * forward.x + dy * forward.y + dz * forward.z) / distance
    cosine = math.max(-1.0, math.min(1.0, cosine))
    return math.deg(math.acos(cosine)), distance
end

function Targeting.rank(origin, forward, candidates)
    local ranked = {}
    for _, candidate in ipairs(candidates or {}) do
        local angle, distance = Targeting.offset(origin, forward, candidate)
        if angle <= MAX_ANGLE and distance <= MAX_DISTANCE then
            ranked[#ranked + 1] = {
                candidate = candidate,
                angle = angle,
                distance = distance,
                score = angle + distance / WORLD_UNITS_PER_METER * DEGREES_PER_METER,
            }
        end
    end
    table.sort(ranked, function(a, b)
        if a.score == b.score then
            return a.distance < b.distance
        end
        return a.score < b.score
    end)
    return ranked
end

return Targeting
