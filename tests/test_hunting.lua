local Expect = require("expect")
local FakeGame = require("fake_game")
local Autopilot = require("encosted.domain.autopilot")
local Catalog = require("encosted.domain.catalog")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Hunting = require("encosted.application.hunting")
local Session = require("encosted.application.session")
local Settings = require("encosted.application.settings")
local HuntView = require("encosted.ui.hunt_view")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local CAPTURE_ON = "hunt.capture=true\n"
local NEUTRAL, FIRE = 1, 2

local function here(time, extra)
    local sample = { now = time, x = 0.0, y = 0.0, z = 0.0, yaw = 0.0, mounted = false }
    for name, value in pairs(extra or {}) do
        sample[name] = value
    end
    return sample
end

local function prey(key, x, extra)
    local entry = { key = key, id = "SheepBall", level = 3, x = x, y = 0.0, z = 0.0, hp = 1.0 }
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

local function build(values)
    local notices = {}
    local hunting = Hunting.new({
        settings = Settings.new(values),
        paldex = Paldex.new({ names = { SheepBall = "Lamball" } }),
        notify = function(text) notices[#notices + 1] = text end,
    })
    return hunting, notices
end

function Tests.nothing_is_asked_of_the_game_while_everything_is_off()
    local hunting = build()
    Expect.equal(hunting:request(), nil)
    local command, actions, card = hunting:frame(here(1.0), 1.0, nil)
    Expect.equal(command, nil)
    Expect.equal(actions, nil)
    Expect.equal(card, nil)
end

function Tests.the_request_says_what_each_mode_needs()
    local hunting = build()
    hunting:toggle(here(1.0))
    local request = hunting:request()
    Expect.equal(request.census, true)
    Expect.near(request.reach, 10000.0)
    Expect.equal(request.aim, false)
    Expect.equal(request.spheres, false)
    hunting:frame(here(1.1), 1.1, field({ prey(5, 2000.0) }))
    Expect.equal(hunting:request().focus, 5)

    local catcher = build({ ["hunt.capture"] = true })
    request = catcher:request()
    Expect.equal(request.census, false)
    Expect.equal(request.focus, nil)
    Expect.equal(request.aim, true)
    Expect.equal(request.spheres, true)
    catcher:toggle(here(1.0))
    Expect.equal(catcher:request().aim, false)
    Expect.equal(catcher:request().spheres, true)
end

function Tests.starting_needs_a_position_and_your_own_feet()
    local hunting, notices = build()
    hunting:toggle(nil)
    Expect.equal(notices[#notices], "No player position yet")
    hunting:toggle(here(1.0, { mounted = true }))
    Expect.equal(notices[#notices], "Get off your mount first")
    Expect.equal(hunting:active(), false)
    hunting:toggle(here(1.0))
    Expect.equal(notices[#notices], "Auto hunt on, looking within 40 m")
    Expect.equal(hunting:active(), true)
    hunting:toggle(here(1.1))
    Expect.equal(notices[#notices], "Auto hunt off")
    Expect.equal(hunting:active(), false)
end

function Tests.the_card_follows_the_hunt()
    local hunting = build()
    hunting:toggle(here(1.0))
    local command, _, card = hunting:frame(here(1.1), 1.1, field({}))
    Expect.equal(command, nil)
    Expect.equal(card.heading, "AUTO HUNT - SEARCHING")
    Expect.equal(card.name, "Looking for wild Pals")
    Expect.equal(card.detail, "Within 40 m")
    Expect.equal(card.health, nil)

    local wild = prey(5, 3000.0)
    command, _, card = hunting:frame(here(1.2), 1.2, field({ wild }))
    Expect.near(command.forward, 1.0)
    Expect.near(command.vertical, 0.0)
    Expect.equal(card.heading, "AUTO HUNT - CLOSING IN")
    Expect.equal(card.name, "Lamball Lv 3")
    Expect.equal(card.detail, "30 m   Health 100%")
    Expect.contains(card.icon, "T_SheepBall_icon_normal")
    Expect.equal(card.weak, false)

    wild.x, wild.hp, wild.name = 600.0, 0.42, "Ovelha"
    command, _, card = hunting:frame(here(1.3), 1.3, field({ wild }))
    Expect.near(command.forward, 0.0)
    Expect.equal(card.heading, "AUTO HUNT - PARTNER FIGHTING")
    Expect.equal(card.name, "Ovelha Lv 3")
    Expect.equal(card.detail, "6 m   Health 42%")
    Expect.near(card.health, 0.42)
end

function Tests.alpha_pals_are_recognised_by_their_id()
    local hunting = build()
    hunting:toggle(here(1.0))
    local _, _, card = hunting:frame(here(1.1), 1.1, field({ prey(5, 1000.0, { id = "BOSS_SheepBall" }) }))
    Expect.equal(card.heading, "AUTO HUNT - SEARCHING")
    _, _, card = hunting:frame(here(1.2), 1.2, field({ prey(6, 1000.0, { id = "SheepBall" }) }))
    Expect.equal(card.name, "Lamball Lv 3")
end

function Tests.the_partner_is_ordered_onto_the_target()
    local hunting = build()
    hunting:toggle(here(1.0))
    local _, actions = hunting:frame(here(1.1), 1.1, field({ prey(5, 2000.0) }))
    Expect.equal(actions.order, 5)
    Expect.equal(actions.throw, nil)
    _, actions = hunting:frame(here(1.2), 1.2, field({ prey(5, 2000.0) }))
    Expect.equal(actions, nil)
end

function Tests.a_weakened_hunt_target_is_aimed_at_and_thrown_at()
    local hunting = build({ ["hunt.capture"] = true })
    hunting:toggle(here(1.0))
    local wild = prey(5, 600.0, { hp = 0.5 })
    local command, actions, card = hunting:frame(here(1.1), 1.1, field({ wild }, { spheres = 4 }))
    Expect.truthy(command)
    Expect.equal(actions.throw, nil)
    Expect.equal(card.detail, "6 m   Health 50%   Spheres 4")
    Expect.equal(card.weak, false)

    wild.hp = 0.25
    command, actions, card = hunting:frame(here(1.2), 1.2, field({ wild }, { spheres = 4 }))
    Expect.equal(command, nil)
    Expect.equal(actions.throw, "press")
    Expect.equal(actions.aim, 5)
    Expect.equal(card.heading, "AUTO HUNT - THROWING SPHERE")
    Expect.equal(card.weak, true)

    command, actions = hunting:frame(here(1.5), 1.5, field({ wild }, { spheres = 4 }))
    Expect.equal(command, nil)
    Expect.equal(actions.throw, nil)
    Expect.equal(actions.aim, 5)
    _, actions = hunting:frame(here(1.75), 1.75, field({ wild }, { spheres = 4 }))
    Expect.equal(actions.throw, "release")

    wild.capturing = true
    command, actions, card = hunting:frame(here(2.0), 2.0, field({ wild }, { spheres = 3 }))
    Expect.truthy(command)
    Expect.equal(actions, nil)
    Expect.equal(card.heading, "AUTO HUNT - CAPTURING")
end

function Tests.without_the_hunt_the_crosshair_target_is_thrown_at_and_the_camera_is_left_alone()
    local hunting = build({ ["hunt.capture"] = true })
    local aimed = prey(9, 700.0, { hp = 0.2, distance = 700.0 })
    local command, actions, card = hunting:frame(here(1.0), 1.0, { aimed = aimed, spheres = 2 })
    Expect.equal(command, nil)
    Expect.equal(card, nil)
    Expect.equal(actions.throw, "press")
    Expect.equal(actions.aim, nil)
    _, actions = hunting:frame(here(1.5), 1.5, { spheres = 2 })
    Expect.equal(actions.throw, "release")
    Expect.equal(actions.aim, nil)
    _, actions = hunting:frame(here(1.6), 1.6, { aimed = aimed, spheres = 1 })
    Expect.equal(actions, nil)
end

function Tests.the_capture_threshold_follows_the_setting()
    local hunting = build({ ["hunt.capture"] = true, ["hunt.capture_below"] = 50 })
    local aimed = prey(9, 700.0, { hp = 0.45, distance = 700.0 })
    local _, actions = hunting:frame(here(1.0), 1.0, { aimed = aimed, spheres = 2 })
    Expect.equal(actions.throw, "press")
end

function Tests.capture_events_become_notices()
    local hunting, notices = build({ ["hunt.capture"] = true })
    local aimed = prey(9, 700.0, { hp = 0.2, distance = 700.0 })
    hunting:frame(here(1.0), 1.0, { aimed = aimed, spheres = 0 })
    Expect.equal(notices[#notices], "Out of Pal Spheres")
    hunting:frame(here(1.1), 1.1, { aimed = aimed, spheres = 0 })
    Expect.equal(#notices, 1)

    local time = 2.0
    for _ = 1, 3 do
        hunting:frame(here(time), time, { aimed = aimed, spheres = 6 })
        hunting:frame(here(time + 0.5), time + 0.5, { aimed = aimed, spheres = 6 })
        hunting:frame(here(time + 3.6), time + 3.6, { aimed = aimed, spheres = 6 })
        time = time + 5.0
    end
    Expect.contains(notices[#notices], "Capture weakened paused")
end

function Tests.a_ue4ss_build_without_the_throw_button_is_reported_once()
    local hunting, notices = build({ ["hunt.capture"] = true })
    local aimed = prey(9, 700.0, { hp = 0.2, distance = 700.0 })
    local _, actions = hunting:frame(here(1.0), 1.0, { aimed = aimed, spheres = 2, thrower = false })
    Expect.equal(actions, nil)
    Expect.contains(notices[#notices], "cannot throw spheres")
    hunting:frame(here(1.1), 1.1, { aimed = aimed, spheres = 2, thrower = false })
    Expect.equal(#notices, 1)
end

function Tests.switching_capture_off_mid_throw_still_releases_the_button()
    local hunting = build({ ["hunt.capture"] = true })
    local aimed = prey(9, 700.0, { hp = 0.2, distance = 700.0 })
    hunting:frame(here(1.0), 1.0, { aimed = aimed, spheres = 2 })
    hunting.settings:toggle("hunt.capture")
    Expect.truthy(hunting:request())
    local _, actions = hunting:frame(here(1.6), 1.6, nil)
    Expect.equal(actions.throw, "release")
    hunting:frame(here(1.7), 1.7, nil)
    Expect.equal(hunting:request(), nil)
end

function Tests.stopping_tells_the_partner_to_stand_down_once()
    local hunting = build()
    hunting:toggle(here(1.0))
    hunting:frame(here(1.1), 1.1, field({ prey(5, 600.0) }))
    Expect.equal(hunting:stop(), true)
    Expect.equal(hunting:stop(), false)
    local command, actions, card = hunting:frame(here(1.2), 1.2, nil)
    Expect.equal(command, nil)
    Expect.equal(card, nil)
    Expect.equal(actions.stand_down, true)
    _, actions = hunting:frame(here(1.3), 1.3, nil)
    Expect.equal(actions, nil)
end

function Tests.the_reason_the_hunt_stopped_is_announced()
    local hunting, notices = build()
    hunting:toggle(here(1.0))
    local command, actions, card = hunting:frame(here(1.1), 1.1, field({ prey(5, 600.0) }, { health = 0.2 }))
    Expect.equal(notices[#notices], "Auto hunt stopped: your health is low")
    Expect.equal(command, nil)
    Expect.equal(card, nil)
    Expect.equal(actions.stand_down, true)
    Expect.equal(hunting:active(), false)

    hunting:toggle(here(2.0))
    hunting:frame(here(2.1), 2.1, field({}, { partner = false }))
    hunting:frame(here(5.2), 5.2, field({}, { partner = false }))
    Expect.equal(notices[#notices], "Auto hunt stopped: send out your partner Pal")

    hunting:toggle(here(6.0))
    _, actions = hunting:frame(here(6.1, { mounted = true }), 6.1, field({ prey(5, 600.0) }))
    Expect.equal(notices[#notices], "Auto hunt stopped: you are riding a Pal")
    Expect.equal(actions.stand_down, true)

    hunting:toggle(here(7.0))
    _, actions = hunting:frame(nil, 7.1, nil)
    Expect.equal(actions.stand_down, true)
    Expect.equal(hunting:active(), false)
end

function Tests.out_of_range_settings_are_clamped()
    local hunting = build({ ["hunt.range"] = 5000, ["hunt.capture_below"] = 95 })
    Expect.equal(hunting:radius(), 100)
    Expect.near(hunting:threshold(), 0.5)
    local tiny = build({ ["hunt.range"] = -3, ["hunt.capture_below"] = 0 })
    Expect.equal(tiny:radius(), 20)
    Expect.near(tiny:threshold(), 0.1)
end

local DATA = {
    categories = { pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" } },
    destinations = {
        { id = "near", name = "Near", category = "pal_merchant", map_x = 0.0, map_y = 10.0, verified = true },
    },
}

local function session_with(values)
    local saved = {}
    local session = Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        version = "test",
        save = function(text) saved[#saved + 1] = text end,
    })
    return session, saved
end

local function at_map(time)
    local x, y = Geometry.map_to_world(0.0, 0.0)
    return { now = time, x = x, y = y, z = 0.0, yaw = 0.0, mounted = false }
end

function Tests.the_hunt_and_the_autopilot_take_turns()
    local session = session_with()
    session:frame(at_map(1.0), 1.0)
    Expect.equal(session:hunt_request(), nil)
    session:handle("hunt")
    local state = session:frame(at_map(1.1), 1.1, nil, nil, { prey = {} })
    Expect.equal(state.notice, "Auto hunt on, looking within 40 m")
    Expect.equal(state.hunt.heading, "AUTO HUNT - SEARCHING")
    Expect.equal(state.travel, nil)
    Expect.truthy(session:hunt_request().census)

    session:handle("autopilot")
    state = session:frame(at_map(1.2), 1.2)
    Expect.equal(session.hunting:active(), false)
    Expect.equal(state.hunt, nil)
    Expect.equal(state.travel.name, "Near")
    Expect.equal(state.actions.stand_down, true)

    session:handle("hunt")
    state = session:frame(at_map(1.3), 1.3, nil, nil, { prey = {} })
    Expect.equal(session.autopilot.active, false)
    Expect.equal(state.travel, nil)
    Expect.truthy(state.hunt)

    session:handle("stop")
    state = session:frame(at_map(1.4), 1.4)
    Expect.equal(state.notice, "Everything stopped")
    Expect.equal(state.hunt, nil)
    Expect.equal(session.hunting:active(), false)
end

function Tests.the_hunt_drives_the_character_through_the_session()
    local session = session_with()
    local sample = at_map(1.0)
    session:frame(sample, 1.0)
    session:handle("hunt")
    local wild = { key = 3, id = "SheepBall", level = 2, x = sample.x + 2000.0, y = sample.y, z = 0.0, hp = 1.0 }
    local state = session:frame(at_map(1.1), 1.1, nil, nil, { prey = { wild }, partner = { level = 9 }, health = 1.0 })
    Expect.near(state.command.forward, 1.0)
    Expect.near(state.command.yaw, 0.0)
    Expect.equal(state.actions.order, 3)
    Expect.equal(state.hunt.name, "SheepBall Lv 2")
    Expect.equal(state.travel, nil)
end

function Tests.the_automation_page_has_working_rows()
    local session, saved = session_with()
    session:frame(at_map(1.0), 1.0)
    session:handle("menu")
    session:handle("page_next")
    session:handle("page_next")
    local view = session:frame(at_map(1.1), 1.1).menu
    Expect.equal(view.title, "Automation")
    Expect.equal(view.items[1].label, "Auto hunt")
    Expect.equal(view.items[1].section, "Hunting")
    Expect.equal(view.items[1].kind, "toggle")
    Expect.equal(view.items[1].on, false)
    Expect.equal(view.items[1].active, true)
    Expect.equal(view.items[2].label, "Capture weakened")
    Expect.equal(view.items[2].on, false)
    Expect.equal(view.items[3].value_text, "40 m")
    Expect.equal(view.items[4].value_text, "30%")
    Expect.equal(view.items[5].section, "Movement")
    Expect.equal(view.items[7].label, "Work without holding")
    Expect.equal(view.items[7].section, "Work")
    Expect.equal(view.items[7].on, false)
    Expect.equal(view.items[8].kind, "planned")

    session:handle("right")
    Expect.equal(session.hunting:active(), true)
    Expect.equal(session:frame(at_map(1.2), 1.2).menu.items[1].on, true)
    session:handle("left")
    Expect.equal(session.hunting:active(), false)

    session:handle("down")
    session:handle("right")
    Expect.equal(session.settings:get("hunt.capture"), true)
    Expect.contains(saved[#saved], "hunt.capture=true")
    session:handle("down")
    session:handle("right")
    session:handle("right")
    Expect.equal(session.settings:get("hunt.range"), 60)
    for _ = 1, 9 do
        session:handle("right")
    end
    Expect.equal(session.settings:get("hunt.range"), 100)
    session:handle("down")
    session:handle("left")
    session:handle("left")
    session:handle("left")
    Expect.equal(session.settings:get("hunt.capture_below"), 10)
    view = session:frame(at_map(1.3), 1.3).menu
    Expect.equal(view.items[3].value_text, "100 m")
    Expect.equal(view.items[4].value_text, "10%")
    Expect.contains(saved[#saved], "hunt.capture_below=10")
end

function Tests.the_settings_page_lists_the_hunt_key()
    local session = session_with()
    session:frame(at_map(1.0), 1.0)
    session:handle("menu")
    session:handle("page_previous")
    local view = session:frame(at_map(1.1), 1.1).menu
    Expect.equal(view.title, "Settings")
    local found = false
    for _, item in ipairs(view.items) do
        if item.label == "Toggle auto hunt" then
            found = item.value_text == "F9"
        end
    end
    Expect.truthy(found, "no F9 row on the settings page")
end

local function recording_canvas(icons_available)
    local canvas = { width = 1920.0, height = 1080.0, scale = 1.0, texts = {}, rects = {}, icons = {} }
    function canvas:rect(x, y, width, height, color)
        self.rects[#self.rects + 1] = { x = x, y = y, width = width, height = height, color = color }
    end
    function canvas:polygon(x, y, radius)
        self.rects[#self.rects + 1] = { x = x - radius, y = y - radius, width = radius * 2.0, height = radius * 2.0 }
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
    function canvas:has(fragment)
        for _, entry in ipairs(self.texts) do
            if entry.text:find(fragment, 1, true) then
                return true
            end
        end
        return false
    end
    return canvas
end

local function card(extra)
    local view = {
        heading = "AUTO HUNT - PARTNER FIGHTING",
        name = "Lamball Lv 3",
        detail = "6 m   Health 42%   Spheres 7",
        icon = "/Game/Lamball",
        health = 0.42,
        weak = false,
    }
    for name, value in pairs(extra or {}) do
        view[name] = value
    end
    return view
end

function Tests.the_hunt_card_shows_the_target_its_health_and_the_key()
    local canvas = recording_canvas(true)
    HuntView.draw(canvas, card())
    for _, fragment in ipairs({ "AUTO HUNT - PARTNER FIGHTING", "Lamball Lv 3", "6 m   Health 42%   Spheres 7", "F9" }) do
        Expect.truthy(canvas:has(fragment), "card is missing " .. fragment)
    end
    Expect.equal(canvas.icons[1], "/Game/Lamball")
    local track, fill = canvas.rects[#canvas.rects - 1], canvas.rects[#canvas.rects]
    Expect.near(fill.width, track.width * 0.42, 0.01)
    Expect.equal(fill.x, track.x)
end

function Tests.the_hunt_card_stays_in_the_top_middle_of_the_screen()
    local canvas = recording_canvas(false)
    HuntView.draw(canvas, card({
        name = "A wild Pal with a name that goes on for far too long to fit in the card Lv 3",
        detail = "A detail line that is also far too long to fit inside the space the card has for it",
    }))
    local frame = canvas.rects[1]
    for _, rect in ipairs(canvas.rects) do
        Expect.truthy(rect.x >= 660.0 and rect.x + rect.width <= 1260.0, "rect outside the card")
        Expect.truthy(rect.y >= 36.0 and rect.y + rect.height <= 136.0, "rect above or below the card")
    end
    for _, entry in ipairs(canvas.texts) do
        local right = entry.x + #entry.text * 9.0 * entry.size
        Expect.truthy(entry.x >= frame.x and right <= frame.x + frame.width, "text outside the card: " .. entry.text)
    end
end

function Tests.the_hunt_card_draws_nothing_when_idle_and_no_bar_without_health()
    local canvas = recording_canvas(true)
    HuntView.draw(canvas, nil)
    Expect.equal(#canvas.rects, 0)
    Expect.equal(#canvas.texts, 0)
    local with_bar, without_bar = recording_canvas(true), recording_canvas(true)
    HuntView.draw(with_bar, card())
    HuntView.draw(without_bar, card({ health = false, name = "Looking for wild Pals" }))
    Expect.equal(#without_bar.rects, #with_bar.rects - 2)
end

local function boot(options)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    local world = FakeGame.install(options)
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

local function partner()
    return { { id = "Kitsunebi", level = 10, elements = { FIRE }, skills = { 12 }, summoned = true } }
end

local function lamball(extra)
    local spec = { id = "SheepBall", level = 3, elements = { NEUTRAL }, ahead = 30.0 }
    for name, value in pairs(extra or {}) do
        spec[name] = value
    end
    return spec
end

local function gap(world, index)
    local spec = world.wild[index].spec
    return Geometry.distance(world.x, world.y, spec.x, spec.y)
end

function Tests.f9_walks_to_a_wild_pal_and_the_partner_defeats_it()
    local world = boot({ party = partner(), wild = { lamball() } })
    Expect.truthy(world.binds.F9, "F9 is not bound")
    world.frame()
    world.press("F9")
    world.frame()
    Expect.truthy(world.shows("Auto hunt on, looking within 40 m"))
    local fighting = world.run(8, function() return world.shows("AUTO HUNT - PARTNER FIGHTING") end)
    Expect.truthy(fighting, "never reached the wild Pal")
    Expect.truthy(world.shows("Lamball Lv 3"))
    Expect.truthy(world.shows("Health"))
    Expect.truthy(gap(world, 1) <= 820.0, "stopped too far away: " .. gap(world, 1))
    Expect.truthy(gap(world, 1) >= 600.0, "walked into the wild Pal: " .. gap(world, 1))
    Expect.equal(world.orders, 1)
    Expect.equal(world.ordered, world.wild[1])

    local won = world.run(8, function() return world.defeated == 1 end)
    Expect.truthy(won, "the partner never won")
    world.run(1.5)
    Expect.truthy(world.shows("AUTO HUNT - SEARCHING"))
    Expect.truthy(world.shows("Looking for wild Pals"))
    Expect.equal(world.thrown, 0)
    Expect.equal(world.stance, 0)
    Expect.truthy(logged(world, "hunt: wild Pals readable"))
    Expect.truthy(logged(world, "hunt: partner Pal readable"))
    Expect.truthy(logged(world, "hunt: partner attack order accepted"))
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))

    world.press("F9")
    world.frame()
    Expect.truthy(world.shows("Auto hunt off"))
    Expect.falsy(world.shows("AUTO HUNT"))
end

function Tests.after_one_wild_pal_it_goes_for_the_next()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 12.0 }), lamball({ ahead = 4.0, side = 25.0, id = "PinkCat", level = 5 }) },
    })
    world.frame()
    world.press("F9")
    local done = world.run(30, function() return world.defeated == 2 end)
    Expect.truthy(done, "defeated " .. world.defeated .. " of 2")
    Expect.equal(world.orders, 2)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.pals_outside_the_range_alphas_and_strong_ones_are_left_alone()
    local world = boot({
        party = partner(),
        wild = {
            lamball({ ahead = 60.0 }),
            lamball({ ahead = 10.0, id = "BOSS_SheepBall", level = 8 }),
            lamball({ ahead = -12.0, level = 30 }),
        },
    })
    world.frame()
    world.press("F9")
    world.run(6)
    Expect.truthy(world.shows("AUTO HUNT - SEARCHING"))
    Expect.equal(world.orders, 0)
    Expect.equal(world.defeated, 0)
    Expect.truthy(Geometry.distance(world.x, world.y, Geometry.map_to_world(75.0, -440.0)) < 1.0, "moved without a target")
end

function Tests.capture_weakened_throws_your_own_spheres_during_the_hunt()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 20.0, side = 6.0, z = 150.0 }) },
        spheres = { PalSphere = 3 },
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.frame()
    world.press("F9")
    local thrown = world.run(12, function() return world.thrown == 1 end)
    Expect.truthy(thrown, "no sphere was thrown")
    local spec = world.wild[1].spec
    Expect.truthy(spec.hp <= 0.3 and spec.hp > 0.0, "thrown at the wrong time: " .. spec.hp)
    Expect.near(world.yaw, Geometry.yaw_to(world.x, world.y, spec.x, spec.y), 0.5)
    Expect.truthy(world.pitch > 0.0, "did not aim up at a target above the camera")
    Expect.equal(spec.capturing, true)
    world.frame()
    world.frame()
    Expect.truthy(world.shows("AUTO HUNT - CAPTURING"))

    local caught = world.run(4, function() return world.captured == 1 end)
    Expect.truthy(caught, "the capture never finished")
    world.run(1.5)
    Expect.equal(world.spheres.PalSphere, 2)
    Expect.equal(world.thrown, 1)
    Expect.equal(world.presses, 1)
    Expect.equal(world.defeated, 0)
    Expect.truthy(world.shows("AUTO HUNT - SEARCHING"))
    Expect.truthy(world.shows("Spheres 2"))
    Expect.truthy(logged(world, "hunt: sphere count readable"))
    Expect.truthy(logged(world, "hunt: sphere throw button reachable"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.a_failed_capture_is_tried_again_until_the_spheres_run_out()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 10.0, hp = 0.25, catch = false, sturdy = true }) },
        spheres = { PalSphere = 2 },
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.frame()
    world.press("F9")
    local empty = world.run(20, function() return world.shows("Out of Pal Spheres") end)
    Expect.truthy(empty, "never ran out of spheres")
    Expect.equal(world.thrown, 2)
    Expect.equal(world.spheres.PalSphere, 0)
    Expect.equal(world.captured, 0)
    world.run(8)
    Expect.equal(world.presses, 2)
    Expect.truthy(world.shows("Spheres 0"))
end

function Tests.capture_alone_throws_at_the_weakened_pal_under_the_crosshair()
    local world = boot({
        wild = { lamball({ ahead = 8.0, hp = 0.9 }), lamball({ ahead = 9.0, side = 9.0, hp = 0.1 }) },
        spheres = { PalSphere = 1, PalSphere_Mega = 4 },
        ball = "PalSphere_Mega",
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.aim(1)
    world.run(2)
    Expect.equal(world.presses, 0)
    Expect.falsy(world.shows("AUTO HUNT"))

    world.wild[1].spec.hp = 0.28
    local caught = world.run(4, function() return world.captured == 1 end)
    Expect.truthy(caught, "the Pal under the crosshair was not captured")
    Expect.equal(world.thrown, 1)
    Expect.equal(world.spheres.PalSphere_Mega, 3)
    Expect.equal(world.spheres.PalSphere, 1)
    Expect.equal(world.yaw, 0.0)
    Expect.equal(world.orders, 0)
    Expect.equal(world.wild[2].spec.capturing, nil)
    world.aim(nil)
    world.run(6)
    Expect.equal(world.presses, 1)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.pals_that_cannot_be_captured_and_distant_ones_are_not_thrown_at()
    local world = boot({
        wild = { lamball({ ahead = 8.0, hp = 0.1 }), lamball({ ahead = 25.0, hp = 0.1, id = "PinkCat" }) },
        spheres = { PalSphere = 5 },
        uncapturable = { SheepBall = true },
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.aim(1)
    world.run(2)
    world.aim(2)
    world.run(2)
    Expect.equal(world.presses, 0)
end

function Tests.the_hunt_stops_when_no_partner_is_out()
    local world = boot({ party = { { id = "Kitsunebi", level = 10, elements = { FIRE } } }, wild = { lamball() } })
    world.frame()
    world.press("F9")
    local stopped = world.run(6, function() return world.shows("Auto hunt stopped: send out your partner Pal") end)
    Expect.truthy(stopped, "kept hunting without a partner")
    world.frame()
    Expect.falsy(world.shows("AUTO HUNT"))
    local x = world.x
    world.run(1)
    Expect.equal(world.x, x)
end

function Tests.the_hunt_stops_when_the_partner_is_recalled_or_your_health_drops()
    local world = boot({ party = partner(), wild = { lamball({ sturdy = true }) } })
    world.frame()
    world.press("F9")
    world.run(2)
    world.recalled = true
    Expect.truthy(world.run(6, function() return world.shows("Auto hunt stopped: send out your partner Pal") end))

    world = boot({ party = partner(), wild = { lamball({ sturdy = true }) } })
    world.frame()
    world.press("F9")
    world.run(2)
    Expect.truthy(world.shows("AUTO HUNT - CLOSING IN"))
    world.health = 0.3
    Expect.truthy(world.run(2, function() return world.shows("Auto hunt stopped: your health is low") end))
    world.frame()
    Expect.falsy(world.shows("AUTO HUNT -"))
end

function Tests.without_direct_orders_the_partner_attacks_aggressively_and_gets_its_stance_back()
    for _, mode in ipairs({ false, "ignored" }) do
        local world = boot({ party = partner(), wild = { lamball({ ahead = 12.0 }) }, direct_order = mode })
        world.frame()
        world.press("F9")
        world.run(1)
        Expect.equal(world.stance, 1)
        Expect.equal(world.ordered, nil)
        Expect.truthy(logged(world, "hunt: partner set to attack aggressively while hunting"))
        Expect.truthy(world.run(10, function() return world.defeated == 1 end), "the partner never won")
        world.press("F9")
        world.frame()
        world.frame()
        Expect.equal(world.stance, 0)
    end
end

function Tests.a_stance_you_chose_yourself_is_left_alone()
    local world = boot({ party = partner(), wild = { lamball({ ahead = 12.0 }) }, direct_order = false, stance = 1 })
    world.frame()
    world.press("F9")
    world.run(2)
    world.press("F10")
    world.run(0.1)
    Expect.equal(world.stance, 1)
    Expect.truthy(world.shows("Everything stopped"))
    Expect.falsy(world.shows("AUTO HUNT"))
end

function Tests.a_game_without_the_throw_button_says_so_once()
    local world = boot({
        wild = { lamball({ ahead = 8.0, hp = 0.2 }) },
        spheres = { PalSphere = 5 },
        throw_button = false,
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.aim(1)
    local told = world.run(3, function() return world.shows("Capture weakened cannot throw spheres with this UE4SS build") end)
    Expect.truthy(told, "no notice about the missing throw button")
    Expect.truthy(logged(world, "hunt: sphere throw not available"))
    Expect.equal(world.thrown, 0)
    Expect.equal(world.spheres.PalSphere, 5)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.a_throw_button_that_does_nothing_pauses_the_capture()
    local world = boot({
        wild = { lamball({ ahead = 8.0, hp = 0.2 }) },
        spheres = { PalSphere = 5 },
        throw_button = "dud",
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.aim(1)
    local paused = world.run(20, function() return world.shows("Capture weakened paused") end)
    Expect.truthy(paused, "never noticed that no sphere left")
    Expect.equal(world.presses, 3)
    world.run(20)
    Expect.equal(world.presses, 3)
    Expect.equal(world.spheres.PalSphere, 5)
end

function Tests.unreadable_health_and_spheres_do_not_break_the_hunt()
    local world = boot({
        party = partner(),
        wild = { lamball({ ahead = 12.0 }) },
        vitals = false,
        inventory = false,
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.frame()
    world.press("F9")
    Expect.truthy(world.run(10, function() return world.defeated == 1 end), "the partner never won")
    Expect.equal(world.presses, 0)
    Expect.truthy(logged(world, "hunt: sphere count not readable"))
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))
end

function Tests.the_hunt_survives_a_game_that_exposes_nothing()
    local world = boot({
        party = partner(), wild = { lamball() },
        utility = false, holder = false, reticle = false, actor_list = false, search = false, throw_button = false,
        files = { [SETTINGS_FILE] = CAPTURE_ON },
    })
    world.frame()
    world.press("F9")
    world.run(5)
    Expect.truthy(world.shows("AUTO HUNT - SEARCHING"))
    Expect.truthy(logged(world, "hunt: wild Pals not readable"))
    Expect.truthy(logged(world, "hunt: partner Pal not readable"))
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))
end

function Tests.f8_takes_over_from_the_hunt()
    local world = boot({ party = partner(), wild = { lamball({ sturdy = true }) } })
    world.frame()
    world.press("F9")
    world.run(1)
    Expect.truthy(world.shows("AUTO HUNT - CLOSING IN"))
    world.press("F8")
    world.frame()
    world.frame()
    Expect.truthy(world.shows("AUTOPILOT - ON FOOT"))
    Expect.falsy(world.shows("AUTO HUNT"))
    world.press("F9")
    world.frame()
    world.frame()
    Expect.falsy(world.shows("AUTOPILOT"))
    Expect.truthy(world.shows("AUTO HUNT"))
end

function Tests.with_everything_off_the_hunt_reads_nothing_from_the_game()
    local world = boot({ party = partner(), wild = { lamball({ ahead = 8.0, hp = 0.1 }) }, spheres = { PalSphere = 5 } })
    world.aim(1)
    world.run(3)
    Expect.falsy(logged(world, "hunt:"))
    Expect.equal(world.presses, 0)
    Expect.equal(world.orders, 0)
end

function Tests.the_menu_rows_work_in_the_game()
    local world = boot({ party = partner(), wild = { lamball({ sturdy = true }) } })
    world.frame()
    world.press("INS")
    world.press("PAGE_DOWN")
    world.press("PAGE_DOWN")
    world.frame()
    for _, fragment in ipairs({ "Automation", "HUNTING", "Auto hunt", "Capture weakened", "Hunt range", "40 m", "Capture below", "30%" }) do
        Expect.truthy(world.shows(fragment), "automation page is missing " .. fragment)
    end
    world.press("RIGHT_ARROW")
    world.run(0.5)
    Expect.truthy(world.shows("AUTO HUNT - CLOSING IN"))
    world.press("DOWN_ARROW")
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.contains(world.saved(), "hunt.capture=true")
    Expect.falsy(logged(world, "frame error"))
end

return Tests
