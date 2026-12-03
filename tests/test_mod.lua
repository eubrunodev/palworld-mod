local Expect = require("expect")
local FakeGame = require("fake_game")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"

local QUIET_ALERTS = "alerts.rare=false\nalerts.raid=false\nalerts.care=false\nalerts.egg=false\n"

local function boot(options)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = options.files or {}
    options.files[SETTINGS_FILE] = QUIET_ALERTS .. (options.files[SETTINGS_FILE] or "")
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

function Tests.loads_hooks_the_hud_and_binds_every_key()
    local world = boot()
    Expect.truthy(logged(world, "HUD hook registered"))
    Expect.truthy(logged(world, "loaded v0.1.0"))
    Expect.falsy(logged(world, "could not bind"))
    for _, code in ipairs({ "INS", "F8", "F10", "UP_ARROW", "DOWN_ARROW", "LEFT_ARROW", "RIGHT_ARROW", "PAGE_UP", "PAGE_DOWN" }) do
        Expect.truthy(world.binds[code], "missing bind " .. code)
    end
    world.frame()
    Expect.truthy(logged(world, "drawing at 1920x1080"))
    Expect.falsy(logged(world, "frame error"))
    Expect.truthy(world.shows("75, -440"))
    Expect.truthy(world.shows("Mouse button 4 opens Encosted Menu"))
end

