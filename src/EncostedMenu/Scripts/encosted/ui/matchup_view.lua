local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")

local MatchupView = {}

local LEFT, TOP, WIDTH, PADDING = 24.0, 250.0, 330.0, 14.0
local ICON = 48.0
local LINE, ROW, NOTE_LINE = 20.0, 26.0, 18.0
local VERDICT_COLORS = { strong = Theme.green, even = Theme.soft, weak = Theme.danger }

local function verdict_color(verdict)
    return VERDICT_COLORS[verdict] or Theme.muted
end

local function compose(canvas, advice, x, y, s, paint)
    local inner_x, inner_width = x + PADDING * s, (WIDTH - PADDING * 2.0) * s
    local right = x + (WIDTH - PADDING) * s
    local beside_icon = inner_width - (ICON + 12.0) * s
    local cursor = y + 10.0 * s

    local function text(value, text_x, text_y, size, color)
        if paint then
            canvas:text(value, text_x, text_y, size, color)
        end
    end
    local function rect(rect_x, rect_y, rect_width, rect_height, color)
        if paint then
            canvas:rect(rect_x, rect_y, rect_width, rect_height, color)
        end
    end
    local function portrait(icon, icon_x, icon_y)
        if paint and not canvas:icon(icon, icon_x, icon_y, ICON * s) then
            canvas:rect(icon_x, icon_y, ICON * s, ICON * s, Theme.track)
        end
    end

    text("MATCHUP", inner_x, cursor, 0.55, Theme.accent_bright)
    cursor = cursor + 22.0 * s

    portrait(advice.icon, inner_x, cursor)
    local beside_x = inner_x + (ICON + 12.0) * s
    text(Text.fit(canvas, advice.title, beside_icon, 0.85), beside_x, cursor + 2.0 * s, 0.85, Theme.text)
    text(Text.fit(canvas, advice.elements, beside_icon, 0.62), beside_x, cursor + 28.0 * s, 0.62, Theme.soft)
    cursor = cursor + (ICON + 10.0) * s

    text(Text.fit(canvas, advice.weak_to, inner_width, 0.62), inner_x, cursor, 0.62, Theme.gold)
    cursor = cursor + LINE * s
    if advice.resists then
        text(Text.fit(canvas, advice.resists, inner_width, 0.62), inner_x, cursor, 0.62, Theme.muted)
        cursor = cursor + LINE * s
    end
    cursor = cursor + 6.0 * s

    local best = advice.best
    if best then
        local block_height = (24.0 + ICON + 12.0) * s
        local color = verdict_color(best.verdict)
        rect(x + 6.0 * s, cursor, (WIDTH - 12.0) * s, block_height, Theme.row_active)
        rect(x + 6.0 * s, cursor, 4.0 * s, block_height, color)
        if paint then
            Text.right(canvas, best.verdict_label, right, cursor + 6.0 * s, 0.55, color)
        end
        local heading_width = inner_width - 8.0 * s - canvas:text_width(best.verdict_label, 0.55)
        text(Text.fit(canvas, best.heading, heading_width, 0.55), inner_x + 4.0 * s, cursor + 6.0 * s, 0.55, Theme.accent_bright)
        portrait(best.icon, inner_x + 4.0 * s, cursor + 26.0 * s)
        local best_x = inner_x + (ICON + 14.0) * s
        local best_width = right - best_x
        text(Text.fit(canvas, best.label, best_width, 0.8), best_x, cursor + 28.0 * s, 0.8, Theme.text)
        text(Text.fit(canvas, best.detail, best_width, 0.56), best_x, cursor + 54.0 * s, 0.56, Theme.soft)
        cursor = cursor + block_height + 8.0 * s
    end

    for _, row in ipairs(advice.others) do
        local usable = row.verdict == "strong" or row.verdict == "even" or row.verdict == "weak"
        local label_width = inner_width - 26.0 * s - canvas:text_width(row.verdict_label, 0.55)
        text(row.slot and tostring(row.slot) or "-", inner_x, cursor + 4.0 * s, 0.6, Theme.muted)
        text(Text.fit(canvas, row.label, label_width, 0.64), inner_x + 20.0 * s, cursor + 3.0 * s, 0.64, usable and Theme.text or Theme.muted)
        if paint then
            Text.right(canvas, row.verdict_label, right, cursor + 5.0 * s, 0.55, verdict_color(row.verdict))
        end
        cursor = cursor + ROW * s
    end

    if advice.note then
        for _, line in ipairs(Text.wrap(canvas, advice.note, inner_width, 0.58)) do
            text(line, inner_x, cursor + 2.0 * s, 0.58, Theme.gold)
            cursor = cursor + NOTE_LINE * s
        end
        cursor = cursor + 4.0 * s
    end

    return cursor + 6.0 * s - y
end

function MatchupView.draw(canvas, advice, right_limit)
    if not advice then
        return
    end
    local s = canvas.scale
    if right_limit and (LEFT + WIDTH + 2.0) * s > right_limit then
        return
    end
    local x, y = LEFT * s, TOP * s
    local height = compose(canvas, advice, x, y, s, false)
    canvas:rect(x - 2.0 * s, y - 2.0 * s, WIDTH * s + 4.0 * s, height + 4.0 * s, Theme.accent)
    canvas:rect(x, y, WIDTH * s, height, Theme.window)
    compose(canvas, advice, x, y, s, true)
end

return MatchupView
