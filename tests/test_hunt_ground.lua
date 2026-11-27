local Expect = require("expect")
local FakeGame = require("fake_game")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Terrain = require("encosted.domain.terrain")
local Hunting = require("encosted.application.hunting")
local Settings = require("encosted.application.settings")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local CAPTURE_ON = "hunt.capture=true\n"
local NEUTRAL, FIRE = 1, 2
local METER = 100.0

local function here(time, extra)
    local sample = { now = time, x = 0.0, y = 0.0, z = 0.0, yaw = 0.0, mounted = false }
    for name, value in pairs(extra or {}) do
        sample[name] = value
    end
    return sample
end

local function prey(key, x, y, extra)
    local entry = { key = key, id = "SheepBall", level = 3, x = x, y = y, z = 0.0, hp = 1.0 }
    for name, value in pairs(extra or {}) do
        entry[name] = value
    end
    return entry
end

local function build(values, terrain)
    local notices = {}
    local hunting = Hunting.new({
        settings = Settings.new(values),
        paldex = Paldex.new({ names = { SheepBall = "Lamball" } }),
        terrain = terrain,
        notify = function(text) notices[#notices + 1] = text end,
    })
    return hunting, notices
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

function Tests.the_hunt_tells_the_game_which_paths_and_probes_it_wants()
    local hunting = build()
    hunting:toggle(here(1.0))
    Expect.equal(hunting:request().routes, nil)
    Expect.equal(hunting:request().feel, nil)
    local field = { prey = { prey(5, 2000.0, 0.0), prey(6, 0.0, 2500.0) }, partner = { level = 10 }, health = 1.0, routes = {} }
    hunting:frame(here(1.1), 1.1, field)
    local asked = hunting:request().routes
    table.sort(asked)
    Expect.equal(table.concat(asked, " "), "5 6")
    Expect.equal(hunting:request().feel, nil)

    field.routes[5] = path(1.2, { { 0.0, 0.0 }, { 2000.0, 0.0 } })
    field.routes[6] = path(1.2, { { 0.0, 0.0 }, { 0.0, 2500.0 } })
    hunting:frame(here(1.3), 1.3, field)
    Expect.equal(hunting:request().routes, nil)
    Expect.equal(#hunting:request().feel, 7)

    hunting:stop()
    Expect.equal(hunting:request(), nil)
end

function Tests.the_card_says_when_it_is_going_around_or_leaving_water()
    local hunting = build()
    hunting:toggle(here(1.0))
    local field = { prey = { prey(5, 600.0, 0.0) }, partner = { level = 10 }, health = 1.0, routes = {}, swimming = false }
    hunting:frame(here(1.1), 1.1, field)
    field.routes[5] = path(1.2, { { 0.0, 0.0 }, { 0.0, 1200.0 }, { 600.0, 1200.0 }, { 600.0, 0.0 } })
    local command, _, card = hunting:frame(here(1.3), 1.3, field)
    Expect.equal(card.heading, "AUTO HUNT - GOING AROUND")
    Expect.equal(card.detail, "30 m   Health 100%")
    Expect.truthy(command.forward >= 0.0)

    field.swimming = true
    command, _, card = hunting:frame(here(1.4), 1.4, field)
    Expect.equal(card.heading, "AUTO HUNT - LEAVING THE WATER")
    Expect.truthy(command)
end

function Tests.a_straight_path_keeps_the_plain_heading()
    local hunting = build()
    hunting:toggle(here(1.0))
    local field = { prey = { prey(5, 2000.0, 0.0) }, partner = { level = 10 }, health = 1.0, routes = {} }
    hunting:frame(here(1.1), 1.1, field)
    field.routes[5] = path(1.2, { { 0.0, 0.0 }, { 2000.0, 0.0 } })
    local _, _, card = hunting:frame(here(1.3), 1.3, field)
    Expect.equal(card.heading, "AUTO HUNT - CLOSING IN")
    Expect.equal(card.detail, "20 m   Health 100%")
end

function Tests.no_sphere_is_thrown_at_a_target_behind_a_wall()
    local hunting = build({ ["hunt.capture"] = true })
    hunting:toggle(here(1.0))
    local weak = prey(5, 600.0, 0.0, { hp = 0.2 })
    local field = { prey = { weak }, partner = { level = 10 }, health = 1.0, routes = {}, spheres = 5 }
    hunting:frame(here(1.1), 1.1, field)
    field.routes[5] = path(1.2, { { 0.0, 0.0 }, { 0.0, 1200.0 }, { 600.0, 1200.0 }, { 600.0, 0.0 } })
    for tick = 3, 12 do
        local _, actions = hunting:frame(here(1.0 + tick * 0.1), 1.0 + tick * 0.1, field)
        Expect.equal(actions and actions.throw, nil)
    end
    field.routes[5] = path(2.3, { { 0.0, 0.0 }, { 600.0, 0.0 } })
    local _, actions = hunting:frame(here(2.4), 2.4, field)
    Expect.equal(actions.throw, "press")
end

function Tests.being_stuck_in_deep_water_stops_the_hunt_with_a_notice()
    local hunting, notices = build()
    hunting:toggle(here(1.0))
    local field = { prey = { prey(5, 2000.0, 0.0) }, partner = { level = 10 }, health = 1.0, swimming = true }
    hunting:frame(here(1.1), 1.1, field)
    hunting:frame(here(13.0), 13.0, field)
    local _, actions = hunting:frame(here(13.3), 13.3, field)
    Expect.equal(notices[#notices], "Auto hunt stopped: you are in deep water")
    Expect.equal(actions.stand_down, true)
    Expect.equal(hunting:active(), false)
end

local function coast()
    local rows = {}
    for row = 1, 4 do
        rows[row] = row <= 2 and "...." or "0000"
    end
    rows[4] = "0009"
    return Terrain.new({ min_x = -2000.0, max_x = 2000.0, min_y = -2000.0, max_y = 2000.0, size = 4, height_step = 1000.0, rows = rows })
end

function Tests.the_terrain_grid_makes_it_prefer_the_pal_on_easy_ground()
    local terrain = coast()
    Expect.equal(terrain:kind(1500.0, -500.0), "water")
    Expect.equal(terrain:kind(-500.0, -500.0), "land")
    local hunting = build({ ["hunt.range"] = 100 }, terrain)
    hunting:toggle(here(1.0, { x = -500.0, y = -500.0 }))
    local at_sea, on_land = prey(5, 800.0, -500.0), prey(6, -500.0, 1300.0)
    local field = { prey = { at_sea, on_land }, partner = { level = 10 }, health = 1.0 }
    local _, actions, card = hunting:frame(here(1.1, { x = -500.0, y = -500.0 }), 1.1, field)
    Expect.equal(actions.order, 6)
    Expect.equal(card.name, "Lamball Lv 3")

    local flat = build({ ["hunt.range"] = 100 })
    flat:toggle(here(1.0, { x = -500.0, y = -500.0 }))
    _, actions = flat:frame(here(1.1, { x = -500.0, y = -500.0 }), 1.1, field)
    Expect.equal(actions.order, 5)
end

function Tests.a_steep_climb_on_the_grid_also_counts_against_a_target()
    local terrain = coast()
    local hunting = build({ ["hunt.range"] = 100 }, terrain)
    hunting:toggle(here(1.0, { x = -500.0, y = 500.0 }))
    local up_the_cliff, level_ground = prey(5, -1500.0, 1500.0), prey(6, -500.0, -1200.0)
    local field = { prey = { up_the_cliff, level_ground }, partner = { level = 10 }, health = 1.0 }
    local _, actions = hunting:frame(here(1.1, { x = -500.0, y = 500.0 }), 1.1, field)
    Expect.equal(actions.order, 6)
end

local function boot(options)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    local world = FakeGame.install(options)
    FakeGame.load_mod(TEST_ROOT)
    world.home_x, world.home_y = world.x, world.y
    return world
end

local function logged(world, fragment)
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then
            return true
        end
    end
    return false
end

local function partner()
    return { { id = "Kitsunebi", level = 10, elements = { FIRE }, skills = { 12 }, summoned = true } }
end

local function lamball(extra)
    local spec = { id = "SheepBall", level = 3, elements = { NEUTRAL }, ahead = 16.0, sturdy = true }
    for name, value in pairs(extra or {}) do
        spec[name] = value
    end
    return spec
end

local function cattiva(extra)
    extra.id = "PinkCat"
    return lamball(extra)
end

local function hunt(world, seconds, done)
    world.frame()
    world.press("F9")
    local seen = {}
    local finished = world.run(seconds, function()
        for _, heading in ipairs({ "GOING AROUND", "LEAVING THE WATER", "PARTNER FIGHTING", "SEARCHING" }) do
            if world.shows("AUTO HUNT - " .. heading) then
                seen[heading] = true
            end
        end
        return done()
    end)
    return finished, seen
end

local function fighting(world, index)
    return function()
        return world.shows("AUTO HUNT - PARTNER FIGHTING") and world.ordered == world.wild[index]
    end
end

local function offset(world)
    return (world.x - world.home_x) / METER, (world.y - world.home_y) / METER
end

function Tests.walks_around_a_wall_using_the_games_own_navigation()
    local world = boot({ party = partner(), wild = { lamball() }, walls = { { 8, -6, 9, 6 } } })
    local arrived, seen = hunt(world, 8, fighting(world, 1))
    Expect.truthy(arrived, "never got around the wall")
    Expect.equal(world.bumps, 0)
    Expect.truthy(seen["GOING AROUND"], "the card never said it was going around")
    local ahead, side = offset(world)
    Expect.truthy(ahead > 9.0 and math.abs(side) > 3.0, string.format("ended at %.1f, %.1f", ahead, side))
    Expect.truthy(logged(world, "hunt: game navigation readable, walking around obstacles"))
    world.run(10)
    Expect.truthy(world.paths <= 12, "asked for " .. world.paths .. " paths")
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))
end

function Tests.feels_its_way_around_a_wall_when_the_game_gives_no_path()
    local world = boot({ party = partner(), wild = { lamball() }, walls = { { 8, -6, 9, 6 } }, navigation = false })
    local arrived, seen = hunt(world, 12, fighting(world, 1))
    Expect.truthy(arrived, "never got around the wall")
    Expect.truthy(world.bumps <= 5, "bumped " .. world.bumps .. " times")
    Expect.truthy(seen["GOING AROUND"])
    Expect.equal(world.paths, 0)
    Expect.truthy(logged(world, "hunt: game navigation not found, walking straight at targets"))
    Expect.truthy(logged(world, "hunt: ground probes readable, watching for ledges"))
end

function Tests.with_no_senses_at_all_it_still_sidesteps_a_rock()
    local world = boot({
        party = partner(), wild = { lamball() }, walls = { { 8, -1.5, 9.5, 1.5 } },
        navigation = false, floor_probe = false, water_sense = false,
    })
    local arrived, seen = hunt(world, 12, fighting(world, 1))
    Expect.truthy(arrived, "never got around the rock")
    Expect.truthy(world.bumps > 0)
    Expect.truthy(seen["GOING AROUND"])
    Expect.truthy(world.jumps >= 1)
    Expect.truthy(logged(world, "hunt: ground probes not readable, ledges are not watched"))
    Expect.truthy(logged(world, "hunt: water state not readable"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.gives_up_on_a_pal_behind_a_wall_it_cannot_get_around()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 20.0 }), cattiva({ ahead = -25.0 }) },
        walls = { { 8, -40, 9, 40 } },
        navigation = false, floor_probe = false,
    })
    local arrived = hunt(world, 30, fighting(world, 2))
    Expect.truthy(arrived, "never moved on to the other Pal")
    local ahead = offset(world)
    Expect.truthy(ahead < -10.0, "ended at " .. ahead)
