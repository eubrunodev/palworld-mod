local Expect = require("expect")
local FakeGame = require("fake_game")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local WORK_ROW = 7

local function boot(options, settings)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    options.files = { [SETTINGS_FILE] = "battle.card=false\n" .. (settings or "") }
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

-- Opens the menu on the work row. The menu remembers the page and the row afterwards.
local function open_work_row(world)
    world.press("INS")
    world.press("PAGE_DOWN")
    world.press("PAGE_DOWN")
    for _ = 2, WORK_ROW do
        world.press("DOWN_ARROW")
    end
    world.frame()
    Expect.contains(table.concat(world.texts, "\n"), "Work without holding")
end

local function flip(world)
    world.press("RIGHT_ARROW")
    world.press("INS")
end

function Tests.the_game_option_is_left_alone_by_default()
    local world = boot()
    world.run(5)
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, false)
    Expect.falsy(logged(world, "work:"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_saved_option_makes_the_work_button_a_toggle()
    local world = boot({}, "work.toggle=true\n")
    world.frame()
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, true)
    Expect.equal(world.game_options.KeyboardSettings.MouseSensitivity, 1.0)
    Expect.equal(world.game_options.PadSettings.bIsToggleInteract, nil)
    Expect.truthy(logged(world, "work: work button set to toggle in KeyboardSettings"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_menu_row_turns_it_on_and_off_again()
    local world = boot()
    world.frame()
    open_work_row(world)
    flip(world)
    world.run(3)
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, true)
    Expect.contains(world.saved(), "work.toggle=true")
    world.press("INS")
    flip(world)
    world.run(3)
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, false)
    Expect.contains(world.saved(), "work.toggle=false")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.the_game_resetting_the_option_is_undone()
    local world = boot({}, "work.toggle=true\n")
    world.frame()
    world.game_options.KeyboardSettings.bIsToggleInteract = false
    world.run(6)
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, true)
end

function Tests.a_toggle_the_player_already_had_stays_on_when_the_mod_option_goes_off()
    local world = boot({ toggle_interact = true }, "work.toggle=true\n")
    world.frame()
    open_work_row(world)
    flip(world)
    world.run(3)
    Expect.contains(world.saved(), "work.toggle=false")
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, true)
end

function Tests.a_game_version_without_the_option_says_so()
    local world = boot({ toggle_option = false }, "work.toggle=true\n")
    world.run(3)
    Expect.equal(world.game_options.KeyboardSettings.bIsToggleInteract, nil)
    Expect.truthy(logged(world, "work: work button option not found in this game version"))
    open_work_row(world)
    Expect.contains(table.concat(world.texts, "\n"), "Not available in this game version")
    Expect.falsy(logged(world, "frame error"))
end

return Tests
