local Expect = require("expect")
local FakeAlerts = require("fake_alerts")
local FakeDungeons = require("fake_dungeons")
local FakeGame = require("fake_game")
local Geometry = require("encosted.domain.geometry")

-- What keeps the mod from stopping the game: no search over every object as a matter of
-- routine, long reads spread over frames, nothing looked up or loaded while the HUD draws.
local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local NEUTRAL, GRASS = 1, 4

local function fresh_chores()
    package.loaded["encosted.game.chores"] = nil
    local Chores = require("encosted.game.chores")
    package.loaded["encosted.game.chores"] = nil
    return Chores
end

local function logged(world, fragment)
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then
            return true
        end
    end
    return false
end

local function searches(world)
    local total = 0
    for _, count in pairs(world.searches) do
        total = total + count
    end
    return total
end

function Tests.a_chore_runs_a_little_each_frame_within_the_budget()
    local Chores = fresh_chores()
    local clock = 0.0
    Chores.use_clock(function() return clock end)
    local done = 0
    Chores.frame()
    Chores.start("count", function()
        clock = clock + 0.0001
        done = done + 1
        return done >= 100
    end)
    Expect.truthy(done >= 1 and done <= 10, "did " .. done .. " steps in the first frame")
    Expect.truthy(Chores.busy("count"))
    local frames = 1
    while Chores.busy("count") and frames < 100 do
        local before = done
        Chores.frame()
        frames = frames + 1
        Expect.truthy(done - before <= 10, "did " .. (done - before) .. " steps in one frame")
    end
    Expect.equal(done, 100)
    Expect.truthy(frames >= 10, "finished in " .. frames .. " frames")
    Expect.falsy(Chores.busy("count"))
    Chores.use_clock(nil)
end

function Tests.a_quick_chore_finishes_where_it_starts_and_a_running_one_is_not_started_twice()
    local Chores = fresh_chores()
    local clock = 0.0
    Chores.use_clock(function() return clock end)
    Chores.frame()
    local ran = 0
    Expect.truthy(Chores.start("quick", function()
        ran = ran + 1
        return true
    end))
    Expect.equal(ran, 1)
    Expect.falsy(Chores.busy("quick"))
    local steps = 0
    Chores.start("slow", function()
        clock = clock + 1.0
        steps = steps + 1
        return steps >= 2
    end)
    Expect.equal(steps, 1)
    Expect.truthy(Chores.busy("slow"))
    Expect.falsy(Chores.start("slow", function() return true end))
    Chores.frame()
    Expect.equal(steps, 2)
    Expect.falsy(Chores.busy("slow"))
    Chores.use_clock(nil)
end

function Tests.chores_share_the_budget_and_a_broken_one_does_not_stop_the_others()
    local Chores = fresh_chores()
    local Journal = require("encosted.game.journal")
    Journal.drain()
    local clock = 0.0
    Chores.use_clock(function() return clock end)
    Chores.frame()
    local first, second = 0, false
    Chores.start("first", function()
        clock = clock + 1.0
        first = first + 1
        if first >= 2 then
            error("boom")
        end
        return false
    end)
    Chores.start("second", function()
        second = true
        return true
    end)
    Expect.falsy(second, "the second chore ran in a frame that was already over budget")
    Chores.frame()
    Chores.frame()
    Expect.truthy(second)
    Expect.falsy(Chores.busy("first"))
    local notes = table.concat(Journal.drain() or {}, "\n")
    Expect.contains(notes, "first failed")
    Chores.use_clock(nil)
end

local function boot(options, settings)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = { [SETTINGS_FILE] = settings or "" }
    local world = FakeGame.install(options)
    FakeAlerts.install(world, options)
    FakeDungeons.install(world, options)
    FakeGame.load_mod(TEST_ROOT)
    return world
end

local function busy_world()
    return {
        party = { { id = "SheepBall", level = 12, elements = { NEUTRAL }, summoned = true } },
        wild = {
            { id = "BOSS_GrassMammoth", level = 38, elements = { GRASS }, ahead = 12.0 },
            { id = "SheepBall", level = 3, elements = { NEUTRAL }, ahead = 30.0, side = 4.0 },
            { id = "SheepBall", level = 4, elements = { NEUTRAL }, ahead = 80.0, side = -9.0 },
        },
        locations = true,
        unlocked = { "FT_A" },
        bases = { { name = "Farm", x = 1000.0, y = 2000.0 } },
        camps = { { name = "Farm", workers = { { id = "SheepBall" } } } },
        incubators = {},
        player_level = 25,
        dungeons = {
            { name = "Hillside Cavern", level = 24, north = 60.0 },
            { name = "Mossy Hollow", level = 20, north = 40.0 },
        },
    }
end

