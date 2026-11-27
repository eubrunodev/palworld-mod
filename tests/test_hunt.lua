local Expect = require("expect")
local Hunt = require("encosted.domain.hunt")

local Tests = {}

local BEHAVIOR = { radius = 4000.0, jump = true }

local function at(x, y, time, yaw)
    return { now = time, x = x, y = y, z = 0.0, yaw = yaw or 0.0 }
end

local function prey(key, x, y, extra)
    local entry = { key = key, id = "SheepBall", level = 3, x = x, y = y, z = 0.0, hp = 1.0 }
    for name, value in pairs(extra or {}) do
        entry[name] = value
    end
    return entry
end

local function field(list, extra)
    local result = { prey = list, partner = { level = 10 }, health = 1.0 }
    for name, value in pairs(extra or {}) do
        result[name] = value
    end
    return result
end

local function started(time)
    local hunt = Hunt.new()
    hunt:start(at(0.0, 0.0, time or 0.0))
    return hunt
end

function Tests.searches_until_a_wild_pal_is_within_the_radius()
    local hunt = started()
    local idle = hunt:update(at(0.0, 0.0, 0.1), field({ prey(1, 6000.0, 0.0) }), BEHAVIOR)
    Expect.equal(idle.phase, "search")
    Expect.equal(idle.prey, nil)
    Expect.equal(idle.forward, nil)
    local chase = hunt:update(at(0.0, 0.0, 0.2), field({ prey(1, 3000.0, 0.0) }), BEHAVIOR)
    Expect.equal(chase.phase, "approach")
    Expect.equal(chase.prey.key, 1)
    Expect.near(chase.forward, 1.0)
    Expect.near(chase.distance, 3000.0)
end

function Tests.walks_to_the_closest_one_and_stops_at_fighting_distance()
    local hunt = started()
    local wild = field({ prey(1, 3000.0, 0.0), prey(2, 0.0, 1500.0) })
    local first = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    Expect.equal(first.prey.key, 2)
    local closer = hunt:update(at(0.0, 600.0, 1.0, 90.0), wild, BEHAVIOR)
    Expect.equal(closer.phase, "approach")
    Expect.near(closer.forward, 1.0)
    local there = hunt:update(at(0.0, 750.0, 1.5, 90.0), wild, BEHAVIOR)
    Expect.equal(there.phase, "fight")
    Expect.near(there.forward, 0.0)
    Expect.equal(there.jump, false)
    Expect.near(there.yaw, 90.0)
end

function Tests.turns_toward_the_target_before_running()
    local hunt = started()
    local wild = field({ prey(1, -2000.0, 0.0) })
    local turning = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    Expect.near(turning.forward, 0.25)
    Expect.near(math.abs(turning.yaw), 24.0, 0.01)
    local facing = hunt:update(at(0.0, 0.0, 0.2, 170.0), wild, BEHAVIOR)
    Expect.near(facing.forward, 1.0)
end

function Tests.orders_the_partner_once_close_and_repeats_the_order()
    local hunt = started()
    local far = field({ prey(1, 3500.0, 0.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), far, BEHAVIOR).order, nil)
    local wild = field({ prey(1, 2000.0, 0.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.2), wild, BEHAVIOR).order, 1)
    Expect.equal(hunt:update(at(60.0, 0.0, 0.7), wild, BEHAVIOR).order, nil)
    Expect.equal(hunt:update(at(200.0, 0.0, 2.3), wild, BEHAVIOR).order, 1)
end

function Tests.alpha_pals_and_much_stronger_pals_are_left_alone()
    local hunt = started()
    local alpha = field({ prey(1, 1000.0, 0.0, { alpha = true }) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), alpha, BEHAVIOR).phase, "search")
    local strong = field({ prey(2, 1000.0, 0.0, { level = 16 }) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.2), strong, BEHAVIOR).phase, "search")
    local fair = field({ prey(3, 1000.0, 0.0, { level = 15 }) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), fair, BEHAVIOR).prey.key, 3)

    local blind = started()
    local unknown = field({ prey(4, 1000.0, 0.0, { level = 40 }) }, { partner = {} })
    Expect.equal(blind:update(at(0.0, 0.0, 0.1), unknown, BEHAVIOR).prey.key, 4)
end

