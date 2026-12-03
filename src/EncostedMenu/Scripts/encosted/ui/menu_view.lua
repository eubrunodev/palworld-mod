local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")
local Locale = require("encosted.ui.locale")

local MenuView = {}

local WIDTH, HEIGHT = 1400.0, 780.0
local SCREEN_SHARE = 0.96
local HEADER, FOOTER, SIDE = 88.0, 62.0, 34.0
local CODEX, GAP, CURSOR, BODY_PAD = 420.0, 30.0, 30.0, 14.0
local ROW, LAUNCH, TILE, HEADING, SPACING = 52.0, 60.0, 44.0, 34.0, 6.0
local SELECTOR = 210.0
local TEXT_HEIGHT = 27.0
local LORE_LINES = 4
local COMING_SOON = "Coming soon"
-- The buttons shown follow the device last used: keyboard, or a controller.
-- The page names get arrows instead of keycaps: the mouse wheel turns the page, and a
-- controller reaches the page names with up from the first row. PgUp, PgDn and Insert
-- still work, they are just not shown.
local KEYS = {
    keys = { { "Up/Down", "Select" }, { "Left/Right", "Change" }, { "Wheel", "Tabs" }, { "Mouse 4", "Close" } },
    pad = { { "D-pad", "Move" }, { "A", "Change" }, { "Up", "Tabs" }, { "B", "Close" } },
}
local CAPS = {
    keys = { close = "Mouse 4", launch = "F8" },
    pad = { close = "B", launch = "A" },
}
local EDGE_ARROW = 20.0

local function caps_of(view)
    return CAPS[view.device] or CAPS.keys
end
local GLYPHS = {
    autopilot = { { 12, 3, 14, 10, 21, 12, 14, 14, 12, 21, 10, 14, 3, 12, 10, 10, 12, 3 } },
    battle = { { 5, 5, 17, 17 }, { 19, 5, 7, 17 }, { 14, 20, 20, 14 }, { 4, 14, 10, 20 } },
    automation = { { 4, 11, 4, 8, 20, 8 }, { 17, 5, 20, 8, 17, 11 }, { 20, 13, 20, 16, 4, 16 }, { 7, 13, 4, 16, 7, 19 } },
    breeding = { { 12, 3, 16, 6, 18, 11, 18, 15, 15, 19, 12, 20, 9, 19, 6, 15, 6, 11, 8, 6, 12, 3 }, { 9, 13, 12, 11, 15, 13 } },
    map = { { 3, 6, 9, 4, 15, 6, 21, 4, 21, 18, 15, 20, 9, 18, 3, 20, 3, 6 }, { 9, 4, 9, 18 }, { 15, 6, 15, 20 } },
    alerts = { { 4, 18, 6, 15, 6, 10, 9, 5, 15, 5, 18, 10, 18, 15, 20, 18, 4, 18 }, { 10, 20.5, 14, 20.5 } },
    base = { { 4, 21, 4, 7, 7, 7, 7, 9, 10, 9, 10, 7, 14, 7, 14, 9, 17, 9, 17, 7, 20, 7, 20, 21, 4, 21 }, { 10, 21, 10, 16, 14, 16, 14, 21 } },
    settings = {
        { 12, 5, 16.9, 7, 19, 12, 16.9, 17, 12, 19, 7.1, 17, 5, 12, 7.1, 7, 12, 5 },
        { 12, 2, 12, 5 }, { 12, 19, 12, 22 }, { 2, 12, 5, 12 }, { 19, 12, 22, 12 },
    },
}

local function pen(canvas)
    local k = math.min(1.0, canvas.width * SCREEN_SHARE / (WIDTH * canvas.scale))
    return { canvas = canvas, u = canvas.scale * k, k = k }
end

local function write(p, text, x, y, size, color)
    p.canvas:text(text, x, y, size * p.k, color)
end

local function width_of(p, text, size)
    return p.canvas:text_width(text, size * p.k)
end

local function middle(p, center_y, size)
    return center_y - TEXT_HEIGHT * size * p.u / 2.0
end

local function fit(p, text, width, size)
    return Text.fit(p.canvas, text, width, size * p.k)
end

local function centered(p, text, center_x, y, size, color)
    write(p, text, center_x - width_of(p, text, size) / 2.0, y, size, color)
end

local function right_aligned(p, text, right, y, size, color)
    write(p, text, right - width_of(p, text, size), y, size, color)
end

