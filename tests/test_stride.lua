local Expect = require("expect")
local FakeGame = require("fake_game")
local Autopilot = require("encosted.domain.autopilot")
local Catalog = require("encosted.domain.catalog")
local Geometry = require("encosted.domain.geometry")
local Session = require("encosted.application.session")
local Settings = require("encosted.application.settings")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local REFUSED = "Step height cannot be changed in this game version. See UE4SS.log"
local DATA = {
    categories = { pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" } },
    destinations = {
        { id = "near", name = "Near", category = "pal_merchant", map_x = 0.0, map_y = 10.0, verified = true },
    },
}

local function boot(options, settings)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = { [SETTINGS_FILE] = "battle.card=false\n" .. (settings or "") }
    local world = FakeGame.install(options)
    FakeGame.load_mod(TEST_ROOT)
    return world
end

local function lines(world, fragment)
    local count = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then
            count = count + 1
        end
    end
    return count
end

local function logged(world, fragment)
    return lines(world, fragment) > 0
end

local function open_automation(world, row)
    world.press("INS")
    world.press("PAGE_DOWN")
    world.press("PAGE_DOWN")
    for _ = 2, row do
        world.press("DOWN_ARROW")
    end
end

local STEP_OVER_ROW, STEP_HEIGHT_ROW = 5, 6

function Tests.the_character_steps_higher_as_soon_as_the_world_loads()
    local world = boot()
    world.frame()
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 70)
    Expect.equal(world.movement.mount.MaxStepHeight, 45.0)
    Expect.truthy(logged(world, "steps: player step height raised from 45 to 70 cm"))
    world.run(5)
    Expect.equal(lines(world, "steps:"), 1)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.nothing_is_touched_while_the_option_is_off()
    local world = boot({ mounted = true }, "move.step_over=false\n")
    world.run(2)
    Expect.equal(world.movement.player.MaxStepHeight, 45.0)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 45.0)
    Expect.equal(world.movement.mount.MaxStepHeight, 45.0)
    Expect.falsy(logged(world, "steps:"))
end

function Tests.the_menu_switches_it_off_and_the_game_value_comes_back()
    local world = boot()
    world.frame()
    open_automation(world, STEP_OVER_ROW)
    world.frame()
    for _, fragment in ipairs({ "MOVEMENT", "Step over ledges", "Step height", "70 cm" }) do
        Expect.truthy(world.shows(fragment), "menu is missing " .. fragment)
    end
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.contains(world.saved(), "move.step_over=false")
    Expect.equal(world.movement.player.MaxStepHeight, 45.0)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 45.0)
    Expect.truthy(logged(world, "steps: player step height back to 45 cm"))
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_height_follows_the_menu_up_and_down()
    local world = boot()
    world.frame()
    open_automation(world, STEP_HEIGHT_ROW)
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.contains(world.saved(), "move.step_height=80")
    Expect.truthy(world.shows("80 cm"))
    Expect.truthy(world.shows("The game's own is 45 cm"))
    Expect.equal(world.movement.player.MaxStepHeight, 80)
    world.press("LEFT_ARROW")
    world.press("LEFT_ARROW")
    world.frame()
    Expect.equal(world.movement.player.MaxStepHeight, 60)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 60)
end

function Tests.a_taller_game_value_is_never_lowered()
    local world = boot({ step_height = 90.0 })
    world.run(1)
    Expect.equal(world.movement.player.MaxStepHeight, 90.0)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 90.0)
    Expect.truthy(logged(world, "steps: player step height is already 90 cm"))
    open_automation(world, STEP_HEIGHT_ROW)
    world.frame()
    Expect.truthy(world.shows("The game already allows 90 cm for this character"))
end

function Tests.the_pal_you_ride_gets_it_and_loses_it_when_you_get_off()
    local world = boot({ mounted = true, mount_step_height = 50.0 })
    world.frame()
    Expect.equal(world.movement.mount.MaxStepHeight, 70)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.truthy(logged(world, "steps: mount step height raised from 50 to 70 cm"))
    world.mounted = false
    world.run(1)
    Expect.equal(world.movement.mount.MaxStepHeight, 50.0)
    Expect.equal(world.movement.mount.DefaultMaxStepHeight, 50.0)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    world.mounted = true
    world.run(1)
    Expect.equal(world.movement.mount.MaxStepHeight, 70)
    Expect.equal(lines(world, "steps: mount"), 1)
end

function Tests.a_new_character_after_a_respawn_is_raised_again()
    local world = boot()
    world.frame()
    world.respawn()
    Expect.equal(world.movement.player.MaxStepHeight, 45.0)
    world.run(1)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 70)
end

function Tests.the_height_survives_a_loading_screen()
    local world = boot()
    world.frame()
    world.teleport(world.x + 90000.0, world.y, 90)
    world.run(1)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.equal(lines(world, "steps:"), 1)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.stepping_the_game_switched_off_is_left_alone()
    local world = boot()
    world.frame()
    local movement = world.movement.player
    movement.MaxStepHeight = 0.0
    world.run(2)
    Expect.equal(movement.MaxStepHeight, 0.0)
    Expect.equal(movement.DefaultMaxStepHeight, 70)
    movement.MaxStepHeight = 45.0
    world.run(1)
    Expect.equal(movement.MaxStepHeight, 70)
    world.run(6)
    Expect.falsy(world.shows("Step height cannot be changed"))
    Expect.falsy(logged(world, "not writable"))
end

