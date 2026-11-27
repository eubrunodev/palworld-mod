local Unreal = require("encosted.game.unreal")

local Player = {}

local attempt, usable, controller, pawn_of = Unreal.attempt, Unreal.usable, Unreal.controller, Unreal.pawn_of

local function mount_of(pawn)
    local found = attempt(function() return pawn:GetAttachParentActor() end)
    return usable(found) and found or nil
end

function Player.sample(now)
    local player_controller = controller()
    local pawn = player_controller and pawn_of(player_controller)
    if not pawn then
        return nil
    end
    local location = attempt(function() return pawn:K2_GetActorLocation() end)
    local rotation = attempt(function() return player_controller:GetControlRotation() end)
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
    local rotation = attempt(function() return player_controller:GetControlRotation() end)
    local pitch = rotation and rotation.Pitch or 0.0
    attempt(function()
        player_controller:SetControlRotation({ Pitch = pitch, Yaw = command.yaw, Roll = 0.0 })
    end)

    local angle = math.rad(command.yaw)
    local direction = {
        X = math.cos(angle) * command.forward,
        Y = math.sin(angle) * command.forward,
        Z = command.vertical or 0.0,
    }
    local mount = mount_of(pawn)
    if mount then
        attempt(function() mount:AddMovementInput(direction, 1.0, false) end)
    end
    attempt(function() pawn:AddMovementInput(direction, 1.0, false) end)
    if command.jump then
        attempt(function() pawn:Jump() end)
    end
    return true
end

return Player
