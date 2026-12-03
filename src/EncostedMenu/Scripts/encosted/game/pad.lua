local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

-- Reads the gamepad through the player controller, so the menu works with a controller,
-- a real one or the touch controller of Steam Link, without any Steam Input setup.
-- Holding D-pad up opens and closes the menu. While it is open the D-pad moves and
-- changes, up from the first row reaches the page names, A changes the row forward and
-- B closes. The shoulder buttons are left out: LB calls your Pal even with the
-- character's input off. The character and the controller ignore input while the menu
-- is open, so the buttons that drive it do not also act in the game.
-- The mouse wheel is read here too, since UE4SS key binds cannot see it: while the menu
-- is open it turns the pages.
local Pad = {}

local HOLD_TO_TOGGLE = 0.6
local DEVICE_INTERVAL = 0.25
local STICK_SHARE = 0.35
local TOGGLE_KEY = "Gamepad_DPad_Up"

local MENU_KEYS = {
    { "Gamepad_DPad_Up", "climb" },
    { "Gamepad_DPad_Down", "down" },
    { "Gamepad_DPad_Left", "left" },
    { "Gamepad_DPad_Right", "right" },
    { "Gamepad_FaceButton_Bottom", "confirm" },
    { "Gamepad_FaceButton_Right", "menu" },
}
-- Each notch of the mouse wheel is a press and release in the same frame, so a notch is
-- seen only as "just pressed" and every frame with one turns the page.
local WHEEL_KEYS = {
    { "MouseScrollUp", "page_previous" },
    { "MouseScrollDown", "page_next" },
}
-- Held keys repeat in the open menu, so a long list can be scrolled by holding a key. D-pad
-- up is left out: holding it closes the menu.
local REPEAT_KEYS = {
    { "Up", "up" }, { "Down", "down" }, { "Left", "left" }, { "Right", "right" },
    { "Gamepad_DPad_Down", "down" }, { "Gamepad_DPad_Left", "left" }, { "Gamepad_DPad_Right", "right" },
}
local REPEAT_DELAY, REPEAT_EVERY = 0.35, 0.07
local STICKS = { "Gamepad_LeftX", "Gamepad_LeftY", "Gamepad_RightX", "Gamepad_RightY" }
local MOUSE = { "MouseX", "MouseY" }

local keys = {}
local was_active = {}
local repeated_at = {}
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

local function read_wheel(controller, actions)
    for _, entry in ipairs(WHEEL_KEYS) do
        local fkey = key(entry[1])
        if fkey and Unreal.call(controller, "WasInputKeyJustPressed", fkey) == true then
            actions[#actions + 1] = entry[2]
            device = "keys"
            Journal.note("pad", "wheel", "the mouse wheel turns the menu pages")
        end
    end
end

local function read_repeats(controller, actions, now)
    for _, entry in ipairs(REPEAT_KEYS) do
        local name = entry[1]
        local fkey = key(name)
        local ok, value = false, nil
        if fkey then
            ok, value = Unreal.try(controller, "GetInputKeyTimeDown", fkey)
        end
        local held = ok and Unreal.number(value) or 0.0
        if held >= REPEAT_DELAY then
            local last = repeated_at[name]
            if not last or now < last or now - last >= REPEAT_EVERY then
                repeated_at[name] = now
                actions[#actions + 1] = entry[2]
            end
        else
            repeated_at[name] = nil
        end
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
        read_wheel(controller, actions)
        read_repeats(controller, actions, now)
    else
        was_active, repeated_at = {}, {}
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
    if not (record and Unreal.usable(record.controller)) then
        return
    end
    if record.controller_held then
        Unreal.call(record.controller, "EnableInput", record.controller)
    end
    if Unreal.usable(record.pawn) then
        Unreal.call(record.pawn, "EnableInput", record.controller)
    end
end

-- Keeps the game from acting on the buttons that drive the menu while it is open, and gives
-- the controls back as soon as it closes. The character's input alone was not enough: LB
-- still called the Pal, a binding the game keeps on the player controller, so the
-- controller's own input is switched off too. The buttons are still read for the menu.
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
    local pawn_held = Unreal.try(pawn, "DisableInput", controller)
    local controller_held = Unreal.try(controller, "DisableInput", controller)
    frozen = { pawn = pawn, controller = controller, id = id, controller_held = controller_held }
    if not pawn_held then
        Journal.note("pad", "hold", "the character could not be held while the menu is open (DisableInput failed)")
    end
    if not controller_held then
        Journal.note("pad", "hold_controller", "the player controller could not be held while the menu is open (DisableInput failed)")
    end
end

return Pad
