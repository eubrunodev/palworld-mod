local Expect = require("expect")
local TripView = require("encosted.ui.trip_view")

local Tests = {}

local function recording_canvas()
    local canvas = { width = 1920.0, height = 1080.0, scale = 1.0, texts = {}, rects = {} }
    function canvas:rect(x, y, width, height)
        self.rects[#self.rects + 1] = { x = x, y = y, width = width, height = height }
    end
    function canvas:text(text, x, y, size)
        self.texts[#self.texts + 1] = { text = text, x = x, y = y, size = size }
    end
    function canvas:text_width(text, size)
        return #text * 9.0 * size
    end
    function canvas:has(fragment)
        for _, entry in ipairs(self.texts) do
            if entry.text:find(fragment, 1, true) then
                return true
            end
        end
        return false
    end
    return canvas
end

local function trip(stage)
    return {
        stage = stage,
        entry = "Small Settlement",
        exit = "Duneshelter",
        exit_coordinates = "356, 347",
        destination = "Wandering Merchant",
    }
end

function Tests.the_strip_names_the_three_steps_of_the_trip()
    local canvas = recording_canvas()
    TripView.draw(canvas, trip("to_entry"))
    for _, fragment in ipairs({ "1  GO TO", "Small Settlement", "2  FAST TRAVEL TO", "Duneshelter", "3  GO TO", "Wandering Merchant" }) do
        Expect.truthy(canvas:has(fragment), "missing text: " .. fragment)
    end
    Expect.falsy(canvas:has("DONE"))
    Expect.falsy(canvas:has("Open the statue"))
end

function Tests.at_the_statue_it_says_which_one_to_pick_and_where_it_is()
    local canvas = recording_canvas()
    TripView.draw(canvas, trip("at_entry"))
    Expect.truthy(canvas:has("1  GO TO  DONE"))
    Expect.truthy(canvas:has("Open the statue and pick Duneshelter (356, 347)"))
    local later = recording_canvas()
    TripView.draw(later, trip("to_destination"))
    Expect.truthy(later:has("2  FAST TRAVEL TO  DONE"))
    Expect.falsy(later:has("Open the statue"))
end

function Tests.the_strip_sits_under_the_travel_card_and_inside_the_screen()
    for _, stage in ipairs({ "to_entry", "at_entry", "to_destination" }) do
        local canvas = recording_canvas()
        local long = trip(stage)
        long.entry = "A statue with a name far too long to fit in one small box"
        long.exit = "Another statue whose name goes on and on without any end in sight"
        TripView.draw(canvas, long)
        for _, rect in ipairs(canvas.rects) do
            Expect.truthy(rect.y >= 148.0, "strip overlaps the travel card")
            Expect.truthy(rect.x >= 356.0 and rect.x + rect.width <= canvas.width - 356.0, "strip leaves the middle of the screen")
            Expect.truthy(rect.y + rect.height <= 260.0, "strip is too tall")
        end
        for _, entry in ipairs(canvas.texts) do
            local right = entry.x + #entry.text * 9.0 * entry.size
            Expect.truthy(entry.x >= 550.0 and right <= 1370.5, "text outside the strip: " .. entry.text)
        end
    end
end

function Tests.nothing_is_drawn_without_a_fast_travel_trip()
    local canvas = recording_canvas()
    TripView.draw(canvas, nil)
    TripView.draw(canvas, { stage = "unknown", entry = "A", exit = "B", destination = "C" })
    Expect.equal(#canvas.rects, 0)
    Expect.equal(#canvas.texts, 0)
end

function Tests.the_strip_scales_with_the_screen()
    local big, reference = recording_canvas(), recording_canvas()
    big.width, big.height, big.scale = 3840.0, 2160.0, 2.0
    TripView.draw(big, trip("to_entry"))
    TripView.draw(reference, trip("to_entry"))
    Expect.near(big.rects[1].width, reference.rects[1].width * 2.0, 0.01)
    Expect.near(big.rects[1].y, reference.rects[1].y * 2.0, 0.01)
end

return Tests
