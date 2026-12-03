local Expect = require("expect")
local Autopilot = require("encosted.domain.autopilot")
local Catalog = require("encosted.domain.catalog")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Session = require("encosted.application.session")
local Settings = require("encosted.application.settings")
local Spawns = require("encosted.domain.spawns")
local Teleports = require("encosted.domain.teleports")
local Terrain = require("encosted.domain.terrain")

local Tests = {}

local DATA = {
    categories = {
        black_marketeer = { label = "Black Marketeer", icon = "/Game/Black" },
        pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" },
    },
    destinations = {
        { id = "near", name = "Near", category = "pal_merchant", map_x = 0.0, map_y = 10.0, verified = true },
        { id = "middle", name = "Middle", category = "black_marketeer", map_x = 50.0, map_y = 0.0, verified = false },
        { id = "far", name = "Far", category = "pal_merchant", map_x = 0.0, map_y = -200.0, verified = true },
    },
}

local function build(values)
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

local function at_map(map_x, map_y, time, extra)
    local x, y = Geometry.map_to_world(map_x, map_y)
    local sample = { now = time, x = x, y = y, z = 0.0, yaw = 0.0, mounted = false }
    for key, value in pairs(extra or {}) do
        sample[key] = value
    end
    return sample
end

function Tests.autopilot_needs_a_player_position()
    local session = build()
    session:frame(nil, 1.0)
    session:handle("autopilot")
    Expect.equal(session:frame(nil, 1.1).notice, "No player position yet")
    Expect.equal(session.autopilot.active, false)
end

function Tests.starts_toward_the_nearest_destination()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    local state = session:frame(at_map(0, 0, 1.1), 1.1)
    Expect.equal(state.notice, "Heading to Near")
    Expect.equal(state.travel.name, "Near")
    Expect.equal(state.travel.category_label, "Pal Merchant")
    Expect.equal(state.travel.icon, "/Game/Pal")
    Expect.near(state.travel.distance_m, 45.9, 0.01)
    Expect.equal(state.travel.cardinal, "N")
    Expect.near(state.travel.relative, 0.0, 1e-6)
    Expect.near(state.travel.progress, 0.0, 1e-6)
    Expect.truthy(state.command.forward > 0)
end

function Tests.toggle_again_turns_it_off()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    session:handle("autopilot")
    local state = session:frame(at_map(0, 0, 1.1), 1.1)
    Expect.equal(state.notice, "Autopilot off")
    Expect.equal(state.command, nil)
    Expect.equal(state.travel, nil)
end

function Tests.arrival_is_announced()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    local state = session:frame(at_map(0, 10, 2.0), 2.0)
    Expect.equal(state.notice, "Arrived at Near")
    Expect.equal(state.command, nil)
    Expect.equal(session.autopilot.active, false)
end

function Tests.notices_expire()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("stop")
    Expect.equal(session:frame(at_map(0, 0, 2.0), 2.0).notice, "Everything stopped")
    Expect.equal(session:frame(at_map(0, 0, 9.0), 9.0).notice, nil)
end

function Tests.flying_requires_being_mounted()
    local session = build({ ["pilot.mode"] = "flying" })
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    Expect.equal(session:frame(at_map(0, 0, 1.1), 1.1).notice, "Mount your flying Pal first")
    session:frame(at_map(0, 0, 1.2, { mounted = true }), 1.2)
    session:handle("autopilot")
    local state = session:frame(at_map(0, 0, 1.3, { mounted = true }), 1.3)
    Expect.equal(state.travel.flying, true)
    Expect.near(state.command.vertical, 1.0)
end

function Tests.category_filter_changes_the_default_destination()
    local session = build({ ["pilot.category"] = "black_marketeer" })
    session:frame(at_map(0, 0, 1.0), 1.0)
    Expect.equal(session:destination().id, "middle")
end

