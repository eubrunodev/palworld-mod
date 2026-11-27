local Expect = require("expect")
local Geometry = require("encosted.domain.geometry")
local Terrain = require("encosted.domain.terrain")

local Tests = {}

local CELL = 100.0

local function grid(rows, height_step)
    return Terrain.new({
        min_x = 0.0, max_x = #rows * CELL, min_y = 0.0, max_y = #rows * CELL,
        size = #rows, height_step = height_step or 10.0, rows = rows,
    })
end

local function at(terrain, row, column)
    return { x = terrain.max_x - (row - 0.5) * CELL, y = (column - 0.5) * CELL }
end

local function straight(a, b)
    return Geometry.distance(a.x, a.y, b.x, b.y)
end

function Tests.cells_know_land_water_and_height()
    local terrain = grid({ "0.5", "000", "..0" })
    Expect.equal(terrain:kind(250.0, 50.0), "land")
    Expect.equal(terrain:kind(250.0, 150.0), "water")
    Expect.near(terrain:height(250.0, 250.0), 50.0)
    Expect.equal(terrain:height(250.0, 150.0), nil)
    Expect.equal(terrain:kind(50.0, 250.0), "land")
    Expect.equal(terrain:kind(50.0, 50.0), "water")
    Expect.equal(terrain:kind(-1.0, 50.0), nil)
    Expect.equal(terrain:kind(50.0, 301.0), nil)
    local center = terrain:center(terrain:index_of(250.0, 50.0))
    Expect.near(center.x, 250.0)
    Expect.near(center.y, 50.0)
end

function Tests.an_empty_terrain_covers_nothing()
    local terrain = Terrain.new()
    Expect.equal(terrain:index_of(0.0, 0.0), nil)
    Expect.equal(terrain:path({ x = 0.0, y = 0.0 }, { x = 10.0, y = 10.0 }), nil)
end