local function diamond(p, x, y, radius, color)
    p.canvas:polygon(x, y, radius, 4, color)
end

local function disc(p, x, y, radius, color)
    p.canvas:polygon(x, y, radius, 24, color)
end

local function outline(p, x, y, width, height, thickness, color)
    local canvas = p.canvas
    canvas:rect(x, y, width, thickness, color)
    canvas:rect(x, y + height - thickness, width, thickness, color)
    canvas:rect(x, y + thickness, thickness, height - thickness * 2.0, color)
    canvas:rect(x + width - thickness, y + thickness, thickness, height - thickness * 2.0, color)
end

local function chevron(p, x, y, size, direction, color)
    local reach = size * 0.6 * direction
    p.canvas:line(x - reach, y - size, x + reach, y, color, 2.5 * p.u)
    p.canvas:line(x + reach, y, x - reach, y + size, color, 2.5 * p.u)
end

local function caret(p, x, y, direction, color)
    local u = p.u
    p.canvas:line(x - 8.0 * u, y + 4.0 * u * direction, x, y - 4.0 * u * direction, color, 2.0 * u)
    p.canvas:line(x, y - 4.0 * u * direction, x + 8.0 * u, y + 4.0 * u * direction, color, 2.0 * u)
end

local function keycap_width(p, label, size)
    return width_of(p, label, size) + 16.0 * p.u
end

local function keycap(p, label, x, center_y, size, color)
    local u = p.u
    local width, height = keycap_width(p, label, size), 26.0 * u
    local top = center_y - height / 2.0
    p.canvas:rect(x, top, width, height, Theme.keycap)
    p.canvas:rect(x, top + height - 2.0 * u, width, 2.0 * u, Theme.keycap_edge)
    write(p, label, x + 8.0 * u, middle(p, center_y - u, size), size, color or Theme.text)
    return width
end

local function glyph(p, name, x, y, size, color)
    local shape = GLYPHS[name]
    if not shape then
        return
    end
    local unit = size / 24.0
    local left, top = x - size / 2.0, y - size / 2.0
    for _, path in ipairs(shape) do
        for index = 1, #path - 3, 2 do
            p.canvas:line(
                left + path[index] * unit, top + path[index + 1] * unit,
                left + path[index + 2] * unit, top + path[index + 3] * unit,
                color, 2.2 * p.u
            )
        end
    end
end

local function portrait(p, icon, x, y, size, ring)
    local u = p.u
    p.canvas:rect(x - 2.0 * u, y - 2.0 * u, size + 4.0 * u, size + 4.0 * u, ring)
    p.canvas:rect(x, y, size, size, Theme.orb)
    p.canvas:icon(icon, x, y, size)
end

local function draw_frame(p, x, y, width, height)
    local canvas, u = p.canvas, p.u
    canvas:rect(x + 8.0 * u, y + 12.0 * u, width, height, Theme.shadow)
    canvas:rect(x, y, width, height, Theme.glass)
    canvas:rect(x, y, width, HEADER * u, Theme.crown)
    canvas:rect(x, y + height - FOOTER * u, width, FOOTER * u, Theme.base)
    canvas:rect(x, y + HEADER * u, width, u, Theme.rule)
    canvas:rect(x, y + height - FOOTER * u, width, u, Theme.rule)
    outline(p, x, y, width, height, 1.5 * u, Theme.frame)
    outline(p, x + 7.0 * u, y + 7.0 * u, width - 14.0 * u, height - 14.0 * u, u, Theme.frame_dim)
    local arm, thickness = 46.0 * u, 3.0 * u
    for _, corner in ipairs({ { x, y, 1, 1 }, { x + width, y, -1, 1 }, { x, y + height, 1, -1 }, { x + width, y + height, -1, -1 } }) do
        local corner_x, corner_y, along_x, along_y = corner[1], corner[2], corner[3], corner[4]
        local left = along_x > 0 and corner_x or corner_x - arm
        local top = along_y > 0 and corner_y or corner_y - thickness
        canvas:rect(left, top, arm, thickness, Theme.gold)
        left = along_x > 0 and corner_x or corner_x - thickness
        top = along_y > 0 and corner_y or corner_y - arm
        canvas:rect(left, top, thickness, arm, Theme.gold)
        diamond(p, corner_x, corner_y, 7.0 * u, Theme.gold)
    end
end

local function edge_width(p, label)
    return label and keycap_width(p, label, 0.55) or EDGE_ARROW * p.u
