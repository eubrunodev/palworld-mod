local Unreal = require("encosted.game.unreal")

local Player = {}

local call, controller, pawn_of = Unreal.call, Unreal.controller, Unreal.pawn_of

-- What the character rides changes a few times an hour, and asking costs a game call, so the
-- answer is kept for MOUNT_LIFE seconds. The kept mount is checked again before it is used.
local MOUNT_LIFE = 0.25
local ridden = { at = nil, pawn = nil, mount = nil }

local function mount_of(pawn)
    local now = os.clock()
    if ridden.pawn ~= pawn or not ridden.at or now < ridden.at or now - ridden.at >= MOUNT_LIFE then
        ridden.pawn, ridden.at, ridden.mount = pawn, now, Unreal.mount_of(pawn)
    end
    local mount = ridden.mount
    if mount and not Unreal.usable(mount) then
        ridden.mount, mount = nil, nil
    end
    return mount
end

function Player.sample(now)
    local player_controller = controller()
    local pawn = player_controller and pawn_of(player_controller)
    if not pawn then
        return nil
    end
    local location = call(pawn, "K2_GetActorLocation")
    local rotation = call(player_controller, "GetControlRotation")
    if not (location and location.X and location.Y and location.Z and rotation and rotation.Yaw) then
        return nil
    end
    return {
        now = now,
        x = location.X,
        y = location.Y,
        z = location.Z,
        yaw = rotation.Yaw,
        pitch = rotation.Pitch,
        mounted = mount_of(pawn) ~= nil,
    }
end

function Player.apply(command)
    local player_controller = controller()
    local pawn = player_controller and pawn_of(player_controller)
    if not pawn then
        return false
    end
    local rotation = call(player_controller, "GetControlRotation")
    local pitch = rotation and rotation.Pitch or 0.0
    call(player_controller, "SetControlRotation", { Pitch = pitch, Yaw = command.yaw, Roll = 0.0 })

    local angle = math.rad(command.yaw)
    local direction = {
        X = math.cos(angle) * command.forward,
        Y = math.sin(angle) * command.forward,
        Z = command.vertical or 0.0,
    }
    local mount = mount_of(pawn)
    if mount then
        call(mount, "AddMovementInput", direction, 1.0, false)
    end
    call(pawn, "AddMovementInput", direction, 1.0, false)
    if command.jump then
        call(pawn, "Jump")
    end
    return true
end

return Player