function Tests.the_hunt_stays_near_where_it_started()
    local hunt = started()
    local wild = field({ prey(1, 3900.0, 0.0), prey(2, -4100.0, 0.0) })
    Expect.equal(hunt:update(at(-1000.0, 0.0, 0.1), wild, BEHAVIOR).prey.key, 1)
    local fled = field({ prey(1, 6100.0, 0.0) })
    Expect.equal(hunt:update(at(-900.0, 0.0, 0.2), fled, BEHAVIOR).phase, "search")
    local back = field({ prey(1, 3000.0, 0.0) })
    Expect.equal(hunt:update(at(-900.0, 0.0, 10.0), back, BEHAVIOR).phase, "search")
    Expect.equal(hunt:update(at(-900.0, 0.0, 46.0), back, BEHAVIOR).prey.key, 1)
end

function Tests.tries_to_get_around_then_gives_up_on_a_target_it_cannot_reach()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0), prey(2, 0.0, 3000.0) })
    local modes, time, last = {}, 0.0, nil
    repeat
        time = time + 0.1
        last = hunt:update(at(0.0, 0.0, time), wild, BEHAVIOR)
        if last.mode and last.mode ~= modes[#modes] then
            modes[#modes + 1] = last.mode
        end
    until last.phase == "search" or time > 20.0
    Expect.equal(last.phase, "search")
    Expect.truthy(time > 10.0 and time < 12.5, "gave up at " .. time)
    Expect.equal(table.concat(modes, " "), "direct detour direct detour direct detour direct")
    Expect.equal(hunt:update(at(0.0, 0.0, time + 0.1), wild, BEHAVIOR).prey.key, 2)
    local only_first = field({ prey(1, 2000.0, 0.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, time + 20.0), only_first, BEHAVIOR).phase, "search")
    Expect.equal(hunt:update(at(0.0, 0.0, time + 46.0), only_first, BEHAVIOR).prey.key, 1)
end

function Tests.jumps_when_barely_moving_if_allowed()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).jump, false)
    Expect.equal(hunt:update(at(10.0, 0.0, 1.2), wild, BEHAVIOR).jump, true)
    Expect.equal(hunt:update(at(700.0, 0.0, 2.3), wild, BEHAVIOR).jump, false)

    local grounded = started()
    grounded:update(at(0.0, 0.0, 0.1), wild, { radius = 4000.0, jump = false })
    Expect.equal(grounded:update(at(10.0, 0.0, 1.2), wild, { radius = 4000.0, jump = false }).jump, false)
end

function Tests.gives_up_on_a_fight_that_makes_no_progress()
    local hunt = started()
    local tough = prey(1, 500.0, 0.0)
    local wild = field({ tough })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 30.0), wild, BEHAVIOR).phase, "fight")
    tough.hp = 0.9
    Expect.equal(hunt:update(at(0.0, 0.0, 39.0), wild, BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 78.0), wild, BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 79.5), wild, BEHAVIOR).phase, "search")
    Expect.equal(hunt:update(at(0.0, 0.0, 80.0), wild, BEHAVIOR).phase, "search")
end

function Tests.a_capture_in_progress_or_unreadable_health_never_counts_as_a_stall()
    local hunt = started()
    local caught = prey(1, 500.0, 0.0, { capturing = true })
    hunt:update(at(0.0, 0.0, 0.1), field({ caught }), BEHAVIOR)
    Expect.equal(hunt:update(at(0.0, 0.0, 60.0), field({ caught }), BEHAVIOR).phase, "fight")

    local blind = started()
    local unknown = prey(2, 500.0, 0.0)
    unknown.hp = nil
    blind:update(at(0.0, 0.0, 0.1), field({ unknown }), BEHAVIOR)
    Expect.equal(blind:update(at(0.0, 0.0, 120.0), field({ unknown }), BEHAVIOR).phase, "fight")
end

function Tests.moves_on_when_the_target_is_gone()
    local hunt = started()
    local both = field({ prey(1, 500.0, 0.0), prey(2, 0.0, 2500.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), both, BEHAVIOR).prey.key, 1)
    local next_one = hunt:update(at(0.0, 0.0, 4.0), field({ prey(2, 0.0, 2500.0) }), BEHAVIOR)
    Expect.equal(next_one.prey.key, 2)
    Expect.equal(next_one.phase, "approach")
    Expect.equal(next_one.order, 2)
    Expect.equal(hunt:update(at(0.0, 0.0, 4.1), field({}), BEHAVIOR).phase, "search")
end

function Tests.resumes_the_chase_when_the_target_walks_away()
    local hunt = started()
    local roamer = prey(1, 500.0, 0.0)
    local wild = field({ roamer })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).phase, "fight")
    roamer.x = 1200.0
    Expect.equal(hunt:update(at(0.0, 0.0, 0.2), wild, BEHAVIOR).phase, "fight")
    roamer.x = 1400.0
    local chase = hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR)
    Expect.equal(chase.phase, "approach")
    Expect.near(chase.forward, 1.0)
    Expect.equal(hunt:update(at(0.0, 0.0, 3.0), wild, BEHAVIOR).phase, "approach")