function Tests.f8_walks_the_character_to_the_nearest_merchant()
    local world = boot()
    world.frame()
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("AUTOPILOT - ON FOOT"))
    Expect.truthy(world.shows("Small Settlement"))
    world.frame()
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    local arrived = world.run(60, function() return world.shows("Arrived at Small Settlement") end)
    Expect.truthy(arrived, "never arrived")
    local target_x, target_y = Geometry.map_to_world(76.0, -474.2)
    Expect.truthy(Geometry.distance(world.x, world.y, target_x, target_y) <= 600.0, "stopped too far from the merchant")
    Expect.equal(world.jumps, 0)
    world.frame()
    Expect.falsy(world.shows("AUTOPILOT"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.f8_again_hands_control_back()
    local world = boot()
    world.frame()
    world.press("F8")
    world.run(2)
    world.press("F8")
    world.frame()
    local x, y = world.x, world.y
    world.run(2)
    Expect.equal(world.x, x)
    Expect.equal(world.y, y)
end

function Tests.blocked_character_jumps_then_stops()
    local world = boot({ blocked = true })
    world.frame()
    world.press("F8")
    local stuck = world.run(10, function() return world.shows("Stuck on the way to") end)
    Expect.truthy(stuck, "never reported being stuck")
    Expect.truthy(world.jumps >= 3)
end

function Tests.menu_opens_navigates_and_saves()
    local world = boot()
    world.frame()
    world.press("INS")
    world.frame()
    for _, fragment in ipairs({ "ENCOSTED", "Autopilot", "Start autopilot", "Small Settlement", "Destination: Small Settlement" }) do
        Expect.truthy(world.shows(fragment), "menu is missing " .. fragment)
    end
    Expect.falsy(world.shows("Mouse button 4 opens Encosted Menu"))
    for _ = 1, 8 do
        world.press("DOWN_ARROW")
    end
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Flying mount"))
    Expect.contains(world.saved(), "pilot.mode=flying")
    world.press("PAGE_DOWN")
    world.frame()
    Expect.truthy(world.shows("Matchup card"))
    world.press("PAGE_DOWN")
    world.frame()
    Expect.truthy(world.shows("Auto hunt"))
    Expect.truthy(world.shows("Capture weakened"))
    world.press("UP_ARROW")
    world.frame()
    Expect.truthy(world.shows("Work without holding"))
    Expect.truthy(world.shows("SOON"))
    world.press("INS")
    world.frame()
    Expect.falsy(world.shows("ENCOSTED"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.saved_settings_are_loaded_on_start()
    local world = boot({ files = { [SETTINGS_FILE] = "pilot.mode=flying\npilot.cruise_height=40\n" } })
    world.frame()
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("Mount your flying Pal first"))
end

function Tests.flying_mode_climbs_while_heading_to_the_target()
    local world = boot({ mounted = true, files = { [SETTINGS_FILE] = "pilot.mode=flying\npilot.cruise_height=40\n" } })
    world.frame()
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("AUTOPILOT - FLYING"))
    world.run(14)
    Expect.truthy(world.z >= 4000.0 - 210.0, "did not climb: " .. world.z)
    Expect.truthy(world.z <= 4000.0 + 610.0, "climbed too far: " .. world.z)
    Expect.equal(world.jumps, 0)
end

function Tests.f10_stops_everything()
    local world = boot()
    world.frame()
    world.press("F8")
    world.run(1)
    world.press("F10")
    world.frame()
    Expect.truthy(world.shows("Everything stopped"))
    local x = world.x
    world.run(1)
    Expect.equal(world.x, x)
end

local NEUTRAL, FIRE, WATER, GRASS, ICE = 1, 2, 3, 4, 6
local FIRE_SKILL, NEUTRAL_SKILL, GRASS_SKILL = 12, 11, 14

local function party()
    return {
        { id = "SheepBall", level = 12, elements = { NEUTRAL }, skills = { NEUTRAL_SKILL } },
        { id = "Kitsunebi", level = 10, elements = { FIRE }, skills = { FIRE_SKILL, 30 }, nickname = "Fofo" },
        { id = "Penguin", level = 15, elements = { WATER, ICE }, fainted = true },
    }
end

local function mammorest(extra)
    local spec = { id = "BOSS_GrassMammoth", level = 38, elements = { GRASS }, skills = { GRASS_SKILL }, ahead = 12.0 }
    for key, value in pairs(extra or {}) do
        spec[key] = value
    end
    return spec
end

local AIM_ONLY = "battle.source=aim\n"

local function battle_lines(world)
    local lines = 0
    for _, line in ipairs(world.logs) do
        if line:find("battle:", 1, true) then
            lines = lines + 1
        end
    end
    return lines
end

function Tests.the_card_appears_on_its_own_with_no_key_pressed_and_the_menu_closed()
    local world = boot({ party = party(), wild = { mammorest() } })
    world.run(1)
    Expect.falsy(world.shows("ENCOSTED"))
    for _, fragment in ipairs({ "MATCHUP", "Mammorest Lv 38", "Weak to Fire", "BEST PICK - SLOT 2", "Fofo (Foxparks) Lv 10" }) do
        Expect.truthy(world.shows(fragment), "card is missing " .. fragment)
    end
    Expect.truthy(world.listings.game >= 1)
    Expect.equal(world.searches.PalMonsterCharacter, nil)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_card_is_gone_when_no_wild_pal_is_around()
    local world = boot({ party = party() })
    world.run(2)
    Expect.falsy(world.shows("MATCHUP"))
    Expect.falsy(world.shows("Matchup card cannot find Pals"))
end

function Tests.the_pal_fighting_you_is_used_even_when_it_is_behind_you()
    local world = boot({
        party = party(),
        wild = { mammorest({ ahead = -8.0 }), { id = "BluePlatypus", level = 4, elements = { WATER }, ahead = -20.0 } },
    })
    world.run(1)
    Expect.falsy(world.shows("MATCHUP"))
    world.fight(1)
    world.run(0.5)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.truthy(world.shows("BEST PICK - SLOT 2"))
end

function Tests.the_crosshair_wins_over_the_fight_and_the_fight_over_the_view()
    local world = boot({
        party = party(),
        wild = {
            { id = "BluePlatypus", level = 4, elements = { WATER }, ahead = 10.0 },
            mammorest({ ahead = -8.0 }),
            { id = "ElecCat", level = 6, elements = { 5 }, ahead = 5.0, side = 30.0 },
        },
    })
    world.run(1)
    Expect.truthy(world.shows("Fuack Lv 4"))
    world.fight(2)
    world.run(0.5)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    world.aim(3)
    world.run(0.5)
    Expect.truthy(world.shows("Sparkit Lv 6"))
    Expect.falsy(world.shows("Mammorest Lv 38"))
end

function Tests.people_in_view_are_ignored_but_can_be_aimed_at()
    local world = boot({
        party = party(),
        wild = { { id = "Hunter_Rifle", level = 20, elements = { NEUTRAL }, human = true, ahead = 10.0 } },
    })
    world.run(1)
    Expect.falsy(world.shows("MATCHUP"))
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Hunter Rifle Lv 20"))
    Expect.truthy(world.shows("Weak to Dark"))
end

function Tests.pals_are_listed_through_the_engine_when_the_game_list_is_missing()
    local world = boot({ party = party(), wild = { mammorest() }, pal_list = false })
    world.run(1)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.equal(world.listings.game, 0)
    Expect.truthy(world.listings.engine >= 1)
    Expect.equal(world.searches.PalMonsterCharacter, nil)
end

function Tests.pals_are_found_by_object_search_as_the_last_resort_and_rarely()
    local world = boot({ party = party(), wild = { mammorest() }, pal_list = false, actor_list = false })
    world.run(70)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.truthy(world.searches.PalMonsterCharacter >= 2)
    Expect.truthy(world.searches.PalMonsterCharacter <= 3, "searched too often: " .. world.searches.PalMonsterCharacter)
    Expect.truthy(logged(world, "battle: Pals in view readable by object search"))
end

function Tests.one_broken_reader_does_not_stop_the_others()
    local world = boot({ party = party(), wild = { mammorest() }, reticle = false, battle = false })
    world.run(1)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.truthy(logged(world, "battle: aim target not readable"))
    Expect.truthy(logged(world, "battle: enemies in battle not readable"))
    Expect.falsy(world.shows("Matchup card cannot find Pals"))

    world = boot({ party = party(), wild = { mammorest() }, pal_list = false, actor_list = false, search = false })
    world.run(1)
    Expect.falsy(world.shows("MATCHUP"))
    Expect.truthy(logged(world, "battle: Pals in view not readable"))
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    world.aim(nil)
    world.fight(1)
    world.run(9)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.falsy(world.shows("Matchup card cannot find Pals"))
end

function Tests.aiming_at_a_wild_pal_shows_the_best_pick_from_the_party()
    local world = boot({ party = party(), wild = { mammorest() }, files = { [SETTINGS_FILE] = AIM_ONLY } })
    world.frame()
    Expect.falsy(world.shows("MATCHUP"))
    world.aim(1)
    world.run(0.5)
    for _, fragment in ipairs({
        "MATCHUP", "Mammorest Lv 38", "Grass", "Weak to Fire", "BEST PICK - SLOT 2", "Fofo (Foxparks) Lv 10",
        "Deals x2 with Fire, takes x0.5", "STRONG", "Lamball Lv 12", "EVEN", "Pengullet Lv 15", "FAINTED",
    }) do
        Expect.truthy(world.shows(fragment), "card is missing " .. fragment)
    end
    Expect.contains(world.textures[1], "T_GrassMammoth_icon_normal")
    Expect.contains(world.textures[2], "T_Kitsunebi_icon_normal")
    Expect.truthy(logged(world, "battle: party readable"))
    Expect.truthy(logged(world, "battle: aim target readable"))
    Expect.truthy(logged(world, "battle: skill table loaded, 10 skills"))
    Expect.falsy(logged(world, "frame error"))
    Expect.falsy(logged(world, "scan failed"))
    Expect.equal(world.searches.PalMonsterCharacter, nil)
    Expect.equal(world.listings.game, 0)
end

function Tests.the_card_lingers_then_leaves_after_looking_away()
    local world = boot({ party = party(), wild = { mammorest() }, files = { [SETTINGS_FILE] = AIM_ONLY } })
    world.aim(1)
    world.run(0.5)
    world.aim(nil)
    world.run(4)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    world.run(5)
    Expect.falsy(world.shows("MATCHUP"))
end

function Tests.your_own_pals_and_dead_ones_are_not_targets()
    local world = boot({
        party = party(),
        wild = { mammorest({ own = true }), mammorest({ base = true }), mammorest({ fainted = true }) },
    })
    for index = 1, 3 do
        world.aim(index)
        world.run(0.5)
        Expect.falsy(world.shows("MATCHUP"), "target " .. index .. " should be ignored")
    end
end

function Tests.in_view_mode_picks_the_pal_near_the_screen_center()
    local world = boot({
        party = party(),
        wild = {
            { id = "BluePlatypus", level = 4, elements = { WATER }, ahead = 10.0, side = 9.0 },
            mammorest({ ahead = 15.0, side = 1.0 }),
            { id = "Kitsunebi", level = 7, elements = { FIRE }, ahead = -6.0 },
        },
        files = { [SETTINGS_FILE] = "battle.source=view\n" },
    })
    world.run(0.6)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.falsy(world.shows("Fuack"))
    Expect.truthy(world.listings.game >= 1)
    Expect.truthy(world.listings.game <= 3, "listed too often: " .. world.listings.game)
    Expect.falsy(logged(world, "frame error"))
    world.fight(1)
    world.aim(1)
    world.run(0.6)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.falsy(world.shows("Fuack"))
end

function Tests.the_game_chart_and_localized_names_are_used_when_available()
    local world = boot({
        party = party(),
        wild = { mammorest() },
        localized = { Kitsunebi = "Raposa", BOSS_GrassMammoth = "Mamute" },
        game_chart = function(attack, first)
            if attack == FIRE and first == GRASS then
                return 3.0
            end
            return 1.0
        end,
    })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Mamute Lv 38"))
    Expect.truthy(world.shows("Fofo (Raposa) Lv 10"))
    Expect.truthy(world.shows("Deals x3 with Fire, takes x1"))
    Expect.truthy(world.shows("Lamball Lv 12"))
    Expect.truthy(logged(world, "battle: using the game's own element chart"))
end

function Tests.a_broken_game_chart_falls_back_to_the_built_in_one()
    local world = boot({ party = party(), wild = { mammorest() }, game_chart = function() return 1.0 end })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Deals x2 with Fire, takes x0.5"))
    Expect.truthy(logged(world, "battle: game element chart not readable, using the built-in chart"))
end

function Tests.without_skill_data_the_pal_elements_are_used()
    local team = party()
    team[1].skills = { FIRE_SKILL }
    local world = boot({ party = team, wild = { mammorest() }, skills = false })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Fofo (Foxparks) Lv 10"))
    Expect.truthy(world.shows("Deals x2 with Fire, takes x0.5"))
    Expect.truthy(logged(world, "battle: skill table not readable"))
end

function Tests.equipped_skills_change_the_pick()
    local team = party()
    team[1].skills = { FIRE_SKILL }
    team[2].skills = { NEUTRAL_SKILL }
    local world = boot({ party = team, wild = { mammorest() } })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("BEST PICK - SLOT 1"))
    Expect.truthy(world.shows("Lamball Lv 12"))
end

function Tests.the_summoned_pal_is_marked_as_already_out()
    local team = party()
    team[2].summoned = true
    local world = boot({ party = team, wild = { mammorest() } })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("BEST PICK - ALREADY OUT"))