end

function Tests.walks_around_water_when_the_game_knows_the_way()
    local world = boot({ party = partner(), wild = { lamball({ ahead = 20.0 }) }, ponds = { { 7, -5, 13, 5 } } })
    local arrived, seen = hunt(world, 10, fighting(world, 1))
    Expect.truthy(arrived, "never got around the water")
    Expect.equal(world.swum, 0.0)
    Expect.truthy(seen["GOING AROUND"])
    Expect.falsy(seen["LEAVING THE WATER"])
end

function Tests.backs_out_of_water_it_walked_into_and_hunts_something_else()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 20.0 }), cattiva({ ahead = -25.0, side = 4.0 }) },
        ponds = { { 7, -5, 13, 5 } },
        navigation = false,
    })
    local arrived, seen = hunt(world, 15, fighting(world, 2))
    Expect.truthy(arrived, "never moved on to the Pal on dry land")
    Expect.truthy(seen["LEAVING THE WATER"])
    Expect.truthy(world.swum > 0.0 and world.swum < 1.5, "spent " .. world.swum .. " s in the water")
    Expect.truthy(logged(world, "hunt: water state readable"))
    local before = world.swum
    world.run(5)
    Expect.equal(world.swum, before)
    Expect.truthy(world.shows("AUTO HUNT"))