end

function Tests.low_health_stops_the_hunt()
    local hunt = started()
    local wild = { prey(1, 500.0, 0.0) }
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), field(wild, { health = 0.36 }), BEHAVIOR).phase, "fight")
    local outcome = hunt:update(at(0.0, 0.0, 0.2), field(wild, { health = 0.3 }), BEHAVIOR)
    Expect.equal(outcome.finished, "low_health")
    Expect.equal(hunt.active, false)
    Expect.equal(hunt.result, "low_health")
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), field(wild), BEHAVIOR), nil)
end

function Tests.a_missing_partner_stops_the_hunt_after_a_moment()
    local hunt = started()
    local alone = field({ prey(1, 500.0, 0.0) }, { partner = false })
    Expect.equal(hunt:update(at(0.0, 0.0, 1.0), alone, BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 2.0), field({ prey(1, 500.0, 0.0) }), BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 4.5), alone, BEHAVIOR).phase, "fight")
    Expect.equal(hunt:update(at(0.0, 0.0, 5.1), alone, BEHAVIOR).finished, "no_partner")
    Expect.equal(hunt.active, false)

    local unreadable = started()
    local unknown = { prey = { prey(1, 500.0, 0.0) } }
    Expect.equal(unreadable:update(at(0.0, 0.0, 60.0), unknown, BEHAVIOR).phase, "fight")
end

function Tests.starting_again_forgets_the_previous_hunt()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0) })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    hunt:skip(1, 5.3)
    Expect.equal(hunt:update(at(0.0, 0.0, 5.4), wild, BEHAVIOR).phase, "search")
    hunt:stop("stopped")
    hunt:start(at(1000.0, 0.0, 6.0))
    Expect.equal(hunt.target, nil)
    Expect.equal(hunt:update(at(1000.0, 0.0, 6.1), wild, BEHAVIOR).prey.key, 1)
end

local function path(time, points, extra)
    local plan = { at = time, points = {}, length = 0.0, gap = 0.0 }
    for position, point in ipairs(points) do
        plan.points[position] = { x = point[1], y = point[2] }
        if position > 1 then
            local before = plan.points[position - 1]
            plan.length = plan.length + math.sqrt((point[1] - before.x) ^ 2 + (point[2] - before.y) ^ 2)
        end
    end
    local first, last = plan.points[1], plan.points[#plan.points]
    plan.from, plan.to = { x = first.x, y = first.y }, { x = last.x, y = last.y }
    for name, value in pairs(extra or {}) do
        plan[name] = value
    end
    return plan
end

function Tests.with_game_navigation_it_measures_the_paths_before_choosing()
    local hunt = started()
    local wild = field({ prey(1, 1000.0, 0.0), prey(2, 0.0, 1500.0) }, { routes = {} })
    local waiting = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    Expect.equal(waiting.phase, "survey")
    Expect.equal(waiting.prey, nil)
    Expect.equal(#waiting.routes, 2)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 0.0, -2000.0 }, { 1000.0, -2000.0 }, { 1000.0, 0.0 } })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.25), wild, BEHAVIOR).routes[1], 2)
    wild.routes[2] = path(0.3, { { 0.0, 0.0 }, { 0.0, 1500.0 } })
    local chosen = hunt:update(at(0.0, 0.0, 0.35), wild, BEHAVIOR)
    Expect.equal(chosen.phase, "approach")
    Expect.equal(chosen.prey.key, 2)
    Expect.equal(chosen.mode, "route")
    Expect.near(chosen.travel, 1500.0)
    Expect.equal(chosen.blocked, false)
    Expect.equal(chosen.routes, nil)
end

function Tests.a_pal_the_path_cannot_reach_is_skipped_without_a_step()
    local hunt = started()
    local wild = field({ prey(1, 1000.0, 0.0), prey(2, 0.0, 2500.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 150.0, 0.0 } }, { gap = 850.0, partial = true, to = { x = 1000.0, y = 0.0 } })
    wild.routes[2] = path(0.2, { { 0.0, 0.0 }, { 0.0, 2500.0 } })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR).prey.key, 2)

    local alone = started()
    local island = field({ prey(1, 1000.0, 0.0) }, { routes = {} })
    alone:update(at(0.0, 0.0, 0.1), island, BEHAVIOR)
    island.routes[1] = path(0.2, { { 0.0, 0.0 }, { 150.0, 0.0 } }, { gap = 850.0, partial = true, to = { x = 1000.0, y = 0.0 } })
    Expect.equal(alone:update(at(0.0, 0.0, 0.3), island, BEHAVIOR).phase, "search")
    Expect.equal(alone:update(at(0.0, 0.0, 10.0), island, BEHAVIOR).phase, "search")
    island.routes[1] = path(20.5, { { 0.0, 0.0 }, { 1000.0, 0.0 } })
    Expect.equal(alone:update(at(0.0, 0.0, 20.6), island, BEHAVIOR).prey.key, 1)
