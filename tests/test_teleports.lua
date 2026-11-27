local Expect = require("expect")
local Teleports = require("encosted.domain.teleports")

local Tests = {}

local DATA = {
    points = {
        { id = "FTPoint1", name = "Home", map = "palpagos", x = 0.0, y = 0.0, z = 0.0 },
        { id = "FTPoint2", name = "Hill", map = "palpagos", x = 1000.0, y = 0.0, z = 50.0 },
        { id = "WatchTower_3", name = "Far Tower", map = "palpagos", x = 90000.0, y = 0.0, z = 0.0 },
    },
}

function Tests.points_are_found_whatever_the_letter_case()
    local teleports = Teleports.new(DATA)
    Expect.equal(#teleports.points, 3)
    Expect.equal(teleports:find("FTPoint2").name, "Hill")
    Expect.equal(teleports:find("ftpoint2").name, "Hill")
    Expect.equal(teleports:find("WATCHTOWER_3").name, "Far Tower")
    Expect.equal(teleports:find("Nowhere"), nil)
    Expect.equal(teleports:find(nil), nil)
end

function Tests.unlock_states_are_unknown_until_the_game_reports_them()
    local teleports = Teleports.new(DATA)
    Expect.equal(teleports:known(), false)
    Expect.equal(teleports:unlocked(teleports:find("FTPoint1")), nil)
    Expect.equal(teleports:unlocked_count(), 0)
    teleports:update({ ftpoint1 = true, FTPoint2 = false, Unlisted = true })
    Expect.equal(teleports:known(), true)
    Expect.equal(teleports:unlocked(teleports:find("FTPoint1")), true)
    Expect.equal(teleports:unlocked(teleports:find("FTPoint2")), false)
    Expect.equal(teleports:unlocked(teleports:find("WatchTower_3")), false)
    Expect.equal(teleports:unlocked_count(), 1)
    teleports:update(nil)
    Expect.equal(teleports:known(), false)
    Expect.equal(teleports:unlocked(teleports:find("FTPoint1")), nil)
end

function Tests.nearest_can_be_limited_to_some_points()
    local teleports = Teleports.new(DATA)
    local point, distance = teleports:nearest(900.0, 0.0)
    Expect.equal(point.name, "Hill")
    Expect.near(distance, 100.0)
    point, distance = teleports:nearest(900.0, 0.0, function(candidate) return candidate.id ~= "FTPoint2" end)
    Expect.equal(point.name, "Home")
    Expect.near(distance, 900.0)
    Expect.equal(teleports:nearest(0.0, 0.0, function() return false end), nil)
    Expect.equal(Teleports.new():nearest(0.0, 0.0), nil)
end

function Tests.bases_join_the_network_as_points_that_are_always_unlocked()
    local teleports = Teleports.new(DATA)
    teleports:set_bases({ { x = 500.0, y = 0.0, z = 0.0 }, { name = "Mine", x = 60000.0, y = 0.0, z = 0.0 } })
    Expect.equal(#teleports.bases, 2)
    Expect.equal(teleports.bases[1].name, "Base 1")
    Expect.equal(teleports.bases[2].name, "Mine")
    Expect.equal(teleports:unlocked(teleports.bases[1]), true)
    Expect.equal(teleports:can_arrive(teleports.bases[1]), true)
    local point, distance = teleports:nearest(450.0, 0.0)
    Expect.equal(point.name, "Base 1")
    Expect.near(distance, 50.0)
    Expect.equal(teleports:unlocked_count(), 0)
    teleports:set_bases(nil)
    Expect.equal(#teleports.bases, 0)
    Expect.equal(teleports:nearest(450.0, 0.0).name, "Home")
end

function Tests.the_nearest_few_come_sorted_and_limited()
    local teleports = Teleports.new(DATA)
    teleports:set_bases({ { name = "Camp", x = 400.0, y = 0.0, z = 0.0 } })
    local found = teleports:nearest_few(0.0, 0.0, 3)
    Expect.equal(#found, 3)
    Expect.equal(found[1].point.name, "Home")
    Expect.equal(found[2].point.name, "Camp")
    Expect.equal(found[3].point.name, "Hill")
    Expect.near(found[3].distance, 1000.0)
    Expect.equal(#teleports:nearest_few(0.0, 0.0, 10), 4)
    Expect.equal(#teleports:nearest_few(0.0, 0.0, 2, function(point) return point.base ~= true end), 2)
end

function Tests.world_rules_can_switch_fast_travel_off_or_limit_it_to_bases()
    local teleports = Teleports.new(DATA)
    teleports:update({ FTPoint1 = true })
    teleports:set_bases({ { name = "Camp", x = 400.0, y = 0.0, z = 0.0 } })
    local statue, locked, base = teleports:find("FTPoint1"), teleports:find("FTPoint2"), teleports.bases[1]
    Expect.equal(teleports:allowed(), true)
    Expect.equal(teleports:can_depart(locked), true)
    Expect.equal(teleports:can_arrive(locked), false)
    Expect.equal(teleports:can_arrive(statue), true)

    teleports:set_rules({ enabled = true, only_bases = true })
    Expect.equal(teleports:can_depart(statue), false)
    Expect.equal(teleports:can_arrive(statue), false)
    Expect.equal(teleports:can_arrive(base), true)

    teleports:set_rules({ enabled = false })
    Expect.equal(teleports:allowed(), false)
    Expect.equal(teleports:can_depart(base), false)
    Expect.equal(teleports:can_arrive(base), false)

    teleports:set_rules(nil)
    Expect.equal(teleports:can_arrive(statue), true)
end

function Tests.the_bundled_list_is_complete_and_well_formed()
    local teleports = Teleports.new(require("encosted.data.fast_travel"))
    Expect.truthy(#teleports.points >= 150, "only " .. #teleports.points .. " points")
    local names = {}
    for _, point in ipairs(teleports.points) do
        Expect.truthy(point.id:match("^[%w_]+$"), "odd id " .. point.id)
        Expect.truthy(#point.name > 0 and not names[point.name], "missing or repeated name " .. point.name)
        Expect.truthy(type(point.x) == "number" and type(point.y) == "number", "no position for " .. point.id)
        names[point.name] = true
    end
    Expect.equal(teleports:find("FTPoint24").name, "Small Settlement")
end

return Tests
