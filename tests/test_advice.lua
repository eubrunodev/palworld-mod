local Expect = require("expect")
local Advice = require("encosted.application.advice")
local Elements = require("encosted.domain.elements")
local Paldex = require("encosted.domain.paldex")

local Tests = {}

local paldex = Paldex.new(require("encosted.data.pal_names"))

local function pal(slot, id, level, elements, extra)
    local made = { slot = slot, id = id, level = level, elements = elements }
    for key, value in pairs(extra or {}) do
        made[key] = value
    end
    return made
end

local MAMMOREST = pal(nil, "BOSS_GrassMammoth", 38, { "grass" })

local function build(party, target)
    return Advice.build(Elements.new(), paldex, party, target or MAMMOREST)
end

function Tests.describes_the_enemy_and_what_hurts_it()
    local advice = build({ pal(1, "SheepBall", 12, { "neutral" }) })
    Expect.equal(advice.title, "Mammorest Lv 38")
    Expect.equal(advice.elements, "Grass")
    Expect.equal(advice.weak_to, "Weak to Fire")
    Expect.equal(advice.resists, "Resists Grass, Ground")
    Expect.contains(advice.icon, "T_GrassMammoth_icon_normal")
end

function Tests.names_the_best_pick_with_its_slot_and_numbers()
    local advice = build({
        pal(1, "SheepBall", 12, { "neutral" }),
        pal(2, "Kitsunebi", 10, { "fire" }),
        pal(3, "Penguin", 15, { "water", "ice" }),
    })
    Expect.equal(advice.best.heading, "BEST PICK - SLOT 2")
    Expect.equal(advice.best.label, "Foxparks Lv 10")
    Expect.equal(advice.best.detail, "Deals x2 with Fire, takes x0.5")
    Expect.equal(advice.best.verdict_label, "STRONG")
    Expect.contains(advice.best.icon, "T_Kitsunebi_icon_normal")
    Expect.equal(#advice.others, 2)
    Expect.equal(advice.others[1].label, "Pengullet Lv 15")
    Expect.equal(advice.others[1].verdict_label, "EVEN")
    Expect.equal(advice.others[2].slot, 1)
    Expect.equal(advice.note, nil)
    Expect.equal(advice.summary, "Foxparks Lv 10 (strong)")
end

function Tests.nicknames_keep_the_species_visible()
    local advice = build({ pal(1, "Kitsunebi", 10, { "fire" }, { nickname = "Fofo" }) })
    Expect.equal(advice.best.label, "Fofo (Foxparks) Lv 10")
    advice = build({ pal(1, "Kitsunebi", 10, { "fire" }, { nickname = "Foxparks" }) })
    Expect.equal(advice.best.label, "Foxparks Lv 10")
end

function Tests.the_pal_already_out_is_marked()
    local advice = build({ pal(1, "Kitsunebi", 10, { "fire" }, { active = true }) })
    Expect.equal(advice.best.heading, "BEST PICK - ALREADY OUT")
end

function Tests.names_read_from_the_game_win_over_the_bundled_ones()
    local advice = build({ pal(1, "Kitsunebi", 10, { "fire" }, { name = "Raposinha" }) }, pal(nil, "GrassMammoth", 5, { "grass" }, { name = "Mamute" }))
    Expect.equal(advice.best.label, "Raposinha Lv 10")
    Expect.equal(advice.title, "Mamute Lv 5")
end

function Tests.says_so_when_nobody_has_the_edge()
    local advice = build({ pal(1, "SheepBall", 12, { "neutral" }), pal(2, "Penguin", 15, { "water", "ice" }) })
    Expect.equal(advice.best.heading, "SAFEST PICK - SLOT 2")
    Expect.equal(advice.best.verdict_label, "EVEN")
    Expect.equal(advice.note, "No Pal in your party has the edge here.")
end

function Tests.says_so_when_the_whole_party_is_at_a_disadvantage()
    local advice = build({ pal(1, "Kitsunebi", 10, { "fire" }) }, pal(nil, "BluePlatypus", 9, { "water" }))
    Expect.equal(advice.best.heading, "LEAST RISKY - SLOT 1")
    Expect.equal(advice.best.verdict_label, "WEAK")
    Expect.equal(advice.best.detail, "Deals x0.5 with Fire, takes x2")
    Expect.equal(advice.note, "Bad matchup for your whole party.")
    Expect.equal(advice.title, "Fuack Lv 9")
end

function Tests.explains_a_missing_or_empty_party()
    local unread = build(nil)
    Expect.equal(unread.best, nil)
    Expect.equal(#unread.others, 0)
    Expect.equal(unread.note, "Could not read your party yet.")
    Expect.equal(unread.summary, "None")
    Expect.equal(build({}).note, "No Pals in your party.")
end

function Tests.fainted_and_unread_pals_are_listed_but_not_picked()
    local advice = build({
        pal(1, "Kitsunebi", 10, { "fire" }, { fainted = true }),
        pal(2, "SheepBall", 12, {}),
    })
    Expect.equal(advice.best, nil)
    Expect.equal(advice.note, "No Pal in your party is ready to fight.")
    Expect.equal(advice.others[1].verdict_label, "FAINTED")
    Expect.equal(advice.others[1].detail, "Fainted, revive it first")
    Expect.equal(advice.others[2].verdict_label, "UNKNOWN")
    Expect.equal(advice.others[2].detail, "Elements not read yet")
end

function Tests.manual_targets_have_no_name_level_or_icon()
    local advice = build({ pal(1, "Kitsunebi", 10, { "fire" }) }, { manual = true, elements = { "grass", "ice" } })
    Expect.equal(advice.title, "Manual target")
    Expect.equal(advice.icon, nil)
    Expect.equal(advice.elements, "Grass / Ice")
    Expect.equal(advice.best.detail, "Deals x4 with Fire, takes x0.5")
end

function Tests.a_target_without_elements_gives_no_advice()
    Expect.equal(build({ pal(1, "Kitsunebi", 10, { "fire" }) }, pal(nil, "Mystery", 1, {})), nil)
end

function Tests.an_enemy_without_weaknesses_says_so()
    local chart = Elements.new(function() return 1.0 end)
    local advice = Advice.build(chart, paldex, {}, MAMMOREST)
    Expect.equal(advice.weak_to, "No elemental weakness")
    Expect.equal(advice.resists, nil)
end

function Tests.multipliers_print_without_trailing_zeros()
    Expect.equal(Advice.multiplier_text(2.0), "x2")
    Expect.equal(Advice.multiplier_text(0.5), "x0.5")
    Expect.equal(Advice.multiplier_text(0.25), "x0.25")
    Expect.equal(Advice.multiplier_text(1.0), "x1")
    Expect.equal(Advice.multiplier_text(1.5), "x1.5")
    Expect.equal(Advice.multiplier_text(10.0), "x10")
end

return Tests
