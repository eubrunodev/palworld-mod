local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")

local HuntView = {}

local CARD_WIDTH, CARD_HEIGHT, CARD_TOP, CARD_EDGE = 560.0, 92.0, 40.0, 2.0
local PORTRAIT = 62.0
local TEXT_HEIGHT = 27.0
local KEY = "F9"

local function middle(center_y, size, s)
    return center_y - TEXT_HEIGHT * size * s / 2.0
end

function HuntView.draw(canvas, hunt)
    if not hunt then
        return
    end
    local s = canvas.scale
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
    if not canvas:icon(hunt.icon, portrait_x, portrait_y, size) then
        canvas:rect(portrait_x + size * 0.3, portrait_y + size * 0.3, size * 0.4, size * 0.4, Theme.dim)
    end

    local right = x + width - half
    local key_width = canvas:text_width(KEY, 0.55) + 16.0 * s
    canvas:rect(right - key_width, y + half - 13.0 * s, key_width, 26.0 * s, Theme.keycap)
    canvas:rect(right - key_width, y + half + 11.0 * s, key_width, 2.0 * s, Theme.keycap_edge)
    canvas:text(KEY, right - key_width + 8.0 * s, middle(y + half - s, 0.55, s), 0.55, Theme.text)

    local text_x = portrait_x + size + 18.0 * s
    local room = right - key_width - 16.0 * s - text_x
    canvas:text(Text.fit(canvas, hunt.heading, room, 0.5), text_x, y + 12.0 * s, 0.5, Theme.accent_bright)
    canvas:text(Text.fit(canvas, hunt.name, room, 0.9), text_x, y + 28.0 * s, 0.9, Theme.text)
    canvas:text(Text.fit(canvas, hunt.detail, room, 0.6), text_x, y + 55.0 * s, 0.6, Theme.soft)

    if hunt.health then
        local bar_y = y + height - 13.0 * s
        local share = math.max(0.0, math.min(1.0, hunt.health))
        canvas:rect(text_x, bar_y, room, 4.0 * s, Theme.track)
        canvas:rect(text_x, bar_y, room * share, 4.0 * s, hunt.weak and Theme.gold or Theme.green)
    end
end

return HuntView
