local Expect = require("expect")
local Autopilot = require("encosted.domain.autopilot")
local Catalog = require("encosted.domain.catalog")
local Dungeons = require("encosted.domain.dungeons")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Session = require("encosted.application.session")
local Settings = require("encosted.application.settings")
local FakeGame = require("fake_game")
local FakeDungeons = require("fake_dungeons")

local Tests = {}

local METER = Geometry.WORLD_UNITS_PER_METER
local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local PINS_FILE = TEST_ROOT .. "/src/EncostedMenu/pins.txt"
local SPOTS = {
    spots = {
        { id = "cave_a", kind = "cave", region = "Forest", x = 10000.0, y = 0.0, z = 0.0 },
        { id = "cave_b", kind = "cave", x = 50000.0, y = 0.0, z = 0.0 },
        { id = "realm_FlameBuffalo", kind = "sealed_realm", boss = "FlameBuffalo", x = 0.0, y = 30000.0, z = 0.0 },
    },
}
local PALDEX = Paldex.new({ names = { FlameBuffalo = "Arsox" } })

local function dungeons()
    return Dungeons.new(SPOTS, PALDEX)
end

local function open(list, level)
    local found = {}
    for index, spec in ipairs(list) do
        found[index] = {
            id = spec.id or ("g" .. index),
            name = spec.name,
            level = spec.level,
            defeated = spec.defeated,
            fixed = spec.fixed,
            closes_at = spec.closes_at,
            x = spec.x or index * 10000.0,
            y = spec.y or 0.0,
            z = 0.0,
        }
    end
    return { open = found, level = level }
end

local function names(list)
    local result = {}
    for index, entry in ipairs(list) do
        result[index] = entry.name
    end
    return table.concat(result, ", ")
end