function Tests.a_minute_of_play_with_everything_on_searches_for_nothing_once_it_is_running()
    local world = boot(busy_world())
    world.run(5)
    world.build_incubator({ camp = 1, ready = {} })
    world.run(15)
    local before, controllers = searches(world), world.controller_searches
    local walks, listings = world.location_walks, world.listings.game
    world.run(60)
    Expect.equal(searches(world) - before, 0, "objects were searched for by class")
    Expect.equal(world.controller_searches - controllers, 0, "the player controller was searched for")
    Expect.truthy(world.location_walks - walks <= 6, "walked the map locations " .. (world.location_walks - walks) .. " times in a minute")
    Expect.truthy(world.listings.game - listings <= 62, "listed the Pals around " .. (world.listings.game - listings) .. " times in a minute")
    Expect.equal(world.loads_while_drawing, 0)
    Expect.equal(world.lookups_while_drawing, 0)
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "failed"))
end

function Tests.the_battle_card_the_alerts_and_the_hunt_share_one_list_of_the_pals_around()
    local world = boot(busy_world())
    world.run(2)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    world.press("F9")
    world.run(1)
    local before = world.listings.game
    world.run(10)
    local listed = world.listings.game - before
    Expect.truthy(listed >= 8 and listed <= 11, "listed the Pals around " .. listed .. " times in 10 s")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.an_incubator_built_while_playing_is_announced_and_never_searched_for()
    local world = boot({ camps = { { name = "Farm" } }, incubators = {} }, "battle.card=false\n")
    world.run(1)
    Expect.truthy(logged(world, "alerts: new incubators are announced by the game"))
    local incubator = world.build_incubator({ camp = 1, ready = {} })
    world.run(12)
    local before = searches(world)
    incubator.ready = { "Kitsunebi" }
    local shown = world.run(15, function() return world.shows("EGG READY") end)
    Expect.truthy(shown, "the egg notice never showed")
    Expect.truthy(world.shows("Foxparks"))
    world.run(700)
    Expect.equal(searches(world) - before, 0, "incubators were searched for")
    Expect.equal(world.incubator_calls, nil, "a function was called on an incubator")
end

function Tests.incubators_the_game_never_announces_are_still_found_by_a_search_once_a_minute()
    local world = boot({
        announcements = false,
        camps = { { name = "Farm" } },
        incubators = { { camp = 1, ready = { "Kitsunebi" } } },
    }, "battle.card=false\n")
    local shown = world.run(12, function() return world.shows("EGG READY") end)
    Expect.truthy(shown, "the egg notice never showed")
    Expect.truthy(logged(world, "alerts: new incubators cannot be watched, searching for them instead"))
    local before = world.searches.PalMapObjectHatchingEggModel
    world.run(185)
    local again = world.searches.PalMapObjectHatchingEggModel - before
    Expect.truthy(again >= 1 and again <= 2, "searched " .. again .. " times in three minutes")
end