end

function Tests.a_path_that_ends_within_fighting_distance_is_good_enough()
    local hunt = started()
    local wild = field({ prey(1, 1500.0, 0.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 900.0, 0.0 } }, { gap = 600.0, partial = true, to = { x = 1500.0, y = 0.0 } })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR).prey.key, 1)
end

function Tests.it_stops_waiting_for_navigation_that_does_not_answer()
    local hunt = started()
    local wild = field({ prey(1, 1000.0, 0.0), prey(2, 0.0, 1500.0) }, { routes = {} })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).phase, "survey")
    Expect.equal(hunt:update(at(0.0, 0.0, 1.0), wild, BEHAVIOR).phase, "survey")
    local chosen = hunt:update(at(0.0, 0.0, 1.2), wild, BEHAVIOR)
    Expect.equal(chosen.prey.key, 1)
    Expect.equal(chosen.mode, "direct")
    Expect.equal(chosen.routes[1], 1)
end

function Tests.empty_answers_fall_back_to_the_straight_distance()
    local hunt = started()
    local wild = field({ prey(1, 1000.0, 0.0), prey(2, 0.0, 1500.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1], wild.routes[2] = { none = true, at = 0.2 }, { none = true, at = 0.2 }
    local chosen = hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR)
    Expect.equal(chosen.prey.key, 1)
    Expect.equal(chosen.mode, "direct")
    Expect.near(chosen.forward, 1.0)
end

function Tests.only_the_closest_few_are_measured()
    local hunt = started()
    local wild = field({ prey(1, 500.0, 0.0), prey(2, 900.0, 0.0), prey(3, 1300.0, 0.0), prey(4, 1700.0, 0.0), prey(5, 2100.0, 0.0) }, { routes = {} })
    local waiting = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    table.sort(waiting.routes)
    Expect.equal(table.concat(waiting.routes, " "), "1 2 3")
end

function Tests.harder_ground_makes_a_closer_target_lose()
    local hunt = started()
    local wild = field({ prey(1, 1000.0, 0.0), prey(2, 0.0, 1500.0) })
    local uphill = { radius = 4000.0, jump = true, effort = function(_, to) return to.key == 1 and 4.0 or 0.5 end }
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, uphill).prey.key, 2)
end

function Tests.pals_standing_next_to_an_alpha_or_a_much_stronger_pal_are_left_alone()
    local hunt = started()
    local wild = field({
        prey(1, 1000.0, 0.0, { alpha = true }),
        prey(2, 1500.0, 300.0),
        prey(3, -2500.0, 0.0),
        prey(4, -2500.0, 900.0, { level = 30 }),
        prey(5, 0.0, 3500.0),
    })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).prey.key, 5)
    local calm = started()
    local open = field({ prey(1, 1000.0, 0.0, { alpha = true }), prey(2, 1500.0, 1300.0) })
    Expect.equal(calm:update(at(0.0, 0.0, 0.1), open, BEHAVIOR).prey.key, 2)
end

function Tests.close_behind_a_wall_is_not_fighting_distance()
    local hunt = started()
    local wild = field({ prey(1, 600.0, 0.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 0.0, 1200.0 }, { 600.0, 1200.0 }, { 600.0, 0.0 } })
    local walking = hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR)
    Expect.equal(walking.phase, "approach")
    Expect.equal(walking.blocked, true)
    Expect.near(walking.travel, 3000.0)
    Expect.near(walking.yaw, 90.0, 60.0)
    Expect.truthy(walking.yaw > 0.0)
    hunt:update(at(0.0, 1150.0, 2.3, 90.0), wild, BEHAVIOR)
    hunt:update(at(550.0, 1200.0, 3.3, 0.0), wild, BEHAVIOR)
    local arriving = hunt:update(at(600.0, 700.0, 4.3, -90.0), wild, BEHAVIOR)
    Expect.equal(arriving.phase, "fight")
    Expect.equal(arriving.blocked, false)
    Expect.near(arriving.forward, 0.0)
end

