local FakeHunt = {}

local ATTACK_AGGRESSIVELY = 1
local CAPTURE_SECONDS = 1.5
local HIT_ANGLE, HIT_REACH = 6.0, 2500.0
local PARTNER_REACH = 2000.0
local PARTNER_DAMAGE = 0.25
local NAVIGATION_PATH = "/Script/NavigationSystem.Default__NavigationSystemV1"
local METER = 100.0
local CELL = 100.0
local MARGIN = 3000.0
local FEET = 90.0
local WALL_TOP, PIT_FLOOR, POND_FLOOR = 1000.0, -5000.0, -150.0
local STEPS = {
    { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
    { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
}

local function name(value)
    return { ToString = function() return value end }
end

local function wrapped(value)
    return { get = function() return value end }
end

local function valid()
    return true
end

local function regions(list, origin_x, origin_y)
    local result = {}
    for _, area in ipairs(list or {}) do
        result[#result + 1] = {
            x1 = origin_x + math.min(area[1], area[3]) * METER,
            y1 = origin_y + math.min(area[2], area[4]) * METER,
            x2 = origin_x + math.max(area[1], area[3]) * METER,
            y2 = origin_y + math.max(area[2], area[4]) * METER,
        }
    end
    return result
end

local function inside(areas, x, y)
    for _, area in ipairs(areas) do
        if x >= area.x1 and x <= area.x2 and y >= area.y1 and y <= area.y2 then
            return true
        end
    end
    return false
end

local function install_ground(world, options, pawn, utility)
    local walls = regions(options.walls, world.x, world.y)
    local ponds = regions(options.ponds, world.x, world.y)
    local pits = regions(options.pits, world.x, world.y)
    world.bumps, world.swum, world.fell, world.paths = 0, 0.0, false, 0

    local function closed(x, y)
        return inside(walls, x, y) or inside(ponds, x, y) or inside(pits, x, y)
    end

    local function sight(from, to)
        local dx, dy = to.x - from.x, to.y - from.y
        local pieces = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / (CELL * 0.25)))
        for piece = 0, pieces do
            local share = piece / pieces
            if closed(from.x + dx * share, from.y + dy * share) then
                return false
            end
        end
        return true
    end

    local function navigate(from, to)
        if closed(from.X, from.Y) then
            return {}, true
        end
        local min_x, min_y = math.min(from.X, to.X) - MARGIN, math.min(from.Y, to.Y) - MARGIN
        local columns = math.ceil((math.max(from.X, to.X) + MARGIN - min_x) / CELL)
        local rows = math.ceil((math.max(from.Y, to.Y) + MARGIN - min_y) / CELL)
        local function center(column, row)
            return { x = min_x + (column + 0.5) * CELL, y = min_y + (row + 0.5) * CELL }
        end
        local function open(column, row)
            if column < 0 or row < 0 or column >= columns or row >= rows then
                return false
            end
            local spot = center(column, row)
            return not closed(spot.x, spot.y)
        end
        local start_column, start_row = math.floor((from.X - min_x) / CELL), math.floor((from.Y - min_y) / CELL)
        local goal_column, goal_row = math.floor((to.X - min_x) / CELL), math.floor((to.Y - min_y) / CELL)
        local start, goal = start_row * columns + start_column, goal_row * columns + goal_column
        local came, queue, head = { [start] = start }, { start }, 1
        local nearest, nearest_gap = start, math.huge
        while queue[head] do
            local current = queue[head]
            head = head + 1
            local column, row = current % columns, current // columns
            local away = (column - goal_column) ^ 2 + (row - goal_row) ^ 2
            if away < nearest_gap then
                nearest, nearest_gap = current, away
            end
            if current == goal then
                break
            end
            for _, step in ipairs(STEPS) do
                local next_column, next_row = column + step[1], row + step[2]
                local id = next_row * columns + next_column
                local free = open(next_column, next_row)
                if free and step[1] ~= 0 and step[2] ~= 0 then
                    free = open(column + step[1], row) and open(column, row + step[2])
                end
                if free and came[id] == nil then
                    came[id] = current
                    queue[#queue + 1] = id
                end
            end
        end
        local complete = came[goal] ~= nil
        local cells, current = {}, complete and goal or nearest
        while current ~= start do
            table.insert(cells, 1, current)
            current = came[current]
        end
        local points = { { x = from.X, y = from.Y } }
        for _, id in ipairs(cells) do
            points[#points + 1] = center(id % columns, id // columns)
        end
        if complete then
            points[#points] = { x = to.X, y = to.Y }
        end
        local smooth, anchor = { points[1] }, 1
        while anchor < #points do
            local reach = anchor + 1
            for candidate = #points, anchor + 2, -1 do
                if sight(points[anchor], points[candidate]) then
                    reach = candidate
                    break
                end
            end
            smooth[#smooth + 1] = points[reach]
            anchor = reach
        end
        return smooth, not complete
    end

    local navigation = {
        IsValid = valid,
        FindPathToLocationSynchronously = function(_, _, from, to)
            world.paths = world.paths + 1
            local points, partial = {}, true
            if options.navigation ~= "empty" then
                points, partial = navigate(from, to)
            end
            local listed = {}
            for index, point in ipairs(points) do
                listed[index] = { X = point.x, Y = point.y, Z = from.Z }
            end
            return { IsValid = valid, PathPoints = listed, IsPartial = function() return partial end }
        end,
    }
    local find = StaticFindObject
    StaticFindObject = function(path)
        if path == NAVIGATION_PATH then
            return options.navigation ~= false and navigation or nil
        end
        return find(path)
    end

    if utility and options.floor_probe ~= false then
        utility.GetFloorHitLocationByLocation = function(_, _, location)
            local floor = world.z - FEET
            if options.floor_probe == "garbage" then
                floor = world.z + 5000.0
            elseif inside(walls, location.X, location.Y) then
                floor = floor + WALL_TOP
            elseif inside(pits, location.X, location.Y) then
                floor = floor + PIT_FLOOR
            elseif inside(ponds, location.X, location.Y) then
                floor = floor + POND_FLOOR
            end
            return { X = location.X, Y = location.Y, Z = floor }
        end
    end

    local movement = pawn.CharacterMovement or { IsValid = valid }
    pawn.CharacterMovement = movement
    movement.IsFalling = movement.IsFalling or function() return false end
    if options.water_sense ~= false then
        movement.GetInWaterRate = function() return inside(ponds, world.x, world.y) and 1.0 or 0.0 end
        movement.IsSwimming = function() return inside(ponds, world.x, world.y) end
    end

    return function(step, before_x, before_y)
        if inside(walls, world.x, world.y) then
            world.bumps = world.bumps + 1
            if not inside(walls, before_x, world.y) then
                world.x = before_x
            elseif not inside(walls, world.x, before_y) then
                world.y = before_y
            else
                world.x, world.y = before_x, before_y
            end
        end
        if inside(pits, world.x, world.y) then
            world.fell = true
        end
        if inside(ponds, world.x, world.y) then
            world.swum = world.swum + step
        end
    end
end

function FakeHunt.install(world, options, game)
    local pawn, controller, pals = game.pawn, game.controller, game.pals
    local holder, utility = pals.holders[1], pals.utility
    local pending = {}

    world.health = options.health or 1.0
    world.spheres = options.spheres or {}
    world.ball = options.ball or next(world.spheres) or "None"
    world.stance = options.stance or 0
    world.orders, world.presses, world.thrown, world.captured, world.defeated = 0, 0, 0, 0, 0

    local settle_ground = install_ground(world, options, pawn, utility)

    local function wild(actor)
        local spec = actor.spec
        return actor:IsValid() and not spec.own and not spec.fainted and not spec.capturing
    end

    local function offset(actor)
        local dx, dy = actor.spec.x - world.x, actor.spec.y - world.y
        return math.sqrt(dx * dx + dy * dy), math.deg(math.atan(dy, dx))
    end

    local function closest(accept)
        local found, nearest
        for _, actor in ipairs(pals.monsters) do
            if wild(actor) then
                local distance, bearing = offset(actor)
                if accept(distance, bearing) and (not nearest or distance < nearest) then
                    found, nearest = actor, distance
                end
            end
        end
        return found
    end

    if options.vitals ~= false then
        for _, actor in ipairs(pals.monsters) do
            local spec, component = actor.spec, actor.CharacterParameterComponent
            component.GetHPRate = function() return spec.hp or 1.0 end
            component.GetIsCapturedProcessing = function() return spec.capturing == true end
        end
        pawn.CharacterParameterComponent.GetHPRate = function() return world.health end
    end

    if holder then
        local spawned = holder.TryGetSpawnedOtomo
        holder.TryGetSpawnedOtomo = function()
            if world.recalled then
                return nil
            end
            return spawned()
        end
        if options.direct_order ~= false then
            holder.SetDirectOrderTarget_ToServer = function(_, actor)
                world.orders = world.orders + 1
                if options.direct_order ~= "ignored" then
                    world.ordered = actor
                end
            end
            holder.GetDirectOrderTarget = function() return world.ordered end
        end
        holder.GetOtomoOrder = function() return world.stance end
        holder.RequestSetOtomoOrder = function(_, value) world.stance = value end
    end

    local inventory = {
        IsValid = valid,
        CountItemNum = function(_, id) return world.spheres[id:ToString()] or 0 end,
    }
    local selector = {
        IsValid = valid,
        spawnedBallMap = {
            ForEach = function(_, visit)
                for id in pairs(world.spheres) do
                    visit(wrapped(name(id)), wrapped(true))
                end
            end,
        },
        GetNowEquipedBallItemID = function(_, out) out.OutBallItemID = name(world.ball) end,
    }
    if utility then
        utility.GetIsCharacterCaptureable = function(_, _, id)
            return (options.uncapturable or {})[id:ToString()] ~= true
        end
        if options.inventory ~= false then
            utility.GetLocalInventoryData = function() return inventory end
        end
    end
    controller.GetLoadoutSelectorComponent = function() return selector end

    local function land()
        local left = world.spheres[world.ball] or 0
        if options.throw_button == "dud" or left <= 0 then
            return
        end
        world.spheres[world.ball] = left - 1
        world.thrown = world.thrown + 1
        local hit = closest(function(distance, bearing)
            local off = math.abs((bearing - world.yaw + 180.0) % 360.0 - 180.0)
            return off <= HIT_ANGLE and distance <= HIT_REACH
        end)
        if hit then
            hit.spec.capturing = true
            pending[#pending + 1] = { actor = hit, at = world.time + CAPTURE_SECONDS }
        end
    end

    if options.throw_button ~= false then
        controller.OnPressedThrowPalButtonDelegate = {
            Broadcast = function()
                world.presses = world.presses + 1
                world.winding = true
            end,
        }
        controller.OnReleasedThrowPalButtonDelegate = {
            Broadcast = function()
                if world.winding then
                    world.winding = false
                    land()
                end
            end,
        }
    end

    local turn = controller.SetControlRotation
    controller.SetControlRotation = function(self, rotation)
        world.pitch = rotation.Pitch
        return turn(self, rotation)
    end

    local function settle()
        for index = #pending, 1, -1 do
            local capture = pending[index]
            if world.time >= capture.at then
                table.remove(pending, index)
                local actor = capture.actor
                actor.spec.capturing = false
                if actor.spec.catch ~= false then
                    actor.IsValid = function() return false end
                    world.captured = world.captured + 1
                    if world.ordered == actor then
                        world.ordered = nil
                    end
                end
            end
        end
    end

    local function skirmish(step)
        settle()
        if not (holder and holder.TryGetSpawnedOtomo()) then
            return
        end
        local target = world.ordered
        if not target and world.stance == ATTACK_AGGRESSIVELY then
            target = closest(function(distance) return distance <= PARTNER_REACH end)
        end
        if not target or not wild(target) or target.spec.sturdy then
            return
        end
        local spec = target.spec
        spec.hp = (spec.hp or 1.0) - (options.partner_damage or PARTNER_DAMAGE) * step
        if spec.hp <= 0.0 then
            spec.hp, spec.fainted = 0.0, true
            world.defeated = world.defeated + 1
            world.ordered = nil
        end
    end

    local frame = world.frame
    world.frame = function(elapsed)
        local step, before_x, before_y = elapsed or 1.0 / 60.0, world.x, world.y
        frame(elapsed)
        settle_ground(step, before_x, before_y)
        skirmish(step)
    end
end

return FakeHunt