end

function Tests.never_walks_off_a_ledge_and_moves_on()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 20.0 }), cattiva({ ahead = -25.0 }) },
        pits = { { 7, -60, 10, 60 } },
        navigation = false,
    })
    local arrived, seen = hunt(world, 30, function()
        return world.fell or fighting(world, 2)()
    end)
    Expect.equal(world.fell, false)
    Expect.truthy(arrived, "never moved on to the other Pal")
    Expect.truthy(seen["GOING AROUND"])
    Expect.equal(world.jumps, 0)
end

function Tests.goes_around_a_hole_in_the_ground()
    local world = boot({ party = partner(), wild = { lamball({ ahead = 20.0 }) }, pits = { { 7, -2, 10, 2 } }, navigation = false })
    local arrived = hunt(world, 10, function()
        return world.fell or fighting(world, 1)()
    end)
    Expect.equal(world.fell, false)
    Expect.truthy(arrived, "never got around the hole")
end

function Tests.a_pal_on_an_island_is_not_chased()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 14.0 }), cattiva({ ahead = -15.0, side = 5.0 }) },
        ponds = { { 9, -5, 19, 5 } },
    })
    local first
    local arrived = hunt(world, 10, function()
        first = first or world.ordered
        return fighting(world, 2)()
    end)
    Expect.truthy(arrived, "never went for the Pal it can reach")
    Expect.equal(first, world.wild[2])
    Expect.equal(world.swum, 0.0)
    Expect.truthy(world.paths >= 2)
