local Theme = require("encosted.ui.theme")

-- A small plate in the top left corner, shown while the menu is closed, that says which
-- button opens it: hold D-pad up on a controller, mouse button 4 on a computer.
local LauncherView = {}

local LEFT, TOP, HEIGHT = 22.0, 22.0, 40.0
local TEXT_HEIGHT = 27.0
local LABEL, LABEL_SIZE = "MENU", 0.62
local HOLD, HOLD_SIZE = "HOLD", 0.5
local KEY, KEY_SIZE = "Mouse 4", 0.55

local function middle(center_y, size, s)
    return center_y - TEXT_HEIGHT * size * s / 2.0
end

local function emblem(canvas, x, y, s)
    canvas:polygon(x, y, 13.0 * s, 24, Theme.gold)
    canvas:polygon(x, y, 11.5 * s, 24, Theme.orb)
    canvas:line(x - 9.0 * s, y + 4.0 * s, x + 9.0 * s, y - 4.0 * s, Theme.gold, 1.2 * s)
    canvas:polygon(x, y, 4.0 * s, 24, Theme.accent_bright)
end

-- A D-pad with its up arm lit.
local function dpad(canvas, x, y, s)
    local arm, half = 11.0 * s, 3.5 * s
    canvas:rect(x - half, y - arm, half * 2.0, arm * 2.0, Theme.keycap)
    canvas:rect(x - arm, y - half, arm * 2.0, half * 2.0, Theme.keycap)
    canvas:rect(x - half, y - arm, half * 2.0, arm - half, Theme.gold)
end

local function keycap(canvas, label, x, center_y, s)
    local width, height = canvas:text_width(label, KEY_SIZE) + 16.0 * s, 26.0 * s
    local top = center_y - height / 2.0
    canvas:rect(x, top, width, height, Theme.keycap)
    canvas:rect(x, top + height - 2.0 * s, width, 2.0 * s, Theme.keycap_edge)
    canvas:text(label, x + 8.0 * s, middle(center_y - s, KEY_SIZE, s), KEY_SIZE, Theme.text)
    return width
end

function LauncherView.draw(canvas, launcher)
    if not launcher then
        return
    end
    local s = canvas.scale
    local pad = launcher.device == "pad"
    local x, y, height = LEFT * s, TOP * s, HEIGHT * s
    local center_y = y + height / 2.0
    local label_width = canvas:text_width(LABEL, LABEL_SIZE)
    local hint_width = pad and (26.0 * s + canvas:text_width(HOLD, HOLD_SIZE)) or (canvas:text_width(KEY, KEY_SIZE) + 16.0 * s)
    local width = 44.0 * s + label_width + 16.0 * s + hint_width + 14.0 * s
    canvas:rect(x, y, width, height, Theme.plate)
    canvas:rect(x, y, 2.0 * s, height, Theme.gold)
    emblem(canvas, x + 22.0 * s, center_y, s)
    local cursor = x + 44.0 * s
    canvas:text(LABEL, cursor, middle(center_y, LABEL_SIZE, s), LABEL_SIZE, Theme.text)
    cursor = cursor + label_width + 16.0 * s
    if pad then
        dpad(canvas, cursor + 11.0 * s, center_y, s)
        canvas:text(HOLD, cursor + 26.0 * s, middle(center_y, HOLD_SIZE, s), HOLD_SIZE, Theme.soft)
    else
        keycap(canvas, KEY, cursor, center_y, s)
    end
end

return LauncherView
