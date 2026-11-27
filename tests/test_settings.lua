local Expect = require("expect")
local Settings = require("encosted.application.settings")

local Tests = {}

function Tests.defaults_apply_when_nothing_is_stored()
    local settings = Settings.new(Settings.parse(nil))
    Expect.equal(settings:get("pilot.mode"), "foot")
    Expect.equal(settings:get("pilot.cruise_height"), 60)
    Expect.equal(settings:get("pilot.jump"), true)
end

function Tests.values_survive_a_save_and_load()
    local settings = Settings.new()
    settings:set("pilot.mode", "flying")
    settings:set("pilot.cruise_height", 90)
    settings:toggle("hud.arrow")
    local loaded = Settings.new(Settings.parse(settings:serialize()))
    Expect.equal(loaded:get("pilot.mode"), "flying")
    Expect.equal(loaded:get("pilot.cruise_height"), 90)
    Expect.equal(loaded:get("hud.arrow"), false)
end

function Tests.unknown_keys_and_wrong_types_are_rejected()
    local settings = Settings.new()
    Expect.equal(settings:set("pilot.unknown", true), false)
    Expect.equal(settings:set("pilot.jump", "yes"), false)
    Expect.equal(settings:toggle("pilot.mode"), false)
    Expect.equal(settings:get("pilot.jump"), true)
end

function Tests.garbage_in_the_file_is_ignored()
    local values = Settings.parse("nonsense\npilot.unknown=1\npilot.cruise_height=abc\n  hud.hint = false  \n")
    Expect.equal(values["pilot.unknown"], nil)
    Expect.equal(values["pilot.cruise_height"], 60)
    Expect.equal(values["hud.hint"], false)
end

function Tests.choice_settings_only_accept_their_listed_values()
    local settings = Settings.new(Settings.parse("battle.source=telepathy\nbattle.manual_first=plasma\nbattle.manual_second=ice\n"))
    Expect.equal(settings:get("battle.source"), "auto")
    Expect.equal(settings:get("battle.manual_first"), "fire")
    Expect.equal(settings:get("battle.manual_second"), "ice")
    Expect.equal(settings:set("battle.source", "telepathy"), false)
    Expect.equal(settings:set("battle.manual_first", "none"), false)
    Expect.equal(settings:set("battle.source", "view"), true)
    Expect.equal(settings:get("battle.source"), "view")
    Expect.equal(settings:set("pilot.category", "anything"), true)
    Expect.equal(table.concat(Settings.choices("battle.source"), ","), "auto,aim,view,manual")
    Expect.equal(#Settings.choices("battle.manual_second"), 10)
    Expect.equal(Settings.choices("pilot.mode"), nil)
end

function Tests.battle_defaults_keep_the_card_on_and_automatic()
    local settings = Settings.new()
    Expect.equal(settings:get("battle.card"), true)
    Expect.equal(settings:get("battle.source"), "auto")
    Expect.equal(settings:get("battle.manual_second"), "none")
end

function Tests.reset_restores_every_default()
    local settings = Settings.new()
    settings:set("pilot.mode", "flying")
    settings:toggle("hud.hint")
    settings:reset()
    Expect.equal(settings:get("pilot.mode"), "foot")
    Expect.equal(settings:get("hud.hint"), true)
end

return Tests
