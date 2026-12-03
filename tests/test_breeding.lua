local Expect = require("expect")
local FakeGame = require("fake_game")
local FakeBreeding = require("fake_breeding")
local Breeding = require("encosted.domain.breeding")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

local MALE, FEMALE = Breeding.MALE, Breeding.FEMALE
local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
local QUIET = "alerts.rare=false\nalerts.raid=false\nalerts.care=false\nalerts.egg=false\nbattle.card=false\n"

local function species(list)
    local result = {}
    for _, entry in ipairs(list) do
        result[#result + 1] = {
            id = entry[1], rank = entry[2], tribe = entry[3], zukan = entry[4] or 1,
            priority = entry.priority, ignore = entry.ignore,
        }
    end
    return result
end

local function model()
    return Breeding.new(species({
        { "SheepBall", 1470, 1, 1 }, { "PinkCat", 1460, 2, 2 }, { "Kitsunebi", 1400, 4, 5 },
        { "Penguin", 1350, 5, 10 }, { "Kitsunebi_Ice", 1390, 7, 5.5 }, { "Anubis", 570, 6, 100 },
        { "Jetragon", 100, 8, 111, ignore = true },
    }), { { tribe_a = 4, gender_a = MALE, tribe_b = 5, gender_b = 0, child = "Kitsunebi_Ice" } })
end

function Tests.two_pals_of_one_species_make_that_species()
    local breeding = model()
    Expect.equal(breeding:child("Penguin", MALE, "Penguin", FEMALE).id, "Penguin")
    Expect.equal(breeding:child("BOSS_Anubis", MALE, "Anubis", FEMALE).id, "Anubis")
end

function Tests.other_pairs_make_the_pal_with_the_nearest_rank()
    local breeding = model()
    -- (1470 + 570 + 1) // 2 = 1020: nearest is Penguin (330 away) over Anubis (450 away).
    Expect.equal(breeding:child("SheepBall", MALE, "Anubis", FEMALE).id, "Penguin")
    -- 1465 is 5 from both Lamball and Cattiva: the lower rank wins.
    Expect.equal(breeding:child("SheepBall", MALE, "PinkCat", FEMALE).id, "PinkCat")
    -- Jetragon (rank 100, IgnoreCombi) is never the answer, even when nearest.
    Expect.equal(breeding:child("Anubis", MALE, "Jetragon", FEMALE).id, "Anubis")
end

function Tests.the_lower_duplicate_priority_wins_a_tie()
    local breeding = Breeding.new(species({
        { "A", 100, 1 }, { "B", 200, 2 }, { "C", 150, 3, priority = 5 }, { "D", 150, 4, priority = 1 },
    }), {})
    Expect.equal(breeding:child("A", MALE, "B", FEMALE).id, "D")
end

function Tests.special_pairs_follow_the_game_table_and_its_genders()
    local breeding = model()
    Expect.equal(breeding:child("Kitsunebi", MALE, "Penguin", FEMALE).id, "Kitsunebi_Ice")
    Expect.equal(breeding:child("Penguin", FEMALE, "Kitsunebi", MALE).id, "Kitsunebi_Ice")
    -- A female Foxparks does not count, and Foxparks Cryst never comes from ranks.
    Expect.equal(breeding:child("Kitsunebi", FEMALE, "Penguin", MALE).id, "Penguin")
    Expect.equal(breeding:nearest(1390).id, "Kitsunebi")
end

function Tests.a_pal_that_is_not_breedable_makes_nothing()
    local breeding = model()
    Expect.equal(breeding:child("Male_Scholar01", MALE, "Penguin", FEMALE), nil)
end

local function owned(id, gender, place, level, key)
    return { key = key or (id .. gender .. place), id = id, gender = gender, level = level or 10, place = { kind = place, page = 1 } }
end

local function plan(breeding, list, step)
    local planner = breeding:planner(list, step)
    local results, calls = nil, 0
    repeat
        calls = calls + 1
        results = planner()
    until results or calls > 1000
    return results, calls
end

local function by_id(results)
    local found = {}
    for _, result in ipairs(results) do
        found[result.child.id] = result
    end
    return found
end