function Tests.choosing_a_destination_while_travelling_retargets()
    local session, saved = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    session:select_destination("far")
    local state = session:frame(at_map(0, 0, 1.1), 1.1)
    Expect.equal(state.travel.name, "Far")
    Expect.equal(state.travel.cardinal, "S")
    Expect.contains(saved[#saved], "pilot.destination=far")
end

function Tests.coordinates_match_the_in_game_map()
    local session = build()
    local state = session:frame(at_map(75.4, -439.6, 1.0), 1.0)
    Expect.equal(state.coordinates.x, 75)
    Expect.equal(state.coordinates.y, -440)
    session.settings:toggle("hud.coordinates")
    Expect.equal(session:frame(at_map(75.4, -439.6, 1.1), 1.1).coordinates, nil)
end

function Tests.hint_shows_only_at_first_and_only_with_the_menu_closed()
    local session = build()
    Expect.equal(session:frame(at_map(0, 0, 1.0), 1.0).hint, true)
    session:handle("menu")
    Expect.equal(session:frame(at_map(0, 0, 2.0), 2.0).hint, false)
    session:handle("menu")
    Expect.equal(session:frame(at_map(0, 0, 30.0), 30.0).hint, false)
end

function Tests.menu_lists_destinations_nearest_first_and_marks_the_current_one()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(view.title, "Autopilot")
    Expect.equal(view.items[1].label, "Start autopilot")
    Expect.equal(view.items[1].active, true)
    Expect.equal(view.items[3].label, "Pal Merchant - Near")
    Expect.equal(view.items[3].marked, true)
    Expect.equal(view.items[3].value_text, "46 m  N")
    Expect.equal(view.items[4].label, "Black Marketeer - Middle")
    Expect.equal(view.items[4].warning, "unverified spot")
    Expect.equal(view.destination.name, "Near")
end

function Tests.menu_navigation_changes_and_saves_settings()
    local session, saved = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    for _ = 1, 5 do
        session:handle("down")
    end
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(view.items[view.selected].label, "Travel mode")
    session:handle("right")
    Expect.equal(session.settings:get("pilot.mode"), "flying")
    Expect.contains(saved[#saved], "pilot.mode=flying")
    session:handle("down")
    session:handle("right")
    session:handle("right")
    Expect.equal(session.settings:get("pilot.cruise_height"), 80)
end

function Tests.menu_skips_planned_rows_and_wraps_around()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    session:handle("up")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(view.items[view.selected].label, "Use fast travel")
    session:handle("down")
    view = session:frame(at_map(0, 0, 1.2), 1.2).menu
    Expect.equal(view.items[view.selected].label, "Start autopilot")
end

function Tests.controller_up_from_the_first_row_reaches_the_page_names()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    session:handle("climb")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.truthy(view.tabs_focused)
    Expect.equal(view.selected, nil)
    session:handle("right")
    view = session:frame(at_map(0, 0, 1.2), 1.2).menu
    Expect.equal(view.title, "Battle")
    Expect.truthy(view.tabs_focused)
    session:handle("left")
    session:handle("confirm")
    view = session:frame(at_map(0, 0, 1.3), 1.3).menu
    Expect.equal(view.title, "Autopilot")
    Expect.falsy(view.tabs_focused)
    Expect.equal(view.items[view.selected].label, "Start autopilot")
    session:handle("down")
    session:handle("climb")
    view = session:frame(at_map(0, 0, 1.4), 1.4).menu
    Expect.falsy(view.tabs_focused)
    Expect.equal(view.items[view.selected].label, "Start autopilot")
end

function Tests.menu_keys_do_nothing_while_closed()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("right")
    Expect.equal(session.autopilot.active, false)
    session:handle("page_next")
    session:handle("menu")
    Expect.equal(session:frame(at_map(0, 0, 1.1), 1.1).menu.title, "Autopilot")
end

function Tests.pages_turn_and_planned_only_pages_have_no_selection()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    session:handle("page_next")
    Expect.equal(session:frame(at_map(0, 0, 1.05), 1.05).menu.title, "Battle")
    session:handle("page_next")
    Expect.equal(session:frame(at_map(0, 0, 1.08), 1.08).menu.title, "Automation")
    session:handle("page_next")
    Expect.equal(session:frame(at_map(0, 0, 1.09), 1.09).menu.title, "Breeding")
    session:handle("page_next")
    session:handle("page_next")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(view.title, "Alerts")
    Expect.equal(view.selected, 1)
    session:handle("page_next")
    view = session:frame(at_map(0, 0, 1.12), 1.12).menu
    Expect.equal(view.title, "Base")
    Expect.equal(view.selected, nil)
    session:handle("right")
    for _ = 1, 7 do
        session:handle("page_previous")
    end
    Expect.equal(session:frame(at_map(0, 0, 1.2), 1.2).menu.title, "Settings")
end

local function pal(slot, id, level, elements)
    return { slot = slot, id = id, level = level, elements = elements }
end

local function scouting(target)
    return {
        party = { pal(1, "SheepBall", 12, { "neutral" }), pal(2, "Kitsunebi", 10, { "fire" }) },
        target = target,
    }
end

local MAMMOREST = pal(nil, "GrassMammoth", 38, { "grass" })

function Tests.matchup_card_follows_the_scouted_target()
    local session = build()
    Expect.equal(session:scout_source(), "auto")
    Expect.equal(session:frame(at_map(0, 0, 1.0), 1.0, scouting(nil)).matchup, nil)
    local matchup = session:frame(at_map(0, 0, 1.1), 1.1, scouting(MAMMOREST)).matchup
    Expect.equal(matchup.title, "GrassMammoth Lv 38")
    Expect.equal(matchup.best.label, "Kitsunebi Lv 10")
    Expect.equal(matchup.best.verdict, "strong")
end

function Tests.matchup_card_lingers_after_the_target_is_lost()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0, scouting(MAMMOREST))
    Expect.truthy(session:frame(at_map(0, 0, 5.0), 5.0, scouting(nil)).matchup)
    Expect.truthy(session:frame(at_map(0, 0, 8.9), 8.9, nil).matchup)
    Expect.equal(session:frame(at_map(0, 0, 9.1), 9.1, scouting(nil)).matchup, nil)
end

function Tests.matchup_is_rebuilt_only_when_something_changes()
    local session = build()
    local scout = scouting(MAMMOREST)
    local first = session:frame(at_map(0, 0, 1.0), 1.0, scout).matchup
    Expect.equal(session:frame(at_map(0, 0, 1.1), 1.1, scout).matchup, first)
    local refreshed = { party = scout.party, target = pal(nil, "BluePlatypus", 9, { "water" }) }
    local second = session:frame(at_map(0, 0, 1.2), 1.2, refreshed).matchup
    Expect.equal(second.title, "BluePlatypus Lv 9")
    Expect.equal(second.best.verdict, "even")
    local regrouped = { party = { pal(1, "Kitsunebi", 10, { "fire" }) }, target = refreshed.target }
    Expect.equal(session:frame(at_map(0, 0, 1.3), 1.3, regrouped).matchup.best.verdict, "weak")
end

function Tests.matchup_card_can_be_turned_off()
    local session = build({ ["battle.card"] = false })
    Expect.equal(session:scout_source(), nil)
    Expect.equal(session:frame(at_map(0, 0, 1.0), 1.0, scouting(MAMMOREST)).matchup, nil)
    session.settings:toggle("battle.card")
    Expect.truthy(session:frame(at_map(0, 0, 1.1), 1.1, scouting(MAMMOREST)).matchup)
    session.settings:toggle("battle.card")
    Expect.equal(session:frame(at_map(0, 0, 1.2), 1.2, scouting(nil)).matchup, nil)
    session.settings:toggle("battle.card")
    Expect.equal(session:frame(at_map(0, 0, 1.3), 1.3, scouting(nil)).matchup, nil)
end

function Tests.manual_elements_rank_the_party_without_a_target()
    local session = build({ ["battle.source"] = "manual", ["battle.manual_first"] = "grass", ["battle.manual_second"] = "ice" })
    Expect.equal(session:scout_source(), "manual")
    local matchup = session:frame(at_map(0, 0, 1.0), 1.0, scouting(nil)).matchup
    Expect.equal(matchup.title, "Manual target")
    Expect.equal(matchup.elements, "Grass / Ice")
    Expect.equal(matchup.best.detail, "Deals x4 with Fire, takes x0.5")
    Expect.equal(session:frame(at_map(0, 0, 1.1), 1.1, nil).matchup.note, "Could not read your party yet.")
end

function Tests.battle_page_switches_source_and_edits_manual_elements()
    local session, saved = build()
    session:frame(at_map(0, 0, 1.0), 1.0, scouting(nil))
    session:handle("menu")
    session:handle("page_next")
    local view = session:frame(at_map(0, 0, 1.1), 1.1, scouting(nil)).menu
    Expect.equal(view.title, "Battle")
    Expect.equal(view.items[1].label, "Matchup card")
    Expect.equal(view.items[1].on, true)
    Expect.equal(view.items[2].value_text, "Automatic")
    Expect.equal(view.items[3].label, "Target")
    Expect.equal(view.items[3].value_text, "Look at a Pal")
    Expect.equal(#view.items, 3)

    session:handle("down")
    session:handle("right")
    view = session:frame(at_map(0, 0, 1.15), 1.15, scouting(nil)).menu
    Expect.equal(view.items[2].value_text, "Pal I aim at")
    Expect.equal(view.items[3].value_text, "Aim at a Pal")
    session:handle("right")
    view = session:frame(at_map(0, 0, 1.2), 1.2, scouting(nil)).menu
    Expect.equal(view.items[2].value_text, "Pal in view")
    Expect.equal(view.items[3].value_text, "Look at a Pal")
    session:handle("right")
    Expect.equal(session.settings:get("battle.source"), "manual")
    Expect.contains(saved[#saved], "battle.source=manual")

    session:handle("down")
    session:handle("right")
    session:handle("down")
    session:handle("left")
    view = session:frame(at_map(0, 0, 1.3), 1.3, scouting(nil)).menu
    Expect.equal(view.items[3].label, "Enemy element")
    Expect.equal(view.items[3].value_text, "Water")
    Expect.equal(view.items[4].value_text, "Dragon")
    Expect.equal(view.items[5].value_text, "Manual target - Water / Dragon")
    Expect.equal(view.items[6].label, "Weakness")
    Expect.equal(view.items[6].value_text, "Weak to Electric, Ice")
    Expect.equal(view.items[7].label, "Best pick")
    Expect.equal(view.items[7].value_text, "SheepBall Lv 12 (even)")
end

function Tests.a_game_that_hides_its_pals_is_reported_once_on_screen()
    local session = build()
    local blind = { party = {}, target = nil, blind = true }
    Expect.equal(session:frame(at_map(0, 0, 1.0), 1.0, blind).notice, nil)
    Expect.equal(session:frame(at_map(0, 0, 20.0), 20.0, blind).notice, nil)
    local notice = session:frame(at_map(0, 0, 21.5), 21.5, blind).notice
    Expect.contains(notice, "Matchup card cannot find Pals")
    Expect.contains(session:frame(at_map(0, 0, 30.0), 30.0, blind).notice, "UE4SS.log")
    Expect.equal(session:frame(at_map(0, 0, 32.0), 32.0, blind).notice, nil)
    Expect.equal(session:frame(at_map(0, 0, 90.0), 90.0, blind).notice, nil)
end

function Tests.short_blind_spells_and_a_disabled_card_stay_quiet()
    local session = build()
    local blind, fine = { party = {}, blind = true }, { party = {}, blind = false }
    session:frame(at_map(0, 0, 1.0), 1.0, blind)
    session:frame(at_map(0, 0, 15.0), 15.0, fine)
    Expect.equal(session:frame(at_map(0, 0, 25.0), 25.0, blind).notice, nil)
    Expect.equal(session:frame(at_map(0, 0, 40.0), 40.0, blind).notice, nil)

    local off = build({ ["battle.card"] = false })
    off:frame(at_map(0, 0, 1.0), 1.0, blind)
    Expect.equal(off:frame(at_map(0, 0, 60.0), 60.0, blind).notice, nil)
end

function Tests.battle_page_shows_the_live_target_and_the_off_state()
    local session = build()
    session:handle("menu")
    session:handle("page_next")
    local view = session:frame(at_map(0, 0, 1.0), 1.0, scouting(MAMMOREST)).menu
    Expect.equal(view.items[3].value_text, "GrassMammoth Lv 38 - Grass")
    Expect.equal(view.items[4].value_text, "Weak to Fire")
    Expect.equal(view.items[5].value_text, "Kitsunebi Lv 10 (strong)")
    session:handle("right")
    view = session:frame(at_map(0, 0, 1.1), 1.1, scouting(MAMMOREST)).menu
    Expect.equal(view.items[1].on, false)
    Expect.equal(view.items[3].value_text, "Card is off")
    Expect.equal(#view.items, 3)
end

local STATUES = {
    points = {
        { id = "Start", name = "Start Statue", map = "palpagos", map_x = 0.0, map_y = 2.0 },
        { id = "Goal", name = "Goal Statue", map = "palpagos", map_x = 0.0, map_y = -198.0 },
    },
}
for _, point in ipairs(STATUES.points) do
    point.x, point.y = Geometry.map_to_world(point.map_x, point.map_y)
    point.z = 0.0
end

local function build_with_statues(values, unlocked)
    values = values or {}
    if values["pilot.destination"] == nil then
        values["pilot.destination"] = "far"
    end
    local session = Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        teleports = Teleports.new(STATUES),
        version = "test",
    })
    local states = nil
    if unlocked then
        states = {}
        for _, id in ipairs(unlocked) do
            states[id] = true
        end
    end
    return session, { states = states }
end

local function start_trip(session, network)
    session:frame(at_map(0, 0, 1.0), 1.0, nil, network)
    session:handle("autopilot")
    return session:frame(at_map(0, 0, 1.1), 1.1, nil, network)
end

function Tests.a_long_trip_heads_for_the_nearest_statue_first()
    local session, network = build_with_statues(nil, { "Goal" })
    local state = start_trip(session, network)
    Expect.equal(state.notice, "Heading to the fast travel at Start Statue")
    Expect.equal(state.travel.name, "Start Statue")
    Expect.equal(state.travel.category_label, "Fast Travel")
    Expect.equal(state.travel.icon, nil)
    Expect.equal(state.trip.stage, "to_entry")
    Expect.equal(state.trip.entry, "Start Statue")
    Expect.equal(state.trip.exit, "Goal Statue")
    Expect.equal(state.trip.exit_coordinates, "0, -198")
    Expect.equal(state.trip.destination, "Far")
end

function Tests.at_the_statue_it_waits_and_says_where_to_travel()
    local session, network = build_with_statues(nil, { "Goal" })
    start_trip(session, network)
    local state = session:frame(at_map(0, 2, 5.0), 5.0, nil, network)
    Expect.equal(state.notice, "Fast travel to Goal Statue")
    Expect.equal(state.command, nil)
    Expect.equal(state.travel, nil)
    Expect.equal(state.trip.stage, "at_entry")
    Expect.equal(session.autopilot.active, false)
    Expect.equal(session:travelling(), true)
    state = session:frame(at_map(0.02, 2, 9.0), 9.0, nil, network)
    Expect.equal(state.trip.stage, "at_entry")
    Expect.equal(state.command, nil)
end

function Tests.after_the_teleport_it_continues_to_the_destination_on_its_own()
    local session, network = build_with_statues(nil, { "Goal" })
    start_trip(session, network)
    session:frame(at_map(0, 2, 5.0), 5.0, nil, network)
    Expect.equal(session:frame(nil, 6.0, nil, network).trip.stage, "at_entry")
    Expect.equal(session:frame(nil, 12.0, nil, network).trip.stage, "at_entry")
    local state = session:frame(at_map(0, -198, 14.0), 14.0, nil, network)
    Expect.equal(state.notice, "Continuing to Far")
    Expect.equal(state.trip.stage, "to_destination")
    state = session:frame(at_map(0, -198.1, 14.1), 14.1, nil, network)
    Expect.equal(state.travel.name, "Far")
    Expect.truthy(state.command.forward > 0)
    state = session:frame(at_map(0, -200, 16.0), 16.0, nil, network)
    Expect.equal(state.notice, "Arrived at Far")
    Expect.equal(state.trip, nil)
    Expect.equal(session:travelling(), false)
end

function Tests.picking_another_statue_still_continues_from_wherever_you_land()
    local session, network = build_with_statues(nil, { "Goal" })
    start_trip(session, network)
    session:frame(at_map(0, 2, 5.0), 5.0, nil, network)
    local state = session:frame(at_map(40, -120, 8.0), 8.0, nil, network)
    Expect.equal(state.notice, "Continuing to Far")
    Expect.equal(session:frame(at_map(40, -120.1, 8.1), 8.1, nil, network).travel.name, "Far")
end

function Tests.walking_away_from_the_statue_cancels_the_trip()
    local session, network = build_with_statues(nil, { "Goal" })
    start_trip(session, network)
    session:frame(at_map(0, 2, 5.0), 5.0, nil, network)
    local state
    for step = 1, 5 do
        state = session:frame(at_map(step * 8.0, 2, 5.0 + step), 5.0 + step, nil, network)
        Expect.equal(state.trip ~= nil, step < 5)
    end
    Expect.equal(state.notice, "Trip cancelled")
    Expect.equal(state.trip, nil)
    Expect.equal(session:travelling(), false)
    Expect.equal(session:frame(at_map(0, -198, 20.0), 20.0, nil, network).command, nil)
end

function Tests.the_autopilot_key_and_stop_key_end_a_waiting_trip()
    for _, action in ipairs({ "autopilot", "stop" }) do
        local session, network = build_with_statues(nil, { "Goal" })
        start_trip(session, network)
        session:frame(at_map(0, 2, 5.0), 5.0, nil, network)
        session:handle(action)
        local state = session:frame(at_map(0, 2, 5.1), 5.1, nil, network)
        Expect.equal(state.trip, nil)
        Expect.equal(session:travelling(), false)
        Expect.equal(session:frame(at_map(0, -198, 9.0), 9.0, nil, network).command, nil)
    end
end

function Tests.trips_stay_direct_when_fast_travel_cannot_help()
    local cases = {
        { values = { ["pilot.fast_travel"] = false }, unlocked = { "Goal" } },
        { values = {}, unlocked = nil },
        { values = {}, unlocked = {} },
        { values = { ["pilot.destination"] = "near" }, unlocked = { "Start", "Goal" } },
    }
    for _, case in ipairs(cases) do
        local session, network = build_with_statues(case.values, case.unlocked)
        local state = start_trip(session, network)
        Expect.equal(state.trip, nil)
        Expect.contains(state.notice, "Heading to ")
        Expect.falsy(state.notice:find("fast travel", 1, true), "unexpected fast travel leg")
    end
end

function Tests.the_statue_list_is_only_asked_for_while_the_option_is_on()
    local session = build_with_statues(nil, { "Goal" })
    Expect.equal(session:wants_teleports(), true)
    session.settings:toggle("pilot.fast_travel")
    Expect.equal(session:wants_teleports(), false)
    Expect.equal(build():wants_teleports(), false)
end

function Tests.changing_the_destination_mid_trip_plans_again()
    local session, network = build_with_statues(nil, { "Goal" })
    start_trip(session, network)
    session:select_destination("near")
    local state = session:frame(at_map(0, 0, 1.2), 1.2, nil, network)
    Expect.equal(state.notice, "Heading to Near")
    Expect.equal(state.trip, nil)
    Expect.equal(state.travel.name, "Near")
    session:select_destination("far")
    state = session:frame(at_map(0, 0, 1.3), 1.3, nil, network)
    Expect.equal(state.travel.name, "Start Statue")
    Expect.equal(state.trip.stage, "to_entry")
end

function Tests.autopilot_page_reports_the_planned_route_and_unlocked_statues()
    local session, network = build_with_statues(nil, { "Goal" })
    session:frame(at_map(0, 0, 1.0), 1.0, nil, network)
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1, nil, network).menu
    local rows = {}
    for _, item in ipairs(view.items) do
        rows[item.label] = item
    end
    Expect.equal(rows["Use fast travel"].on, true)
    Expect.equal(rows["Use fast travel"].section, "Fast travel")
    Expect.equal(rows["Route"].value_text, "Start Statue > Goal Statue, saves 900 m")
    Expect.equal(rows["Statues unlocked"].value_text, "1 of 2")

    rows["Use fast travel"].change()
    view = session:frame(at_map(0, 0, 1.2), 1.2, nil, network).menu
    for _, item in ipairs(view.items) do
        rows[item.label] = item
    end
    Expect.equal(rows["Use fast travel"].on, false)
    Expect.equal(rows["Route"].value_text, "Direct")
    Expect.equal(rows["Statues unlocked"].value_text, "Off")
end

function Tests.route_row_explains_why_a_trip_is_direct()
    local expectations = {
        { unlocked = nil, text = "Direct, statue list not readable", count = "Not readable" },
        { unlocked = {}, text = "Direct, no statue unlocked yet", count = "0 of 2" },
        { unlocked = { "Start" }, text = "Direct, walking is shorter", count = "1 of 2" },
    }
    for _, expected in ipairs(expectations) do
        local session, network = build_with_statues(nil, expected.unlocked)
        session:frame(at_map(0, 0, 1.0), 1.0, nil, network)
        session:handle("menu")
        local view = session:frame(at_map(0, 0, 1.1), 1.1, nil, network).menu
        for _, item in ipairs(view.items) do
            if item.label == "Route" then
                Expect.equal(item.value_text, expected.text)
            elseif item.label == "Statues unlocked" then
                Expect.equal(item.value_text, expected.count)
            end
        end
    end
end

function Tests.statues_are_their_own_destination_list_with_lock_warnings()
    local session, network = build_with_statues({ ["pilot.destination"] = "", ["pilot.category"] = "fast_travel" }, { "Goal" })
    session:frame(at_map(0, 0, 1.0), 1.0, nil, network)
    Expect.equal(session:destination().name, "Start Statue")
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1, nil, network).menu
    Expect.equal(view.items[2].value_text, "Fast Travel")
    Expect.equal(view.items[3].name, "Start Statue")
    Expect.equal(view.items[3].warning, "not unlocked yet")
    Expect.equal(view.items[3].marked, true)
    Expect.equal(view.items[4].name, "Goal Statue")
    Expect.equal(view.items[4].warning, nil)

    local everything = build_with_statues({ ["pilot.destination"] = "" }, { "Goal" })
    everything:frame(at_map(0, 0, 1.0), 1.0, nil, network)
    Expect.equal(everything:destination().id, "near")
end

local function world_at(map_x, map_y)
    local x, y = Geometry.map_to_world(map_x, map_y)
    return math.floor(x), math.floor(y)
end

local function pal_data()
    local near_x, near_y = world_at(0, 30)
    local far_x, far_y = world_at(0, -150)
    local alpha_x, alpha_y = world_at(60, 0)
    local lamb_x, lamb_y = world_at(5, 5)
    return {
        species = {
            { code = "Kitsunebi", areas = { far_x, far_y, 7, near_x, near_y, 3 }, alphas = {} },
            { code = "Anubis", areas = {}, alphas = { alpha_x, alpha_y, 55 } },
            { code = "SheepBall", areas = { lamb_x, lamb_y, 1 }, alphas = {} },
        },
    }
end

local PAL_NAMES = { names = { Kitsunebi = "Foxparks", Anubis = "Anubis", SheepBall = "Lamball" } }

local function build_with_pals(values)
    local saved = {}
    local session = Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        spawns = Spawns.new(pal_data(), Paldex.new(PAL_NAMES)),
        version = "test",
        save = function(text) saved[#saved + 1] = text end,
    })
    return session, saved
end

local function row(view, label)
    for _, item in ipairs(view.items) do
        if item.label == label then
            return item
        end
    end
    return nil
end

function Tests.a_pal_can_be_the_destination_and_its_nearest_area_is_the_default()
    local session = build_with_pals({ ["pilot.category"] = "pal", ["pilot.pal"] = "Kitsunebi" })
    session:frame(at_map(0, 0, 1.0), 1.0)
    local target = session:destination()
    Expect.equal(target.id, "pal:Kitsunebi:2")
    Expect.equal(target.name, "Foxparks")
    session:handle("autopilot")
    local state = session:frame(at_map(0, 0, 1.1), 1.1)
    Expect.equal(state.notice, "Heading to Foxparks")
    Expect.equal(state.travel.name, "Foxparks")
    Expect.equal(state.travel.category_label, "Pal")
    Expect.contains(state.travel.icon, "T_Kitsunebi_icon_normal")
    Expect.near(state.travel.distance_m, 137.7, 0.5)
    Expect.equal(session:frame(at_map(0, 30, 9.0), 9.0).notice, "Arrived at Foxparks")
end

function Tests.the_pal_picker_sits_above_the_places_where_that_pal_appears()
    local session, saved = build_with_pals({ ["pilot.category"] = "pal", ["pilot.pal"] = "Kitsunebi" })
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(view.items[2].value_text, "Pal")
    Expect.equal(view.items[3].label, "Letter")
    Expect.equal(view.items[3].value_text, "F")
    Expect.equal(view.items[4].label, "Pal")
    Expect.equal(view.items[4].value_text, "Foxparks")
    Expect.equal(view.items[5].kind, "destination")
    Expect.equal(view.items[5].name, "Foxparks")
    Expect.equal(view.items[5].description, "3 spawn points")
    Expect.equal(view.items[5].value_text, "138 m  N")
    Expect.equal(view.items[5].marked, true)
    Expect.equal(view.items[6].description, "7 spawn points")
    Expect.equal(view.items[7].label, "Travel mode")

    view.items[4].change(1)
    Expect.equal(session.settings:get("pilot.pal"), "SheepBall")
    Expect.contains(saved[#saved], "pilot.pal=SheepBall")
    view = session:frame(at_map(0, 0, 1.2), 1.2).menu
    Expect.equal(view.items[3].value_text, "L")
    Expect.equal(view.items[5].name, "Lamball")
    Expect.equal(view.items[5].description, "1 spawn point")
    Expect.equal(view.items[6].label, "Travel mode")

    view.items[3].change(1)
    view = session:frame(at_map(0, 0, 1.3), 1.3).menu
    Expect.equal(view.items[4].value_text, "Anubis")
    Expect.equal(view.items[5].name, "Alpha Anubis Lv 55")
    Expect.equal(view.items[5].description, "Alpha boss")
    Expect.equal(view.destination.name, "Alpha Anubis Lv 55")
    Expect.equal(view.destination.category, "pal")
end

function Tests.picking_one_spawn_area_is_remembered_until_the_pal_changes()
    local session, saved = build_with_pals({ ["pilot.category"] = "pal", ["pilot.pal"] = "Kitsunebi" })
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    view.items[6].change()
    Expect.equal(session.settings:get("pilot.destination"), "pal:Kitsunebi:1")
    Expect.contains(saved[#saved], "pilot.destination=pal:Kitsunebi:1")
    Expect.equal(session:destination().id, "pal:Kitsunebi:1")
    view = session:frame(at_map(0, 0, 1.2), 1.2).menu
    Expect.equal(view.items[6].marked, true)
    Expect.equal(view.items[5].marked, false)
    view.items[4].change(-1)
    Expect.equal(session.settings:get("pilot.destination"), "")
    Expect.equal(session:destination().name, "Alpha Anubis Lv 55")
end

function Tests.pals_stay_out_of_the_other_lists_and_of_the_entry_list()
    local session = build_with_pals()
    session:frame(at_map(0, 0, 1.0), 1.0)
    Expect.equal(session:destination().id, "near")
    Expect.equal(#session.catalog.entries, 3)
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1).menu
    Expect.equal(row(view, "Letter"), nil)
    Expect.equal(row(view, "Pal"), nil)
    Expect.equal(build():frame(at_map(0, 0, 1.0), 1.0).menu, nil)

    local unset = build_with_pals({ ["pilot.category"] = "pal" })
    unset:frame(at_map(0, 0, 1.0), 1.0)
    Expect.equal(unset:destination().name, "Alpha Anubis Lv 55")
end

local function with_bases(states, bases, rules)
    local network = { rules = rules, bases = {} }
    if states then
        network.states = {}
        for _, id in ipairs(states) do
            network.states[id] = true
        end
    end
    for _, base in ipairs(bases or {}) do
        local x, y = Geometry.map_to_world(base[2], base[3])
        network.bases[#network.bases + 1] = { name = base[1], x = x, y = y, z = 0.0 }
    end
    return network
end

function Tests.a_base_near_the_destination_is_used_as_the_way_out()
    local session = build_with_statues()
    local network = with_bases(nil, { { "Outpost", 0, -197 } })
    local state = start_trip(session, network)
    Expect.equal(state.notice, "Heading to the fast travel at Start Statue")
    Expect.equal(state.trip.exit, "Outpost")
    Expect.equal(state.trip.entry_is_base, false)
    Expect.equal(state.trip.exit_coordinates, "0, -197")
end

function Tests.a_base_near_the_player_is_used_as_the_way_in()
    local session = build_with_statues()
    local network = with_bases({ "Goal" }, { { "", 0, 1 } })
    local state = start_trip(session, network)
    Expect.equal(state.notice, "Heading to the fast travel at Base 1")
    Expect.equal(state.travel.name, "Base 1")
    Expect.equal(state.travel.category_label, "Fast Travel")
    Expect.equal(state.trip.entry_is_base, true)
    Expect.equal(state.trip.exit, "Goal Statue")
    state = session:frame(at_map(0, 1, 5.0), 5.0, nil, network)
    Expect.equal(state.notice, "Fast travel to Goal Statue")
    Expect.equal(state.trip.stage, "at_entry")
end

function Tests.bases_are_listed_with_the_statues_and_follow_the_game()
    local session = build_with_statues({ ["pilot.destination"] = "", ["pilot.category"] = "fast_travel" })
    local network = with_bases({ "Goal" }, { { "Outpost", 0, 1 } })
    session:frame(at_map(0, 0, 1.0), 1.0, nil, network)
    Expect.equal(#session.catalog.entries, 6)
    Expect.equal(session:destination().name, "Outpost")
    session:handle("menu")
    local view = session:frame(at_map(0, 0, 1.1), 1.1, nil, network).menu
    Expect.equal(view.items[3].name, "Outpost")
    Expect.equal(view.items[3].warning, nil)
    Expect.equal(view.items[4].name, "Start Statue")
    Expect.equal(row(view, "Statues unlocked").value_text, "1 of 2")

    local moved = with_bases({ "Goal" }, { { "Outpost", 0, -100 }, { "Second", 3, 3 } })
    session:frame(at_map(0, 0, 1.2), 1.2, nil, moved)
    Expect.equal(#session.catalog.entries, 7)
    Expect.equal(session:destination().name, "Start Statue")
    session:frame(at_map(0, 0, 1.3), 1.3, nil, with_bases({ "Goal" }, {}))
    Expect.equal(#session.catalog.entries, 5)
    Expect.equal(session.catalog:find("fast_travel:base:1"), nil)
end

function Tests.world_rules_for_fast_travel_shape_the_route()
    local off = build_with_statues()
    local network = with_bases({ "Goal" }, {}, { enabled = false, only_bases = false })
    Expect.equal(start_trip(off, network).trip, nil)
    off:handle("menu")
    Expect.equal(row(off:frame(at_map(0, 0, 1.2), 1.2, nil, network).menu, "Route").value_text, "Direct, fast travel is off in this world")

    local only = build_with_statues()
    local bases_only = with_bases({ "Goal" }, { { "Home", 0, 1 }, { "Outpost", 0, -190 } }, { enabled = true, only_bases = true })
    local state = start_trip(only, bases_only)
    Expect.equal(state.trip.entry, "Home")
    Expect.equal(state.trip.exit, "Outpost")
end

local LAKE = {
    "00000000000",
    "00000000000",
    "00000000000",
    "00000000000",
    "00.......00",
    "00.......00",
    "00.......00",
    "00000000000",
    "00000000000",
    "00000000000",
    "00000000000",
}

local function lake_terrain()
    local top = select(1, Geometry.map_to_world(0, 0)) + 10000.0
    local left = select(2, Geometry.map_to_world(0, 0)) - 55000.0
    return Terrain.new({
        min_x = top - 110000.0, max_x = top, min_y = left, max_y = left + 110000.0,
        size = 11, height_step = 10.0, rows = LAKE,
    })
end

local function build_with_lake(values)
    values = values or {}
    values["pilot.destination"] = "far"
    return Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        terrain = lake_terrain(),
        version = "test",
    })
end

function Tests.on_foot_the_walk_goes_around_water_instead_of_straight_through()
    local session = build_with_lake()
    Expect.equal(session.terrain:kind(Geometry.map_to_world(0, 0)), "land")
    Expect.equal(session.terrain:kind(Geometry.map_to_world(0, -100)), "water")
    Expect.equal(session.terrain:kind(Geometry.map_to_world(0, -200)), "land")
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    local state = session:frame(at_map(0, 0, 1.1), 1.1)
    Expect.truthy(#session.autopilot.waypoints >= 1, "expected waypoints around the lake")
    Expect.truthy(state.travel.distance_m > 918.0 * 1.05, "the path should be longer than the straight line: " .. state.travel.distance_m)
    Expect.truthy(state.travel.distance_m < 918.0 * 1.8, "the detour is unreasonably long: " .. state.travel.distance_m)
    Expect.truthy(math.abs(math.abs(state.travel.relative) - 180.0) > 10.0, "still heading straight for the lake")
    Expect.equal(state.travel.cardinal, "S")
    for _, waypoint in ipairs(session.autopilot.waypoints) do
        Expect.equal(session.terrain:kind(waypoint.x, waypoint.y), "land")
    end
end

function Tests.straight_lines_remain_for_flying_and_when_the_option_is_off()
    local cases = {
        { ["pilot.terrain"] = false },
        { ["pilot.mode"] = "flying" },
    }
    for _, values in ipairs(cases) do
        local session = build_with_lake(values)
        session:frame(at_map(0, 0, 1.0, { mounted = true }), 1.0)
        session:handle("autopilot")
        local state = session:frame(at_map(0, 0, 1.1, { mounted = true }), 1.1)
        Expect.equal(#session.autopilot.waypoints, 0)
        Expect.near(state.travel.distance_m, 918.0, 0.5)
        Expect.near(math.abs(state.travel.relative), 180.0, 0.01)
    end
    Expect.equal(build():uses_terrain(), false)
end

function Tests.the_route_is_planned_once_per_place_and_setting()
    local session = build_with_lake()
    local sample = at_map(0, 0, 1.0)
    session:frame(sample, 1.0)
    local target = session:destination()
    local first = session:plan(sample, target)
    Expect.equal(session:plan(at_map(0.5, -0.5, 1.1), target), first)
    Expect.truthy(first.direct_effort >= first.direct, "effort should never be below the length")
    Expect.truthy(first.direct > 918.0 * 100.0, "expected the planned length, not the straight line")
    Expect.truthy(session:plan(at_map(0, -60, 1.2), target) ~= first, "a new place needs a new plan")
    local again = session:plan(sample, target)
    session:persist()
    Expect.truthy(session:plan(sample, target) ~= again, "a changed setting needs a new plan")
end

function Tests.selecting_a_destination_row_starts_nothing_but_remembers_it()
    local session = build()
    session:frame(at_map(0, 0, 1.0), 1.0)
    session:handle("menu")
    session:handle("down")
    session:handle("down")
    session:handle("down")
    session:handle("right")
    Expect.equal(session.settings:get("pilot.destination"), "middle")
    Expect.equal(session.autopilot.active, false)
end

return Tests
