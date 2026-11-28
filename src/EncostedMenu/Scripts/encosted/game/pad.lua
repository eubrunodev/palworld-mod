local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

-- Reads the gamepad through the player controller, so the menu works with a controller,
-- a real one or the touch controller of Steam Link, without any Steam Input setup.
-- Holding D-pad up opens and closes the menu. While it is open the D-pad moves and
-- changes, A changes the row forward, B closes, LB and RB turn the page, and the
-- character ignores the controller so those buttons do not also jump or attack.
local Pad = {}

local HOLD_TO_TOGGLE = 0.6
local DEVICE_INTERVAL = 0.1
local STICK_SHARE = 0.35
local TOGGLE_KEY = "Gamepad_DPad_Up"

local MENU_KEYS = {
    { "Gamepad_DPad_Up", "up" },
    { "Gamepad_DPad_Down", "down" },
    { "Gamepad_DPad_Left", "left" },
    { "Gamepad_DPad_Right", "right" },
    { "Gamepad_FaceButton_Bottom", "right" },
    { "Gamepad_FaceButton_Right", "menu" },
    { "Gamepad_LeftShoulder", "page_previous" },
    { "Gamepad_RightShoulder", "page_next" },
}
local STICKS = { "Gamepad_LeftX", "Gamepad_LeftY", "Gamepad_RightX", "Gamepad_RightY" }
local MOUSE = { "MouseX", "MouseY" }

local keys = {}
local was_active = {}
local was_open = false
local toggled = false
local device = "keys"
local device_checked_at = nil
local frozen = nil

local function key(name)
    local made = keys[name]
    if made == nil then
        made = Unreal.attempt(function() return { KeyName = FName(name) } end) or false
        keys[name] = made
    end
    return made or nil
end

-- A tap shorter than a frame is only seen as "just pressed", a held key only as "down".
local function active(controller, name)
    local fkey = key(name)
    if not fkey then
        return false
    end
    return Unreal.call(controller, "WasInputKeyJustPressed", fkey) == true
        or Unreal.call(controller, "IsInputKeyDown", fkey) == true
end

local function deflection(controller, names)
    local total = 0.0
    for _, name in ipairs(names) do
        local fkey = key(name)
        local value = fkey and Unreal.number(Unreal.call(controller, "GetInputAnalogKeyState", fkey))
        if value then
            total = total + math.abs(value)
        end
    end
    return total
end

local function read_menu_keys(controller, actions, opened)
    for _, entry in ipairs(MENU_KEYS) do
        local name, action = entry[1], entry[2]
        local on = active(controller, name)
        -- Keys already held when the menu opens, like the D-pad up that opened it, wait for a new press.
        if on and not was_active[name] and not opened then
            actions[#actions + 1] = action
            device = "pad"
            Journal.note("pad", "menu_keys", "controller buttons drive the menu")
        end
        was_active[name] = on
    end
end

local function read_toggle(controller, actions)
    local fkey = key(TOGGLE_KEY)
    local ok, value = false, nil
    if fkey then
        ok, value = Unreal.try(controller, "GetInputKeyTimeDown", fkey)
    end
    if not ok then
        Journal.note("pad", "reads", "controller buttons cannot be read (GetInputKeyTimeDown failed), the menu needs the keyboard keys")
    end
    local held = ok and Unreal.number(value) or 0.0
    if held >= HOLD_TO_TOGGLE then
        if not toggled then
            toggled = true
            actions[#actions + 1] = "menu"
            device = "pad"
            Journal.note("pad", "toggle", "menu toggled by holding D-pad up")
        end
    elseif held <= 0.0 then
        toggled = false
    end
end

-- The device last used decides which buttons the menu and the on-screen button show:
-- a stick moved means a controller, the mouse moved means keyboard and mouse.
local function read_device(controller, now)
    if device_checked_at and now - device_checked_at < DEVICE_INTERVAL and now >= device_checked_at then
        return
    end
    device_checked_at = now
    if deflection(controller, STICKS) > STICK_SHARE then
        device = "pad"
    elseif deflection(controller, MOUSE) > 0.0 then
        device = "keys"
    end
end

-- Returns the menu actions pressed on the controller this frame and the device last used.
function Pad.sample(now, menu_open)
    local actions = {}
    local controller = Unreal.controller()
    if not controller then
        was_open = menu_open
        return actions, device
    end
    if menu_open then
        read_menu_keys(controller, actions, not was_open)
    else
        was_active = {}
    end
    was_open = menu_open
    read_toggle(controller, actions)
    read_device(controller, now)
    return actions, device
end

local function address(object)
    return Unreal.attempt(function() return object:GetAddress() end)
end

local function release()
    local record = frozen
    frozen = nil
    if record and Unreal.usable(record.pawn) and Unreal.usable(record.controller) then
        Unreal.call(record.pawn, "EnableInput", record.controller)
    end
end

-- Keeps the character from acting on the buttons that drive the menu while it is open, and
-- gives the controls back as soon as it closes. Only the character's input is switched off,
-- never the controller's own, so the game's pause menu still opens.
function Pad.hold(menu_open)
    if not menu_open then
        release()
        return
    end
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    if not pawn then
        return
    end
    local id = address(pawn)
    if frozen and frozen.id == id then
        return
    end
    release()
    if Unreal.try(pawn, "DisableInput", controller) then
        frozen = { pawn = pawn, controller = controller, id = id }
    else
        Journal.note("pad", "hold", "the character could not be held while the menu is open (DisableInput failed)")
    end
end

return Pad
