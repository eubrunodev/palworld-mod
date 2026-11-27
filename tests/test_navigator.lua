local Expect = require("expect")
local Navigator = require("encosted.domain.navigator")

local Tests = {}

local GOAL = { x = 3000.0, y = 0.0 }
local WALK = { jump = true }
local NOTHING = {}

local function at(x, y, time, yaw)
    return { now = time, x = x, y = y, z = 0.0, yaw = yaw or 0.0 }
end

local function started(time)
    local navigator = Navigator.new()
    navigator:reset(at(0.0, 0.0, time or 0.0))
    return navigator
end

local function route(points, time, extra)
    local plan = { points = {}, at = time or 0.0, from = { x = points[1][1], y = points[1][2] } }
    for _, point in ipairs(points) do
        plan.points[#plan.points + 1] = { x = point[1], y = point[2] }
    end
    local last = plan.points[#plan.points]
    plan.to = { x = last.x, y = last.y }
    for name, value in pairs(extra or {}) do
        plan[name] = value
    end
    return plan
end

local function footing(time, base, clear)
    local probes = {}
    for position, angle in ipairs({ 0.0, 40.0, -40.0, 80.0, -80.0, 120.0, -120.0 }) do
        probes[position] = { yaw = base + angle, clear = clear[position] }
    end
    return { footing = { at = time, probes = probes } }
end

function Tests.walks_straight_at_the_goal_without_a_route()
    local navigator = started()
    local move = navigator:step(at(0.0, 0.0, 0.1), GOAL, NOTHING, WALK)
    Expect.equal(move.mode, "direct")
    Expect.near(move.yaw, 0.0)
    Expect.near(move.forward, 1.0)
    Expect.near(move.remaining, 3000.0)
    Expect.equal(move.give_up, nil)
    local turning = navigator:step(at(0.0, 0.0, 0.2, 170.0), GOAL, NOTHING, WALK)
    Expect.near(turning.forward, 0.25)
    Expect.near(turning.yaw, 146.0, 0.01)
end

function Tests.follows_the_route_point_by_point()
    local navigator = started()
    local plan = route({ { 0.0, 0.0 }, { 0.0, 1000.0 }, { 2000.0, 1000.0 }, { 3000.0, 0.0 } })
    navigator:hear(plan, at(0.0, 0.0, 0.1))
    Expect.near(navigator:heading(at(0.0, 0.0, 0.1), GOAL), 90.0)
    Expect.near(navigator:remaining(at(0.0, 0.0, 0.1), GOAL), 1000.0 + 2000.0 + math.sqrt(2.0) * 1000.0, 0.01)
    local move = navigator:step(at(0.0, 500.0, 1.0, 90.0), GOAL, NOTHING, WALK)
    Expect.equal(move.mode, "route")
    Expect.near(move.yaw, 90.0)
    Expect.near(navigator:heading(at(0.0, 900.0, 1.8), GOAL), 90.0)
    Expect.near(navigator:heading(at(0.0, 950.0, 2.0), GOAL), math.deg(math.atan(50.0, 2000.0)), 0.01)
    Expect.equal(navigator:bends(at(1000.0, 1000.0, 3.0)), true)
    Expect.near(navigator:heading(at(1950.0, 1000.0, 4.0), GOAL), math.deg(math.atan(-1000.0, 1050.0)), 0.01)
    Expect.equal(navigator:bends(at(1950.0, 1000.0, 4.0)), false)
    local last = navigator:step(at(2970.0, 30.0, 6.0, -45.0), GOAL, NOTHING, WALK)
    Expect.equal(last.mode, "direct")
    Expect.equal(navigator:bends(at(2970.0, 30.0, 6.0)), false)
    Expect.near(last.remaining, math.sqrt(2.0) * 30.0, 0.01)
end

function Tests.does_not_cut_the_corner_around_a_wall()
    local navigator = started()
    local behind = { x = 500.0, y = 0.0 }
    navigator:hear(route({ { 0.0, 0.0 }, { 0.0, 1000.0 }, { 500.0, 1000.0 }, { 500.0, 0.0 } }), at(0.0, 0.0, 0.1))
    Expect.near(navigator:heading(at(0.0, 0.0, 0.1), behind), 90.0)
    Expect.near(navigator:heading(at(0.0, 600.0, 1.0), behind), 90.0)
    Expect.near(navigator:remaining(at(0.0, 600.0, 1.0), behind), 400.0 + 500.0 + 1000.0, 0.01)
    Expect.equal(navigator:bends(at(0.0, 600.0, 1.0)), true)
    Expect.near(navigator:heading(at(0.0, 950.0, 2.0), behind), math.deg(math.atan(50.0, 500.0)), 0.01)
    Expect.equal(navigator:bends(at(300.0, 1000.0, 2.5)), true)
    Expect.near(navigator:heading(at(450.0, 1000.0, 3.0), behind), math.deg(math.atan(-1000.0, 50.0)), 0.01)
    Expect.equal(navigator:bends(at(500.0, 960.0, 3.5)), false)
    Expect.near(navigator:remaining(at(500.0, 400.0, 4.0), behind), 400.0)
    Expect.equal(Navigator.new():bends(at(0.0, 0.0, 0.0)), false)
end

function Tests.a_route_planned_a_moment_ago_does_not_send_it_back_to_the_start()
    local navigator = started()
    navigator:hear(route({ { 0.0, 0.0 }, { 3000.0, 0.0 } }), at(200.0, 0.0, 0.3))
    Expect.near(navigator:heading(at(200.0, 0.0, 0.3), GOAL), 0.0)
    Expect.near(navigator:astray(at(200.0, 150.0, 0.4)), 150.0)
end

function Tests.a_point_it_ran_past_still_counts_as_reached()
    local navigator = started()
    navigator:hear(route({ { 0.0, 0.0 }, { 0.0, 1000.0 }, { 2000.0, 1000.0 } }), at(0.0, 0.0, 0.1))
    Expect.near(navigator:heading(at(30.0, 1250.0, 2.0), GOAL), Navigator.new():heading(at(30.0, 1250.0, 2.0), { x = 2000.0, y = 1000.0 }), 0.01)
    local far = started()
    far:hear(route({ { 0.0, 0.0 }, { 0.0, 1000.0 }, { 2000.0, 1000.0 } }), at(0.0, 0.0, 0.1))
    Expect.near(far:heading(at(600.0, 1500.0, 2.0), GOAL), math.deg(math.atan(-500.0, -600.0)), 0.01)
end

function Tests.asks_for_a_route_when_it_has_none_or_it_went_stale()
    local navigator = started()
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 0.1), GOAL), true)
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 0.2), GOAL), true)
    navigator:hear(route({ { 0.0, 0.0 }, { 3000.0, 0.0 } }, 0.3), at(0.0, 0.0, 0.3))
    Expect.equal(navigator:wants_route(at(100.0, 0.0, 0.4), GOAL), false)
    Expect.equal(navigator:wants_route(at(900.0, 0.0, 2.0), GOAL), false)
    Expect.equal(navigator:wants_route(at(900.0, 0.0, 2.1), { x = 3000.0, y = 350.0 }), true)
    Expect.equal(navigator:wants_route(at(900.0, 0.0, 2.2), { x = 3000.0, y = 350.0 }), true)
    navigator:hear(route({ { 900.0, 0.0 }, { 3000.0, 350.0 } }, 2.3), at(900.0, 0.0, 2.3))
    Expect.equal(navigator:wants_route(at(1000.0, 20.0, 2.4), { x = 3000.0, y = 350.0 }), false)
    Expect.equal(navigator:wants_route(at(1500.0, 600.0, 3.2), { x = 3000.0, y = 350.0 }), true)
    navigator:hear(route({ { 1500.0, 600.0 }, { 3000.0, 350.0 } }, 3.3), at(1500.0, 600.0, 3.3))
    Expect.equal(navigator:wants_route(at(1600.0, 580.0, 5.0), { x = 3000.0, y = 350.0 }), false)
    Expect.equal(navigator:wants_route(at(2000.0, 520.0, 7.4), { x = 3000.0, y = 350.0 }), true)