end

function Tests.manual_elements_work_without_any_target()
    local world = boot({
        party = party(),
        files = { [SETTINGS_FILE] = "battle.source=manual\nbattle.manual_first=grass\nbattle.manual_second=ice\n" },
    })
    world.run(0.2)
    Expect.truthy(world.shows("Manual target"))
    Expect.truthy(world.shows("Grass / Ice"))
    Expect.truthy(world.shows("Deals x4 with Fire, takes x0.5"))
    Expect.equal(world.searches.PalMonsterCharacter, nil)
end

function Tests.the_card_survives_a_game_that_exposes_nothing()
    local world = boot({
        party = party(), wild = { mammorest() },
        utility = false, holder = false, reticle = false, actor_list = false, search = false,
    })
    world.aim(1)
    world.run(1.5)
    Expect.falsy(world.shows("MATCHUP"))
    Expect.truthy(world.shows("75, -440"))
    Expect.truthy(logged(world, "battle: party not readable"))
    Expect.truthy(logged(world, "battle: aim target not readable"))
    Expect.truthy(logged(world, "battle: enemies in battle not readable"))
    Expect.truthy(logged(world, "battle: Pals in view not readable"))
    Expect.falsy(world.shows("Matchup card cannot find Pals"))
    world.run(21)
    Expect.truthy(world.shows("Matchup card cannot find Pals in this game version. See UE4SS.log"))
    world.run(12)
    Expect.falsy(world.shows("Matchup card cannot find Pals"))
    Expect.falsy(logged(world, "frame error"))
    Expect.truthy(battle_lines(world) <= 5, "battle log is noisy: " .. battle_lines(world))
    Expect.truthy(world.searches.PalMonsterCharacter <= 8, "searched too often: " .. world.searches.PalMonsterCharacter)
