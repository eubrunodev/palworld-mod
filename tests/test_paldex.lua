local Expect = require("expect")
local Paldex = require("encosted.domain.paldex")

local Tests = {}

local function real()
    return Paldex.new(require("encosted.data.pal_names"))
end

function Tests.internal_codes_become_the_names_players_know()
    local paldex = real()
    Expect.equal(paldex:name("SheepBall"), "Lamball")
    Expect.equal(paldex:name("Kitsunebi"), "Foxparks")
    Expect.equal(paldex:name("GrassMammoth_Ice"), "Mammorest Cryst")
end

function Tests.boss_and_variant_codes_resolve_to_the_species()
    local paldex = real()
    Expect.equal(paldex:name("BOSS_SheepBall"), "Lamball")
    Expect.equal(paldex:name("GYM_ElecPanda"), "Grizzbolt")
    Expect.equal(paldex:name("GYM_ElecPanda_2"), "Grizzbolt")
    Expect.equal(paldex:name("RAID_BOSS_Anubis"), "Anubis")
    Expect.equal(paldex:name("sheepball"), "Lamball")
end

function Tests.an_unlisted_variant_borrows_the_name_of_its_species()
    local paldex = real()
    Expect.equal(paldex:name("PlantSlime_Flower"), "Gumoss Flower")
    Expect.equal(paldex:name("BOSS_SheepBall_Golden"), "Lamball Golden")
    Expect.equal(paldex:name("Nobody_Special"), "Nobody Special")
end

function Tests.unknown_codes_stay_readable()
    local paldex = real()
    Expect.equal(paldex:name("Hunter_Rifle"), "Hunter Rifle")
    Expect.equal(paldex:name(""), "Unknown")
    Expect.equal(paldex:name(nil), "Unknown")
    Expect.equal(Paldex.new():name("SheepBall"), "SheepBall")
end

function Tests.icons_point_at_the_game_textures_of_known_species()
    local paldex = real()
    Expect.equal(
        paldex:icon("BOSS_kitsunebi"),
        "/Game/Pal/Texture/PalIcon/Normal/T_Kitsunebi_icon_normal.T_Kitsunebi_icon_normal"
    )
    Expect.equal(paldex:icon("Hunter_Rifle"), nil)
    Expect.equal(paldex:icon(nil), nil)
end

function Tests.the_bundled_table_covers_the_paldeck()
    local count = 0
    for code, name in pairs(require("encosted.data.pal_names").names) do
        count = count + 1
        Expect.truthy(code:match("^[%w_]+$"), "odd code " .. code)
        Expect.truthy(#name > 0, "empty name for " .. code)
    end
    Expect.truthy(count >= 300, "only " .. count .. " names")
end

return Tests
