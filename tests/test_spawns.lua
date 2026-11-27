local Expect = require("expect")
local Paldex = require("encosted.domain.paldex")
local Spawns = require("encosted.domain.spawns")

local Tests = {}

local paldex = Paldex.new(require("encosted.data.pal_names"))

local DATA = {
    species = {
        { code = "SheepBall", areas = { 1000, 2000, 3 }, alphas = {} },
        { code = "Kitsunebi", areas = { 5000, 6000, 1, 9000, 9500, 12 }, alphas = {} },
        { code = "Kitsunebi_Ice", areas = { 7000, 7000, 2 }, alphas = {} },
        { code = "Anubis", areas = { 100, 200, 4 }, alphas = { -167230, 96430, 55 } },
        { code = "JetDragon", areas = {}, alphas = { 300, 400, 0 } },
    },
}

local function names(spawns)
    local list = {}
    for _, item in ipairs(spawns.species) do
        list[#list + 1] = item.name
    end
    return table.concat(list, ",")
end

function Tests.species_are_listed_by_the_name_players_know()
    local spawns = Spawns.new(DATA, paldex)
    Expect.equal(spawns:count(), 5)
    Expect.equal(names(spawns), "Anubis,Foxparks,Foxparks Cryst,Jetragon,Lamball")
    Expect.equal(spawns:resolve("kitsunebi").name, "Foxparks")
    Expect.equal(spawns:resolve("").name, "Anubis")
    Expect.equal(spawns:resolve("Nobody").name, "Anubis")
    Expect.equal(spawns:known("Nobody"), nil)
    Expect.equal(spawns:resolve("SheepBall").letter, "L")
    Expect.equal(Spawns.new():resolve("x"), nil)
    Expect.equal(Spawns.new():count(), 0)
end

function Tests.stepping_walks_the_alphabet_and_wraps()
    local spawns = Spawns.new(DATA, paldex)
    Expect.equal(spawns:step("Anubis", 1).name, "Foxparks")
    Expect.equal(spawns:step("Kitsunebi", 1).name, "Foxparks Cryst")
    Expect.equal(spawns:step("SheepBall", 1).name, "Anubis")
    Expect.equal(spawns:step("Anubis", -1).name, "Lamball")
    Expect.equal(spawns:step("", 1).name, "Foxparks")
end

function Tests.jumping_lands_on_the_first_pal_of_the_next_letter()
    local spawns = Spawns.new(DATA, paldex)
    Expect.equal(spawns:jump("Anubis", 1).name, "Foxparks")
    Expect.equal(spawns:jump("Kitsunebi", 1).name, "Jetragon")
    Expect.equal(spawns:jump("Kitsunebi_Ice", 1).name, "Jetragon")
    Expect.equal(spawns:jump("SheepBall", 1).name, "Anubis")
    Expect.equal(spawns:jump("JetDragon", -1).name, "Foxparks")
    Expect.equal(spawns:jump("Kitsunebi_Ice", -1).name, "Anubis")
    Expect.equal(spawns:jump("Anubis", -1).name, "Lamball")
end

function Tests.a_species_lists_its_alpha_then_its_spawn_areas()
    local spawns = Spawns.new(DATA, paldex)
    local entries = spawns:entries("Anubis")
    Expect.equal(#entries, 2)
    Expect.equal(entries[1].id, "pal:Anubis:a1")
    Expect.equal(entries[1].name, "Alpha Anubis Lv 55")
    Expect.equal(entries[1].note, "Alpha boss")
    Expect.equal(entries[1].x, -167230)
    Expect.equal(entries[2].id, "pal:Anubis:1")
    Expect.equal(entries[2].name, "Anubis")
    Expect.equal(entries[2].note, "4 spawn points")
    Expect.equal(entries[2].category, "pal")
    Expect.equal(entries[2].category_label, "Pal")
    Expect.equal(entries[2].verified, true)
    Expect.contains(entries[2].icon, "T_Anubis_icon_normal")
    Expect.equal(spawns:entries("Anubis"), entries)

    local foxparks = spawns:entries("Kitsunebi")
    Expect.equal(#foxparks, 2)
    Expect.equal(foxparks[1].note, "1 spawn point")
    Expect.equal(foxparks[2].id, "pal:Kitsunebi:2")
    Expect.equal(spawns:entries("JetDragon")[1].name, "Alpha Jetragon")
    Expect.equal(#spawns:entries("JetDragon"), 1)
end

function Tests.entries_are_found_again_by_their_id()
    local spawns = Spawns.new(DATA, paldex)
    Expect.equal(spawns:find("pal:Kitsunebi:2").y, 9500)
    Expect.equal(spawns:find("pal:Anubis:a1").name, "Alpha Anubis Lv 55")
    Expect.equal(spawns:find("pal:Kitsunebi:9"), nil)
    Expect.equal(spawns:find("pal:Nobody:1"), nil)
    Expect.equal(spawns:find("fast_travel:FTPoint1"), nil)
    Expect.equal(spawns:find(nil), nil)
end

function Tests.the_bundled_data_covers_the_paldeck()
    local spawns = Spawns.new(require("encosted.data.pal_spawns"), paldex)
    Expect.truthy(spawns:count() >= 250, "only " .. spawns:count() .. " species")
    local areas = 0
    for _, item in ipairs(spawns.species) do
        Expect.truthy(#item.areas % 3 == 0 and #item.alphas % 3 == 0, "malformed rows for " .. item.code)
        Expect.truthy(#item.areas + #item.alphas > 0, "no place listed for " .. item.code)
        Expect.truthy(item.letter:match("^%u$"), "odd first letter for " .. item.name)
        areas = areas + #item.areas // 3
    end
    Expect.truthy(areas > 3000, "only " .. areas .. " areas")
    Expect.equal(spawns:resolve("SheepBall").name, "Lamball")
    Expect.equal(spawns:resolve("PlantSlime_Flower").name, "Gumoss Flower")
    Expect.truthy(#spawns:entries("Kitsunebi") >= 3)
end

return Tests
