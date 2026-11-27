local Expect = require("expect")
local Elements = require("encosted.domain.elements")
local Matchup = require("encosted.domain.matchup")

local Tests = {}

local function pal(slot, id, level, elements, extra)
    local made = { slot = slot, id = id, level = level, elements = elements }
    for key, value in pairs(extra or {}) do
        made[key] = value
    end
    return made
end

local function skill(element, power)
    return { element = element, power = power or 50 }
end

local function order(ranking)
    local ids = {}
    for _, entry in ipairs(ranking.entries) do
        ids[#ids + 1] = entry.pal.id
    end
    return table.concat(ids, ",")
end

function Tests.the_pal_with_the_element_advantage_ranks_first()
    local party = {
        pal(1, "Lamball", 30, { "neutral" }),
        pal(2, "Foxparks", 10, { "fire" }),
        pal(3, "Pengullet", 20, { "water", "ice" }),
    }
    local ranking = Matchup.rank(Elements.new(), party, pal(nil, "Mammorest", 38, { "grass" }))
    Expect.equal(order(ranking), "Foxparks,Lamball,Pengullet")
    local best = ranking.best
    Expect.equal(best.pal.id, "Foxparks")
    Expect.equal(best.verdict, "strong")
    Expect.near(best.dealt, 2.0)
    Expect.equal(best.dealt_element, "fire")
    Expect.near(best.taken, 0.5)
    Expect.near(best.ratio, 4.0)
    Expect.equal(ranking.entries[2].verdict, "even")
end

function Tests.equipped_skills_decide_the_attack_element()
    local party = {
        pal(1, "Foxparks", 20, { "fire" }, { skills = { skill("neutral") } }),
        pal(2, "Lamball", 20, { "neutral" }, { skills = { skill("neutral"), skill("fire") } }),
    }
    local ranking = Matchup.rank(Elements.new(), party, pal(nil, "Mammorest", 38, { "grass" }))
    Expect.equal(ranking.best.pal.id, "Lamball")
    Expect.equal(ranking.best.dealt_element, "fire")
    Expect.equal(ranking.best.same_element, false)
    Expect.equal(ranking.best.from_skills, true)
    Expect.near(ranking.entries[2].dealt, 1.0)
end

function Tests.skills_without_power_fall_back_to_the_pal_elements()
    local party = { pal(1, "Foxparks", 20, { "fire" }, { skills = { skill("water", 0) } }) }
    local entry = Matchup.rank(Elements.new(), party, pal(nil, "Mammorest", 38, { "grass" })).best
    Expect.equal(entry.dealt_element, "fire")
    Expect.equal(entry.from_skills, false)
end

function Tests.the_enemy_skills_decide_the_damage_taken()
    local party = { pal(1, "Lamball", 20, { "neutral" }) }
    local enemy = pal(nil, "Cattiva", 5, { "neutral" }, { skills = { skill("neutral"), skill("dark") } })
    local entry = Matchup.rank(Elements.new(), party, enemy).best
    Expect.near(entry.taken, 2.0)
    Expect.equal(entry.taken_element, "dark")
    Expect.equal(entry.verdict, "weak")
end

function Tests.a_resisted_pal_that_takes_double_is_weak()
    local party = { pal(1, "Foxparks", 20, { "fire" }) }
    local entry = Matchup.rank(Elements.new(), party, pal(nil, "Fuack", 5, { "water" })).best
    Expect.near(entry.dealt, 0.5)
    Expect.near(entry.taken, 2.0)
    Expect.near(entry.ratio, 0.25)
    Expect.equal(entry.verdict, "weak")
end

function Tests.hitting_double_and_taking_double_is_even()
    local party = { pal(1, "Lamball", 20, { "neutral" }, { skills = { skill("fire") } }) }
    local enemy = pal(nil, "Mammorest", 38, { "grass" }, { skills = { skill("dark") } })
    local entry = Matchup.rank(Elements.new(), party, enemy).best
    Expect.near(entry.dealt, 2.0)
    Expect.near(entry.taken, 2.0)
    Expect.equal(entry.verdict, "even")
end

function Tests.a_dual_element_enemy_can_cancel_an_advantage()
    local party = { pal(1, "Fuack", 20, { "water" }) }
    local entry = Matchup.rank(Elements.new(), party, pal(nil, "Hybrid", 20, { "fire", "electric" })).best
    Expect.near(entry.dealt, 1.0)
    Expect.near(entry.taken, 2.0)
    Expect.equal(entry.taken_element, "electric")
    Expect.equal(entry.verdict, "weak")
end

function Tests.ties_prefer_harder_hits_then_own_element_then_level()
    local enemy = pal(nil, "Mammorest", 38, { "grass" }, { skills = { skill("dark") } })
    local party = {
        pal(1, "Plain", 50, { "fire" }, { skills = { skill("neutral") } }),
        pal(2, "Hitter", 10, { "neutral" }, { skills = { skill("fire") } }),
    }
    local ranking = Matchup.rank(Elements.new(), party, enemy)
    Expect.near(ranking.entries[1].ratio, ranking.entries[2].ratio)
    Expect.equal(order(ranking), "Hitter,Plain")

    local grass = pal(nil, "Mammorest", 38, { "grass" })
    party = {
        pal(1, "Borrowed", 40, { "neutral" }, { skills = { skill("fire") } }),
        pal(2, "Native", 10, { "fire", "ground" }, { skills = { skill("fire") } }),
    }
    Expect.equal(order(Matchup.rank(Elements.new(), party, grass)), "Native,Borrowed")

    party = { pal(1, "Low", 5, { "neutral" }), pal(2, "High", 25, { "neutral" }), pal(3, "Same", 25, { "neutral" }) }
    Expect.equal(order(Matchup.rank(Elements.new(), party, grass)), "High,Same,Low")
end

function Tests.fainted_and_unreadable_pals_are_never_the_best()
    local party = {
        pal(1, "Foxparks", 40, { "fire" }, { fainted = true }),
        pal(2, "Mystery", 40, {}),
        pal(3, "Lamball", 3, { "neutral" }),
    }
    local ranking = Matchup.rank(Elements.new(), party, pal(nil, "Mammorest", 38, { "grass" }))
    Expect.equal(order(ranking), "Lamball,Foxparks,Mystery")
    Expect.equal(ranking.best.pal.id, "Lamball")
    Expect.equal(ranking.entries[2].verdict, "fainted")
    Expect.equal(ranking.entries[3].verdict, "unknown")
end

function Tests.no_best_pick_when_nobody_can_fight()
    local party = { pal(1, "Foxparks", 40, { "fire" }, { fainted = true }) }
    local ranking = Matchup.rank(Elements.new(), party, pal(nil, "Mammorest", 38, { "grass" }))
    Expect.equal(ranking.best, nil)
    Expect.equal(#ranking.entries, 1)
    Expect.equal(Matchup.rank(Elements.new(), {}, pal(nil, "Mammorest", 38, { "grass" })).best, nil)
    Expect.equal(#Matchup.rank(Elements.new(), nil, pal(nil, "Mammorest", 38, { "grass" })).entries, 0)
end

function Tests.an_enemy_without_known_elements_cannot_be_ranked()
    local party = { pal(1, "Foxparks", 40, { "fire" }) }
    Expect.equal(Matchup.rank(Elements.new(), party, pal(nil, "Mystery", 1, {})), nil)
    Expect.equal(Matchup.rank(Elements.new(), party, nil), nil)
end

function Tests.the_chart_in_use_drives_the_result()
    local chart = Elements.new(function(attack, first)
        if attack == "neutral" and first == "grass" then
            return 3.0
        end
        return nil
    end)
    local party = { pal(1, "Lamball", 5, { "neutral" }), pal(2, "Foxparks", 5, { "fire" }) }
    local ranking = Matchup.rank(chart, party, pal(nil, "Mammorest", 38, { "grass" }))
    Expect.equal(ranking.best.pal.id, "Foxparks")
    Expect.near(ranking.entries[2].dealt, 3.0)
end

return Tests
