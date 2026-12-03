local Expect = require("expect")
local MatchupView = require("encosted.ui.matchup_view")
local MenuView = require("encosted.ui.menu_view")
local Text = require("encosted.ui.text")
local TravelView = require("encosted.ui.travel_view")

local Tests = {}

local function recording_canvas(icons_available)
    local canvas = { width = 1920.0, height = 1080.0, scale = 1.0, texts = {}, rects = {}, lines = 0, polygons = 0, icons = {} }
    function canvas:rect(x, y, width, height)
        self.rects[#self.rects + 1] = { x = x, y = y, width = width, height = height }
    end
    function canvas:line()
        self.lines = self.lines + 1
    end
    function canvas:polygon()
        self.polygons = self.polygons + 1
    end
    function canvas:text(text, x, y, size)
        self.texts[#self.texts + 1] = { text = text, x = x, y = y, size = size }
    end
    function canvas:text_width(text, size)
        return #text * 9.0 * size
    end
    function canvas:icon(path)
        self.icons[#self.icons + 1] = path
        return icons_available
    end
    function canvas:has(fragment)
        for _, entry in ipairs(self.texts) do
            if entry.text:find(fragment, 1, true) then
                return true
            end
        end
        return false
    end
    function canvas:shows(text)
        for _, entry in ipairs(self.texts) do
            if entry.text == text then
                return true
            end
        end
        return false
    end
    function canvas:calls()
        return #self.rects + #self.texts + #self.icons + self.lines + self.polygons
    end
    return canvas
end

local function menu_view(item_count)
    local items = {}
    for index = 1, item_count do
        items[index] = { kind = "toggle", label = "Option " .. index, description = "Description " .. index, on = index % 2 == 0, change = function() end }
    end
    if items[2] then
        items[2].active = true
    end
    return {
        page_id = "autopilot",
        title = "Autopilot",
        about = "A long explanation that has to wrap over several lines inside the narrow information panel on the right.",
        pages = { { id = "autopilot", label = "Autopilot", active = true }, { id = "settings", label = "Settings", active = false } },
        items = items,
        selected = 2,
        destination = { name = "Small Settlement", category = "pal_merchant", category_label = "Pal Merchant", icon = "/Game/Pal" },
        route = { distance_text = "157 m", cardinal = "S", bearing = 180.0, mode = "On foot" },
        version = "Encosted Menu v0.1.0",
    }
end

local function autopilot_page()
    local view = menu_view(1)
    view.items = {
        { kind = "action", launch = true, label = "Start autopilot", description = "Destination: Small Settlement", change = function() end, active = true },
        { kind = "choice", section = "Destination", label = "Show", value_text = "All", change = function() end },
        {
            kind = "destination", label = "Wandering Merchant - Small Settlement", name = "Small Settlement", category = "wandering_merchant",
            category_label = "Wandering Merchant", distance_text = "157 m", cardinal = "S", icon = "/Game/Wandering", marked = true, change = function() end,
        },
        {
            kind = "destination", label = "Black Marketeer - Isolated Church", name = "Isolated Church", category = "black_marketeer",
            category_label = "Black Marketeer", distance_text = "214 m", cardinal = "NW", icon = "/Game/Black", warning = "unverified spot", change = function() end,
        },
        { kind = "choice", section = "Travel", label = "Travel mode", value_text = "On foot", change = function() end },
        { kind = "number", label = "Cruise height", value_text = "60 m", change = function() end },
        { kind = "toggle", label = "Jump low obstacles", on = true, change = function() end },
        { kind = "planned", label = "Summon my flying mount" },
        { kind = "planned", label = "Land on arrival" },
        { kind = "planned", label = "Sprint while stamina lasts" },
    }
    view.selected = 1
    return view
end

function Tests.menu_draws_brand_tabs_rows_and_the_destination_panel()
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, menu_view(4))
    for _, fragment in ipairs({ "ENCOSTED", "Autopilot", "Settings", "Option 1", "Option 4", "Small Settlement", "PAL MERCHANT", "157 m  S", "On foot", "Description 2", "v0.1.0", "Mouse 4", "Wheel" }) do
        Expect.truthy(canvas:has(fragment), "missing text: " .. fragment)
    end
    Expect.falsy(canvas:has("Description 1"), "only the selected row shows its description")
    Expect.equal(canvas.icons[1], "/Game/Pal")
end

function Tests.autopilot_rows_show_place_names_headings_and_sealed_features()
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, autopilot_page())
    for _, text in ipairs({ "Start autopilot", "Small Settlement", "Isolated Church", "?", "157 m", "214 m", "NW", "DESTINATION", "TRAVEL", "COMING SOON", "Summon my flying mount", "Land on arrival", "Destination: Small Settlement", "On", "F8" }) do
        Expect.truthy(canvas:shows(text), "missing text: " .. text)
    end
    Expect.falsy(canvas:has("Wandering Merchant - Small Settlement"))
    Expect.equal(canvas.icons[1], "/Game/Wandering")
    Expect.equal(canvas.icons[2], "/Game/Black")
end

function Tests.pages_without_a_destination_show_their_emblem_and_readiness()
    local view = menu_view(3)
    view.page_id, view.title, view.destination = "map", "Map & Radar", nil
    view.items[3] = { kind = "planned", label = "Minimap" }
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, view)
    Expect.truthy(canvas:shows("Map & Radar"))
    Expect.truthy(canvas:shows("2 / 3"))
    Expect.truthy(canvas:shows("READY"))
    Expect.truthy(canvas.lines >= 10, "the page emblem is drawn with lines")
