local Expect = require("expect")
local Route = require("encosted.domain.route")
local Teleports = require("encosted.domain.teleports")

local Tests = {}

local METER = 100.0

local function network(unlocked)
    local teleports = Teleports.new({
        points = {
            { id = "Start", name = "Start Statue", map = "palpagos", x = 100.0 * METER, y = 0.0, z = 0.0 },
            { id = "Middle", name = "Middle Statue", map = "palpagos", x = 2000.0 * METER, y = 0.0, z = 0.0 },
            { id = "Goal", name = "Goal Statue", map = "palpagos", x = 4900.0 * METER, y = 0.0, z = 0.0 },
        },
    })
    if unlocked then
        local states = {}
        for _, id in ipairs(unlocked) do
            states[id] = true
        end
        teleports:update(states)
    end
    return teleports
end

local HERE = { x = 0.0, y = 0.0 }
local FAR = { x = 5000.0 * METER, y = 0.0 }

function Tests.a_long_trip_goes_through_the_nearest_statue_to_the_unlocked_one_by_the_goal()
    local plan = Route.plan(network({ "Goal", "Middle" }), HERE, FAR, true)
    Expect.equal(plan.kind, "teleport")
    Expect.equal(plan.entry.name, "Start Statue")
    Expect.equal(plan.exit.name, "Goal Statue")
    Expect.near(plan.direct, 5000.0 * METER)
    Expect.near(plan.entry_leg, 100.0 * METER)
    Expect.near(plan.exit_leg, 100.0 * METER)
    Expect.near(plan.saved, 4800.0 * METER)
end

function Tests.the_exit_must_be_unlocked_but_the_entry_does_not_have_to_be()
    local plan = Route.plan(network({ "Middle" }), HERE, FAR, true)
    Expect.equal(plan.kind, "teleport")
    Expect.equal(plan.entry.name, "Start Statue")
    Expect.equal(plan.exit.name, "Middle Statue")
    Expect.near(plan.saved, (5000.0 - 100.0 - 3000.0) * METER)
end

function Tests.without_an_unlocked_statue_the_trip_is_direct()
    local plan = Route.plan(network({}), HERE, FAR, true)
    Expect.equal(plan.kind, "direct")
    Expect.equal(plan.reason, "none_unlocked")
    Expect.near(plan.direct, 5000.0 * METER)
end

function Tests.an_unreadable_list_or_a_disabled_option_keeps_the_trip_direct()
    Expect.equal(Route.plan(network(nil), HERE, FAR, true).reason, "unknown")
    Expect.equal(Route.plan(nil, HERE, FAR, true).reason, "unknown")
    local off = Route.plan(network({ "Goal" }), HERE, FAR, false)
    Expect.equal(off.kind, "direct")
    Expect.equal(off.reason, "off")
end

function Tests.short_trips_and_small_savings_are_walked()
    local near = { x = 350.0 * METER, y = 0.0 }
    local short = Route.plan(network({ "Start", "Middle", "Goal" }), HERE, near, true)
    Expect.equal(short.kind, "direct")
    Expect.equal(short.reason, "walking_is_shorter")

    local beside = { x = 2100.0 * METER, y = 0.0 }
    local from = { x = 1900.0 * METER, y = 0.0 }
    local same = Route.plan(network({ "Middle" }), from, beside, true)
    Expect.equal(same.kind, "direct")
    Expect.equal(same.reason, "walking_is_shorter")

    local detour = { x = 0.0, y = 1300.0 * METER }
    local sideways = Route.plan(network({ "Start", "Middle", "Goal" }), HERE, detour, true)
    Expect.equal(sideways.kind, "direct")
end

local function pair(entry_at, exit_at)
    local teleports = Teleports.new({
        points = {
            { id = "Entry", name = "Entry", map = "palpagos", x = entry_at * METER, y = 0.0, z = 0.0 },
            { id = "Exit", name = "Exit", map = "palpagos", x = exit_at * METER, y = 0.0, z = 0.0 },
        },
    })
    teleports:update({ Exit = true })
    return teleports
end

function Tests.a_detour_must_save_three_hundred_meters_and_a_quarter_of_the_walk()
    local small = Route.plan(pair(100.0, 360.0), HERE, { x = 380.0 * METER, y = 0.0 }, true)
    Expect.equal(small.kind, "direct")
    Expect.equal(small.reason, "walking_is_shorter")

    local enough = Route.plan(pair(100.0, 680.0), HERE, { x = 700.0 * METER, y = 0.0 }, true)
    Expect.equal(enough.kind, "teleport")
    Expect.near(enough.saved, 580.0 * METER)

    local long_walk_to_statue = Route.plan(pair(-1700.0, 2500.0), HERE, { x = 4000.0 * METER, y = 0.0 }, true)
    Expect.equal(long_walk_to_statue.kind, "direct")
    Expect.equal(long_walk_to_statue.reason, "walking_is_shorter")

    local worth_it = Route.plan(pair(-500.0, 3500.0), HERE, { x = 4000.0 * METER, y = 0.0 }, true)
    Expect.equal(worth_it.kind, "teleport")
    Expect.near(worth_it.saved, 3000.0 * METER)