end

function Tests.an_unreadable_party_still_shows_the_enemy_weakness()
    local world = boot({ party = party(), wild = { mammorest() }, holder = false })
    world.aim(1)
    world.run(0.5)
    Expect.truthy(world.shows("Mammorest Lv 38"))
    Expect.truthy(world.shows("Weak to Fire"))
    Expect.truthy(world.shows("Could not read your party yet."))
    Expect.falsy(world.shows("BEST PICK"))
    Expect.truthy(world.searches.PalOtomoHolderComponentBase <= 1, "searched for the party too often")
end

function Tests.the_party_is_found_by_search_when_the_shortcut_fails()
    local world = boot({ party = party(), wild = { mammorest() }, holder = "search" })
    world.aim(1)
    world.run(3)
    Expect.truthy(world.shows("BEST PICK - SLOT 2"))
    Expect.equal(world.searches.PalOtomoHolderComponentBase, 1)
end

function Tests.turning_the_card_off_stops_every_battle_read()
    local world = boot({ party = party(), wild = { mammorest() }, files = { [SETTINGS_FILE] = "battle.card=false\n" } })
    world.aim(1)
    world.run(1)
    Expect.falsy(world.shows("MATCHUP"))
    Expect.falsy(logged(world, "battle:"))
end

function Tests.the_battle_page_reports_the_live_matchup()
    local world = boot({ party = party(), wild = { mammorest() } })
    world.aim(1)
    world.run(0.5)
    world.press("INS")
    world.press("PAGE_DOWN")
    world.frame()
    for _, fragment in ipairs({ "Battle", "Matchup card", "Automatic", "Mammorest Lv 38 - Grass", "Weak to Fire", "Fofo (Foxparks) Lv 10 (strong)" }) do
        Expect.truthy(world.shows(fragment), "battle page is missing " .. fragment)
    end
    world.press("DOWN_ARROW")
    world.press("RIGHT_ARROW")
    world.press("RIGHT_ARROW")
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Manual elements"))
    Expect.truthy(world.shows("Enemy element"))
    Expect.contains(world.saved(), "battle.source=manual")
    Expect.falsy(logged(world, "frame error"))
end

local FAR_MERCHANT = "pal_merchant:342:358"
local TRIP_SETTINGS = "pilot.destination=" .. FAR_MERCHANT .. "\nbattle.card=false\n"

local function far_trip()
    local teleports = require("encosted.domain.teleports").new(require("encosted.data.fast_travel"))
    local start_x, start_y = Geometry.map_to_world(75.0, -440.0)
    local goal_x, goal_y = Geometry.map_to_world(341.9, 358.0)
    return {
        entry = teleports:nearest(start_x, start_y),
        exit = teleports:nearest(goal_x, goal_y),
        goal_x = goal_x,
        goal_y = goal_y,
    }
end

local function boot_trip(trip, options)
    options = options or {}
    options.speed = 3000.0
    options.unlocked = options.unlocked or { trip.exit.id }
    options.files = { [SETTINGS_FILE] = TRIP_SETTINGS .. (options.settings or "") }
    local world = boot(options)
    world.frame()
    world.press("F8")
    world.frame()
    return world
end

