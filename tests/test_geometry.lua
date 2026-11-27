local Expect = require("expect")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

function Tests.world_and_map_round_trip_matches_a_known_merchant()
    local map_x, map_y = Geometry.world_to_map(-408340.66, 75075.875)
    Expect.near(map_x, -180.7, 0.1)
    Expect.near(map_y, -619.7, 0.1)
    local world_x, world_y = Geometry.map_to_world(map_x, map_y)
    Expect.near(world_x, -408340.66, 0.01)
    Expect.near(world_y, 75075.875, 0.01)
end

function Tests.yaw_follows_the_engine_convention()
    Expect.near(Geometry.yaw_to(0, 0, 100, 0), 0.0)
    Expect.near(Geometry.yaw_to(0, 0, 0, 100), 90.0)
    Expect.near(Geometry.yaw_to(0, 0, -100, 0), 180.0)
    Expect.near(Geometry.yaw_to(0, 0, 0, -100), -90.0)
end

function Tests.north_on_the_map_is_yaw_zero()
    local from_x, from_y = Geometry.map_to_world(0, 0)
    local north_x, north_y = Geometry.map_to_world(0, 10)
    local east_x, east_y = Geometry.map_to_world(10, 0)
    Expect.equal(Geometry.cardinal(Geometry.yaw_to(from_x, from_y, north_x, north_y)), "N")
    Expect.equal(Geometry.cardinal(Geometry.yaw_to(from_x, from_y, east_x, east_y)), "E")
end

function Tests.angles_normalize_and_step()
    Expect.near(Geometry.normalize_angle(190), -170.0)
    Expect.near(Geometry.normalize_angle(-190), 170.0)
    Expect.near(Geometry.normalize_angle(-180), 180.0)
    Expect.near(Geometry.step_angle(170, -170, 5), 175.0)
    Expect.near(Geometry.step_angle(10, 12, 5), 12.0)
    Expect.near(Geometry.step_angle(0, -90, 30), -30.0)
end

function Tests.cardinals_cover_the_compass()
    Expect.equal(Geometry.cardinal(0), "N")
    Expect.equal(Geometry.cardinal(44), "NE")
    Expect.equal(Geometry.cardinal(90), "E")
    Expect.equal(Geometry.cardinal(-90), "W")
    Expect.equal(Geometry.cardinal(200), "S")
    Expect.equal(Geometry.cardinal(350), "N")
end

function Tests.distance_is_euclidean()
    Expect.near(Geometry.distance(0, 0, 3, 4), 5.0)
end

return Tests
