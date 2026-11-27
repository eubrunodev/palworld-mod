local Theme = require("encosted.ui.theme")
local Text = require("encosted.ui.text")

local TripView = {}

local TOP, STEP_WIDTH, STEP_HEIGHT, GAP, PADDING = 150.0, 268.0, 46.0, 8.0, 12.0
local STAGES = { to_entry = 1, at_entry = 2, to_destination = 3 }
local PROMPT_HEIGHT = 26.0

local function steps_of(trip)
    return {
        { title = "1  GO TO", name = trip.entry },
        { title = "2  FAST TRAVEL TO", name = trip.exit },
        { title = "3  GO TO", name = trip.destination },
    }
end

function TripView.draw(canvas, trip)
    if not trip then
        return
    end
    local current = STAGES[trip.stage]
    if not current then
        return
    end
    local s = canvas.scale
    local steps = steps_of(trip)
    local total = (STEP_WIDTH * #steps + GAP * (#steps - 1)) * s
    local x, y = (canvas.width - total) / 2.0, TOP * s
    local waiting = current == 2

    for index, step in ipairs(steps) do
        local step_x = x + (index - 1) * (STEP_WIDTH + GAP) * s
        local active, done = index == current, index < current
        canvas:rect(step_x - 2.0 * s, y - 2.0 * s, STEP_WIDTH * s + 4.0 * s, STEP_HEIGHT * s + 4.0 * s, active and Theme.accent or Theme.track)
        canvas:rect(step_x, y, STEP_WIDTH * s, STEP_HEIGHT * s, active and Theme.row_active or Theme.window)
        local title = done and (step.title .. "  DONE") or step.title
        local title_color = active and Theme.accent_bright or (done and Theme.green or Theme.muted)
        local inner = (STEP_WIDTH - PADDING * 2.0) * s
        canvas:text(Text.fit(canvas, title, inner, 0.5), step_x + PADDING * s, y + 5.0 * s, 0.5, title_color)
        canvas:text(Text.fit(canvas, step.name, inner, 0.72), step_x + PADDING * s, y + 21.0 * s, 0.72, active and Theme.text or Theme.soft)
    end

    if waiting then
        local prompt = (trip.entry_is_base and "Open the Palbox and pick " or "Open the statue and pick ") .. trip.exit
        if trip.exit_coordinates then
            prompt = prompt .. " (" .. trip.exit_coordinates .. ")"
        end
        prompt = Text.fit(canvas, prompt, total - PADDING * 2.0 * s, 0.66)
        local prompt_y = y + (STEP_HEIGHT + GAP) * s
        canvas:rect(x, prompt_y, total, PROMPT_HEIGHT * s, Theme.window)
        canvas:text(prompt, x + (total - canvas:text_width(prompt, 0.66)) / 2.0, prompt_y + 4.0 * s, 0.66, Theme.gold)
    end
end

return TripView
