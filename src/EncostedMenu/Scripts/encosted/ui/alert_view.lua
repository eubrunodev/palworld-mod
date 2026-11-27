local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")
local MinimapView = require("encosted.ui.minimap_view")

local AlertView = {}

local WIDTH, HEIGHT, GAP, MARGIN, EDGE = 400.0, 76.0, 10.0, 24.0, 1.5
local TOP_SHARE = 0.3
local EMBLEM = 52.0
local STRIPE = 4.0
local BAR = 3.0
local MINIMAP_FOOTER = 32.0
local TEXT_HEIGHT = 27.0
local COLORS = {
    rare = Theme.gold,
    raid = Theme.launch_stop,
    care = Theme.green,
    egg = Theme.accent_bright,
}
local GLYPHS = { raid = "!", care = "+", egg = "+", rare = "!" }

local function middle(center_y, size, s)
    return center_y - TEXT_HEIGHT * size * s / 2.0
end

local function stack_top(canvas, minimap, x, total)
    local s = canvas.scale
    local top = canvas.height * TOP_SHARE
    if not minimap then
        return top
    end
    local map_x, map_y, size = MinimapView.bounds(canvas, minimap)
    local map_bottom = map_y + size + MINIMAP_FOOTER * s
    local beside = map_x < x + WIDTH * s and map_x + size > x
    local across = map_y < top + total and map_bottom > top
    if not (beside and across) then
        return top
    end
    if map_bottom + GAP * s + total <= canvas.height - MARGIN * s then
        return map_bottom + GAP * s
    end
    return math.max(MARGIN * s, map_y - GAP * s - total)
end

local function draw_emblem(canvas, alert, x, center_y, color, s)
    local size = EMBLEM * s
    local top = center_y - size / 2.0
    if alert.icon then
        canvas:rect(x - 2.0 * s, top - 2.0 * s, size + 4.0 * s, size + 4.0 * s, color)
        canvas:rect(x, top, size, size, Theme.orb)
        if canvas:icon(alert.icon, x, top, size) then
            return
        end
    end
    local center_x = x + size / 2.0
    canvas:polygon(center_x, center_y, size * 0.5, 4, Theme.outline)
    canvas:polygon(center_x, center_y, size * 0.44, 4, color)
    local glyph = alert.count and tostring(alert.count) or GLYPHS[alert.kind] or "!"
    canvas:text(glyph, center_x - canvas:text_width(glyph, 0.8) / 2.0, middle(center_y, 0.8, s), 0.8, Theme.ink)
end

local function draw_toast(canvas, alert, x, y, s)
    local width, height, edge = WIDTH * s, HEIGHT * s, EDGE * s
    local color = COLORS[alert.kind] or Theme.gold
    canvas:rect(x - edge, y - edge, width + edge * 2.0, height + edge * 2.0, Theme.frame_dim)
    canvas:rect(x, y, width, height, Theme.banner)
    canvas:rect(x, y, STRIPE * s, height, color)
    canvas:polygon(x + width - 12.0 * s, y + 12.0 * s, 4.0 * s, 4, Theme.gold)

    local center_y = y + height / 2.0
    local emblem_x = x + 18.0 * s
    draw_emblem(canvas, alert, emblem_x, center_y, color, s)

    local text_x = emblem_x + EMBLEM * s + 16.0 * s
    local room = x + width - 24.0 * s - text_x
    canvas:text(Text.fit(canvas, alert.title or "", room, 0.48), text_x, y + 9.0 * s, 0.48, color)
    canvas:text(Text.fit(canvas, alert.name or "", room, 0.8), text_x, y + 24.0 * s, 0.8, Theme.text)
    canvas:text(Text.fit(canvas, alert.detail or "", room, 0.56), text_x, y + 49.0 * s, 0.56, Theme.soft)

    local bar_y = y + height - BAR * s
    canvas:rect(x + STRIPE * s, bar_y, width - STRIPE * s, BAR * s, Theme.track)
    canvas:rect(x + STRIPE * s, bar_y, (width - STRIPE * s) * (alert.left or 0.0), BAR * s, color)
end

function AlertView.draw(canvas, alerts, minimap)
    if not alerts or #alerts == 0 then
        return
    end
    local s = canvas.scale
    local x = canvas.width - MARGIN * s - WIDTH * s
    local total = #alerts * HEIGHT * s + (#alerts - 1) * GAP * s
    local y = stack_top(canvas, minimap, x, total)
    for _, alert in ipairs(alerts) do
        draw_toast(canvas, alert, x, y, s)
        y = y + (HEIGHT + GAP) * s
    end
end

return AlertView
