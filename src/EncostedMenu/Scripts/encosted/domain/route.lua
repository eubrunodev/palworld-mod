local Geometry = require("encosted.domain.geometry")

local Route = {}

local MINIMUM_SAVING = 300.0 * Geometry.WORLD_UNITS_PER_METER
local MINIMUM_SHARE = 0.25
local CANDIDATES = 3

local function straight(from, to)
    local distance = Geometry.distance(from.x, from.y, to.x, to.y)
    return distance, distance
end

local function direct(effort, length, reason)
    return { kind = "direct", direct = length, direct_effort = effort, reason = reason }
end

function Route.plan(teleports, from, destination, enabled, measure)
    measure = measure or straight
    local effort, length = measure(from, destination)
    if not enabled then
        return direct(effort, length, "off")
    end
    if not teleports then
        return direct(effort, length, "unknown")
    end
    if not teleports:allowed() then
        return direct(effort, length, "disabled_in_world")
    end
    local exits = teleports:nearest_few(destination.x, destination.y, CANDIDATES, function(point)
        return teleports:can_arrive(point)
    end)
    if #exits == 0 then
        return direct(effort, length, teleports:known() and "none_unlocked" or "unknown")
    end
    local entries = teleports:nearest_few(from.x, from.y, CANDIDATES, function(point)
        return teleports:can_depart(point)
    end)

    local best
    for _, entry in ipairs(entries) do
        local entry_effort, entry_length = measure(from, entry.point)
        for _, exit in ipairs(exits) do
            if exit.point ~= entry.point then
                if not exit.effort then
                    exit.effort, exit.length = measure(exit.point, destination)
                end
                local total = entry_effort + exit.effort
                if not best or total < best.effort then
                    best = {
                        effort = total,
                        entry = entry.point,
                        exit = exit.point,
                        entry_leg = entry_length,
                        exit_leg = exit.length,
                    }
                end
            end
        end
    end
    if not best then
        return direct(effort, length, "walking_is_shorter")
    end
    local saved = effort - best.effort
    if saved < math.max(MINIMUM_SAVING, effort * MINIMUM_SHARE) then
        return direct(effort, length, "walking_is_shorter")
    end
    return {
        kind = "teleport",
        direct = length,
        direct_effort = effort,
        entry = best.entry,
        exit = best.exit,
        entry_leg = best.entry_leg,
        exit_leg = best.exit_leg,
        walk = best.entry_leg + best.exit_leg,
        saved = saved,
    }
end

return Route
