local Expect = require("expect")
local Elements = require("encosted.domain.elements")

local Tests = {}

local function list(values)
    return table.concat(values, ",")
end

function Tests.strong_matchups_double_the_damage()
    local chart = Elements.new()
    local pairs_ = {
        { "fire", "grass" }, { "fire", "ice" }, { "water", "fire" }, { "grass", "ground" }, { "electric", "water" },
        { "ice", "dragon" }, { "ground", "electric" }, { "dark", "neutral" }, { "dragon", "dark" },
    }
    for _, pair in ipairs(pairs_) do
        Expect.near(chart:multiplier(pair[1], pair[2]), 2.0)
    end
end

function Tests.the_reverse_of_a_strong_matchup_is_resisted()
    local chart = Elements.new()
    Expect.near(chart:multiplier("fire", "water"), 0.5)
    Expect.near(chart:multiplier("grass", "fire"), 0.5)
    Expect.near(chart:multiplier("dragon", "ice"), 0.5)
    Expect.near(chart:multiplier("dark", "dragon"), 0.5)
end

function Tests.an_element_resists_itself_except_neutral()
    local chart = Elements.new()
    Expect.near(chart:multiplier("fire", "fire"), 0.5)
    Expect.near(chart:multiplier("dragon", "dragon"), 0.5)
    Expect.near(chart:multiplier("neutral", "neutral"), 1.0)
end

function Tests.neutral_attacks_are_never_reduced()
    local chart = Elements.new()
    Expect.near(chart:multiplier("neutral", "dark"), 1.0)
    Expect.near(chart:multiplier("neutral", "fire"), 1.0)
end

function Tests.unrelated_elements_are_normal()
    local chart = Elements.new()
    Expect.near(chart:multiplier("water", "grass"), 1.0)
    Expect.near(chart:multiplier("ice", "ground"), 1.0)
end

function Tests.two_defending_elements_multiply()
    local chart = Elements.new()
    Expect.near(chart:multiplier("fire", "grass", "ice"), 4.0)
    Expect.near(chart:multiplier("grass", "ground", "fire"), 1.0)
    Expect.near(chart:multiplier("water", "water", "ice"), 0.5)
    Expect.near(chart:against("fire", { "grass", "ice" }), 4.0)
end

function Tests.a_repeated_or_missing_second_element_is_ignored()
    local chart = Elements.new()
    Expect.near(chart:multiplier("fire", "grass", "grass"), 2.0)
    Expect.near(chart:multiplier("fire", "grass", "none"), 2.0)
    Expect.near(chart:multiplier("fire", "grass", nil), 2.0)
end

function Tests.unknown_elements_count_as_normal()
    local chart = Elements.new()
    Expect.near(chart:multiplier("plasma", "grass"), 1.0)
    Expect.near(chart:multiplier("fire", nil), 1.0)
    Expect.near(chart:against("fire", {}), 1.0)
end

function Tests.weaknesses_and_resistances_follow_the_chart_order()
    local chart = Elements.new()
    Expect.equal(list(chart:weaknesses({ "grass", "ground" })), "fire")
    Expect.equal(list(chart:resistances({ "grass", "ground" })), "electric,ground")
    Expect.equal(list(chart:weaknesses({ "neutral" })), "dark")
    Expect.equal(list(chart:resistances({ "neutral" })), "")
    Expect.equal(list(chart:weaknesses({})), "")
end

function Tests.the_game_lookup_wins_and_is_asked_once()
    local calls = 0
    local chart = Elements.new(function(attack, first, second)
        calls = calls + 1
        if attack == "fire" and first == "grass" and second == nil then
            return 3.0
        end
        return nil
    end)
    Expect.near(chart:multiplier("fire", "grass"), 3.0)
    Expect.near(chart:multiplier("fire", "grass"), 3.0)
    Expect.equal(calls, 1)
    Expect.near(chart:multiplier("water", "fire"), 2.0)
    Expect.near(chart:multiplier("water", "fire"), 2.0)
    Expect.equal(calls, 3)
end

function Tests.implausible_game_values_are_ignored()
    local answers = { 0.0, -1.0, 99.0, "2" }
    for _, answer in ipairs(answers) do
        local chart = Elements.new(function() return answer end)
        Expect.near(chart:multiplier("fire", "grass"), 2.0)
    end
end

function Tests.labels_are_readable()
    Expect.equal(Elements.label("electric"), "Electric")
    Expect.equal(Elements.label("plasma"), "Unknown")
    Expect.equal(list(Elements.labels({ "grass", "ground" })), "Grass,Ground")
    Expect.equal(#Elements.ORDER, 9)
    Expect.truthy(Elements.is_element("dark"))
    Expect.falsy(Elements.is_element("none"))
end

return Tests