function Tests.open_ground_is_walked_in_a_straight_line()
    local terrain = grid({ "00000", "00000", "00000", "00000", "00000" })
    local from, to = at(terrain, 5, 1), at(terrain, 1, 5)
    local path = terrain:path(from, to, true)
    Expect.equal(#path.points, 0)
    Expect.near(path.length, straight(from, to), 0.01)
    Expect.near(path.effort, straight(from, to), 0.01)
end

function Tests.a_lake_is_walked_around()
    local terrain = grid({ "0000000", "0000000", "00...00", "00...00", "00...00", "0000000", "0000000" })
    local from, to = at(terrain, 4, 1), at(terrain, 4, 7)
    local path = terrain:path(from, to, true)
    Expect.truthy(#path.points >= 1, "expected a detour")
    for _, point in ipairs(path.points) do
        Expect.equal(terrain:kind(point.x, point.y), "land")
    end
    Expect.truthy(path.length > straight(from, to), "the detour should be longer than the swim")
    Expect.truthy(path.effort < terrain:line_effort(from, to), "the detour should cost less than the swim")
    Expect.near(path.effort, path.length, path.length * 0.05)
end

function Tests.a_river_with_no_way_around_is_crossed()
    local terrain = grid({ "00.00", "00.00", "00.00", "00.00", "00.00" })
    local from, to = at(terrain, 3, 1), at(terrain, 3, 5)
    local path = terrain:path(from, to, true)
    Expect.near(path.length, straight(from, to), 0.01)
    Expect.truthy(path.effort > path.length * 1.5, "water should cost more than land")
end

function Tests.a_wide_sea_is_avoided_when_a_land_bridge_exists()
    local terrain = grid({
        "000000000",
        "0.......0",
        "0.......0",
        "0.......0",
        "0.......0",
        "0.......0",
        "0.......0",
        "0.......0",
        "000000000",
    })
    local from, to = at(terrain, 5, 1), at(terrain, 5, 9)
    local path = terrain:path(from, to, true)
    for _, point in ipairs(path.points) do
        Expect.equal(terrain:kind(point.x, point.y), "land")
    end
    Expect.truthy(path.length > straight(from, to) * 1.5, "expected the long way around")
end

function Tests.a_steep_ridge_is_crossed_through_its_pass()
    local terrain = grid({ "00N00", "00N00", "00000", "00N00", "00N00" })
    local from, to = at(terrain, 1, 1), at(terrain, 1, 5)
    local path = terrain:path(from, to, true)
    Expect.truthy(#path.points >= 1, "expected a detour through the pass")
    for _, point in ipairs(path.points) do
        Expect.near(terrain:height(point.x, point.y), 0.0)
    end
    Expect.truthy(path.effort < terrain:line_effort(from, to), "the pass should cost less than the climb")
end

function Tests.gentle_slopes_cost_nothing_extra()
    local terrain = grid({ "0123", "0123", "0123", "0123" })
    local from, to = at(terrain, 2, 1), at(terrain, 2, 4)
    local path = terrain:path(from, to, true)
    Expect.equal(#path.points, 0)
    Expect.near(path.effort, straight(from, to), 0.01)
end

function Tests.a_trip_inside_one_cell_is_just_its_length()
    local terrain = grid({ "00", ".0" })
    local land = terrain:path({ x = 110.0, y = 10.0 }, { x = 190.0, y = 70.0 }, true)
    Expect.near(land.effort, 100.0, 0.01)
    Expect.equal(#land.points, 0)
    local water = terrain:path({ x = 10.0, y = 10.0 }, { x = 90.0, y = 70.0 }, true)
    Expect.near(water.length, 100.0, 0.01)
    Expect.near(water.effort, 500.0, 0.01)
end

function Tests.places_off_the_grid_have_no_path()
    local terrain = grid({ "00", "00" })
    Expect.equal(terrain:path({ x = 50.0, y = 50.0 }, { x = 500.0, y = 50.0 }), nil)
    Expect.equal(terrain:path({ x = -50.0, y = 50.0 }, { x = 50.0, y = 50.0 }), nil)
end

function Tests.the_quick_estimate_agrees_with_the_detailed_path()
    local terrain = grid({ "0000000", "0000000", "00...00", "00...00", "00...00", "0000000", "0000000" })
    local from, to = at(terrain, 4, 1), at(terrain, 4, 7)
    local quick, detailed = terrain:path(from, to, false), terrain:path(from, to, true)
    Expect.truthy(detailed.effort <= quick.effort * 1.05, "smoothing should not make the path costlier")
    Expect.truthy(detailed.effort >= quick.effort * 0.6, "estimates drifted apart")
end

function Tests.the_bundled_world_routes_around_the_sea()
    local terrain = Terrain.new(require("encosted.data.terrain"))
    Expect.equal(terrain.size, 128)
    local land = 0
    for _, height in ipairs(terrain.heights) do
        if height then
            land = land + 1
        end
    end
    Expect.truthy(land > 2500 and land < 6000, "odd amount of land: " .. land)

    local start_x, start_y = Geometry.map_to_world(75.0, -440.0)
    local goal_x, goal_y = Geometry.map_to_world(341.9, 358.0)
    local from, to = { x = start_x, y = start_y }, { x = goal_x, y = goal_y }
    Expect.equal(terrain:kind(start_x, start_y), "land")
    Expect.equal(terrain:kind(goal_x, goal_y), "land")
    local path = terrain:path(from, to, true)
    Expect.truthy(#path.points >= 1, "expected waypoints on the way to Duneshelter")
    Expect.truthy(path.effort < terrain:line_effort(from, to) * 0.9, "the planned path should beat the straight line")
    Expect.truthy(path.length < straight(from, to) * 1.5, "the detour is unreasonably long")
    local previous = from
    for _, point in ipairs(path.points) do
        Expect.equal(terrain:kind(point.x, point.y), "land")
        Expect.truthy(straight(previous, point) > 1000.0, "waypoints are too close together")
        previous = point
    end
end

return Tests