function Tests.a_character_first_seen_with_stepping_off_waits_for_the_game_value()
    local world = boot({ step_height = 0.0 })
    world.run(1)
    Expect.equal(world.movement.player.MaxStepHeight, 0.0)
    Expect.falsy(logged(world, "steps:"))
    world.movement.player.MaxStepHeight = 45.0
    world.run(1)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.equal(world.movement.player.DefaultMaxStepHeight, 0.0)
    Expect.truthy(logged(world, "steps: player step height raised from 45 to 70 cm"))
end

function Tests.switching_off_while_the_game_holds_stepping_off_only_restores_what_was_changed()
    local world = boot()
    world.frame()
    local movement = world.movement.player
    movement.MaxStepHeight = 0.0
    open_automation(world, STEP_OVER_ROW)
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.equal(movement.MaxStepHeight, 0.0)
    Expect.equal(movement.DefaultMaxStepHeight, 45.0)
end

function Tests.a_game_that_refuses_the_change_is_reported_once()
    local world = boot({ steps_locked = true })
    world.run(2)
    Expect.falsy(world.shows("Step height cannot be changed"))
    Expect.truthy(world.run(6, function() return world.shows(REFUSED) end), "never warned")
    Expect.equal(world.movement.player.MaxStepHeight, 45.0)
    Expect.truthy(logged(world, "steps: player step height not writable"))
    world.run(15)
    Expect.falsy(world.shows("Step height cannot be changed"))
    Expect.equal(lines(world, "steps:"), 1)
    open_automation(world, STEP_HEIGHT_ROW)
    world.frame()
    Expect.truthy(world.shows("Not available in this game version. See UE4SS.log"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.a_game_that_keeps_undoing_the_change_is_reported()
    local world = boot()
    local movement = world.movement.player
    local function undo()
        movement.MaxStepHeight = 45.0
        return world.shows(REFUSED)
    end
    Expect.falsy(world.run(4, undo), "warned too early")
    Expect.falsy(logged(world, "keeps being reset"))
    Expect.truthy(world.run(10, undo), "never warned")
    Expect.truthy(logged(world, "steps: player step height keeps being reset by the game"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.one_reset_by_the_game_is_not_a_failure()
    local world = boot()
    world.run(1)
    world.movement.player.MaxStepHeight = 45.0
    world.run(8)
    Expect.equal(world.movement.player.MaxStepHeight, 70)
    Expect.falsy(world.shows("Step height cannot be changed"))
    Expect.equal(lines(world, "steps:"), 1)
end

function Tests.a_character_without_step_data_is_reported()
    local world = boot({ step_height = false })
    world.run(1)
    Expect.truthy(logged(world, "steps: player step height not readable"))
    Expect.truthy(world.run(6, function() return world.shows(REFUSED) end), "never warned")
    Expect.falsy(logged(world, "frame error"))
end

local function session_with(values)
    return Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        version = "test",
    })
end

local function frame(session, now, stride)
    local sample = { now = now, x = 0.0, y = 0.0, z = 0.0, yaw = 0.0, mounted = false }
    return session:frame(sample, now, nil, nil, nil, stride)
end

function Tests.the_wanted_height_comes_from_the_settings()
    Expect.equal(session_with():step_height(), 70)
    Expect.equal(session_with({ ["move.step_height"] = 90 }):step_height(), 90)
    Expect.equal(session_with({ ["move.step_over"] = false }):step_height(), nil)
end

function Tests.only_the_listed_heights_are_accepted()
    local settings = Settings.new(Settings.parse("move.step_height=5000\n"))
    Expect.equal(settings:get("move.step_height"), 70)
    Expect.equal(settings:set("move.step_height", 55), false)
    Expect.equal(settings:set("move.step_height", 100), true)
    Expect.equal(table.concat(Settings.choices("move.step_height"), ","), "50,60,70,80,90,100")
end

function Tests.the_height_row_tells_what_the_game_allows()
    local session = session_with()
    session:handle("menu")
    session:handle("page_next")
    session:handle("page_next")
    local now = 1.0
    local function hint(stride)
        now = now + 0.1
        local view = frame(session, now, stride).menu
        Expect.equal(view.title, "Automation")
        for index, item in ipairs(view.items) do
            if item.label == "Step height" then
                Expect.equal(view.items[index - 1].label, "Step over ledges")
                Expect.equal(view.items[index - 1].section, "Movement")
                Expect.equal(item.value_text, "70 cm")
                return item.description
            end
        end
        return nil
    end
    Expect.equal(hint(nil), "The tallest ledge walked over without a jump")
    Expect.equal(
        hint({ status = "raised", original = 45.0, height = 70 }),
        "The tallest ledge walked over without a jump. The game's own is 45 cm"
    )
    Expect.equal(hint({ status = "kept", original = 90.0, height = 90.0 }), "The game already allows 90 cm for this character")
    Expect.equal(hint({ status = "failed" }), "Not available in this game version. See UE4SS.log")
end

function Tests.a_failure_is_announced_once_and_only_after_it_lasts()
    local session = session_with({ ["hud.hint"] = false })
    local failed, fine = { status = "failed" }, { status = "raised", original = 45.0, height = 70 }
    Expect.equal(frame(session, 1.0, failed).notice, nil)
    Expect.equal(frame(session, 4.0, fine).notice, nil)
    Expect.equal(frame(session, 5.0, failed).notice, nil)
    Expect.equal(frame(session, 9.0, failed).notice, nil)
    Expect.equal(frame(session, 10.1, failed).notice, REFUSED)
    Expect.equal(frame(session, 30.0, failed).notice, nil)
    Expect.equal(frame(session, 40.0, fine).notice, nil)
    Expect.equal(frame(session, 50.0, failed).notice, nil)
    Expect.equal(frame(session, 60.0, failed).notice, nil)
end

return Tests