end

function Tests.a_base_works_as_the_way_out_even_with_no_statue_unlocked()
    local teleports = network(nil)
    teleports:set_bases({ { name = "Camp", x = 4800.0 * METER, y = 0.0, z = 0.0 } })
    local plan = Route.plan(teleports, HERE, FAR, true)
    Expect.equal(plan.kind, "teleport")
    Expect.equal(plan.entry.name, "Start Statue")
    Expect.equal(plan.exit.name, "Camp")
    Expect.near(plan.walk, 300.0 * METER)

    local from_base = network({ "Goal" })
    from_base:set_bases({ { name = "Home", x = 20.0 * METER, y = 0.0, z = 0.0 } })
    Expect.equal(Route.plan(from_base, HERE, FAR, true).entry.name, "Home")
end

function Tests.world_rules_are_respected()
    local teleports = network({ "Goal" })
    teleports:set_bases({ { name = "Camp", x = 4000.0 * METER, y = 0.0, z = 0.0 }, { name = "Home", x = 50.0 * METER, y = 0.0, z = 0.0 } })
    teleports:set_rules({ enabled = true, only_bases = true })
    local plan = Route.plan(teleports, HERE, FAR, true)
    Expect.equal(plan.entry.name, "Home")
    Expect.equal(plan.exit.name, "Camp")

    teleports:set_rules({ enabled = false })
    local off = Route.plan(teleports, HERE, FAR, true)
    Expect.equal(off.kind, "direct")
    Expect.equal(off.reason, "disabled_in_world")
end

function Tests.the_effort_of_each_leg_decides_not_the_straight_distance()
    local teleports = Teleports.new({
        points = {
            { id = "Near", name = "Near Statue", map = "palpagos", x = 100.0 * METER, y = 0.0, z = 0.0 },
            { id = "Easy", name = "Easy Statue", map = "palpagos", x = 0.0, y = 400.0 * METER, z = 0.0 },
            { id = "Goal", name = "Goal Statue", map = "palpagos", x = 4900.0 * METER, y = 0.0, z = 0.0 },
        },
    })
    teleports:update({ Goal = true })
    local calls = 0
    local function swampy(from, to)
        calls = calls + 1
        local dx, dy = to.x - from.x, to.y - from.y
        local length = math.sqrt(dx * dx + dy * dy)
        local hard = (to.name == "Near Statue" or from.name == "Near Statue") and 10.0 or 1.0
        return length * hard, length
    end
    local plan = Route.plan(teleports, HERE, FAR, true, swampy)
    Expect.equal(plan.kind, "teleport")
    Expect.equal(plan.entry.name, "Easy Statue")
    Expect.near(plan.entry_leg, 400.0 * METER)
    Expect.near(plan.direct, 5000.0 * METER)
    Expect.near(plan.direct_effort, 5000.0 * METER)
    Expect.near(plan.saved, (5000.0 - 400.0 - 100.0) * METER)
    Expect.truthy(calls <= 7, "measured too many legs: " .. calls)

    local costly = Route.plan(teleports, HERE, FAR, true, function(from, to)
        local dx, dy = to.x - from.x, to.y - from.y
        local length = math.sqrt(dx * dx + dy * dy)
        return (from == HERE and to == FAR) and length or length * 50.0, length
    end)
    Expect.equal(costly.kind, "direct")
    Expect.equal(costly.reason, "walking_is_shorter")
end

function Tests.the_second_nearest_statue_is_used_when_the_nearest_is_also_the_exit()
    local teleports = Teleports.new({
        points = {
            { id = "Hub", name = "Hub", map = "palpagos", x = 2500.0 * METER, y = 0.0, z = 0.0 },
            { id = "Start", name = "Start Statue", map = "palpagos", x = 100.0 * METER, y = 0.0, z = 0.0 },
            { id = "Goal", name = "Goal Statue", map = "palpagos", x = 4900.0 * METER, y = 0.0, z = 0.0 },
        },
    })
    teleports:update({ Hub = true })
    local plan = Route.plan(teleports, { x = 2400.0 * METER, y = 0.0 }, { x = 2700.0 * METER, y = 0.0 }, true)
    Expect.equal(plan.kind, "direct")
    local far = Route.plan(teleports, HERE, { x = 2600.0 * METER, y = 0.0 }, true)
    Expect.equal(far.kind, "teleport")
    Expect.equal(far.entry.name, "Start Statue")
    Expect.equal(far.exit.name, "Hub")
end

function Tests.a_statue_can_be_the_destination_itself()
    local teleports = network({ "Goal" })
    local goal = teleports:find("Goal")
    local plan = Route.plan(teleports, HERE, goal, true)
    Expect.equal(plan.kind, "teleport")
    Expect.equal(plan.exit, goal)
    Expect.near(plan.exit_leg, 0.0)
end

return Tests