function Tests.a_statue_unlocked_while_playing_is_known_within_seconds()
    local points = require("encosted.data.fast_travel").points
    local first, second = points[1].id, points[2].id
    local locked = { second }
    local world = boot({ locations = true, unlocked = { first }, locked = locked }, "battle.card=false\n")
    world.run(1)
    Expect.truthy(logged(world, "travel: fast travel list readable"))
    local Travel = require("encosted.game.travel")
    local known = Travel.sample(world.time, true).states
    Expect.equal(known[first], true)
    Expect.equal(known[second], false)
    local walks = world.location_walks
    world.unlocked[#world.unlocked + 1] = second
    table.remove(locked, 1)
    world.run(16)
    Expect.equal(Travel.sample(world.time, true).states[second], true)
    Expect.truthy(world.location_walks - walks <= 1, "walked the map locations " .. (world.location_walks - walks) .. " times in 16 s")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_map_locations_are_walked_in_the_background_not_every_few_seconds()
    local world = boot({ locations = true, unlocked = { "FT_A" }, bases = { { name = "Farm", x = 1000.0, y = 2000.0 } } }, "battle.card=false\n")
    -- One survey walks the list twice when there is a base: once for the kinds, and once
    -- more at the end, to read the bases only from locations still listed.
    world.frame()
    Expect.equal(world.location_walks, 2)
    Expect.truthy(logged(world, "travel: bases readable"))
    world.run(29)
    Expect.equal(world.location_walks, 2)
    world.run(3)
    Expect.equal(world.location_walks, 4)
    world.press("INS")
    world.run(13)
    Expect.truthy(world.location_walks >= 8, "the list is read more often while the menu is open")
end

function Tests.a_new_base_becomes_a_destination_without_reloading()
    local world = boot({ locations = true, unlocked = { "FT_A" }, bases = { { name = "Farm", x = 1000.0, y = 2000.0 } } }, "battle.card=false\n")
    world.run(1)
    world.bases[#world.bases + 1] = { name = "Quarry", x = 5000.0, y = 9000.0 }
    world.run(31)
    world.press("INS")
    world.press("LEFT_ARROW")
    world.frame()
    Expect.falsy(logged(world, "frame error"))
    Expect.equal(world.location_walks, 4)
end

function Tests.many_dungeons_are_learned_a_few_at_a_time()
    local list = {}
    for index = 1, 30 do
        list[index] = { name = "Cave " .. index, level = 10 + index % 20, north = 20.0 + index * 5.0 }
    end
    local world = boot({ player_level = 40, dungeons = list }, "pilot.category=dungeon\npilot.terrain=false\npilot.fast_travel=false\nbattle.card=false\n")
    local previous = 0
    for _ = 1, 240 do
        world.frame()
        local read = world.dungeon_name_reads - previous
        previous = world.dungeon_name_reads
        Expect.truthy(read <= 6, "read " .. read .. " dungeons in full in one frame")
    end
    Expect.equal(world.dungeon_name_reads, 30)
    world.run(20)
    Expect.equal(world.dungeon_name_reads, 30)
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("30 of 30 for you"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_menu_opens_at_once_and_shows_the_route_when_it_is_worked_out()
    local Session = require("encosted.application.session")
    local Settings = require("encosted.application.settings")
    local Catalog = require("encosted.domain.catalog")
    local Autopilot = require("encosted.domain.autopilot")
    local Terrain = require("encosted.domain.terrain")
    local rows = {}
    for row = 1, 120 do
        rows[row] = string.rep("5", 120)
    end
    local x, y = Geometry.map_to_world(-300.0, -700.0)
    local far_x, far_y = Geometry.map_to_world(300.0, -300.0)
    local low_x, low_y = math.min(x, far_x) - 10000.0, math.min(y, far_y) - 10000.0
    local side = math.max(math.abs(far_x - x), math.abs(far_y - y)) + 20000.0
    local data = { size = 120, min_x = low_x, max_x = low_x + side, min_y = low_y, max_y = low_y + side, height_step = 100.0, rows = rows }
    local function session_with(route_cells)
        return Session.new({
            settings = Settings.new({}),
            catalog = Catalog.new({
                categories = { pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" } },
                destinations = { { id = "far", name = "Far", category = "pal_merchant", map_x = 300.0, map_y = -300.0, verified = true } },
            }),
            autopilot = Autopilot.new(),
            terrain = Terrain.new(data),
            route_cells = route_cells,
        })
    end
    local function route(menu)
        for _, item in ipairs(menu.items) do
            if item.label == "Route" then
                return item.value_text
            end
        end
    end
    local sample = { x = x, y = y, z = 0.0, yaw = 0.0, now = 1.0 }

    local at_once = session_with(nil)
    at_once:frame(sample, 1.0)
    at_once:handle("menu")
    local expected = route(at_once:frame(sample, 1.1).menu)
    Expect.truthy(expected ~= "Working out the route")

    local session = session_with(20)
    session:frame(sample, 1.0)
    session:handle("menu")
    Expect.equal(route(session:frame(sample, 1.1).menu), "Working out the route")
    local frames, shown = 1, nil
    repeat
        frames = frames + 1
        shown = route(session:frame(sample, 1.0 + frames * 0.1).menu)
    until shown ~= "Working out the route" or frames > 2000
    Expect.equal(shown, expected)
    Expect.truthy(frames > 3, "the route was worked out in " .. frames .. " frames")
    Expect.equal(session:plan(sample, session:destination()).direct, at_once:plan(sample, at_once:destination()).direct)
end

function Tests.a_search_carried_on_in_pieces_finds_the_same_path()
    local Terrain = require("encosted.domain.terrain")
    local rows = {}
    for row = 1, 60 do
        local line = {}
        for column = 1, 60 do
            local wall = column == 30 and row > 5
            line[column] = wall and "." or string.char(48 + (row * 7 + column * 3) % 9)
        end
        rows[row] = table.concat(line)
    end
    local terrain = Terrain.new({ size = 60, min_x = 0.0, max_x = 60000.0, min_y = 0.0, max_y = 60000.0, height_step = 150.0, rows = rows })
    local from, to = { x = 2500.0, y = 2500.0 }, { x = 4500.0, y = 57500.0 }
    local whole = terrain:path(from, to, false)
    local step = terrain:path_in_steps(from, to, 7)
    local calls, done, path = 0, false, nil
    repeat
        calls = calls + 1
        done, path = step()
    until done or calls > 100000
    Expect.truthy(done)
    Expect.truthy(calls > 10, "the search finished in " .. calls .. " calls")
    Expect.equal(path.effort, whole.effort)
    Expect.equal(path.length, whole.length)
    local outside = terrain:path_in_steps({ x = -5.0, y = 0.0 }, to, 7)
    local finished, nothing = outside()
    Expect.truthy(finished)
    Expect.equal(nothing, nil)
end

return Tests