function Tests.only_dungeons_at_or_below_your_level_are_listed_by_default()
    local model = dungeons()
    model:observe(open({
        { name = "Hillside Cavern", level = 28 },
        { name = "Deep Hollow", level = 31 },
        { name = "Ashen Pit", level = 38 },
        { name = "Mossy Den", level = 30 },
    }, 30))
    Expect.equal(names(model:entries("mine")), "Lv 28 Hillside Cavern, Lv 30 Mossy Den")
    Expect.equal(names(model:entries("plus3")), "Lv 28 Hillside Cavern, Lv 31 Deep Hollow, Lv 30 Mossy Den")
    Expect.equal(#model:entries("plus5"), 3)
    Expect.equal(#model:entries("any"), 4)
    Expect.equal(model.player_level, 30)
end

function Tests.each_dungeon_is_marked_by_how_far_above_you_it_is()
    local model = dungeons()
    model:observe(open({ { level = 30 }, { level = 33 }, { level = 36 } }, 30))
    local listed = model:entries("any")
    Expect.equal(listed[1].category, "dungeon")
    Expect.equal(listed[1].warning, nil)
    Expect.equal(listed[1].seal, nil)
    Expect.equal(listed[2].category, "dungeon_tough")
    Expect.equal(listed[2].warning, "3 levels above you")
    Expect.equal(listed[2].seal, "!")
    Expect.equal(listed[3].category, "dungeon_hard")
    Expect.equal(listed[3].warning, "6 levels above you")
    Expect.equal(Dungeons.gap_text(1), "1 level above you")
end

function Tests.dungeons_whose_boss_is_defeated_are_left_out()
    local model = dungeons()
    model:observe(open({ { level = 20, defeated = true }, { level = 21 } }, 30))
    Expect.equal(names(model:entries("any")), "Lv 21 Dungeon")
    Expect.equal(model:summary("mine").open, 1)
end

function Tests.without_your_level_every_open_dungeon_is_listed_unmarked()
    local model = dungeons()
    model:observe(open({ { level = 10 }, { level = 60 } }, nil))
    local listed = model:entries("mine")
    Expect.equal(#listed, 2)
    Expect.equal(listed[2].category, "dungeon")
    Expect.equal(listed[2].warning, nil)
    Expect.equal(model.player_level, nil)
end

function Tests.an_unreadable_list_falls_back_to_the_known_spots()
    local model = dungeons()
    model:observe({ level = 30 })
    Expect.equal(model.readable, false)
    Expect.equal(model:summary("mine"), nil)
    local listed = model:entries("mine")
    Expect.equal(names(listed), "Forest dungeon, Dungeon, Sealed Realm (Arsox)")
    Expect.equal(listed[1].category, "dungeon_unknown")
    Expect.equal(listed[1].warning, "level unknown, may be closed now")
    Expect.equal(listed[3].warning, "level unknown")
    Expect.equal(listed[3].category_label, "Sealed Realm")
    Expect.contains(listed[3].icon, "T_FlameBuffalo_icon_normal")
    Expect.equal(#model:pins("mine"), 0)
end

function Tests.an_open_dungeon_next_to_a_sealed_realm_takes_its_boss_and_label()
    local model = dungeons()
    model:observe(open({ { level = 35, x = 1500.0, y = 31000.0 } }, 40))
    local entry = model:entries("mine")[1]
    Expect.equal(entry.name, "Lv 35 Sealed Realm (Arsox)")
    Expect.equal(entry.category_label, "Sealed Realm")
    Expect.contains(entry.icon, "T_FlameBuffalo_icon_normal")
    model:observe(open({ { level = 35, name = "Realm of Flames", fixed = true, x = 900000.0 } }, 40))
    entry = model:entries("mine")[1]
    Expect.equal(entry.name, "Lv 35 Realm of Flames")
    Expect.equal(entry.category_label, "Sealed Realm")
    Expect.equal(entry.icon, nil)
end

function Tests.ids_use_the_game_id_and_fall_back_to_the_position()
    local model = dungeons()
    model:observe({ open = {
        { id = "00000001ffffffff0000000000000007", level = 5, x = 123456.0, y = -654321.0 },
        { level = 6, x = 123456.0, y = -654321.0 },
    }, level = 10 })
    local listed = model:entries("mine")
    Expect.equal(listed[1].id, "dungeon:00000001ffffffff0000000000000007")
    Expect.equal(listed[2].id, "dungeon:1234:-6544")
    Expect.equal(model:find(listed[2].id), listed[2])
end

function Tests.closing_time_is_shown_in_minutes_and_hours()
    local model = dungeons()
    model:observe(open({ { level = 5, closes_at = 100.0 + 2 * 3600 + 5 * 60 }, { level = 5 } }, 10))
    local listed = model:entries("mine", 100.0)
    Expect.equal(listed[1].detail, "closes in 2 h 05 min")
    Expect.equal(listed[2].detail, nil)
    Expect.equal(Dungeons.closing_text(30.0), "closes in under a minute")
    Expect.equal(Dungeons.closing_text(14 * 60 + 59), "closes in 14 min")
    model:entries("mine", 100.0 + 2 * 3600)
    Expect.equal(listed[1].detail, "closes in 5 min")
end

function Tests.pins_follow_the_level_filter_and_skip_known_spots()
    local model = dungeons()
    model:observe(open({ { level = 10, x = 1000.0, y = 2000.0 }, { level = 40 } }, 20))
    local pins = model:pins("mine")
    Expect.equal(#pins, 1)
    Expect.equal(pins[1].x, 1000.0)
    Expect.equal(pins[1].y, 2000.0)
    Expect.equal(model:pins("mine"), pins)
    Expect.equal(#model:pins("any"), 2)
end

local function session_with(values)
    local session = Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new({ categories = {}, destinations = {} }),
        autopilot = Autopilot.new(),
        dungeons = dungeons(),
        version = "test",
    })
    return session
end

local function sample(x, y, time)
    return { now = time, x = x, y = y, z = 0.0, yaw = 0.0, mounted = false }
end

local function menu_text(session)
    local lines = {}
    for _, item in ipairs(session.menu:view().items) do
        lines[#lines + 1] = (item.label or "") .. "=" .. tostring(item.value_text or item.name or "")
    end
    return table.concat(lines, "\n")
end

function Tests.the_autopilot_page_lists_dungeons_at_your_level_nearest_first()
    local session = session_with({ ["pilot.category"] = "dungeon", ["pilot.terrain"] = false, ["pilot.fast_travel"] = false })
    session:observe_dungeons(open({
        { name = "Far Cave", level = 12, x = 90000.0 },
        { name = "Near Cave", level = 15, x = 20000.0 },
        { name = "Strong Cave", level = 40, x = 10000.0 },
    }, 20))
    session:frame(sample(0.0, 0.0, 1.0), 1.0)
    session:handle("menu")
    local text = menu_text(session)
    Expect.contains(text, "Show=Dungeon")
    Expect.contains(text, "Dungeon level=Up to my level")
    Expect.contains(text, "Your level=20")
    Expect.contains(text, "Open now=2 of 3 for you")
    Expect.falsy(text:find("Strong Cave", 1, true))
    local first = text:find("Lv 15 Near Cave", 1, true)
    local second = text:find("Lv 12 Far Cave", 1, true)
    Expect.truthy(first and second and first < second, "dungeons are not nearest first:\n" .. text)
    session:handle("autopilot")
    local state = session:frame(sample(0.0, 0.0, 1.1), 1.1)
    Expect.equal(state.notice, "Heading to Lv 15 Near Cave")
    Expect.equal(session.autopilot.target.category_label, "Dungeon")
end

function Tests.raising_the_level_filter_brings_stronger_dungeons_in()
    local session = session_with({ ["pilot.category"] = "dungeon", ["dungeon.reach"] = "any" })
    session:observe_dungeons(open({ { name = "Strong Cave", level = 40 } }, 20))
    session:frame(sample(0.0, 0.0, 1.0), 1.0)
    session:handle("menu")
    local text = menu_text(session)
    Expect.contains(text, "Dungeon level=Any level")
    Expect.contains(text, "Lv 40 Strong Cave")
    local row
    for _, item in ipairs(session.menu:view().items) do
        if item.kind == "destination" then
            row = item
        end
    end
    Expect.equal(row.warning, "20 levels above you")
    Expect.equal(row.seal, "!")
    Expect.equal(row.category, "dungeon_hard")
end

function Tests.no_dungeon_at_your_level_says_so()
    local session = session_with({ ["pilot.category"] = "dungeon" })
    session:observe_dungeons(open({ { level = 40 } }, 20))
    session:frame(sample(0.0, 0.0, 1.0), 1.0)
    session:handle("menu")
    Expect.contains(menu_text(session), "Nearest=None at this level")
end

function Tests.the_minimap_shows_dungeons_at_your_level_unless_turned_off()
    local session = session_with({})
    session:observe_dungeons(open({ { level = 10, x = 5000.0 }, { level = 50, x = 6000.0 } }, 20))
    local state = session:frame(sample(0.0, 0.0, 1.0), 1.0)
    local categories = {}
    for _, marker in ipairs(state.minimap.markers) do
        categories[#categories + 1] = marker.category
    end
    Expect.equal(table.concat(categories, ","), "dungeon")
    session.settings:toggle("dungeon.minimap")
    session:persist()
    state = session:frame(sample(0.0, 0.0, 1.1), 1.1)
    Expect.equal(#state.minimap.markers, 0)
end

function Tests.pins_are_asked_for_only_when_switched_on()
    local session = session_with({})
    session:observe_dungeons(open({ { level = 10 } }, 20))
    Expect.equal(#session:dungeon_pins(), 0)
    session.settings:toggle("dungeon.pins")
    Expect.equal(#session:dungeon_pins(), 1)
    Expect.equal(session_with({}).dungeons ~= nil, true)
end

local function boot(options, files)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = files or {
        [SETTINGS_FILE] = "pilot.category=dungeon\npilot.terrain=false\npilot.fast_travel=false\n",
    }
    local world = FakeGame.install(options)
    FakeDungeons.install(world, options)
    FakeGame.load_mod(TEST_ROOT)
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

function Tests.in_game_the_menu_lists_open_dungeons_with_their_level()
    local world = boot({
        player_level = 25,
        dungeons = {
            { name = "Hillside Cavern", level = 24, north = 60.0, seconds = 3 * 3600 },
            { name = "Ashen Pit", level = 40, north = 30.0 },
        },
    })
    world.frame()
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Lv 24 Hillside Cavern"))
    Expect.falsy(world.shows("Ashen Pit"))
    Expect.truthy(world.shows("Up to my level"))
    Expect.truthy(world.shows("1 of 2 for you"))
    Expect.truthy(logged(world, "dungeons: dungeon list readable"))
    Expect.truthy(logged(world, "dungeons: player level readable"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_open_dungeons_are_not_read_in_full_every_few_seconds()
    local cavern = { name = "Hillside Cavern", level = 24, north = 60.0 }
    local world = boot({ player_level = 25, dungeons = { cavern, { name = "Mossy Hollow", level = 20, north = 40.0 } } })
    world.frame()
    local reads = world.dungeon_name_reads
    Expect.equal(reads, 2)
    world.run(30)
    Expect.equal(world.dungeon_name_reads, reads)
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Lv 24 Hillside Cavern"))
    cavern.defeated = true
    world.run(6)
    world.frame()
    Expect.falsy(world.shows("Hillside Cavern"))
    Expect.truthy(world.shows("Mossy Hollow"))
    world.run(310)
    Expect.truthy(world.dungeon_name_reads > reads, "never read the dungeons in full again")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_f8_walks_to_the_nearest_dungeon_you_can_fight()
    local world = boot({
        player_level = 25,
        dungeons = {
            { name = "Hillside Cavern", level = 24, north = 60.0 },
            { name = "Ashen Pit", level = 40, north = 20.0 },
        },
    })
    world.frame()
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("Lv 24 Hillside Cavern"))
    local arrived = world.run(40, function() return world.shows("Arrived at Lv 24 Hillside Cavern") end)
    Expect.truthy(arrived, "never arrived")
    local spot = world.dungeons[1].spot
    Expect.truthy(Geometry.distance(world.x, world.y, spot.X, spot.Y) <= 6.0 * METER, "stopped too far from the entrance")
end

function Tests.in_game_the_entrance_is_found_from_the_warp_point_or_the_marker()
    local world = boot({
        player_level = 25,
        dungeons = {
            { name = "From Transform", level = 20, north = 40.0, position = "transform" },
            { name = "From Marker", level = 21, north = 50.0, position = "marker" },
            { name = "Nowhere", level = 22, position = "none" },
        },
    })
    world.frame()
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Lv 20 From Transform"))
    Expect.truthy(world.shows("Lv 21 From Marker"))
    Expect.falsy(world.shows("Nowhere"))
    Expect.truthy(logged(world, "1 open dungeons without a readable entrance position"))
end

function Tests.in_game_without_the_dungeon_list_the_known_spots_are_used()
    local world = boot({ dungeons = false, player_level = false })
    world.frame()
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Not readable, known spots"))
    Expect.truthy(world.shows("dungeon") or world.shows("Dungeon"))
    Expect.truthy(logged(world, "dungeon list not readable, dungeon subsystem not found"))
    Expect.truthy(logged(world, "player level not readable"))
    local searches = world.subsystem_searches
    world.run(3)
    Expect.equal(world.subsystem_searches, searches)
    world.run(30)
    Expect.truthy(world.subsystem_searches > searches, "never looked for the dungeon list again")
    Expect.truthy(world.subsystem_searches - searches <= 2, "looked for the dungeon list too often")
end

local function pins_at(world)
    local list = {}
    for _, pin in ipairs(world.pins) do
        list[#list + 1] = string.format("%d,%d", pin.x // 1, pin.y // 1)
    end
    table.sort(list)
    return table.concat(list, ";")
end

local function spot_text(world, index)
    local spot = world.dungeons[index].spot
    return string.format("%d,%d", spot.X // 1, spot.Y // 1)
end

function Tests.in_game_pins_go_on_the_map_and_come_off_when_a_dungeon_closes()
    local world = boot({
        player_level = 25,
        dungeons = {
            { name = "Low", level = 20, north = 60.0 },
            { name = "Even", level = 25, east = 80.0 },
            { name = "High", level = 33, north = -50.0 },
        },
    }, { [SETTINGS_FILE] = "dungeon.pins=true\n" })
    world.place_pin(1.0, 2.0)
    world.frame()
    world.frame()
    local low, even = spot_text(world, 1), spot_text(world, 2)
    Expect.equal(#world.pins, 3)
    Expect.truthy(pins_at(world):find(low, 1, true) and pins_at(world):find(even, 1, true), "missing pins: " .. pins_at(world))
    Expect.equal(world.pins[2].icon, 0)
    Expect.truthy(world.files[PINS_FILE] and #world.files[PINS_FILE] > 0, "pins were not remembered")
    Expect.truthy(logged(world, "dungeons: map pins in sync"))
    world.close_dungeon(1)
    world.run(6)
    Expect.equal(#world.pins, 2)
    Expect.falsy(pins_at(world):find(low, 1, true))
    Expect.truthy(pins_at(world):find("1,2", 1, true), "the player's own pin was removed")
end

function Tests.in_game_switching_pins_off_takes_them_off_even_after_a_restart()
    local files = { [SETTINGS_FILE] = "dungeon.pins=true\n" }
    local world = boot({ player_level = 25, dungeons = { { name = "Low", level = 20, north = 60.0 } } }, files)
    world.frame()
    Expect.equal(#world.pins, 1)
    local remembered = world.files[PINS_FILE]
    local pins = world.pins
    world = boot(
        { player_level = 25, dungeons = { { name = "Low", level = 20, north = 60.0 } } },
        { [SETTINGS_FILE] = "dungeon.pins=false\n", [PINS_FILE] = remembered }
    )
    for _, pin in ipairs(pins) do
        world.pins[#world.pins + 1] = pin
    end
    world.frame()
    Expect.equal(#world.pins, 0)
    Expect.equal(world.files[PINS_FILE], "")
end

function Tests.in_game_pins_are_not_doubled_when_the_list_cannot_be_read()
    local world = boot(
        { player_level = 25, pin_list = false, dungeons = { { name = "Low", level = 20, north = 60.0 } } },
        { [SETTINGS_FILE] = "dungeon.pins=true\n" }
    )
    world.run(25)
    Expect.equal(#world.pins, 1)
    Expect.truthy(logged(world, "old pins cannot be removed"))
end

function Tests.in_game_pins_stay_off_by_default()
    local world = boot({ player_level = 25, dungeons = { { name = "Low", level = 20, north = 60.0 } } })
    world.run(2)
    Expect.equal(#world.pins, 0)
    Expect.equal(world.files[PINS_FILE], nil)
end

return Tests
