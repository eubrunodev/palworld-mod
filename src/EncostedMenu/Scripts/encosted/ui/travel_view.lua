local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")
local Format = require("encosted.application.format")

local TravelView = {}

local CARD_WIDTH, CARD_HEIGHT, CARD_TOP, CARD_EDGE = 560.0, 92.0, 40.0, 2.0
local PORTRAIT = 62.0
local TEXT_HEIGHT = 27.0
local HINT = "Mouse button 4 opens Encosted Menu"

local function middle(center_y, size, s)
    return center_y - TEXT_HEIGHT * size * s / 2.0
end

local function draw_card(canvas, travel, s)
    local width, height = CARD_WIDTH * s, CARD_HEIGHT * s
    local x, y = (canvas.width - width) / 2.0, CARD_TOP * s
    local half, edge = height / 2.0, CARD_EDGE * s
    canvas:rect(x + half, y - edge, width - height, height + edge * 2.0, Theme.gold)
    canvas:polygon(x + half, y + half, half + edge, 4, Theme.gold)
    canvas:polygon(x + width - half, y + half, half + edge, 4, Theme.gold)
    canvas:rect(x + half, y, width - height, height, Theme.banner)
    canvas:polygon(x + half, y + half, half, 4, Theme.banner)
    canvas:polygon(x + width - half, y + half, half, 4, Theme.banner)

    local size = PORTRAIT * s
    local portrait_x, portrait_y = x + 40.0 * s, y + (height - size) / 2.0
    canvas:rect(portrait_x - 2.0 * s, portrait_y - 2.0 * s, size + 4.0 * s, size + 4.0 * s, Theme.gold)
    canvas:rect(portrait_x, portrait_y, size, size, Theme.orb)
    if not canvas:icon(travel.icon, portrait_x, portrait_y, size) then
        canvas:rect(portrait_x + size * 0.3, portrait_y + size * 0.3, size * 0.4, size * 0.4, Theme.dim)
    end

    local right = x + width - half
    local key_width = canvas:text_width("F8", 0.55) + 16.0 * s
    canvas:rect(right - key_width, y + half - 13.0 * s, key_width, 26.0 * s, Theme.keycap)
    canvas:rect(right - key_width, y + half + 11.0 * s, key_width, 2.0 * s, Theme.keycap_edge)
    canvas:text("F8", right - key_width + 8.0 * s, middle(y + half - s, 0.55, s), 0.55, Theme.text)

    local text_x = portrait_x + size + 18.0 * s
    local room = right - key_width - 16.0 * s - text_x
    local mode = travel.flying and "AUTOPILOT - FLYING" or "AUTOPILOT - ON FOOT"
    canvas:text(mode, text_x, y + 12.0 * s, 0.5, Theme.accent_bright)
    canvas:text(Text.fit(canvas, travel.name, room, 0.9), text_x, y + 28.0 * s, 0.9, Theme.text)
    local detail = string.format(
        "%s  %s      %s",
        Format.distance(travel.distance_m),
        travel.cardinal,
        Format.duration(travel.eta_s)
    )
    canvas:text(detail, text_x, y + 55.0 * s, 0.6, travel.verified and Theme.soft or Theme.gold)

    local bar_y = y + height - 13.0 * s
    canvas:rect(text_x, bar_y, room, 4.0 * s, Theme.track)
    canvas:rect(text_x, bar_y, room * math.max(0.0, math.min(1.0, travel.progress)), 4.0 * s, Theme.accent_bright)
end

local function draw_arrow(canvas, travel, s)
    local center_x, center_y = canvas.width / 2.0, canvas.height * 0.8
    local angle = math.rad(travel.relative)
    local forward_x, forward_y = math.sin(angle), -math.cos(angle)
    local length = 46.0 * s
    local tip_x, tip_y = center_x + forward_x * length, center_y + forward_y * length
    local tail_x, tail_y = center_x - forward_x * length * 0.7, center_y - forward_y * length * 0.7
    local head = 26.0 * s
    local function head_point(offset)
        local side = angle + math.rad(offset)
        return tip_x + math.sin(side) * head, tip_y - math.cos(side) * head
    end
    local left_x, left_y = head_point(150.0)
    local right_x, right_y = head_point(-150.0)
    for _, style in ipairs({ { Theme.outline, 9.0 }, { Theme.gold, 5.0 } }) do
        canvas:line(tail_x, tail_y, tip_x, tip_y, style[1], style[2] * s)
        canvas:line(tip_x, tip_y, left_x, left_y, style[1], style[2] * s)
        canvas:line(tip_x, tip_y, right_x, right_y, style[1], style[2] * s)
    end
    canvas:polygon(tail_x, tail_y, 7.0 * s, 4, Theme.gold)
end

local function draw_plate(canvas, text, y, size, color, s)
    local width, height = canvas:text_width(text, size) + 28.0 * s, 32.0 * s
    local x = 22.0 * s
    canvas:rect(x, y, width, height, Theme.plate)
    canvas:rect(x, y, 2.0 * s, height, Theme.gold)
    canvas:text(text, x + 14.0 * s, middle(y + height / 2.0, size, s), size, color)
end

local function draw_notice(canvas, notice, s)
    local size, height = 0.75, 44.0 * s
    local text = Text.fit(canvas, notice, canvas.width - 160.0 * s, size)
    local width = canvas:text_width(text, size) + 84.0 * s
    local x, y = (canvas.width - width) / 2.0, canvas.height - 130.0 * s
    canvas:rect(x, y, width, height, Theme.banner)
    canvas:rect(x, y, width, 1.5 * s, Theme.gold)
    canvas:rect(x, y + height - 1.5 * s, width, 1.5 * s, Theme.gold)
    canvas:polygon(x + 20.0 * s, y + height / 2.0, 5.0 * s, 4, Theme.gold)
    canvas:polygon(x + width - 20.0 * s, y + height / 2.0, 5.0 * s, 4, Theme.gold)
    canvas:text(text, x + 42.0 * s, middle(y + height / 2.0, size, s), size, Theme.text)
end

function TravelView.card_bottom(canvas)
    return (CARD_TOP + CARD_HEIGHT + CARD_EDGE) * canvas.scale
end

function TravelView.draw(canvas, state)
    local s = canvas.scale
    if state.travel then
        if state.travel.show_card then
            draw_card(canvas, state.travel, s)
        end
        if state.travel.show_arrow then
            draw_arrow(canvas, state.travel, s)
        end
    end
    local bottom = canvas.height - 16.0 * s
    if state.coordinates then
        local text = string.format("%d, %d", state.coordinates.x, state.coordinates.y)
        draw_plate(canvas, text, bottom - 32.0 * s, 0.66, Theme.text, s)
    end
    if state.hint then
        draw_plate(canvas, HINT, bottom - 72.0 * s, 0.58, Theme.soft, s)
    end
    if state.notice then
        draw_notice(canvas, state.notice, s)
    end
end

return TravelView
