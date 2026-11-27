local Expect = require("expect")
local Autopilot = require("encosted.domain.autopilot")

local Tests = {}

local WALK = { flying = false, jump = true, stop_when_stuck = true }
local FLY = { flying = true, jump = true, stop_when_stuck = true, cruise_height = 6000.0 }
local FRAME = 1.0 / 60.0

local function sample_at(time, x, y, yaw, z)
    return { now = time, x = x, y = y, z = z or 0.0, yaw = yaw or 0.0 }
end

local function simulate(autopilot, state, behavior, seconds, blocked)
    local last
    for _ = 1, math.floor(seconds / FRAME) do
        state.now = state.now + FRAME
        local command = autopilot:update(state, behavior)
        if not command then
            return last
        end
        last = command
        if command.finished then
            return command
        end
        state.yaw = command.yaw
        if not blocked then
            local angle = math.rad(command.yaw)
            state.x = state.x + math.cos(angle) * command.forward * 600.0 * FRAME
            state.y = state.y + math.sin(angle) * command.forward * 600.0 * FRAME
        end
        state.z = state.z + command.vertical * 400.0 * FRAME
        if command.jump then
            state.jumps = (state.jumps or 0) + 1
        end
    end
    return last
end

function Tests.inactive_autopilot_gives_no_command()
    Expect.equal(Autopilot.new():update(sample_at(0, 0, 0), WALK), nil)
end

function Tests.walks_to_the_target_and_reports_arrival()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 180.0)
    autopilot:start({ x = 3000.0, y = 4000.0, name = "Target" }, state)
    local result = simulate(autopilot, state, WALK, 30)
    Expect.equal(result.finished, "arrived")
    Expect.equal(autopilot.active, false)
    Expect.truthy(result.distance <= 400.0)
    Expect.truthy(state.now < 12.0, "took too long: " .. state.now)
end

function Tests.turning_is_rate_limited_and_slows_the_walk()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 170.0)
    autopilot:start({ x = 10000.0, y = 0.0 }, state)
    state.now = FRAME
    local command = autopilot:update(state, WALK)
    Expect.near(command.yaw, 170.0 - 240.0 * FRAME, 1e-6)
    Expect.near(command.forward, 0.25)
    state.yaw = 0.0
    state.now = FRAME * 2
    Expect.near(autopilot:update(state, WALK).forward, 1.0)
end

function Tests.blocked_on_foot_jumps_then_gives_up()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 0.0)
    autopilot:start({ x = 10000.0, y = 0.0 }, state)
    local result = simulate(autopilot, state, WALK, 10, true)
    Expect.equal(result.finished, "stuck")
    Expect.truthy(state.jumps >= 3, "expected jump attempts")
    Expect.near(state.now, 5.0, 0.1)
end

function Tests.blocked_keeps_going_when_stop_is_disabled()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 0.0)
    autopilot:start({ x = 10000.0, y = 0.0 }, state)
    local result = simulate(autopilot, state, { flying = false, jump = false, stop_when_stuck = false }, 12, true)
    Expect.equal(result.finished, nil)
    Expect.equal(autopilot.active, true)
    Expect.equal(state.jumps, nil)
end

function Tests.flying_climbs_to_cruise_height_and_never_jumps()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 0.0, 1000.0)
    autopilot:start({ x = 900000.0, y = 0.0 }, state)
    local result = simulate(autopilot, state, FLY, 25)
    Expect.equal(result.vertical, 0.0)
    Expect.truthy(state.z >= 1000.0 + 6000.0 - 200.0 - 10.0, "too low: " .. state.z)
    Expect.truthy(state.z <= 1000.0 + 6000.0 + 600.0, "too high: " .. state.z)
    Expect.equal(state.jumps, nil)
end

function Tests.flying_climbs_higher_when_blocked()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 0.0)
    autopilot:start({ x = 900000.0, y = 0.0 }, state)
    simulate(autopilot, state, FLY, 11, true)
    Expect.equal(autopilot.active, true)
    Expect.near(autopilot.extra_climb, 4000.0)
end

function Tests.waypoints_are_walked_in_order_before_the_target()
    local autopilot = Autopilot.new()
    local state = sample_at(0, 0, 0, 0.0)
    local target = { x = 20000.0, y = 20000.0 }
    autopilot:start(target, state, { { x = 20000.0, y = 0.0 } })
    Expect.near(autopilot.initial_distance, 40000.0)
    local first = autopilot:update(sample_at(FRAME, 0, 0, 0.0), WALK)
    Expect.near(first.distance, 40000.0, 1.0)
    Expect.near(first.yaw, 0.0, 1e-6)

    simulate(autopilot, state, WALK, 25)
    Expect.truthy(state.x > 14000.0, "did not head for the waypoint: " .. state.x)
    Expect.near(state.y, 0.0, 1.0)
    Expect.equal(autopilot.leg, 1)

    local result = simulate(autopilot, state, WALK, 60)
    Expect.equal(result.finished, "arrived")
    Expect.equal(autopilot.leg, 2)
    Expect.truthy(math.abs(state.x - 20000.0) < 3500.0, "cut the corner too early: " .. state.x)
    Expect.truthy(state.y >= 20000.0 - 400.0 - 20.0)
end

function Tests.remaining_distance_follows_the_path_not_the_straight_line()
    local autopilot = Autopilot.new()
    autopilot:start({ x = 0.0, y = 30000.0 }, sample_at(0, 0, 0), { { x = 20000.0, y = 0.0 }, { x = 20000.0, y = 30000.0 } })
    Expect.near(autopilot.initial_distance, 70000.0)
    local command = autopilot:update(sample_at(FRAME, 5000.0, 0.0), WALK)
    Expect.near(command.distance, 65000.0, 1.0)
    Expect.near(autopilot:progress(command.distance), 5000.0 / 70000.0, 1e-4)
end

function Tests.a_waypoint_left_behind_is_skipped()
    local autopilot = Autopilot.new()
    autopilot:start({ x = 20000.0, y = 0.0 }, sample_at(0, 0, 0), { { x = -5000.0, y = 0.0 } })
    local command = autopilot:update(sample_at(FRAME, 0.0, 0.0), WALK)
    Expect.equal(autopilot.leg, 2)
    Expect.near(command.distance, 20000.0, 1.0)
    Expect.near(command.yaw, 0.0, 1e-6)
end

function Tests.reaching_the_target_ends_the_trip_even_with_waypoints_left()
    local autopilot = Autopilot.new()
    autopilot:start({ x = 300.0, y = 0.0 }, sample_at(0, 0, 0), { { x = 90000.0, y = 0.0 } })
    Expect.equal(autopilot:update(sample_at(FRAME, 0.0, 0.0), WALK).finished, "arrived")
end

function Tests.progress_goes_from_zero_to_one()
    local autopilot = Autopilot.new()
    autopilot:start({ x = 1000.0, y = 0.0 }, sample_at(0, 0, 0))
    Expect.near(autopilot:progress(1000.0), 0.0)
    Expect.near(autopilot:progress(250.0), 0.75)
    Expect.near(autopilot:progress(0.0), 1.0)
end

return Tests
