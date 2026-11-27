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

function Tests.gives_up_on_a_target_it_cannot_reach_and_tries_another()
    local hunt = started()
    local wild = field({ prey(1, 2000.0, 0.0), prey(2, 0.0, 3000.0) })
    Expect.equal(hunt:update(at(0.0, 0.0, 0.1), wild, BEHAVIOR).prey.key, 1)
    Expect.equal(hunt:update(at(20.0, 0.0, 3.0), wild, BEHAVIOR).prey.key, 1)
    Expect.equal(hunt:update(at(40.0, 0.0, 5.2), wild, BEHAVIOR).phase, "search")
    Expect.equal(hunt:update(at(40.0, 0.0, 5.3), wild, BEHAVIOR).prey.key, 2)
    local only_first = field({ prey(1, 2000.0, 0.0) })
    Expect.equal(hunt:update(at(40.0, 0.0, 30.0), only_first, BEHAVIOR).phase, "search")
    Expect.equal(hunt:update(at(40.0, 0.0, 51.0), only_first, BEHAVIOR).prey.key, 1)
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
    hunt:update(at(0.0, 0.0, 5.3), wild, BEHAVIOR)
    Expect.equal(hunt:update(at(0.0, 0.0, 5.4), wild, BEHAVIOR).phase, "search")
    hunt:stop("stopped")
    hunt:start(at(1000.0, 0.0, 6.0))
    Expect.equal(hunt.target, nil)
    Expect.equal(hunt:update(at(1000.0, 0.0, 6.1), wild, BEHAVIOR).prey.key, 1)
end

return Tests
