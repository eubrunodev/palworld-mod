local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Ground = {}

local attempt, usable = Unreal.attempt, Unreal.usable
local number, items, vector, default_object = Unreal.number, Unreal.items, Unreal.vector, Unreal.default_object

local NAVIGATION_PATH = "/Script/NavigationSystem.Default__NavigationSystemV1"
local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local RETRY_INTERVAL = 30.0
local EMPTY_PATHS_ALLOWED = 3
local PROBE_REACHES = { 90.0, 170.0, 250.0 }
local PROBE_LIFT = 100.0
local FEET_NEAREST, FEET_FARTHEST = 20.0, 250.0
local LARGEST_DROP = 300.0
local SMALLEST_STEP, STEEPEST_CLIMB = 60.0, 0.84
local CALIBRATION_TRIES = 10
local LARGEST_WATER_RATE = 1.0

local PATH_CALLS = {
    function(navigation, context, from, to, pawn)
        return navigation:FindPathToLocationSynchronously(context, from, to, pawn, nil)
    end,
    function(navigation, context, from, to, pawn)
        return navigation:FindPathToLocationSynchronously(context, from, to, pawn)
    end,
    function(navigation, context, from, to)
        return navigation:FindPathToLocationSynchronously(context, from, to)
    end,
}

local path_call = nil
local routing, routing_failed_at, empty_paths = nil, -RETRY_INTERVAL, 0
local probing, probing_failed_at, calibration_misses = nil, -RETRY_INTERVAL, 0

local function note(key, message)
    Journal.note("hunt", key, message)
end

local function flat(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    return math.sqrt(dx * dx + dy * dy)
end

local function without_routes(now, message)
    routing, routing_failed_at, empty_paths = false, now, 0
    note("route", message)
    return nil
end

local function find_path(navigation, context, pawn, from, to)
    local start = { X = from.x, Y = from.y, Z = from.z }
    local finish = { X = to.x, Y = to.y, Z = to.z }
    for index = path_call or 1, path_call or #PATH_CALLS do
        local ok, found = pcall(PATH_CALLS[index], navigation, context, start, finish, pawn)
        if ok and usable(found) then
            path_call = index
            return found
        end
    end
    return nil
end

function Ground.routing(now)
    return not (routing == false and now >= routing_failed_at and now - routing_failed_at < RETRY_INTERVAL)
end

function Ground.route(context, pawn, from, to, now)
    if not Ground.routing(now) then
        return nil
    end
    local navigation = default_object(NAVIGATION_PATH)
    if not navigation then
        return without_routes(now, "game navigation not found, walking straight at targets")
    end
    local path = find_path(navigation, context, pawn, from, to)
    if not path then
        return without_routes(now, "game navigation not available, walking straight at targets")
    end
    local points = {}
    for _, value in ipairs(items(attempt(function() return path.PathPoints end))) do
        local point = vector(value)
        if point then
            points[#points + 1] = point
        end
    end
    if #points < 2 then
        empty_paths = empty_paths + 1
        if routing ~= true and empty_paths >= EMPTY_PATHS_ALLOWED then
            return without_routes(now, "game navigation gives no paths here, walking straight at targets")
        end
        return { none = true }
    end
    routing, empty_paths = true, 0
    note("route", "game navigation readable, walking around obstacles")
    local length = 0.0
    for position = 2, #points do
        length = length + flat(points[position - 1], points[position])
    end
    return {
        points = points,
        length = length,
        gap = flat(points[#points], to),
        partial = attempt(function() return path:IsPartial() end) == true,
        from = { x = from.x, y = from.y },
        to = { x = to.x, y = to.y },
    }
end

function Ground.body(controller, pawn)
    local movement = attempt(function() return pawn.CharacterMovement end)
    if not usable(movement) then
        note("body", "water state not readable, movement component not found")
        return nil, nil, nil
    end
    local wet = number(attempt(function() return movement:GetInWaterRate() end))
    if wet and (wet < 0.0 or wet > LARGEST_WATER_RATE) then
        wet = nil
    end
    local swimming = attempt(function() return movement:IsSwimming() end)
    if type(swimming) ~= "boolean" then
        swimming = attempt(function() return controller:IsSwimming() end)
    end
    if type(swimming) ~= "boolean" then
        swimming = nil
    end
    local falling = attempt(function() return movement:IsFalling() end)
    note("body", (wet ~= nil or swimming ~= nil) and "water state readable" or "water state not readable")
    return wet, swimming, falling == true
end

local function floor_height(tool, pawn, x, y, z)
    local found = vector(attempt(function()
        return tool:GetFloorHitLocationByLocation(pawn, { X = x, Y = y, Z = z })
    end))
    return found and found.z or nil
end

local function calibrated(base, origin, now)
    local good = base ~= nil and base <= origin.z - FEET_NEAREST and base >= origin.z - FEET_FARTHEST
    if good then
        probing, calibration_misses = true, 0
        note("footing", "ground probes readable, watching for ledges")
        return true
    end
    if probing ~= true then
        calibration_misses = calibration_misses + 1
        if calibration_misses >= CALIBRATION_TRIES then
            probing, probing_failed_at, calibration_misses = false, now, 0
            note("footing", "ground probes not readable, ledges are not watched")
        end
    end
    return false
end

function Ground.footing(pawn, origin, yaws, now)
    if probing == false and now >= probing_failed_at and now - probing_failed_at < RETRY_INTERVAL then
        return nil
    end
    local tool = default_object(UTILITY_PATH)
    local lifted = origin.z + PROBE_LIFT
    local base = tool and floor_height(tool, pawn, origin.x, origin.y, lifted)
    if not calibrated(base, origin, now) then
        return nil
    end
    local function walkable(yaw)
        local angle = math.rad(yaw)
        local forward_x, forward_y = math.cos(angle), math.sin(angle)
        for _, reach in ipairs(PROBE_REACHES) do
            local height = floor_height(tool, pawn, origin.x + forward_x * reach, origin.y + forward_y * reach, lifted)
            if not height or base - height > LARGEST_DROP or height - base > math.max(SMALLEST_STEP, reach * STEEPEST_CLIMB) then
                return false
            end
        end
        return true
    end
    local probes = {}
    local ahead = walkable(yaws[1])
    probes[1] = { yaw = yaws[1], clear = ahead }
    for position = 2, #yaws do
        local clear
        if not ahead then
            clear = walkable(yaws[position])
        end
        probes[position] = { yaw = yaws[position], clear = clear }
    end
    return { at = now, probes = probes }
end

return Ground
