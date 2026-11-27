local FakeHunt = {}

local ATTACK_AGGRESSIVELY = 1
local CAPTURE_SECONDS = 1.5
local HIT_ANGLE, HIT_REACH = 6.0, 2500.0
local PARTNER_REACH = 2000.0
local PARTNER_DAMAGE = 0.25

local function name(value)
    return { ToString = function() return value end }
end

local function wrapped(value)
    return { get = function() return value end }
end

local function valid()
    return true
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
        frame(elapsed)
        skirmish(elapsed or 1.0 / 60.0)
    end
end

return FakeHunt