function Tests.a_long_trip_uses_fast_travel_from_start_to_finish()
    local trip = far_trip()
    local world = boot_trip(trip)
    Expect.truthy(world.shows("Heading to the fast travel at " .. trip.entry.name))
    for _, fragment in ipairs({ "1  GO TO", trip.entry.name, "2  FAST TRAVEL TO", trip.exit.name, "3  GO TO", "Duneshelter" }) do
        Expect.truthy(world.shows(fragment), "strip is missing " .. fragment)
    end
    Expect.truthy(logged(world, "travel: fast travel list readable"))

    local waiting = world.run(60, function() return world.shows("Open the statue and pick " .. trip.exit.name) end)
    Expect.truthy(waiting, "never reached the statue")
    Expect.truthy(Geometry.distance(world.x, world.y, trip.entry.x, trip.entry.y) <= 600.0, "stopped too far from the statue")
    local x, y = world.x, world.y
    world.run(2)
    Expect.equal(world.x, x)
    Expect.equal(world.y, y)

    world.teleport(trip.exit.x, trip.exit.y, 30)
    world.frame()
    Expect.truthy(world.shows("Continuing to Duneshelter"))
    local arrived = world.run(120, function() return world.shows("Arrived at Duneshelter") end)
    Expect.truthy(arrived, "never arrived")
    Expect.truthy(Geometry.distance(world.x, world.y, trip.goal_x, trip.goal_y) <= 600.0, "stopped too far from the merchant")
    world.frame()
    Expect.falsy(world.shows("FAST TRAVEL TO"))
    Expect.falsy(world.shows("AUTOPILOT"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_autopilot_key_cancels_a_trip_waiting_at_the_statue()
    local trip = far_trip()
    local world = boot_trip(trip)
    world.run(60, function() return world.shows("Open the statue and pick " .. trip.exit.name) end)
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("Autopilot off"))
    Expect.falsy(world.shows("FAST TRAVEL TO"))
    world.teleport(trip.exit.x, trip.exit.y, 5)
    world.run(1)
    Expect.equal(world.x, trip.exit.x)
    Expect.falsy(world.shows("Continuing to"))
end

function Tests.unlocked_statues_can_come_from_the_map_locations_instead()
    local trip = far_trip()
    local world = boot_trip(trip, { record = false, locations = true, locked = { trip.entry.id } })
    Expect.truthy(world.shows("Heading to the fast travel at " .. trip.entry.name))
    Expect.truthy(logged(world, "travel: fast travel list read from the map locations"))
end

function Tests.trips_stay_direct_when_the_game_does_not_help()
    local trip = far_trip()
    local unreadable = boot_trip(trip, { record = false })
    Expect.truthy(unreadable.shows("Heading to Duneshelter"))
    Expect.falsy(unreadable.shows("FAST TRAVEL TO"))
    Expect.truthy(logged(unreadable, "travel: fast travel list not readable"))

    local nothing = boot_trip(trip, { unlocked = {} })
    Expect.truthy(nothing.shows("Heading to Duneshelter"))
    Expect.truthy(logged(nothing, "travel: fast travel list readable, nothing unlocked yet"))

    local off = boot_trip(trip, { settings = "pilot.fast_travel=false\n" })
    Expect.truthy(off.shows("Heading to Duneshelter"))
    Expect.falsy(logged(off, "travel:"))
    Expect.falsy(logged(off, "frame error"))
end

function Tests.the_fast_travel_option_lives_on_the_autopilot_page()
    local trip = far_trip()
    local world = boot({ unlocked = { trip.exit.id }, files = { [SETTINGS_FILE] = TRIP_SETTINGS } })
    world.frame()
    world.press("INS")
    world.press("UP_ARROW")
    world.frame()
    Expect.truthy(world.shows("Use fast travel"))
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.contains(world.saved(), "pilot.fast_travel=false")
    Expect.falsy(logged(world, "frame error"))
end

local function nearest_spawn(code)
    local Paldex = require("encosted.domain.paldex")
    local Spawns = require("encosted.domain.spawns")
    local spawns = Spawns.new(require("encosted.data.pal_spawns"), Paldex.new(require("encosted.data.pal_names")))
    local start_x, start_y = Geometry.map_to_world(75.0, -440.0)
    local best, best_distance
    for _, entry in ipairs(spawns:entries(code)) do
        local distance = Geometry.distance(start_x, start_y, entry.x, entry.y)
        if not best_distance or distance < best_distance then
            best, best_distance = entry, distance
        end
    end
    return best, best_distance
end

function Tests.picking_a_pal_walks_to_the_nearest_place_it_appears()
    local area, distance = nearest_spawn("SheepBall")
    Expect.truthy(distance < 60000.0, "expected Lamball to appear near the start: " .. distance)
    local world = boot({
        speed = 3000.0,
        files = { [SETTINGS_FILE] = "pilot.category=pal\npilot.pal=SheepBall\npilot.fast_travel=false\nbattle.card=false\n" },
    })
    world.frame()
    world.press("F8")
    world.frame()
    Expect.truthy(world.shows("Heading to Lamball"))
    Expect.truthy(world.shows("Lamball"))
    world.frame()
    Expect.contains(world.textures[1], "T_SheepBall_icon_normal")
    local arrived = world.run(90, function() return world.shows("Arrived at Lamball") end)
    Expect.truthy(arrived, "never arrived")
    Expect.truthy(Geometry.distance(world.x, world.y, area.x, area.y) <= 600.0, "stopped too far from the spawn area")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_pal_picker_shows_in_the_menu_and_saves_the_choice()
    local world = boot({ files = { [SETTINGS_FILE] = "pilot.category=pal\npilot.pal=SheepBall\nbattle.card=false\n" } })
    world.frame()
    world.press("INS")
    world.press("DOWN_ARROW")
    world.press("DOWN_ARROW")
    world.press("DOWN_ARROW")
    world.frame()
    Expect.truthy(world.shows("Letter"))
    Expect.truthy(world.shows("Lamball"))
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.falsy(world.saved():find("pilot.pal=SheepBall", 1, true))
    Expect.contains(world.saved(), "pilot.pal=")
    world.press("UP_ARROW")
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.falsy(world.shows("Lamball"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.a_base_by_the_destination_shortens_the_trip_without_any_statue()
    local trip = far_trip()
    local base = { name = "Dune Camp", x = trip.goal_x + 3000.0, y = trip.goal_y + 2000.0 }
    local world = boot_trip(trip, { unlocked = {}, bases = { base } })
    Expect.truthy(world.shows("Heading to the fast travel at " .. trip.entry.name))
    Expect.truthy(world.shows("Dune Camp"))
    Expect.truthy(logged(world, "travel: bases readable"))
    world.run(60, function() return world.shows("Open the statue and pick Dune Camp") end)
    Expect.truthy(world.shows("Open the statue and pick Dune Camp"), "never reached the statue")
    world.teleport(base.x, base.y, 20)
    world.frame()
    Expect.truthy(world.shows("Continuing to Duneshelter"))
    Expect.truthy(world.run(60, function() return world.shows("Arrived at Duneshelter") end), "never arrived")
end

function Tests.a_base_next_to_you_is_the_way_in()
    local trip = far_trip()
    local start_x, start_y = Geometry.map_to_world(75.0, -440.0)
    local world = boot_trip(trip, { bases = { { x = start_x + 2500.0, y = start_y } }, base_manager = false })
    Expect.truthy(world.shows("Heading to the fast travel at Base 1"))
    Expect.truthy(logged(world, "travel: bases readable"))
    world.run(30, function() return world.shows("Open the Palbox and pick " .. trip.exit.name) end)
    Expect.truthy(world.shows("Open the Palbox and pick " .. trip.exit.name), "never reached the base")
end

function Tests.bases_can_be_read_from_the_base_models_too()
    local trip = far_trip()
    local base = { name = "Dune Camp", x = trip.goal_x + 3000.0, y = trip.goal_y + 2000.0 }
    local world = boot_trip(trip, { unlocked = {}, base_models = { base } })
    Expect.truthy(world.shows("Dune Camp"))
    Expect.truthy(logged(world, "travel: bases readable"))
end

function Tests.other_guilds_and_closed_bases_are_left_out()
    local trip = far_trip()
    local near_goal = { x = trip.goal_x + 3000.0, y = trip.goal_y + 2000.0 }
    local foreign = boot_trip(trip, { unlocked = {}, base_models = {}, bases = { { x = near_goal.x, y = near_goal.y, foreign = true } } })
    Expect.truthy(foreign.shows("Heading to Duneshelter"))
    local closed = boot_trip(trip, { unlocked = {}, base_models = {}, bases = { { x = near_goal.x, y = near_goal.y, closed = true } } })
    Expect.truthy(closed.shows("Heading to Duneshelter"))
end

function Tests.a_world_with_fast_travel_switched_off_keeps_trips_direct()
    local trip = far_trip()
    local world = boot_trip(trip, { fast_travel = false })
    Expect.truthy(world.shows("Heading to Duneshelter"))
    Expect.falsy(world.shows("FAST TRAVEL TO"))
    Expect.truthy(logged(world, "world fast travel settings readable"))
    local unknown = boot_trip(trip, { world_settings = false })
    Expect.truthy(unknown.shows("Heading to the fast travel at " .. trip.entry.name))
    Expect.truthy(logged(unknown, "world fast travel settings not readable"))
end

function Tests.the_world_settings_are_read_without_the_function_that_crashes_ue4ss()
    local trip = far_trip()
    local world = boot_trip(trip, { fast_travel = false })
    for _ = 1, 600 do
        world.frame(0.05)
    end
    Expect.equal(world.oversized_calls, 0)
end

function Tests.long_walks_follow_the_planned_path_around_the_sea()
    local settings = "pilot.destination=" .. FAR_MERCHANT .. "\npilot.fast_travel=false\nbattle.card=false\n"
    local planned = boot({ files = { [SETTINGS_FILE] = settings } })
    planned.frame()
    planned.press("F8")
    planned.frame()
    local straight = boot({ files = { [SETTINGS_FILE] = settings .. "pilot.terrain=false\n" } })
    straight.frame()
    straight.press("F8")
    straight.frame()
    Expect.truthy(planned.shows("Heading to Duneshelter"))
    Expect.truthy(straight.shows("Heading to Duneshelter"))
    planned.run(20)
    straight.run(20)
    local apart = Geometry.distance(planned.x, planned.y, straight.x, straight.y)
    Expect.truthy(apart > 2000.0, "the planned walk did not leave the straight line: " .. apart)
    Expect.falsy(logged(planned, "frame error"))
end

function Tests.the_player_controller_is_not_searched_for_every_frame()
    local trip = far_trip()
    local world = boot_trip(trip)
    local before = world.controller_searches
    for _ = 1, 1200 do
        world.frame(0.05)
    end
    Expect.truthy(world.controller_searches - before <= 1,
        "searched for the controller " .. (world.controller_searches - before) .. " times in 1200 frames")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.icons_are_never_looked_up_or_loaded_while_the_hud_draws()
    local world = boot()
    world.frame()
    world.press("F8")
    world.run(1)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    Expect.truthy(world.sync_loads >= 1)
    Expect.equal(world.loads_while_drawing, 0)
    Expect.equal(world.lookups_while_drawing, 0)
end

function Tests.a_kept_icon_whose_memory_went_to_another_object_is_never_drawn()
    local world = boot()
    world.frame()
    world.press("F8")
    world.run(0.5)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    world.reuse_textures()
    world.run(0.5)
    Expect.equal(world.stale_draws, 0)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.an_icon_still_loading_or_being_collected_waits_until_it_is_whole()
    local world = boot()
    world.textures_half_loaded = true
    world.frame()
    world.press("F8")
    world.run(0.5)
    Expect.equal(world.half_loaded_draws, 0)
    Expect.equal(#world.textures, 0)
    Expect.truthy(world.shows("AUTOPILOT - ON FOOT"))
    world.textures_half_loaded = false
    world.run(0.5)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
end

function Tests.an_open_menu_does_not_measure_its_text_again_every_frame()
    local world = boot()
    world.frame()
    world.press("INS")
    world.run(1.0)
    local before = world.text_measures
    world.run(2.0)
    Expect.truthy(world.text_measures - before <= 2, "measured text " .. (world.text_measures - before) .. " times in 2 s of a still menu")
end

function Tests.icons_the_game_has_not_loaded_are_loaded_between_frames_not_while_drawing()
    local world = boot({ textures = "later" })
    world.frame()
    world.press("F8")
    world.run(1)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    Expect.truthy(world.sync_loads >= 1)
    Expect.equal(world.loads_while_drawing, 0)
    Expect.truthy(logged(world, "textures: loading /Game/Pal/Texture/PalIcon/Normal/T_SalesPerson_icon_normal"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.icons_load_one_at_a_time_with_a_pause_between()
    local world = boot({ textures = "later" })
    world.frame()
    world.press("INS")
    local previous, last_load_at = world.sync_loads, nil
    for _ = 1, 240 do
        world.frame()
        local added = world.sync_loads - previous
        previous = world.sync_loads
        Expect.truthy(added <= 1, "loaded " .. added .. " textures in one frame")
        if added == 1 then
            if last_load_at then
                Expect.truthy(world.time - last_load_at >= 0.1, "two loads " .. (world.time - last_load_at) .. " s apart")
            end
            last_load_at = world.time
        end
    end
    Expect.truthy(world.sync_loads >= 2, "loaded " .. world.sync_loads .. " textures for the menu")
    Expect.equal(world.loads_while_drawing, 0)
end

function Tests.icons_wait_for_the_game_when_code_cannot_run_between_frames()
    local world = boot({ textures = "later", game_thread = false })
    world.frame()
    world.press("F8")
    world.run(1)
    Expect.equal(#world.textures, 0)
    Expect.equal(world.sync_loads, 0)
    Expect.truthy(world.shows("AUTOPILOT - ON FOOT"))
    world.textures_in_memory = true
    world.run(20)
    Expect.contains(world.textures[1], "T_SalesPerson_icon_normal")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.missing_icon_textures_do_not_break_the_hud_and_are_not_retried_every_frame()
    local world = boot({ textures = false })
    world.frame()
    world.press("F8")
    world.run(10)
    Expect.equal(#world.textures, 0)
    Expect.truthy(world.shows("AUTOPILOT - ON FOOT"))
    Expect.truthy(world.sync_loads >= 1 and world.sync_loads < 5, "tried " .. world.sync_loads .. " loads in 10 s")
    Expect.truthy(logged(world, "could not load"))
    Expect.falsy(logged(world, "frame error"))
end

local UP, DOWN, RIGHT = "Gamepad_DPad_Up", "Gamepad_DPad_Down", "Gamepad_DPad_Right"
local LEFT = "Gamepad_DPad_Left"
local A, B, LB = "Gamepad_FaceButton_Bottom", "Gamepad_FaceButton_Right", "Gamepad_LeftShoulder"

local function menu_shown(world)
    return world.shows("ENCOSTED")
end

function Tests.holding_dpad_up_opens_and_closes_the_menu()
    local world = boot()
    world.frame()
    world.hold(UP)
    world.run(0.4)
    Expect.falsy(menu_shown(world))
    world.run(0.4)
    Expect.truthy(menu_shown(world))
    world.run(1.0)
    Expect.truthy(menu_shown(world), "the hold that opened the menu closed it again")
    world.release(UP)
    world.run(0.2)
    Expect.truthy(menu_shown(world))
    world.hold(UP)
    world.run(0.8)
    Expect.falsy(menu_shown(world))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_controller_moves_and_changes_rows_in_the_open_menu()
    local world = boot()
    world.frame()
    world.press("INS")
    world.run(0.1)
    world.tap(LB)
    world.frame()
    Expect.falsy(world.shows("Menu button on screen"), "LB turned the page, but it also calls the Pal in the game")
    world.tap(UP)
    world.frame()
    world.tap(LEFT)
    world.frame()
    Expect.truthy(world.shows("Menu button on screen"))
    world.tap(A)
    world.frame()
    Expect.falsy(world.saved() and world.saved():find("hud.menu_button=false", 1, true), "A on the page names changed a row")
    world.frame()
    world.tap(A)
    world.frame()
    Expect.contains(world.saved(), "hud.menu_button=false")
    world.tap(DOWN)
    world.frame()
    world.tap(RIGHT)
    world.frame()
    Expect.contains(world.saved(), "hud.hint=false")
    world.tap(B)
    world.frame()
    Expect.falsy(menu_shown(world))
    Expect.falsy(world.shows("MENU"))
end

function Tests.the_game_ignores_input_only_while_the_menu_is_open()
    local world = boot()
    world.frame()
    Expect.falsy(world.input_disabled)
    Expect.falsy(world.controller_input_disabled)
    world.press("INS")
    world.run(0.1)
    Expect.truthy(world.input_disabled)
    Expect.truthy(world.controller_input_disabled)
    world.tap(B)
    world.frame()
    world.frame()
    Expect.falsy(world.input_disabled)
    Expect.falsy(world.controller_input_disabled)
end

function Tests.the_menu_button_shows_the_button_of_the_device_in_use()
    local world = boot()
    world.frame()
    Expect.truthy(world.shows("MENU"))
    Expect.falsy(world.shows("HOLD"))
    world.axis("Gamepad_LeftY", 1.0)
    world.run(0.4)
    Expect.truthy(world.shows("MENU"))
    Expect.truthy(world.shows("HOLD"))
    world.axis("Gamepad_LeftY", 0.0)
    world.axis("MouseX", 4.0)
    world.run(0.4)
    Expect.falsy(world.shows("HOLD"))
end

function Tests.the_open_menu_shows_controller_buttons_once_a_controller_is_used()
    local world = boot()
    world.frame()
    world.press("INS")
    world.run(0.1)
    Expect.truthy(world.shows("Wheel"))
    Expect.truthy(world.shows("Mouse 4"))
    world.tap(DOWN)
    world.run(0.1)
    Expect.truthy(world.shows("D-pad"))
    Expect.falsy(world.shows("Wheel"))
end

function Tests.mouse_button_4_opens_and_closes_the_menu()
    local world = boot()
    world.frame()
    Expect.truthy(world.shows("Mouse 4"))
    world.press("XBUTTON_ONE")
    world.frame()
    Expect.truthy(menu_shown(world))
    world.press("XBUTTON_ONE")
    world.frame()
    Expect.falsy(menu_shown(world))
    Expect.falsy(logged(world, "could not bind"))
end

function Tests.the_mouse_wheel_turns_the_pages_of_the_open_menu()
    local world = boot()
    world.frame()
    world.tap("MouseScrollDown")
    world.frame()
    Expect.falsy(menu_shown(world), "the wheel opened the menu")
    world.press("XBUTTON_ONE")
    world.frame()
    world.tap("MouseScrollDown")
    world.frame()
    Expect.falsy(world.shows("Rare Pal nearby"))
    world.tap("MouseScrollDown")
    world.frame()
    world.tap("MouseScrollDown")
    world.frame()
    world.tap("MouseScrollDown")
    world.frame()
    world.tap("MouseScrollDown")
    world.frame()
    Expect.truthy(world.shows("Rare Pal nearby"), "five notches down should reach Alerts")
    world.tap("MouseScrollUp")
    world.frame()
    Expect.falsy(world.shows("Rare Pal nearby"))
    Expect.truthy(world.shows("Minimap size"))
end

function Tests.a_game_without_controller_reads_keeps_the_keyboard_menu()
    local world = boot({ pad = false })
    world.frame()
    world.hold(UP)
    world.run(1.0)
    Expect.falsy(menu_shown(world))
    world.press("INS")
    world.run(0.1)
    Expect.truthy(menu_shown(world))
    Expect.falsy(world.shows("HOLD"))
    Expect.truthy(logged(world, "controller buttons cannot be read"))
    Expect.falsy(logged(world, "frame error"))
end

return Tests
