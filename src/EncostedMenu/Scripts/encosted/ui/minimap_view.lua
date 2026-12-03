local Minimap = require("encosted.domain.minimap")
local Theme = require("encosted.ui.theme")

local MinimapView = {}

local TEXTURE = "/Game/Pal/Texture/UI/Map/T_WorldMap.T_WorldMap"
local MARGIN, EDGE, FOOTER = 24.0, 2.0, 26.0
local TEXT_HEIGHT = 27.0
local GRID_LINES = 3
local MARKER_INSET = 9.0
local PLAYER_STROKES = { { "outline", 6.0 }, { "text", 2.5 } }
local HINT_TITLE = "MOVING THE MINIMAP"
local HINT_LINES = { "Move the mouse or press the arrow keys", "Mouse 4 places it here    F10 puts it back" }

local function middle(center_y, size, s)
    return center_y - TEXT_HEIGHT * size * s / 2.0
end

function MinimapView.bounds(canvas, minimap)
    local s = canvas.scale
    local margin, footer = MARGIN * s, FOOTER * s
    local size = math.min(minimap.size * s, canvas.width - margin * 2.0, canvas.height - margin * 2.0 - footer)
    local x, y = Minimap.place(minimap.x, minimap.y, canvas.width, canvas.height, size, size + footer, margin)
    return x, y, size
end

local function draw_ground(canvas, window, x, y, size, s)
    canvas:rect(x, y, size, size, Theme.orb)
    local mapped = nil
    if window then
        mapped = canvas:region(
            TEXTURE, x + window.left * size, y + window.top * size, window.width * size, window.height * size,
            window.u, window.v, window.u_width, window.v_height
        ) == true
    end
    if mapped then
        return true
    end
    local step = size / (GRID_LINES + 1)
    for index = 1, GRID_LINES do
        canvas:rect(x + step * index, y, s, size, Theme.frame_dim)
        canvas:rect(x, y + step * index, size, s, Theme.frame_dim)
    end
    return mapped
end

local function draw_markers(canvas, markers, x, y, size, s)
    local half, inset = size / 2.0, MARKER_INSET * s
    local center_x, center_y = x + half, y + half
    for _, marker in ipairs(markers) do
        local marker_x = math.max(x + inset, math.min(x + size - inset, center_x + marker.x * half))
        local marker_y = math.max(y + inset, math.min(y + size - inset, center_y + marker.y * half))
        if marker.chosen then
            canvas:line(center_x, center_y, marker_x, marker_y, Theme.gold, 2.0 * s)
            canvas:polygon(marker_x, marker_y, 9.0 * s, 4, Theme.outline)
            canvas:polygon(marker_x, marker_y, 7.0 * s, 4, Theme.gold)
        else
            local sides = Theme.marker_sides[marker.category] or 4
            local grow = sides == 4 and 0.0 or 2.0 * s
            canvas:polygon(marker_x, marker_y, 7.0 * s + grow, sides, Theme.outline)
            canvas:polygon(marker_x, marker_y, 5.0 * s + grow, sides, Theme.category[marker.category] or Theme.soft)
        end
    end
end

local function draw_player(canvas, heading, center_x, center_y, s)
    local angle = math.rad(heading)
    local function point(offset, length)
        local turned = angle + math.rad(offset)
        return center_x + math.sin(turned) * length * s, center_y - math.cos(turned) * length * s
    end
    local tip_x, tip_y = point(0.0, 13.0)
    local left_x, left_y = point(-145.0, 12.0)
    local right_x, right_y = point(145.0, 12.0)
    local notch_x, notch_y = point(180.0, 4.0)
    for _, stroke in ipairs(PLAYER_STROKES) do
        local color, thickness = Theme[stroke[1]], stroke[2] * s
        canvas:line(tip_x, tip_y, left_x, left_y, color, thickness)
        canvas:line(left_x, left_y, notch_x, notch_y, color, thickness)
        canvas:line(notch_x, notch_y, right_x, right_y, color, thickness)
        canvas:line(right_x, right_y, tip_x, tip_y, color, thickness)
    end
end

local function draw_north(canvas, center_x, y, s)
    local width = canvas:text_width("N", 0.5)
    canvas:rect(center_x - width / 2.0 - 6.0 * s, y + 4.0 * s, width + 12.0 * s, 20.0 * s, Theme.plate)
    canvas:text("N", center_x - width / 2.0, middle(y + 14.0 * s, 0.5, s), 0.5, Theme.gold)
end

local function draw_footer(canvas, minimap, x, y, size, s)
    local height = FOOTER * s
    local center_y = y + height / 2.0
    canvas:rect(x, y, size, height, Theme.window)
    canvas:rect(x, y, size, s, Theme.frame_dim)
    canvas:text(minimap.coordinates, x + 8.0 * s, middle(center_y, 0.55, s), 0.55, Theme.text)
    local range_width = canvas:text_width(minimap.range_text, 0.5)
    canvas:text(minimap.range_text, x + size - 8.0 * s - range_width, middle(center_y, 0.5, s), 0.5, Theme.muted)
end

local function draw_hint(canvas, s)
    local width = canvas:text_width(HINT_TITLE, 0.5)
    for _, line in ipairs(HINT_LINES) do
        width = math.max(width, canvas:text_width(line, 0.62))
    end
    width = math.min(width + 56.0 * s, canvas.width)
    local height = (40.0 + #HINT_LINES * 26.0) * s
    local x, y = (canvas.width - width) / 2.0, canvas.height * 0.36
    canvas:rect(x, y, width, height, Theme.banner)
    canvas:rect(x, y, width, 1.5 * s, Theme.gold)
    canvas:rect(x, y + height - 1.5 * s, width, 1.5 * s, Theme.gold)
    canvas:text(HINT_TITLE, x + 28.0 * s, y + 10.0 * s, 0.5, Theme.accent_bright)
    for index, line in ipairs(HINT_LINES) do
        canvas:text(line, x + 28.0 * s, y + (6.0 + index * 26.0) * s, 0.62, Theme.text)
    end
end

function MinimapView.draw(canvas, minimap)
    if not minimap then
        return
    end
    local s = canvas.scale
    local x, y, size = MinimapView.bounds(canvas, minimap)
    local edge = (minimap.placing and EDGE * 2.0 or EDGE) * s
    canvas:rect(
        x - edge, y - edge, size + edge * 2.0, size + FOOTER * s + edge * 2.0,
        minimap.placing and Theme.accent_bright or Theme.gold
    )
    local mapped = draw_ground(canvas, minimap.window, x, y, size, s)
    draw_markers(canvas, minimap.markers, x, y, size, s)
    draw_player(canvas, minimap.heading, x + size / 2.0, y + size / 2.0, s)
    draw_north(canvas, x + size / 2.0, y, s)
    draw_footer(canvas, minimap, x, y + size, size, s)
    if minimap.placing then
        draw_hint(canvas, s)
    end
    return mapped
end

return MinimapView