end

function Tests.an_unanswered_request_is_repeated_but_not_every_frame()
    local navigator = started()
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 1.0), GOAL), true)
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 2.9), GOAL), true)
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 3.1), GOAL), true)
    Expect.equal(navigator.asked_at, 3.1)
end

function Tests.an_empty_answer_means_walk_straight_and_ask_again_later()
    local navigator = started()
    navigator:hear(route({ { 0.0, 0.0 }, { 0.0, 1000.0 }, { 3000.0, 0.0 } }, 0.1), at(0.0, 0.0, 0.1))
    navigator:hear({ none = true, at = 0.5 }, at(0.0, 0.0, 0.5))
    Expect.equal(navigator.route, nil)
    local move = navigator:step(at(0.0, 0.0, 0.6), GOAL, NOTHING, WALK)
    Expect.equal(move.mode, "direct")
    Expect.near(move.yaw, 0.0)
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 1.0), GOAL), false)
    Expect.equal(navigator:wants_route(at(0.0, 0.0, 4.6), GOAL), true)
end

function Tests.standing_still_triggers_detours_then_gives_up()
    local navigator = started()
    local modes, jumps, yaws, gave_up_at = {}, 0, {}, nil
    for tick = 1, 140 do
        local time = tick * 0.1
        local move = navigator:step(at(0.0, 0.0, time, 0.0), GOAL, NOTHING, WALK)
        if move.give_up then
            gave_up_at = time
            Expect.equal(move.give_up, "blocked")
            break
        end
        if move.mode ~= modes[#modes] then
            modes[#modes + 1] = move.mode
            yaws[#yaws + 1] = move.yaw
        end
        if move.jump and move.mode == "detour" then
            jumps = jumps + 1
        end
    end
    Expect.equal(table.concat(modes, " "), "direct detour direct detour direct detour direct")
    Expect.truthy(yaws[2] > 0.0 and yaws[4] < 0.0 and yaws[6] > 0.0, "detours should alternate sides")
    Expect.truthy(jumps >= 3, "each detour should start with a jump")
    Expect.truthy(gave_up_at and gave_up_at > 10.0 and gave_up_at < 12.5, "gave up at " .. tostring(gave_up_at))
end

function Tests.steady_progress_never_triggers_a_detour()
    local navigator = started()
    for tick = 1, 80 do
        local move = navigator:step(at(tick * 30.0, 0.0, tick * 0.1), GOAL, NOTHING, WALK)
        Expect.equal(move.mode, "direct")
        Expect.equal(move.jump, false)
    end
end

function Tests.hops_when_barely_moving_if_allowed()
    local navigator = started()
    navigator:step(at(0.0, 0.0, 0.1), GOAL, NOTHING, WALK)
    Expect.equal(navigator:step(at(10.0, 0.0, 1.1), GOAL, NOTHING, WALK).jump, true)
    Expect.equal(navigator:step(at(600.0, 0.0, 1.9), GOAL, NOTHING, WALK).jump, false)
    local grounded = started()
    grounded:step(at(0.0, 0.0, 0.1), GOAL, NOTHING, { jump = false })
    Expect.equal(grounded:step(at(10.0, 0.0, 1.1), GOAL, NOTHING, { jump = false }).jump, false)
end

function Tests.holding_faces_the_goal_and_never_detours()
    local navigator = started()
    for tick = 1, 100 do
        local move = navigator:step(at(0.0, 0.0, tick * 0.1, 90.0 - math.min(90.0, tick * 24.0)), GOAL, NOTHING, { hold = true, jump = true })
        Expect.equal(move.mode, "hold")
        Expect.near(move.forward, 0.0)
        Expect.equal(move.jump, false)
    end
    Expect.equal(navigator:step(at(0.0, 0.0, 10.2), GOAL, NOTHING, WALK).mode, "direct")
end

function Tests.feels_seven_headings_around_where_it_is_going()
    local navigator = started()
    local feelers = navigator:feel(at(0.0, 0.0, 0.1), { x = 0.0, y = 1000.0 })
    Expect.equal(#feelers, 7)
    Expect.near(feelers[1], 90.0)
    Expect.near(feelers[2], 130.0)
    Expect.near(feelers[3], 50.0)
    Expect.near(feelers[4], 170.0)
    Expect.near(feelers[5], 10.0)
    Expect.near(feelers[6], -150.0)
    Expect.near(feelers[7], -30.0)
end

function Tests.turns_on_the_spot_before_walking_along_a_ledge()
    local navigator = started()
    local edge = { false, false, false, false, true, false, false }
    local move = navigator:step(at(0.0, 0.0, 0.1, 80.0), GOAL, footing(0.1, 0.0, edge), WALK)
    Expect.equal(move.mode, "swerve")
    Expect.near(move.forward, 0.0)
    Expect.equal(move.jump, false)
    Expect.truthy(move.yaw < 80.0)
    move = navigator:step(at(0.0, 0.0, 0.7, -70.0), GOAL, footing(0.7, 0.0, edge), WALK)
    Expect.near(move.yaw, -80.0)
    Expect.near(move.forward, 1.0)
end

function Tests.backs_away_from_a_ledge_when_only_the_way_back_is_clear()
    local navigator = started()
    local cornered = { false, false, false, false, false, true, false }
    local move = navigator:step(at(0.0, 0.0, 0.1, 0.0), GOAL, footing(0.1, 0.0, cornered), WALK)
    Expect.equal(move.mode, "swerve")
    Expect.near(move.forward, 0.0)
    Expect.truthy(move.yaw > 0.0)
    Expect.equal(move.give_up, nil)
end

function Tests.never_hops_next_to_a_ledge()
    local navigator = started()
    local edge = { false, true, true, true, true }
    for tick = 1, 30 do
        local time = tick * 0.1
        local move = navigator:step(at(0.0, 0.0, time, 40.0), GOAL, footing(time, 0.0, edge), WALK)
        Expect.equal(move.jump, false)
    end
end

function Tests.a_ledge_ahead_is_walked_around_on_one_side()
    local navigator = started()
    local move = navigator:step(at(0.0, 0.0, 0.1), GOAL, footing(0.1, 0.0, { false, true, true, true, true }), WALK)
    Expect.equal(move.mode, "swerve")
    Expect.truthy(move.yaw > 0.0)
    Expect.near(move.forward, 1.0)
    move = navigator:step(at(20.0, 10.0, 0.3, 40.0), GOAL, footing(0.3, 0.0, { false, false, true, true, true }), WALK)
    Expect.equal(move.mode, "swerve")
    Expect.truthy(move.yaw > 40.0, "should stay on the side it picked")
    move = navigator:step(at(30.0, 40.0, 0.5, 80.0), GOAL, footing(0.5, 0.0, { false, false, true, false, true }), WALK)
    Expect.truthy(move.yaw < 80.0, "should switch sides once its side is closed")
    move = navigator:step(at(30.0, 40.0, 0.7, 0.0), GOAL, footing(0.7, 0.0, { true, true, true, true, true }), WALK)
    Expect.equal(move.mode, "direct")
end

function Tests.no_footing_anywhere_holds_still_then_gives_up()
    local navigator = started()
    local closed = { false, false, false, false, false }
    local move = navigator:step(at(0.0, 0.0, 0.1), GOAL, footing(0.1, 0.0, closed), WALK)
    Expect.near(move.forward, 0.0)
    Expect.equal(move.give_up, nil)
    move = navigator:step(at(0.0, 0.0, 1.5), GOAL, footing(1.5, 0.0, closed), WALK)
    Expect.near(move.forward, 0.0)
    move = navigator:step(at(0.0, 0.0, 2.2), GOAL, footing(2.2, 0.0, closed), WALK)
    Expect.equal(move.give_up, "ledge")
end

function Tests.old_probes_and_unknown_answers_are_ignored()
    local navigator = started()
    local old = footing(0.1, 0.0, { false, true, true, true, true })
    Expect.equal(navigator:step(at(0.0, 0.0, 0.8), GOAL, old, WALK).mode, "direct")
    local unknown = footing(0.9, 0.0, {})
    Expect.equal(navigator:step(at(20.0, 0.0, 0.9), GOAL, unknown, WALK).mode, "direct")
    local elsewhere = footing(1.0, 120.0, { false, false, false, false, false })
    Expect.equal(navigator:step(at(40.0, 0.0, 1.0), GOAL, elsewhere, WALK).mode, "direct")
end

function Tests.deep_water_is_left_along_the_way_it_came()
    local navigator = started()
    for tick = 1, 20 do
        navigator:step(at(tick * 50.0, 0.0, tick * 0.1), GOAL, { wet = 0.0, swimming = false }, WALK)
    end
    local wet = { wet = 1.0, swimming = true }
    local move = navigator:step(at(1100.0, 0.0, 2.1), GOAL, wet, WALK)
    Expect.equal(move.mode, "retreat")
    Expect.equal(move.give_up, nil)
    Expect.truthy(move.yaw > 0.0 or move.yaw < 0.0, "should start turning back")
    move = navigator:step(at(1100.0, 0.0, 2.2, 180.0), GOAL, wet, WALK)
    Expect.near(math.abs(move.yaw), 180.0)
    Expect.near(move.forward, 1.0)
    move = navigator:step(at(1010.0, 0.0, 2.6, 180.0), GOAL, { wet = 0.1, swimming = false }, WALK)
    Expect.equal(move.mode, "retreat")
    Expect.equal(move.give_up, nil)
    move = navigator:step(at(900.0, 0.0, 3.3, 180.0), GOAL, { wet = 0.0, swimming = false }, WALK)
    Expect.equal(move.give_up, "water")
    Expect.equal(navigator:step(at(900.0, 0.0, 3.4, 180.0), GOAL, { wet = 0.0 }, WALK).mode, "direct")
end

function Tests.water_it_cannot_leave_is_given_up_after_a_while()
    local navigator = started()
    local wet = { swimming = true }
    Expect.equal(navigator:step(at(0.0, 0.0, 0.1), GOAL, wet, WALK).mode, "retreat")
    Expect.equal(navigator:step(at(0.0, 0.0, 11.9), GOAL, wet, WALK).mode, "retreat")
    Expect.equal(navigator:step(at(0.0, 0.0, 12.2), GOAL, wet, WALK).give_up, "water")
    Expect.equal(navigator:soaked(wet), true)
end

function Tests.shallow_water_and_unreadable_water_do_not_stop_it()
    local navigator = started()
    Expect.equal(navigator:step(at(0.0, 0.0, 0.1), GOAL, { wet = 0.4, swimming = false }, WALK).mode, "direct")
    Expect.equal(navigator:step(at(30.0, 0.0, 0.2), GOAL, {}, WALK).mode, "direct")
    Expect.equal(navigator:step(at(60.0, 0.0, 0.3), GOAL, { wet = 0.7 }, WALK).mode, "retreat")
end

return Tests
