local Expect = require("expect")
local FakeAlerts = require("fake_alerts")
local FakeGame = require("fake_game")
local Alerts = require("encosted.application.alerts")
local Settings = require("encosted.application.settings")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local AlertView = require("encosted.ui.alert_view")

local Tests = {}

local METER = Geometry.WORLD_UNITS_PER_METER
local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local HERE = { x = 0.0, y = 0.0, now = 0.0 }

local function build(values)
    local settings = Settings.new(values or {})
    return Alerts.new({ settings = settings, paldex = Paldex.new(require("encosted.data.pal_names")) }), settings
end

local function names(alerts)
    local list = {}
    for _, toast in ipairs(alerts:view() or {}) do
        list[#list + 1] = toast.title .. "|" .. toast.name .. "|" .. toast.detail
    end
    return list
end

local function only(alerts)
    local list = names(alerts)
    Expect.equal(#list, 1)
    return list[1]
end

local function rare_report(at, list)
    return { rare = list, rare_at = at }
end

local function camps_report(at, list)
    return { camps = list, camps_at = at }
end

local function eggs_report(at, list)
    return { eggs = list, eggs_at = at }
end

function Tests.a_lucky_pal_nearby_raises_one_notice_with_where_it_is()
    local alerts = build()
    local lucky = { key = 7, id = "SheepBall", lucky = true, level = 12, x = 30.0 * METER, y = 30.0 * METER }
    alerts:frame(rare_report(1.0, { lucky }), HERE, 1.0)
    Expect.equal(only(alerts), "LUCKY PAL|Lamball Lv 12|42 m NE")
    alerts:frame(rare_report(3.0, { lucky }), HERE, 3.0)
    alerts:frame(rare_report(5.0, { lucky }), HERE, 5.0)
    Expect.equal(#alerts.waiting, 0)
    Expect.equal(#names(alerts), 1)
end

function Tests.the_notice_follows_the_rare_pal_as_it_moves()
    local alerts = build()
    alerts:frame(rare_report(1.0, { { key = 7, id = "SheepBall", lucky = true, x = 10.0 * METER, y = 0.0 } }), HERE, 1.0)
    alerts:frame(rare_report(3.0, { { key = 7, id = "SheepBall", lucky = true, x = 0.0, y = -80.0 * METER } }), HERE, 3.0)
    Expect.equal(only(alerts), "LUCKY PAL|Lamball|80 m W")
end

function Tests.alphas_and_predators_count_as_rare_and_plain_pals_do_not()
    local alerts = build()
    alerts:frame(rare_report(1.0, {
        { key = 1, id = "BOSS_Kitsunebi", level = 20, x = METER, y = 0.0 },
        { key = 2, id = "PREDATOR_SheepBall", x = METER, y = 0.0 },
        { key = 3, id = "ChickenPal", x = METER, y = 0.0 },
    }), HERE, 1.0)
    local list = names(alerts)
    Expect.equal(#list, 2)
    Expect.equal(list[1], "ALPHA PAL|Foxparks Lv 20|1 m N")
    Expect.equal(list[2], "PREDATOR PAL|Lamball|1 m N")
end

function Tests.a_rare_pal_is_announced_again_only_after_it_was_gone_for_a_while()
    local alerts, settings = build()
    settings:set("alerts.seconds", 5)
    local lucky = { key = 7, id = "SheepBall", lucky = true, x = METER, y = 0.0 }
    alerts:frame(rare_report(1.0, { lucky }), HERE, 1.0)
    alerts:frame(rare_report(10.0, {}), HERE, 10.0)
    Expect.equal(alerts:view(), nil)
    alerts:frame(rare_report(30.0, { lucky }), HERE, 30.0)
    Expect.equal(alerts:view(), nil)
    alerts:frame(rare_report(40.0, {}), HERE, 40.0)
    alerts:frame(rare_report(200.0, {}), HERE, 200.0)
    alerts:frame(rare_report(202.0, { lucky }), HERE, 202.0)
    Expect.equal(#names(alerts), 1)
end

function Tests.a_raid_on_an_unnamed_base_says_how_far_it_is()
    local alerts = build()
    local camp = { key = 11, x = 0.0, y = 1200.0 * METER, raid = "coming" }
    alerts:frame(camps_report(1.0, { camp }), HERE, 1.0)
    Expect.equal(only(alerts), "BASE UNDER ATTACK|Base 1|Raid on the way - 1.2 km E")
end

function Tests.enemies_inside_a_base_count_as_an_attack_and_it_does_not_repeat_while_it_lasts()
    local alerts = build()
    local camp = { key = 11, name = "Hilltop", x = 0.0, y = 0.0, enemies = 2 }
    alerts:frame(camps_report(1.0, { camp }), nil, 1.0)
    Expect.equal(only(alerts), "BASE UNDER ATTACK|Hilltop|2 enemies inside")
    camp.enemies = 0
    alerts:frame(camps_report(20.0, { camp }), nil, 20.0)
    camp.enemies = 1
    alerts:frame(camps_report(30.0, { camp }), nil, 30.0)
    Expect.equal(#alerts.waiting, 0)
    Expect.equal(alerts:status().raid, "Hilltop under attack")
    camp.enemies = 0
    alerts:frame(camps_report(40.0, { camp }), nil, 40.0)
    Expect.equal(alerts:status().raid, "All quiet")
    alerts:frame(camps_report(120.0, { camp }), nil, 120.0)
    camp.raid = "arrived"
    alerts:frame(camps_report(121.0, { camp }), nil, 121.0)
    Expect.equal(only(alerts), "BASE UNDER ATTACK|Hilltop|Raid at the base")
end

function Tests.one_worker_in_trouble_is_named_with_the_problem_and_the_base()
    local alerts = build()
    local camp = { key = 11, name = "Farm", x = 0.0, y = 0.0, workers = {
        { key = 1, id = "ChickenPal", hunger = 1, sanity = 0.9 },
        { key = 2, id = "SheepBall", nickname = "Wooly", sanity = 0.9 },
    } }
    alerts:frame(camps_report(1.0, { camp }), nil, 1.0)
    Expect.equal(only(alerts), "WORKER NEEDS CARE|Chikipi|Hungry - Farm")
    Expect.equal(alerts:status().care, "1 need care")
end

function Tests.several_workers_at_once_make_one_notice_per_base()
    local alerts = build()
    local camp = { key = 11, x = 0.0, y = 0.0, workers = {
        { key = 1, id = "ChickenPal", sick = 1 },
        { key = 2, id = "SheepBall", sanity = 0.2 },
        { key = 3, id = "Kitsunebi", health = 3 },
    } }
    alerts:frame(camps_report(1.0, { camp }), nil, 1.0)
    Expect.equal(only(alerts), "WORKERS NEED CARE|3 workers|Cold, stressed - Base 1")
    Expect.equal(alerts:view()[1].count, 3)
end

function Tests.a_worker_getting_worse_is_announced_again()
    local alerts = build({ ["alerts.seconds"] = 5 })
    local worker = { key = 1, id = "SheepBall", hunger = 1 }
    local camp = { key = 11, name = "Farm", x = 0.0, y = 0.0, workers = { worker } }
    alerts:frame(camps_report(1.0, { camp }), nil, 1.0)
    alerts:frame(camps_report(10.0, { camp }), nil, 10.0)
    Expect.equal(alerts:view(), nil)
    worker.hunger = 2
    alerts:frame(camps_report(11.0, { camp }), nil, 11.0)
    Expect.equal(only(alerts), "WORKER NEEDS CARE|Lamball|Starving - Farm")
end

function Tests.eggs_are_announced_as_they_hatch()
    local alerts = build()
    local incubator = { key = 5, camp = "Farm", ready = {} }
    alerts:frame(eggs_report(1.0, { incubator }), nil, 1.0)
    Expect.equal(alerts:view(), nil)
    Expect.equal(alerts:status().egg, "None ready")
    incubator.ready = { "Kitsunebi" }
    alerts:frame(eggs_report(11.0, { incubator }), nil, 11.0)
    Expect.equal(only(alerts), "EGG READY|Foxparks|Farm")
    incubator.ready = { "Kitsunebi", "SheepBall", "" }
    alerts:frame(eggs_report(15.0, { incubator }), nil, 15.0)
    local list = names(alerts)
    Expect.equal(list[2], "EGGS READY|2 Pals|Farm")
    Expect.equal(alerts:status().egg, "3 ready")
end

function Tests.an_incubator_without_a_named_base_uses_the_base_it_belongs_to()
    local alerts = build()
    local report = camps_report(1.0, { { key = 11, x = 0.0, y = 0.0 } })
    report.eggs, report.eggs_at = { { key = 5, camp_key = 11, ready = { "" } } }, 1.0
    alerts:frame(report, nil, 1.0)
    Expect.equal(only(alerts), "EGG READY|New Pal|Base 1")
end

function Tests.turning_a_kind_off_stops_its_notices_and_its_reads()
    local alerts, settings = build({ ["alerts.rare"] = false, ["alerts.care"] = false })
    local request = alerts:request()
    Expect.equal(request.rare, nil)
    Expect.truthy(request.camps)
    Expect.falsy(request.workers)
    Expect.truthy(request.eggs)
    alerts:frame(rare_report(1.0, { { key = 7, id = "SheepBall", lucky = true, x = 0.0, y = 0.0 } }), nil, 1.0)
    Expect.equal(alerts:view(), nil)
    Expect.equal(alerts:status().rare, "Off")
    settings:set("alerts.raid", false)
    settings:set("alerts.egg", false)
    Expect.equal(alerts:request(), nil)
end

function Tests.the_rare_range_is_sent_in_world_units()
    local alerts = build({ ["alerts.rare_range"] = 250 })
    Expect.equal(alerts:request().rare, 250 * METER)
end

function Tests.at_most_three_notices_show_and_the_rest_wait_their_turn()
    local alerts = build({ ["alerts.seconds"] = 5 })
    local list = {}
    for key = 1, 5 do
        list[key] = { key = key, id = "SheepBall", lucky = true, x = 0.0, y = 0.0 }
    end
    alerts:frame(rare_report(1.0, list), nil, 1.0)
    Expect.equal(#names(alerts), 3)
    alerts:frame(nil, nil, 5.9)
    Expect.equal(#names(alerts), 3)
    alerts:frame(nil, nil, 6.1)
    Expect.equal(#names(alerts), 2)
    alerts:frame(nil, nil, 11.2)
    Expect.equal(alerts:view(), nil)
end

function Tests.notices_wait_while_the_menu_is_open()
    local alerts = build({ ["alerts.seconds"] = 5 })
    alerts:frame(rare_report(1.0, { { key = 1, id = "SheepBall", lucky = true, x = 0.0, y = 0.0 } }), nil, 1.0)
    alerts:frame(nil, nil, 2.0, true)
    alerts:frame(nil, nil, 30.0, true)
    alerts:frame(nil, nil, 31.0)
    Expect.equal(#names(alerts), 1)
    Expect.near(alerts:view()[1].left, 0.8, 1e-6)
    alerts:frame(nil, nil, 34.9)
    Expect.equal(#names(alerts), 1)
    alerts:frame(nil, nil, 35.1)
    Expect.equal(alerts:view(), nil)
end

function Tests.notices_found_while_the_menu_is_open_show_once_it_closes()
    local alerts = build()
    alerts:frame(eggs_report(1.0, { { key = 5, camp = "Farm", ready = { "SheepBall" } } }), nil, 1.0, true)
    Expect.equal(#alerts.shown, 0)
    alerts:frame(nil, nil, 2.0)
    Expect.equal(only(alerts), "EGG READY|Lamball|Farm")
end

function Tests.status_tells_what_could_not_be_read()
    local alerts = build()
    Expect.equal(alerts:status().rare, "Looking")
    alerts:frame({ rare = false, rare_at = 1.0, camps = false, camps_at = 1.0, eggs = {}, eggs_at = 1.0 }, nil, 1.0)
    local status = alerts:status()
    Expect.equal(status.rare, "Not readable")
    Expect.equal(status.raid, "Not readable")
    Expect.equal(status.care, "Not readable")
    Expect.equal(status.egg, "No incubator")
end

function Tests.status_names_the_nearest_rare_pal()
    local alerts = build()
    alerts:frame(rare_report(1.0, {
        { key = 1, id = "SheepBall", lucky = true, x = 90.0 * METER, y = 0.0 },
        { key = 2, id = "BOSS_Kitsunebi", x = -20.0 * METER, y = 0.0 },
    }), HERE, 1.0)
    Expect.equal(alerts:status().rare, "Alpha Foxparks  20 m S")
end

function Tests.a_test_shows_one_sample_of_each_kind_that_is_on()
    local alerts = build({ ["alerts.egg"] = false })
    alerts:demo()
    alerts:frame(nil, nil, 1.0)
    local list = names(alerts)
    Expect.equal(#list, 3)
    Expect.equal(list[1], "LUCKY PAL|Lamball Lv 12|42 m NE")
    Expect.equal(list[2], "BASE UNDER ATTACK|Base 1|Raid on the way - 1.2 km SE")
    Expect.equal(list[3], "WORKER NEEDS CARE|Chikipi|Hungry - Base 1")
end

local function recording_canvas(icons_available)
    local canvas = { width = 1920.0, height = 1080.0, scale = 1.0, texts = {}, rects = {}, icons = {}, polygons = 0 }
    function canvas:rect(x, y, width, height)
        self.rects[#self.rects + 1] = { x = x, y = y, width = width, height = height }
    end
    function canvas:line() end
    function canvas:polygon()
        self.polygons = self.polygons + 1
    end
    function canvas:text(text, x, y, size)
        self.texts[#self.texts + 1] = { text = text, x = x, y = y, size = size }
    end
    function canvas:text_width(text, size)
        return #text * 9.0 * size
    end
    function canvas:icon(path)
        self.icons[#self.icons + 1] = path
        return icons_available
    end
    function canvas:find(text)
        for _, entry in ipairs(self.texts) do
            if entry.text == text then
                return entry
            end
        end
        return nil
    end
    return canvas
end

local TOASTS = {
    { kind = "rare", title = "LUCKY PAL", name = "Lamball Lv 12", detail = "42 m NE", icon = "/Game/T_SheepBall", left = 0.5 },
    { kind = "raid", title = "BASE UNDER ATTACK", name = "Base 1", detail = "Raid on the way", left = 1.0 },
    { kind = "care", title = "WORKERS NEED CARE", name = "3 workers", detail = "Hungry - Base 1", count = 3, left = 1.0 },
}

function Tests.the_view_stacks_notices_on_the_right_edge()
    local canvas = recording_canvas(true)
    AlertView.draw(canvas, TOASTS, nil)
    local first, second = canvas:find("LUCKY PAL"), canvas:find("BASE UNDER ATTACK")
    Expect.truthy(first and second and canvas:find("3 workers") and canvas:find("Raid on the way"))
    Expect.truthy(first.x > canvas.width / 2.0, "notices should sit on the right")
    Expect.truthy(second.y > first.y)
    Expect.equal(canvas.icons[1], "/Game/T_SheepBall")
    Expect.truthy(canvas:find("3"), "a grouped notice shows its count")
    Expect.truthy(canvas:find("!"), "an attack without a portrait shows a mark")
end

function Tests.the_view_keeps_clear_of_a_minimap_in_the_corner()
    local free = recording_canvas(true)
    AlertView.draw(free, { TOASTS[1] }, nil)
    local blocked = recording_canvas(true)
    AlertView.draw(blocked, { TOASTS[1] }, { x = 1.0, y = 0.3, size = 400.0 })
    Expect.truthy(blocked:find("LUCKY PAL").y > free:find("LUCKY PAL").y + 100.0, "notice should move below the minimap")
end

function Tests.the_view_draws_nothing_without_notices()
    local canvas = recording_canvas(true)
    AlertView.draw(canvas, nil, nil)
    AlertView.draw(canvas, {}, nil)
    Expect.equal(#canvas.texts + #canvas.rects, 0)
end

local function boot(options, settings)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = { [SETTINGS_FILE] = "battle.card=false\n" .. (settings or "") }
    local world = FakeGame.install(options)
    FakeAlerts.install(world, options)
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

local function open_alerts_page(world)
    world.press("INS")
    for _ = 1, 4 do
        world.press("PAGE_DOWN")
    end
    world.frame()
end

function Tests.in_game_a_lucky_pal_nearby_shows_a_notice()
    local world = boot({
        wild = {
            { id = "SheepBall", level = 9, elements = { 1 }, ahead = 40.0, lucky = true },
            { id = "ChickenPal", level = 3, elements = { 1 }, ahead = 20.0 },
            { id = "BOSS_Kitsunebi", level = 30, elements = { 2 }, ahead = 400.0 },
        },
    })
    local seen = world.run(3, function() return world.shows("LUCKY PAL") end)
    Expect.truthy(seen, "never announced the lucky Pal")
    Expect.truthy(world.shows("Lamball Lv 9"))
    Expect.truthy(world.shows("40 m"))
    Expect.falsy(world.shows("ALPHA PAL"), "the Alpha is beyond the range")
    Expect.truthy(logged(world, "alerts: wild Pals readable"))
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))
end

function Tests.in_game_raids_workers_and_eggs_reach_the_screen_and_the_menu()
    local world = boot({
        camps = {
            { name = "Farm", ahead = 300.0, workers = {
                { id = "ChickenPal", hunger = 1 },
                { id = "SheepBall" },
            } },
            { name = "Mine", ahead = -900.0, raid = "coming" },
        },
        incubators = {
            { camp = 1, ready = { "Kitsunebi" } },
            { camp = 2, multi = true, ready = { "SheepBall" }, waiting = 2 },
        },
    })
    world.run(2)
    Expect.truthy(world.shows("BASE UNDER ATTACK"))
    Expect.truthy(world.shows("Raid on the way - 900 m S"))
    Expect.truthy(world.shows("EGG READY"))
    Expect.truthy(world.shows("Foxparks") and world.shows("Farm"))
    Expect.truthy(world.shows("Lamball") and world.shows("Mine"))
    Expect.falsy(world.shows("WORKER NEEDS CARE"), "a fourth notice waits for a free spot")
    local cared = world.run(10, function() return world.shows("WORKER NEEDS CARE") end)
    Expect.truthy(cared, "the worker notice never showed")
    Expect.truthy(world.shows("Hungry - Farm"))
    open_alerts_page(world)
    Expect.falsy(world.shows("EGG READY"), "notices hide while the menu is open")
    Expect.truthy(world.shows("Rare Pal nearby") and world.shows("Base under attack"))
    for _ = 1, 6 do
        world.press("DOWN_ARROW")
    end
    world.frame()
    for _, fragment in ipairs({ "Test notices", "Mine under attack", "1 need care", "2 ready" }) do
        Expect.truthy(world.shows(fragment), "menu is missing " .. fragment)
    end
    Expect.truthy(logged(world, "alerts: bases readable"))
    Expect.truthy(logged(world, "alerts: raids readable"))
    Expect.truthy(logged(world, "alerts: workers readable"))
    Expect.truthy(logged(world, "alerts: incubators readable"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_incubators_are_not_searched_for_on_every_scan()
    local incubator = { camp = 1, multi = true, ready = {}, waiting = 1 }
    local world = boot({ camps = { { name = "Farm", ahead = 300.0 } }, incubators = { incubator } })
    world.run(2)
    Expect.falsy(world.shows("EGG READY"))
    incubator.ready = { "Kitsunebi" }
    local hatched = world.run(12, function() return world.shows("EGG READY") end)
    Expect.truthy(hatched, "an egg that hatched in a known incubator was not announced")
    world.run(50)
    local searches = 0
    for _, class in ipairs({ "PalMapObjectHatchingEggModel", "PalMapObjectMultiHatchingEggModel", "PalMapObjectMultiHatchingEggWithBreedModel" }) do
        searches = searches + (world.searches[class] or 0)
    end
    Expect.truthy(searches <= 7, "searched the whole game for incubators " .. searches .. " times in about a minute")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_visitors_are_not_raids()
    local world = boot({ camps = { { name = "Farm", visitor = true } } })
    world.run(3)
    Expect.falsy(world.shows("BASE UNDER ATTACK"))
end

function Tests.in_game_test_notices_closes_the_menu_and_shows_samples()
    local world = boot()
    world.frame()
    open_alerts_page(world)
    for _ = 1, 6 do
        world.press("DOWN_ARROW")
    end
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("LUCKY PAL"))
    Expect.truthy(world.shows("BASE UNDER ATTACK"))
    Expect.truthy(world.shows("WORKER NEEDS CARE"))
    Expect.falsy(world.shows("Rare Pal range"), "menu should be closed")
end

function Tests.in_game_alerts_off_reads_nothing()
    local world = boot({
        camps = { { name = "Farm", enemies = 3, workers = { { id = "SheepBall", hunger = 2 } } } },
        incubators = { { camp = 1, ready = { "SheepBall" } } },
    }, "alerts.rare=false\nalerts.raid=false\nalerts.care=false\nalerts.egg=false\n")
    world.run(12)
    Expect.falsy(world.shows("BASE UNDER ATTACK"))
    Expect.falsy(world.shows("EGG READY"))
    Expect.equal(world.worker_reads, 0)
    Expect.equal(world.invader_reads, 0)
    Expect.equal(world.searches.PalMapObjectHatchingEggModel, nil)
    Expect.falsy(logged(world, "alerts:"))
end

function Tests.in_game_workers_are_read_one_base_at_a_time()
    local world = boot({
        camps = {
            { name = "A", workers = { { id = "SheepBall" } } },
            { name = "B", workers = { { id = "SheepBall" } } },
            { name = "C", workers = { { id = "SheepBall" } } },
        },
    })
    world.run(3)
    Expect.truthy(world.worker_reads >= 5 and world.worker_reads <= 7, "worker reads: " .. world.worker_reads)
end

return Tests
