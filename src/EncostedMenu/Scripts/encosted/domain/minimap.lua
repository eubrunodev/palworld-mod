local Minimap = {}

local WORLD_MIN_X, WORLD_MAX_X = -1099400.0, 349400.0
local WORLD_MIN_Y, WORLD_MAX_Y = -724400.0, 724400.0
local SIZES = { small = 180.0, medium = 240.0, large = 320.0 }
local LOOK_DEGREES_ACROSS, LOOK_DEGREES_DOWN = 130.0, 65.0
local LOOK_LIMIT = 45.0
local NUDGE_ACROSS, NUDGE_DOWN = 0.02, 0.04

Minimap.SIZES = { "small", "medium", "large" }
Minimap.RANGES = { 250, 500, 1000, 2000 }

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

function Minimap.size(name)
    return SIZES[name] or SIZES.medium
end

function Minimap.window(x, y, range)
    local span_u, span_v = WORLD_MAX_Y - WORLD_MIN_Y, WORLD_MAX_X - WORLD_MIN_X
    local left, right = (y - range - WORLD_MIN_Y) / span_u, (y + range - WORLD_MIN_Y) / span_u
    local top, bottom = (WORLD_MAX_X - x - range) / span_v, (WORLD_MAX_X - x + range) / span_v
    local u, u_end = math.max(0.0, left), math.min(1.0, right)
    local v, v_end = math.max(0.0, top), math.min(1.0, bottom)
    if u_end <= u or v_end <= v then
        return nil
    end
    return {
        u = u,
        v = v,
        u_width = u_end - u,
        v_height = v_end - v,
        left = (u - left) / (right - left),
        top = (v - top) / (bottom - top),
        width = (u_end - u) / (right - left),
        height = (v_end - v) / (bottom - top),
    }
end

local function marker(entry, x, y, range, chosen)
    local across, down = (entry.y - y) / range, (x - entry.x) / range
    local reach = math.max(math.abs(across), math.abs(down))
    if reach > 1.0 then
        if not chosen then
            return nil
        end
        across, down = across / reach, down / reach
    end
    return { x = across, y = down, category = entry.category, chosen = chosen, edge = reach > 1.0 }
end

function Minimap.markers(entries, x, y, range, target)
    local markers = {}
    for _, entry in ipairs(entries) do
        if not (target and entry.id == target.id) then
            markers[#markers + 1] = marker(entry, x, y, range, false)
        end
    end
    if target then
        markers[#markers + 1] = marker(target, x, y, range, true)
    end
    return markers
end

function Minimap.drag(across, down, yaw_delta, pitch_delta)
    if math.abs(yaw_delta) > LOOK_LIMIT or math.abs(pitch_delta) > LOOK_LIMIT then
        return across, down
    end
    return clamp(across + yaw_delta / LOOK_DEGREES_ACROSS, 0.0, 1.0), clamp(down - pitch_delta / LOOK_DEGREES_DOWN, 0.0, 1.0)
end

function Minimap.nudge(across, down, steps_across, steps_down)
    return clamp(across + steps_across * NUDGE_ACROSS, 0.0, 1.0), clamp(down + steps_down * NUDGE_DOWN, 0.0, 1.0)
end

function Minimap.place(across, down, screen_width, screen_height, width, height, margin)
    local room_x = math.max(0.0, screen_width - width - margin * 2.0)
    local room_y = math.max(0.0, screen_height - height - margin * 2.0)
    return margin + clamp(across, 0.0, 1.0) * room_x, margin + clamp(down, 0.0, 1.0) * room_y
end

return Minimap