end

function Tests.picks_the_pal_with_the_shorter_walk_not_the_nearer_one()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 12.0 }), cattiva({ ahead = -4.0, side = 17.0 }) },
        walls = { { 8, -14, 9, 14 } },
    })
    local first
    local arrived = hunt(world, 10, function()
        first = first or world.ordered
        return fighting(world, 2)()
    end)
    Expect.truthy(arrived, "never reached the Pal in the open")
    Expect.equal(first, world.wild[2])
    Expect.equal(world.bumps, 0)
end

function Tests.navigation_that_returns_nothing_is_dropped_after_a_few_tries()
    local world = boot({ party = partner(), wild = { lamball() }, navigation = "empty" })
    local arrived = hunt(world, 8, fighting(world, 1))
    Expect.truthy(arrived, "never walked straight to the Pal")
    world.run(10)
    Expect.truthy(world.paths <= 3, "asked for " .. world.paths .. " paths")
    Expect.truthy(logged(world, "hunt: game navigation gives no paths here, walking straight at targets"))
end

function Tests.ground_probes_that_make_no_sense_are_ignored()
    local world = boot({ party = partner(), wild = { lamball({ ahead = 30.0 }) }, navigation = false, floor_probe = "garbage" })
    local arrived, seen = hunt(world, 8, fighting(world, 1))
    Expect.truthy(arrived, "never walked straight to the Pal")
    Expect.falsy(seen["GOING AROUND"])
    Expect.truthy(logged(world, "hunt: ground probes not readable, ledges are not watched"))
end

function Tests.the_sphere_is_thrown_only_once_the_wall_is_out_of_the_way()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 7.0, hp = 0.2 }) },
        walls = { { 4, -10, 5, 10 } },
        spheres = { PalSphere = 3 },
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    local thrown = hunt(world, 15, function() return world.presses >= 1 end)
    Expect.truthy(thrown, "never threw a sphere")
    local ahead = offset(world)
    Expect.truthy(ahead > 4.5, "threw from the wrong side of the wall, at " .. ahead)
    Expect.equal(world.bumps, 0)
end

return Tests