end

-- The keycap that turns the page, or an arrow when there is none.
local function page_edge(p, label, x, center_y, direction, lit)
    if label then
        return keycap(p, label, x, center_y, 0.55)
    end
    local width = EDGE_ARROW * p.u
    chevron(p, x + width / 2.0, center_y, 7.0 * p.u, direction, lit and Theme.gold or Theme.chevron)
    return width
end

local function draw_header(p, view, x, y, width)
    local canvas, u = p.canvas, p.u
    local center_y = y + HEADER * u / 2.0
    local focused = view.tabs_focused

    local emblem_x = x + (SIDE + 24.0) * u
    disc(p, emblem_x, center_y, 23.0 * u, Theme.gold)
    disc(p, emblem_x, center_y, 21.0 * u, Theme.orb)
    canvas:line(emblem_x - 16.0 * u, center_y + 7.0 * u, emblem_x + 16.0 * u, center_y - 7.0 * u, Theme.gold, 1.5 * u)
    canvas:line(emblem_x - 7.0 * u, center_y - 16.0 * u, emblem_x + 7.0 * u, center_y + 16.0 * u, Theme.gold, 1.5 * u)
    disc(p, emblem_x, center_y, 7.0 * u, Theme.accent_bright)
    write(p, "ENCOSTED", emblem_x + 36.0 * u, middle(p, center_y, 1.1), 1.1, Theme.text)

    local caps = caps_of(view)
    local close_right = x + width - SIDE * u
    local close_cap = keycap_width(p, caps.close, 0.6)
    keycap(p, caps.close, close_right - close_cap, center_y, 0.6)
    right_aligned(p, "CLOSE", close_right - close_cap - 10.0 * u, middle(p, center_y, 0.5), 0.5, Theme.muted)

    local spacing = 30.0 * u
    local sizes, widths = {}, {}
    local total = edge_width(p, caps.previous) + edge_width(p, caps.next) + spacing * (#view.pages + 1)
    for index, page in ipairs(view.pages) do
        sizes[index] = page.active and 0.8 or 0.68
        widths[index] = width_of(p, page.label, sizes[index])
        total = total + widths[index]
    end
    local cursor = x + (width - total) / 2.0
    cursor = cursor + page_edge(p, caps.previous, cursor, center_y, -1, focused) + spacing
    for index, page in ipairs(view.pages) do
        local label_width, size = widths[index], sizes[index]
        if index > 1 then
            diamond(p, cursor - spacing / 2.0, center_y, 3.0 * u, Theme.dim)
        end
        local ink = page.active and Theme.text or Theme.muted
        if page.active then
            canvas:rect(cursor - 14.0 * u, center_y - 20.0 * u, label_width + 28.0 * u, 40.0 * u, focused and Theme.focus or Theme.row)
            canvas:rect(cursor - 6.0 * u, y + HEADER * u - 3.0 * u, label_width + 12.0 * u, 2.0 * u, Theme.gold)
            diamond(p, cursor + label_width / 2.0, y + HEADER * u - 2.0 * u, 5.0 * u, Theme.gold)
            if focused then
                ink = Theme.ink
            end
        end
        write(p, page.label, cursor, middle(p, center_y, size), size, ink)
        cursor = cursor + label_width + spacing
    end
    page_edge(p, caps.next, cursor, center_y, 1, focused)
end

local function layout(items, u)
    local lines, sealed = {}, false
    local index = 1
    while index <= #items do
        local item = items[index]
        if item.section then
            lines[#lines + 1] = { heading = item.section, height = HEADING * u }
        end
        if item.kind == "planned" then
            if not sealed then
                sealed = true
                lines[#lines + 1] = { heading = COMING_SOON, height = HEADING * u }
            end
            local pair = items[index + 1]
            if pair and pair.kind == "planned" and not pair.section then
                lines[#lines + 1] = { tiles = { item, pair }, height = TILE * u }
                index = index + 2
            else
                lines[#lines + 1] = { tiles = { item }, height = TILE * u }
                index = index + 1
            end
        else
            lines[#lines + 1] = { item = item, height = (item.launch and LAUNCH or ROW) * u }
            index = index + 1
        end
    end
    return lines
end

local function draw_heading(p, text, x, y, width, height)
    local u = p.u
    local center_y = y + height * 0.62
    local label = Locale.upper(Locale.text(text))
    diamond(p, x + 4.0 * u, center_y, 4.5 * u, Theme.gold)
    write(p, label, x + 16.0 * u, middle(p, center_y, 0.52), 0.52, Theme.gold)
    local after = x + 16.0 * u + width_of(p, label, 0.52) + 12.0 * u
    if after < x + width then
        p.canvas:rect(after, center_y, x + width - after, u, Theme.rule)
    end
end

local function draw_cursor(p, x, center_y)
    p.canvas:polygon(x - 16.0 * p.u, center_y, 10.0 * p.u, 3, Theme.gold)
end

local function draw_launch(p, item, x, y, width, height, launch_key)
    local canvas, u = p.canvas, p.u
    local half = height / 2.0
    local color = item.running and Theme.launch_stop or (item.active and Theme.launch_focus or Theme.launch)
    canvas:rect(x + half, y, width - height, height, color)
    diamond(p, x + half, y + half, half, color)
    diamond(p, x + width - half, y + half, half, color)
    local ink = item.running and Theme.text or Theme.ink
    canvas:polygon(x + half + 12.0 * u, y + half, 9.0 * u, 3, ink)
    write(p, item.label, x + half + 32.0 * u, middle(p, y + half, 0.85), 0.85, ink)
    local cap = keycap_width(p, launch_key, 0.55)
    keycap(p, launch_key, x + width - half - cap, y + half, 0.55, ink)
    if item.active then
        draw_cursor(p, x, y + half)
    end
end

local function draw_selector(p, item, right, center_y, focus)
    local u = p.u
    local width = SELECTOR * u
    local left = right - width
    local arrows = focus and Theme.deep_azure or Theme.chevron
    chevron(p, left + 8.0 * u, center_y, 7.0 * u, -1, arrows)
    chevron(p, right - 8.0 * u, center_y, 7.0 * u, 1, arrows)
    local value, gem = item.value_text or "", nil
    local ink = focus and Theme.ink or Theme.text
    if item.kind == "toggle" then
        value = item.on and "On" or "Off"
        gem = item.on and Theme.gem_on or Theme.gem_off
        if not item.on then
            ink = focus and Theme.ink_soft or Theme.muted
        end
    end
    local gem_room = gem and 22.0 * u or 0.0
    value = fit(p, value, width - 48.0 * u - gem_room, 0.72)
    local start = left + (width - width_of(p, value, 0.72) - gem_room) / 2.0
    if gem then
        diamond(p, start + 7.0 * u, center_y, 7.0 * u, gem)
    end
    write(p, value, start + gem_room, middle(p, center_y, 0.72), 0.72, ink)
    return width
end

local function draw_value(p, item, right, center_y, focus, room)
    local u = p.u
    if item.kind == "toggle" or item.kind == "choice" or item.kind == "number" then
        return draw_selector(p, item, right, center_y, focus)
    end
    if item.kind == "action" then
        local width = 34.0 * u
        p.canvas:rect(right - width, center_y - 13.0 * u, width, 26.0 * u, Theme.keycap)
        chevron(p, right - width / 2.0, center_y, 6.0 * u, 1, focus and Theme.ink or Theme.text)
        return width
    end
    if item.kind == "destination" then
        if not item.distance_text then
            return 0.0
        end
        local cardinal_width = width_of(p, "NW", 0.55)
        write(p, item.cardinal or "", right - cardinal_width, middle(p, center_y, 0.55), 0.55, focus and Theme.ink_soft or Theme.muted)
        local distance_right = right - cardinal_width - 10.0 * u
        right_aligned(p, item.distance_text, distance_right, middle(p, center_y, 0.7), 0.7, focus and Theme.ink or Theme.text)
        return right - distance_right + width_of(p, item.distance_text, 0.7)
    end
    local value = item.value_text
    if not value or value == "" then
        return 0.0
    end
    if #value <= 6 then
        local width = keycap_width(p, value, 0.62)
        keycap(p, value, right - width, center_y, 0.62)
        return width
    end
    value = fit(p, value, room, 0.66)
    right_aligned(p, value, right, middle(p, center_y, 0.66), 0.66, Theme.soft)
    return width_of(p, value, 0.66)
end

local function draw_row(p, item, x, y, width, height)
    local canvas, u = p.canvas, p.u
    local focus = item.active
    local center_y = y + height / 2.0
    local fill = focus and Theme.focus or (item.change and Theme.row or Theme.row_static)
    canvas:rect(x, y, width, height, fill)
    local ink = focus and Theme.ink or Theme.text
    local right = x + width - 16.0 * u
    local label_x = x + 34.0 * u
    if item.kind == "destination" or item.kind == "pal" then
        if item.marked then
            diamond(p, x + 8.0 * u, center_y, 4.0 * u, Theme.gold)
        end
        local ring = item.marked and Theme.gold or (Theme.category[item.category] or Theme.muted)
        portrait(p, item.icon, x + 20.0 * u, center_y - 18.0 * u, 36.0 * u, ring)
        label_x = x + 72.0 * u
    else
        diamond(p, x + 17.0 * u, center_y, 5.0 * u, focus and Theme.deep_azure or Theme.chevron)
    end
    local used = draw_value(p, item, right, center_y, focus, width * 0.55)
    local seal = item.kind == "destination" and item.warning ~= nil
    local room = right - used - 20.0 * u - label_x - (seal and 28.0 * u or 0.0)
    local label = fit(p, (item.kind == "destination" or item.kind == "pal") and (item.name or item.label) or item.label, room, 0.78)
    write(p, label, label_x, middle(p, center_y, 0.78), 0.78, ink)
    if seal then
        local seal_x = label_x + width_of(p, label, 0.78) + 16.0 * u
        disc(p, seal_x, center_y, 9.0 * u, item.seal and (Theme.category[item.category] or Theme.danger) or Theme.gold)
        centered(p, item.seal or "?", seal_x, middle(p, center_y, 0.55), 0.55, Theme.ink)
    end
    if focus then
        draw_cursor(p, x, center_y)
    end
end

local function draw_tiles(p, line, x, y, width)
    local canvas, u = p.canvas, p.u
    local gap = SPACING * u
    local tile_width = (width - gap) / 2.0
    local center_y = y + line.height / 2.0
    for index, item in ipairs(line.tiles) do
        local left = x + (index - 1) * (tile_width + gap)
        canvas:rect(left, y, tile_width, line.height, Theme.seal)
        canvas:rect(left, y, 2.0 * u, line.height, Theme.rule)
        local lock_x = left + 20.0 * u
        canvas:rect(lock_x - 6.0 * u, center_y - u, 12.0 * u, 9.0 * u, Theme.lock)
        canvas:line(lock_x - 4.0 * u, center_y - u, lock_x - 4.0 * u, center_y - 7.0 * u, Theme.lock, 1.6 * u)
        canvas:line(lock_x + 4.0 * u, center_y - u, lock_x + 4.0 * u, center_y - 7.0 * u, Theme.lock, 1.6 * u)
        canvas:line(lock_x - 4.0 * u, center_y - 7.0 * u, lock_x + 4.0 * u, center_y - 7.0 * u, Theme.lock, 1.6 * u)
        local label = fit(p, item.label, tile_width - 52.0 * u, 0.64)
        write(p, label, left + 38.0 * u, middle(p, center_y, 0.64), 0.64, Theme.sealed)
    end
end

local function draw_list(p, view, x, y, width, height)
    local u = p.u
    local lines = layout(view.items, u)
    local total, focus_top, focus_bottom = 0.0, nil, nil
    for _, line in ipairs(lines) do
        line.top = total
        total = total + line.height + SPACING * u
        if line.item and line.item.active then
            focus_top, focus_bottom = line.top, line.top + line.height
        end
    end
    local offset = 0.0
    if total > height and focus_top then
        local room = height - (focus_bottom - focus_top)
        offset = math.max(0.0, math.min(total - height, focus_top - room / 2.0))
    end
    local above, below = false, false
    local function fits(line)
        return line == nil or y + line.top - offset + line.height <= y + height + 0.5
    end
    for index, line in ipairs(lines) do
        local top = y + line.top - offset
        if top < y - 0.5 then
            above = true
        elseif not fits(line) or (line.heading and not fits(lines[index + 1])) then
            below = true
        elseif line.heading then
            draw_heading(p, line.heading, x, top, width, line.height)
        elseif line.tiles then
            draw_tiles(p, line, x, top, width)
        elseif line.item.launch then
            draw_launch(p, line.item, x, top, width, line.height, caps_of(view).launch)
        else
            draw_row(p, line.item, x, top, width, line.height)
        end
    end
    local caret_x = x + width + GAP * u / 2.0
    if above then
        caret(p, caret_x, y + 8.0 * u, 1, Theme.gold)
    end
    if below then
        caret(p, caret_x, y + height - 8.0 * u, -1, Theme.gold)
    end
end

local function lore_text(view)
    local item = view.selected and view.items[view.selected] or nil
    if item then
        if item.kind == "destination" then
            local text = item.category_label or item.label
            if item.warning then
                text = text .. ", " .. item.warning
            end
            if item.detail then
                text = text .. ", " .. item.detail
            end
            return text
        end
        if item.description then
            return item.description
        end
    end
    return view.about or ""
end

local function draw_lore(p, view, x, bottom, width)
    local canvas, u = p.canvas, p.u
    local size, line_height = 0.6, 20.0 * u
    local room = width - 56.0 * u
    local lines = Text.wrap(canvas, lore_text(view), room, size * p.k)
    local count = math.min(#lines, LORE_LINES)
    if #lines > count then
        lines[count] = fit(p, lines[count] .. " " .. lines[count + 1], room, size)
    end
    local height = math.max(64.0 * u, count * line_height + 24.0 * u)
    local top = bottom - height
    canvas:rect(x, top, width, height, Theme.lore)
    canvas:rect(x, top, 2.0 * u, height, Theme.gold)
    diamond(p, x + 22.0 * u, top + height / 2.0, 5.0 * u, Theme.gold)
    local text_y = top + (height - count * line_height) / 2.0
    for index = 1, count do
        write(p, lines[index], x + 40.0 * u, text_y + (index - 1) * line_height, size, Theme.soft)
    end
    return top
end

local function draw_compass(p, route, center_x, center_y, radius)
    local canvas, u = p.canvas, p.u
    disc(p, center_x, center_y, radius + 2.0 * u, Theme.gold)
    disc(p, center_x, center_y, radius, Theme.orb)
    for quarter = 0, 3 do
        local angle = math.rad(quarter * 90.0)
        diamond(p, center_x + math.sin(angle) * radius, center_y - math.cos(angle) * radius, 4.0 * u, Theme.gold)
    end
    centered(p, "N", center_x, center_y - radius + 9.0 * u, 0.5, Theme.gold)
    local angle = math.rad(route.bearing)
    local forward_x, forward_y = math.sin(angle), -math.cos(angle)
    local reach, tail = radius - 16.0 * u, radius * 0.45
    local tip_x, tip_y = center_x + forward_x * reach, center_y + forward_y * reach
    local end_x, end_y = center_x - forward_x * tail, center_y - forward_y * tail
    canvas:line(end_x, end_y, tip_x, tip_y, Theme.outline, 7.0 * u)
    canvas:line(end_x, end_y, tip_x, tip_y, Theme.gold, 3.5 * u)
    diamond(p, tip_x, tip_y, 6.0 * u, Theme.gold)
    disc(p, center_x, center_y, 4.0 * u, Theme.text)
end

local function draw_destination(p, view, x, y, width, limit)
    local canvas, u = p.canvas, p.u
    local destination = view.destination
    local center_x = x + width / 2.0
    local size = 104.0 * u
    local medal_y = y + 30.0 * u
    local ring = Theme.category[destination.category] or Theme.gold
    diamond(p, center_x, medal_y + size / 2.0, 84.0 * u, Theme.halo)
    canvas:rect(center_x - size / 2.0 - 5.0 * u, medal_y - 5.0 * u, size + 10.0 * u, size + 10.0 * u, Theme.gold)
    portrait(p, destination.icon, center_x - size / 2.0, medal_y, size, ring)
    local cursor = medal_y + size + 28.0 * u
    centered(p, fit(p, destination.name, width - 40.0 * u, 1.0), center_x, cursor, 1.0, Theme.text)
    cursor = cursor + 34.0 * u
    centered(p, Locale.upper(Locale.text(destination.category_label or "")), center_x, cursor, 0.52, ring)
    cursor = cursor + 30.0 * u
    local route = view.route
    if not route then
        return
    end
    local box_width = (width - 58.0 * u) / 2.0
    local left = x + 24.0 * u
    canvas:rect(left, cursor, box_width, 46.0 * u, Theme.row)
    canvas:rect(left + box_width + 10.0 * u, cursor, box_width, 46.0 * u, Theme.row)
    centered(p, route.distance_text .. "  " .. route.cardinal, left + box_width / 2.0, middle(p, cursor + 23.0 * u, 0.8), 0.8, Theme.text)
    centered(p, route.mode or "", left + box_width * 1.5 + 10.0 * u, middle(p, cursor + 23.0 * u, 0.66), 0.66, Theme.soft)
    cursor = cursor + 64.0 * u
    local radius = math.min(58.0 * u, (limit - cursor - 16.0 * u) / 2.0)
    if radius > 24.0 * u then
        draw_compass(p, route, center_x, cursor + radius, radius)
    end
end

local function draw_emblem(p, view, x, y, width)
    local u = p.u
    local center_x = x + width / 2.0
    local center_y = y + 88.0 * u
    diamond(p, center_x, center_y, 84.0 * u, Theme.halo)
    disc(p, center_x, center_y, 60.0 * u, Theme.gold)
    disc(p, center_x, center_y, 56.0 * u, Theme.emblem)
    glyph(p, view.page_id, center_x, center_y, 56.0 * u, Theme.text)
    local cursor = center_y + 88.0 * u
    centered(p, view.title or "", center_x, cursor, 1.0, Theme.text)
    cursor = cursor + 46.0 * u
    local ready, total = 0, 0
    for _, item in ipairs(view.items) do
        if item.kind == "planned" then
            total = total + 1
        elseif item.change then
            total, ready = total + 1, ready + 1
        end
    end
    if total == 0 then
        return
    end
    local spacing = 24.0 * u
    local start = center_x - (total - 1) * spacing / 2.0
    for index = 1, total do
        diamond(p, start + (index - 1) * spacing, cursor, 7.0 * u, index <= ready and Theme.gem_on or Theme.gem_off)
    end
    cursor = cursor + 22.0 * u
    centered(p, string.format("%d / %d", ready, total), center_x, cursor, 0.95, Theme.text)
    centered(p, "READY", center_x, cursor + 34.0 * u, 0.45, Theme.muted)
end

local function draw_codex(p, view, x, y, width, height)
    local u = p.u
    p.canvas:rect(x, y, width, height, Theme.panel)
    outline(p, x, y, width, height, u, Theme.frame_dim)
    diamond(p, x + width / 2.0, y, 5.0 * u, Theme.gold)
    diamond(p, x + width / 2.0, y + height, 5.0 * u, Theme.gold)
    local lore_top = draw_lore(p, view, x + 18.0 * u, y + height - 18.0 * u, width - 36.0 * u)
    if (view.page_id == "autopilot" or view.page_id == "breeding") and view.destination then
        draw_destination(p, view, x, y, width, lore_top)
    else
        draw_emblem(p, view, x, y, width)
    end
end

local function draw_footer(p, view, x, y, width)
    local u = p.u
    local center_y = y + FOOTER * u / 2.0
    write(p, view.version or "", x + (SIDE + CURSOR) * u, middle(p, center_y, 0.5), 0.5, Theme.dim)
    local cursor = x + width - SIDE * u
    local keys = KEYS[view.device] or KEYS.keys
    for index = #keys, 1, -1 do
        local key, label = keys[index][1], Locale.upper(Locale.text(keys[index][2]))
        cursor = cursor - width_of(p, label, 0.5)
        write(p, label, cursor, middle(p, center_y, 0.5), 0.5, Theme.muted)
        cursor = cursor - 8.0 * u - keycap_width(p, key, 0.55)
        keycap(p, key, cursor, center_y, 0.55)
        cursor = cursor - 26.0 * u
    end
end

function MenuView.left_edge(canvas)
    local p = pen(canvas)
    return (canvas.width - WIDTH * p.u) / 2.0 - 8.0 * p.u
end

function MenuView.draw(canvas, view)
    local p = pen(canvas)
    local u = p.u
    local width, height = WIDTH * u, HEIGHT * u
    local x, y = (canvas.width - width) / 2.0, (canvas.height - height) / 2.0
    draw_frame(p, x, y, width, height)
    draw_header(p, view, x, y, width)
    local body_y = y + (HEADER + BODY_PAD) * u
    local body_height = height - (HEADER + FOOTER + BODY_PAD * 2.0) * u
    local codex_x = x + width - (SIDE + CODEX) * u
    local list_x = x + (SIDE + CURSOR) * u
    draw_list(p, view, list_x, body_y, codex_x - GAP * u - list_x, body_height)
    draw_codex(p, view, codex_x, body_y, CODEX * u, body_height)
    draw_footer(p, view, x, y + height - FOOTER * u, width)
end

return MenuView