function Tests.the_plan_lists_every_pal_in_the_game_and_what_you_can_make_now()
    local breeding = model()
    local results, calls = plan(breeding, {
        owned("Kitsunebi", MALE, "box"), owned("Penguin", FEMALE, "box"),
        owned("SheepBall", MALE, "box"), owned("PinkCat", FEMALE, "party"),
    }, 1)
    Expect.truthy(calls > 3, "planned in " .. calls .. " calls")
    Expect.equal(#results, 7)
    Expect.equal(results[1].child.id, "SheepBall")
    local found = by_id(results)
    local cryst = found.Kitsunebi_Ice
    Expect.truthy(cryst.ready)
    Expect.equal(cryst.owned, false)
    Expect.equal(cryst.father.id, "Kitsunebi")
    Expect.equal(cryst.mother.id, "Penguin")
    -- Anubis needs a pair you do not have: shown with what is missing.
    local anubis = found.Anubis
    Expect.equal(anubis.ready, false)
    Expect.truthy(#anubis.missing >= 1)
    -- Jetragon only ever comes from two Jetragons.
    Expect.equal(found.Jetragon.father_species.id, "Jetragon")
    Expect.equal(found.Jetragon.mother_species.id, "Jetragon")
end

function Tests.the_parents_picked_are_the_ones_in_the_palbox_then_the_strongest()
    local breeding = model()
    local results = plan(breeding, {
        owned("Penguin", MALE, "party", 50, "party male"),
        owned("Penguin", MALE, "box", 5, "weak box male"),
        owned("Penguin", MALE, "box", 30, "strong box male"),
        owned("Penguin", FEMALE, "base", 9, "worker"),
    })
    local penguin = by_id(results).Penguin
    Expect.truthy(penguin.ready)
    Expect.equal(penguin.father.key, "strong box male")
    Expect.equal(penguin.mother.key, "worker")
end

function Tests.a_pair_you_only_half_own_says_which_parent_and_gender_is_missing()
    local breeding = model()
    local results = plan(breeding, { owned("Penguin", MALE, "box"), owned("Anubis", MALE, "box") })
    for _, result in ipairs(results) do
        Expect.falsy(result.ready, result.child.id .. " cannot be made without a female")
    end
    local penguin = by_id(results).Penguin
    Expect.equal(penguin.missing[1].entry.id, "Penguin")
    Expect.equal(penguin.missing[1].gender, "female")
    Expect.equal(penguin.missing[1].other_gender, true)
end

-- In the game ------------------------------------------------------------------------------

local function boot(breeding, settings)
    local x, y = Geometry.map_to_world(75.0, -440.0)
    local world = FakeGame.install({
        x = x, y = y,
        files = { [SETTINGS_FILE] = QUIET .. (settings or "") },
        breeding = breeding,
    })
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

local function open_breeding(world)
    world.press("INS")
    for _ = 1, 3 do
        world.press("PAGE_DOWN")
    end
    world.frame()
end

local FAMILY = {
    { id = "Kitsunebi", gender = MALE, level = 12 },
    { id = "Penguin", gender = FEMALE, level = 9 },
    { id = "SheepBall", gender = MALE },
    { id = "PinkCat", gender = FEMALE },
}

function Tests.in_game_nothing_is_read_while_the_breeding_page_is_closed()
    local world = boot({ box = FAMILY, cakes = 1 })
    world.run(5)
    world.press("INS")
    world.run(2)
    Expect.equal(world.table_walks.monsters, nil)
    Expect.equal(world.slot_reads, 0)
    Expect.equal(world.work_lookups, nil)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_the_page_lists_what_the_box_can_make_and_breeds_it_at_the_farm()
    local world = boot({ box = FAMILY, cakes = 1 })
    world.frame()
    open_breeding(world)
    local ready = world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    Expect.truthy(ready, "the page never offered Foxparks Cryst")
    Expect.truthy(world.shows("NEW"))
    Expect.truthy(world.shows("4 in the Palbox, 0 with you, 0 at bases"))
    Expect.truthy(world.shows("Farmhouse: empty, no Cake"))
    Expect.truthy(world.shows("FOXPARKS + PENGULLET"))
    Expect.truthy(world.shows("Puts Foxparks (male, Lv 12, Palbox page 1) and Pengullet (female, Lv 9, Palbox page 1)"))
    Expect.equal(world.table_walks.monsters, 1)
    world.press("RIGHT_ARROW")
    local done = world.run(10, function() return world.shows("Breeding Foxparks Cryst at Farmhouse") end)
    Expect.truthy(done, "breeding never finished")
    Expect.equal(world.assigned_ids(), "Kitsunebi,Penguin")
    Expect.equal(world.box_ids(), "SheepBall,PinkCat")
    Expect.equal(world.cakes, 0)
    Expect.equal(table.concat(world.requests, ","), "move,move,assign,assign,cake")
    Expect.truthy(logged(world, "breeding: Breeding Foxparks Cryst at Farmhouse"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_the_pals_already_in_the_farm_go_back_to_normal_work()
    local world = boot({
        box = FAMILY, cake = true,
        farm_pals = { { id = "ChickenPal", gender = MALE }, { id = "ChickenPal", gender = FEMALE } },
    })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    Expect.truthy(world.shows("Farmhouse: Chikipi + Chikipi"))
    world.press("RIGHT_ARROW")
    world.run(10, function() return world.shows("Breeding Foxparks Cryst at Farmhouse") end)
    Expect.equal(world.assigned_ids(), "Kitsunebi,Penguin")
    Expect.equal(table.concat(world.requests, ","), "move,move,unassign,unassign,assign,assign")
end

function Tests.in_game_without_a_cake_the_parents_wait_in_the_farm()
    local world = boot({ box = FAMILY, cakes = 0 })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    world.press("RIGHT_ARROW")
    local told = world.run(15, function() return world.shows("Put a Cake in the farm to start") end)
    Expect.truthy(told, "never asked for a Cake")
    Expect.equal(world.assigned_ids(), "Kitsunebi,Penguin")
end

function Tests.in_game_without_a_breeding_farm_it_says_what_to_build()
    local world = boot({ box = FAMILY, farm = false })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    Expect.truthy(world.shows("None built yet"))
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Build a Breeding Farm at one of your bases first"))
    Expect.equal(#world.requests, 0)
end

function Tests.in_game_a_move_the_game_refuses_stops_with_what_to_do()
    local world = boot({ box = FAMILY, cakes = 1, refuse_moves = true })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    world.press("RIGHT_ARROW")
    local told = world.run(15, function() return world.shows("Stand at that base's Palbox and try again") end)
    Expect.truthy(told, "the refusal was never reported")
    Expect.equal(world.assigned_ids(), "")
    Expect.equal(world.box_ids(), "Kitsunebi,Penguin,SheepBall,PinkCat")
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_a_full_base_is_reported_before_anything_moves()
    local world = boot({ box = FAMILY, cakes = 1, worker_slots = 1, workers = { { id = "ChickenPal", gender = MALE } } })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    world.press("RIGHT_ARROW")
    local told = world.run(5, function() return world.shows("No free worker spot at Farmhouse") end)
    Expect.truthy(told)
    Expect.equal(#world.requests, 0)
end

function Tests.in_game_the_show_filter_goes_from_new_to_what_you_can_make_to_the_whole_game()
    local world = boot({ box = FAMILY, cakes = 1 })
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Breed Foxparks Cryst") end)
    Expect.truthy(world.shows("New (1)"))
    Expect.falsy(world.shows("Cattiva"))
    for _ = 1, 4 do
        world.press("DOWN_ARROW")
    end
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Can make (3)"))
    Expect.truthy(world.shows("Cattiva"))
    Expect.falsy(world.shows("Anubis"))
    Expect.truthy(world.saved():find("breed.show=ready", 1, true) ~= nil)
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Whole game (7)"))
    Expect.truthy(world.shows("NEED"))
    -- Every Pal is listed, with the parents it needs and what you lack.
    for _ = 1, 12 do
        world.press("DOWN_ARROW")
        world.frame()
        if world.shows("You need:") then
            break
        end
    end
    Expect.truthy(world.shows("You need:"), "no Pal said what it needs")
end

function Tests.in_game_breeding_a_pal_you_lack_parents_for_says_what_is_missing()
    local world = boot({ box = { { id = "Penguin", gender = MALE } }, cakes = 1 }, "breed.show=game\n")
    world.frame()
    open_breeding(world)
    world.run(5, function() return world.shows("Whole game (7)") end)
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("You need:"))
    Expect.equal(#world.requests, 0)
end

function Tests.in_game_holding_a_key_repeats_it_in_the_open_menu()
    local world = boot({ box = FAMILY, cakes = 1 })
    world.frame()
    local Pad = require("encosted.game.pad")
    local function downs(seconds)
        local count = 0
        for _ = 1, math.floor(seconds * 60) do
            world.time = world.time + 1.0 / 60.0
            for _, action in ipairs(Pad.sample(world.time, true)) do
                if action == "down" then
                    count = count + 1
                end
            end
        end
        return count
    end
    world.hold("Down")
    local held = downs(1.0)
    Expect.truthy(held >= 6 and held <= 12, "a held key repeated " .. held .. " times in a second")
    world.release("Down")
    Expect.equal(downs(0.5), 0)
    world.hold("Gamepad_DPad_Up")
    local climbs = 0
    for _ = 1, 30 do
        world.time = world.time + 1.0 / 60.0
        for _, action in ipairs(Pad.sample(world.time, true)) do
            if action == "up" then
                climbs = climbs + 1
            end
        end
    end
    Expect.equal(climbs, 0, "holding D-pad up must not scroll: it closes the menu")
end

function Tests.in_game_breeding_data_that_cannot_be_read_is_said_on_the_page()
    local world = boot({ box = FAMILY, tables = false })
    world.frame()
    open_breeding(world)
    world.run(3)
    Expect.truthy(world.shows("Breeding data not readable in this game version. See UE4SS.log"))
    Expect.truthy(logged(world, "breeding: breeding data not readable"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_a_big_palbox_is_read_a_little_each_frame()
    local box = {}
    for index = 1, 300 do
        box[index] = { id = index % 2 == 0 and "Penguin" or "SheepBall", gender = index % 3 == 0 and FEMALE or MALE }
    end
    local world = boot({ box = box, box_size = 960, cakes = 1 })
    world.slot_cost = 0.00005
    world.frame()
    world.press("INS")
    for _ = 1, 3 do
        world.press("PAGE_DOWN")
    end
    local previous, worst = world.slot_reads, 0
    for _ = 1, 600 do
        world.frame()
        worst = math.max(worst, world.slot_reads - previous)
        previous = world.slot_reads
        if world.shows("300 in the Palbox") then
            break
        end
    end
    Expect.truthy(world.shows("300 in the Palbox"), "the box was never read")
    Expect.truthy(worst >= 1 and worst <= 20, "read " .. worst .. " Palbox slots in one frame")
end

return Tests