end

function Tests.menu_stays_inside_the_screen()
    for _, size in ipairs({ { 1920.0, 1080.0 }, { 1280.0, 1024.0 }, { 1280.0, 720.0 }, { 3840.0, 2160.0 } }) do
        local canvas = recording_canvas(true)
        canvas.width, canvas.height, canvas.scale = size[1], size[2], size[2] / 1080.0
        MenuView.draw(canvas, menu_view(20))
        for _, rect in ipairs(canvas.rects) do
            Expect.truthy(rect.x >= 0 and rect.y >= 0, "rect starts off screen")
            Expect.truthy(rect.x + rect.width <= canvas.width + 0.5, "rect too wide")
            Expect.truthy(rect.y + rect.height <= canvas.height + 0.5, "rect too tall")
        end
    end
end

function Tests.long_lists_scroll_around_the_selection()
    local view = menu_view(20)
    view.items[2].active = false
    view.items[15].active = true
    view.selected = 15
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, view)
    Expect.truthy(canvas:shows("Option 15"))
    Expect.truthy(canvas:shows("Option 11"))
    Expect.truthy(canvas:shows("Option 19"))
    Expect.falsy(canvas:shows("Option 10"))
    Expect.falsy(canvas:shows("Option 20"))
end

function Tests.the_description_wraps_within_the_panel()
    local view = menu_view(3)
    view.selected, view.items[2].active = nil, false
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, view)
    local lines = 0
    for _, entry in ipairs(canvas.texts) do
        if entry.text:find("explanation", 1, true) or entry.text:find("panel", 1, true) then
            lines = lines + 1
            Expect.truthy(#entry.text * 9.0 * entry.size <= 420.0 - 36.0 - 56.0 + 0.5, "line too wide: " .. entry.text)
        end
    end
    Expect.truthy(lines >= 2, "expected the text to wrap")
end

function Tests.the_open_menu_stays_within_a_draw_budget()
    local canvas = recording_canvas(true)
    MenuView.draw(canvas, autopilot_page())
    Expect.truthy(canvas:calls() <= 260, "too many draw calls per frame: " .. canvas:calls())
end

function Tests.travel_card_shows_target_distance_and_time()
    local canvas = recording_canvas(true)
    TravelView.draw(canvas, {
        travel = {
            name = "Abandoned Mineshaft", category_label = "Black Marketeer", icon = "/Game/Black", verified = false,
            distance_m = 1234.0, eta_s = 95.0, cardinal = "NW", relative = 40.0, progress = 0.5, flying = true,
            show_card = true, show_arrow = true,
        },
        coordinates = { x = 75, y = -440 },
        notice = "Heading to Abandoned Mineshaft",
        hint = true,
    })
    Expect.truthy(canvas:has("AUTOPILOT - FLYING"))
    Expect.truthy(canvas:has("Abandoned Mineshaft"))
    Expect.truthy(canvas:has("1.2 km"))
    Expect.truthy(canvas:has("1:35"))
    Expect.truthy(canvas:has("75, -440"))
    Expect.truthy(canvas:has("Mouse button 4 opens Encosted Menu"))
    Expect.equal(canvas.icons[1], "/Game/Black")
    Expect.equal(canvas.lines, 6)
    Expect.near(TravelView.card_bottom(canvas), 134.0, 0.01)
end

function Tests.long_notices_fit_on_screen()
    local canvas = recording_canvas(true)
    canvas.width, canvas.height, canvas.scale = 1280.0, 720.0, 720.0 / 1080.0
    TravelView.draw(canvas, { notice = string.rep("Matchup card cannot find Pals in this game version. ", 4) .. "See UE4SS.log" })
    for _, rect in ipairs(canvas.rects) do
        Expect.truthy(rect.x >= 0 and rect.x + rect.width <= canvas.width + 0.5, "notice wider than the screen")
    end
end

function Tests.travel_card_falls_back_when_the_icon_is_missing()
    local canvas = recording_canvas(false)
    local with_icon = recording_canvas(true)
    local state = {
        travel = {
            name = "Target", category_label = "Pal Merchant", icon = "/Game/Missing", verified = true,
            distance_m = 10.0, eta_s = 2.0, cardinal = "N", relative = 0.0, progress = 0.1, flying = false,
            show_card = true, show_arrow = false,
        },
    }
    TravelView.draw(canvas, state)
    TravelView.draw(with_icon, state)
    Expect.equal(#canvas.rects, #with_icon.rects + 1)
    Expect.equal(canvas.lines, 0)
    Expect.truthy(canvas:has("AUTOPILOT - ON FOOT"))
end

function Tests.nothing_is_drawn_when_idle()
    local canvas = recording_canvas(true)
    TravelView.draw(canvas, {})
    MatchupView.draw(canvas, nil)
    Expect.equal(#canvas.texts, 0)
    Expect.equal(#canvas.rects, 0)
    Expect.equal(canvas.polygons, 0)
end

local function matchup_row(slot, label, verdict, verdict_label)
    return { slot = slot, label = label, verdict = verdict, verdict_label = verdict_label, detail = "Detail", heading = "PICK" }
end

local function matchup()
    return {
        title = "Mammorest Lv 38",
        icon = "/Game/Mammorest",
        elements = "Grass",
        weak_to = "Weak to Fire",
        resists = "Resists Grass, Ground",
        best = {
            slot = 2, label = "Foxparks Lv 10", icon = "/Game/Foxparks", verdict = "strong", verdict_label = "STRONG",
            detail = "Deals x2 with Fire, takes x0.5", heading = "BEST PICK - SLOT 2",
        },
        others = {
            matchup_row(3, "Pengullet Lv 15", "even", "EVEN"),
            matchup_row(1, "Lamball Lv 12", "weak", "WEAK"),
            matchup_row(4, "Rooby Lv 9", "fainted", "FAINTED"),
        },
    }
end

function Tests.matchup_card_shows_the_enemy_the_best_pick_and_the_rest()
    local canvas = recording_canvas(true)
    MatchupView.draw(canvas, matchup())
    for _, fragment in ipairs({
        "MATCHUP", "Mammorest Lv 38", "Grass", "Weak to Fire", "Resists Grass, Ground", "BEST PICK - SLOT 2", "STRONG",
        "Foxparks Lv 10", "Deals x2 with Fire, takes x0.5", "Pengullet Lv 15", "EVEN", "Lamball Lv 12", "WEAK", "FAINTED",
    }) do
        Expect.truthy(canvas:has(fragment), "missing text: " .. fragment)
    end
    Expect.equal(canvas.icons[1], "/Game/Mammorest")
    Expect.equal(canvas.icons[2], "/Game/Foxparks")
end

function Tests.matchup_card_keeps_everything_inside_its_frame()
    local canvas = recording_canvas(true)
    local advice = matchup()
    advice.note = "A note long enough that it has to wrap onto a second line inside the card."
    advice.best.label = "A very long nickname that never ends (Foxparks) Lv 10"
    advice.others[1].label = "Another extremely long nickname for a Pal (Pengullet) Lv 15"
    MatchupView.draw(canvas, advice)
    local frame = canvas.rects[1]
    Expect.truthy(frame.x >= 0 and frame.y >= 0, "card starts off screen")
    Expect.truthy(frame.x + frame.width <= 370.0, "card would hide behind the menu")
    Expect.truthy(frame.y + frame.height <= canvas.height, "card too tall")
    for _, rect in ipairs(canvas.rects) do
        Expect.truthy(rect.x >= frame.x and rect.x + rect.width <= frame.x + frame.width + 0.5, "rect outside the card")
        Expect.truthy(rect.y >= frame.y and rect.y + rect.height <= frame.y + frame.height + 0.5, "rect below the card")
    end
    local clipped = 0
    for _, entry in ipairs(canvas.texts) do
        local right = entry.x + #entry.text * 9.0 * entry.size
        Expect.truthy(entry.x >= frame.x and right <= frame.x + frame.width + 0.5, "text outside the card: " .. entry.text)
        Expect.truthy(entry.y >= frame.y and entry.y + 14.0 <= frame.y + frame.height, "text below the card: " .. entry.text)
        if entry.text:sub(-3) == "..." then
            clipped = clipped + 1
        end
    end
    Expect.equal(clipped, 2)
    local last = canvas.texts[#canvas.texts]
    Expect.equal(last.text, "inside the card.")
end

function Tests.matchup_card_grows_with_its_content()
    local short, full = recording_canvas(true), recording_canvas(true)
    local advice = matchup()
    MatchupView.draw(full, advice)
    advice.resists, advice.others = nil, {}
    MatchupView.draw(short, advice)
    Expect.truthy(short.rects[1].height < full.rects[1].height)
    local empty = recording_canvas(true)
    advice.best, advice.note = nil, "No Pals in your party."
    MatchupView.draw(empty, advice)
    Expect.truthy(empty:has("No Pals in your party."))
    Expect.falsy(empty:has("BEST PICK"))
    Expect.truthy(empty.rects[1].height < short.rects[1].height)
end

function Tests.matchup_card_falls_back_when_icons_are_missing()
    local without, with = recording_canvas(false), recording_canvas(true)
    MatchupView.draw(without, matchup())
    MatchupView.draw(with, matchup())
    Expect.equal(#without.rects, #with.rects + 2)
end

function Tests.matchup_card_scales_with_the_screen()
    local canvas = recording_canvas(true)
    canvas.width, canvas.height, canvas.scale = 3840.0, 2160.0, 2.0
    MatchupView.draw(canvas, matchup())
    local reference = recording_canvas(true)
    MatchupView.draw(reference, matchup())
    Expect.near(canvas.rects[1].width, reference.rects[1].width * 2.0, 0.01)
    Expect.near(canvas.rects[1].height, reference.rects[1].height * 2.0, 0.01)
end

function Tests.matchup_card_steps_aside_when_the_open_menu_would_cover_it()
    local wide = recording_canvas(true)
    wide.width = 2560.0
    MatchupView.draw(wide, matchup(), MenuView.left_edge(wide))
    Expect.truthy(wide:has("MATCHUP"))
    Expect.truthy(wide.rects[1].x + wide.rects[1].width <= MenuView.left_edge(wide))

    local narrow = recording_canvas(true)
    narrow.width, narrow.height, narrow.scale = 1280.0, 1024.0, 1024.0 / 1080.0
    MatchupView.draw(narrow, matchup(), MenuView.left_edge(narrow))
    Expect.equal(#narrow.texts, 0)
    Expect.equal(#narrow.rects, 0)
    MatchupView.draw(narrow, matchup())
    Expect.truthy(narrow:has("MATCHUP"))
end

function Tests.clipping_never_cuts_a_character_in_half()
    local canvas = recording_canvas(true)
    local clipped = Text.fit(canvas, "Zoë Zoë Zoë Zoë Zoë Zoë", 100.0, 1.0)
    Expect.equal(clipped:sub(-3), "...")
    Expect.truthy(utf8.len(clipped), "invalid UTF-8 after clipping")
    Expect.truthy(canvas:text_width(clipped, 1.0) <= 100.0)
    Expect.equal(Text.fit(canvas, "Short", 100.0, 1.0), "Short")
end

function Tests.clipping_keeps_the_longest_start_that_fits_and_measures_little()
    local canvas = recording_canvas(true)
    local measures = 0
    local measure = canvas.text_width
    function canvas:text_width(text, size)
        measures = measures + 1
        return measure(self, text, size)
    end
    local text = string.rep("abcdefghij", 20)
    local clipped = Text.fit(canvas, text, 300.0, 1.0)
    local spent = measures
    Expect.equal(clipped:sub(-3), "...")
    Expect.truthy(canvas:text_width(clipped, 1.0) <= 300.0)
    local longer = text:sub(1, #clipped - 3 + 1) .. "..."
    Expect.truthy(canvas:text_width(longer, 1.0) > 300.0, "a longer start would also have fit")
    Expect.truthy(spent <= 10, "measured " .. spent .. " times to clip 200 characters")
    Expect.equal(Text.fit(canvas, "abcdef", 1.0, 1.0), "...")
end

return Tests
