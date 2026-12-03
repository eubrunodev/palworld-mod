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

-- A plan made a step at a time. `begin(from, to)` starts one measurement and returns a
-- function to call until it returns true, the effort and the length. The planner itself is a
-- function to call until it returns a plan: each call carries the measurement under way a
-- step further, so a caller can spread up to seven of them over many frames.
function Route.planner(teleports, from, destination, enabled, begin)
    local effort, length
    local exits, entries, best
    local entry_index, exit_index = 1, 0
    local entry_effort, entry_length
    local poll = begin(from, destination)
    local stage = "direct"

    local function decide()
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

    return function()
        if stage == "direct" then
            local done, found_effort, found_length = poll()
            if not done then
                return nil
            end
            effort, length = found_effort, found_length
            if not enabled then
                return direct(effort, length, "off")
            end
            if not teleports then
                return direct(effort, length, "unknown")
            end
            if not teleports:allowed() then
                return direct(effort, length, "disabled_in_world")
            end
            exits = teleports:nearest_few(destination.x, destination.y, CANDIDATES, function(point)
                return teleports:can_arrive(point)
            end)
            if #exits == 0 then
                return direct(effort, length, teleports:known() and "none_unlocked" or "unknown")
            end
            entries = teleports:nearest_few(from.x, from.y, CANDIDATES, function(point)
                return teleports:can_depart(point)
            end)
            stage, poll = "entry", nil
            return nil
        end
        if stage == "entry" then
            local entry = entries[entry_index]
            if not entry then
                return decide()
            end
            poll = poll or begin(from, entry.point)
            local done, found_effort, found_length = poll()
            if not done then
                return nil
            end
            entry_effort, entry_length = found_effort, found_length
            stage, poll, exit_index = "exit", nil, 1
            return nil
        end
        local entry, exit = entries[entry_index], exits[exit_index]
        if not exit then
            entry_index, stage = entry_index + 1, "entry"
            return nil
        end
        if exit.point ~= entry.point then
            if not exit.effort then
                poll = poll or begin(exit.point, destination)
                local done, found_effort, found_length = poll()
                if not done then
                    return nil
                end
                exit.effort, exit.length, poll = found_effort, found_length, nil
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
        exit_index = exit_index + 1
        return nil
    end
end

function Route.plan(teleports, from, destination, enabled, measure)
    measure = measure or straight
    local step = Route.planner(teleports, from, destination, enabled, function(a, b)
        local effort, length = measure(a, b)
        return function() return true, effort, length end
    end)
    local plan
    repeat
        plan = step()
    until plan
    return plan
end

return Route