function Tests.asks_for_a_fresh_path_only_when_it_needs_one()
    local hunt = started()
    local wild = field({ prey(1, 3000.0, 0.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 3000.0, 0.0 } })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR).routes, nil)
    Expect.equal(hunt:update(at(600.0, 0.0, 1.3), wild, BEHAVIOR).routes, nil)
    local stale = hunt:update(at(2000.0, 0.0, 4.4), wild, BEHAVIOR)
    Expect.equal(stale.routes[1], 1)
    wild.routes[1] = path(4.5, { { 2000.0, 0.0 }, { 3000.0, 0.0 } })
    Expect.equal(hunt:update(at(2060.0, 0.0, 4.6), wild, BEHAVIOR).routes, nil)

    local straight = started()
    Expect.equal(straight:update(at(0.0, 0.0, 0.1), field({ prey(1, 3000.0, 0.0) }), BEHAVIOR).routes, nil)
end

function Tests.a_target_that_becomes_unreachable_on_the_way_is_dropped()
    local hunt = started()
    local wild = field({ prey(1, 3000.0, 0.0) }, { routes = {} })
    hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    wild.routes[1] = path(0.2, { { 0.0, 0.0 }, { 3000.0, 0.0 } })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.3), wild, BEHAVIOR).phase, "approach")
    wild.routes[1] = path(4.5, { { 1000.0, 0.0 }, { 1500.0, 0.0 } }, { gap = 1500.0, partial = true, to = { x = 3000.0, y = 0.0 } })
    Expect.equal(hunt:update(at(1000.0, 0.0, 4.6), wild, BEHAVIOR).phase, "search")
    Expect.equal(hunt.target, nil)
end

function Tests.feels_the_ground_only_while_walking()
    local hunt = started()
    local roamer = prey(1, 2000.0, 0.0)
    local wild = field({ roamer })
    local walking = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    Expect.equal(#walking.feel, 7)
    Expect.near(walking.feel[1], 0.0)
    roamer.x = 500.0
    Expect.equal(hunt:update(at(0.0, 0.0, 0.2), wild, BEHAVIOR).feel, nil)
end

function Tests.a_ledge_on_the_way_is_walked_around()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0) })
    wild.footing = { at = 0.1, probes = {
        { yaw = 0.0, clear = false }, { yaw = 40.0, clear = true }, { yaw = -40.0, clear = false },
        { yaw = 80.0, clear = true }, { yaw = -80.0, clear = false },
    } }
    local around = hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR)
    Expect.equal(around.mode, "swerve")
    Expect.truthy(around.yaw > 0.0)
    Expect.near(around.forward, 1.0)
end

function Tests.deep_water_is_backed_out_of_and_the_target_given_up()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0) }, { wet = 0.0, swimming = false })
    for tick = 1, 10 do
        hunt:update(at(tick * 60.0, 0.0, tick * 0.1), wild, BEHAVIOR)
    end
    wild.wet, wild.swimming = 1.0, true
    local soaked = hunt:update(at(660.0, 0.0, 1.1), wild, BEHAVIOR)
    Expect.equal(soaked.phase, "retreat")
    Expect.equal(soaked.feel, nil)
    Expect.equal(hunt:update(at(660.0, 0.0, 1.6, 180.0), wild, BEHAVIOR).phase, "retreat")
    wild.wet, wild.swimming = 0.0, false
    Expect.equal(hunt:update(at(560.0, 0.0, 1.9, 180.0), wild, BEHAVIOR).phase, "retreat")
    Expect.equal(hunt:update(at(480.0, 0.0, 2.6, 180.0), wild, BEHAVIOR).phase, "search")
    Expect.equal(hunt.active, true)
    Expect.equal(hunt:update(at(480.0, 0.0, 2.7, 180.0), wild, BEHAVIOR).phase, "search")
end

function Tests.water_it_cannot_get_out_of_stops_the_hunt()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0) }, { swimming = true })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).phase, "retreat")
    Expect.equal(hunt:update(at(0.0, 0.0, 12.0), wild, BEHAVIOR).phase, "retreat")
    local outcome = hunt:update(at(0.0, 0.0, 12.3), wild, BEHAVIOR)
    Expect.equal(outcome.finished, "deep_water")
    Expect.equal(hunt.active, false)
end

function Tests.fighting_from_deep_water_also_backs_out()
    local hunt = started()
    local wild = field({ prey(1, 500.0, 0.0) }, { swimming = false })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).phase, "fight")
    wild.swimming = true
    local soaked = hunt:update(at(0.0, 0.0, 0.2), wild, BEHAVIOR)
    Expect.equal(soaked.phase, "retreat")
    Expect.near(soaked.forward, 0.25)
end

return Tests
