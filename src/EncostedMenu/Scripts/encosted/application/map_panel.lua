local Geometry = require("encosted.domain.geometry")
local Minimap = require("encosted.domain.minimap")
local Format = require("encosted.application.format")

local MapPanel = {}
MapPanel.__index = MapPanel

local PLACED, PUT_BACK = "Minimap placed", "Minimap put back"
-- The markers are worked out from every destination, a few hundred of them, and that used to
-- happen on every frame. They are kept until the player has moved a marker's worth of the
-- map (a third of a pixel on the largest minimap), the list or the target changes, or
-- MARKER_LIFE seconds pass.
local MARKER_STEPS, MARKER_LIFE = 500.0, 0.5
local NUDGES = {
    up = { 0, -1 },
    down = { 0, 1 },
    left = { -1, 0 },
    right = { 1, 0 },
}

function MapPanel.new(settings)
    return setmetatable({ settings = settings }, MapPanel)
end

function MapPanel:moving()
    return self.origin ~= nil
end

function MapPanel:start()
    local settings = self.settings
    self.origin = {
        x = settings:get("minimap.x"),
        y = settings:get("minimap.y"),
        shown = settings:get("hud.minimap"),
    }
    self.look_yaw, self.look_pitch = nil, nil
    settings:set("hud.minimap", true)
end

function MapPanel:finish(keep)
    local origin, settings = self.origin, self.settings
    self.origin = nil
    if not origin then
        return nil
    end
    if keep then
        return PLACED
    end
    settings:set("minimap.x", origin.x)
    settings:set("minimap.y", origin.y)
    settings:set("hud.minimap", origin.shown)
    return PUT_BACK
end

function MapPanel:shift(x, y)
    self.settings:set("minimap.x", x)
    self.settings:set("minimap.y", y)
end

function MapPanel:press(action)
    if action == "menu" or action == "autopilot" then
        return self:finish(true)
    end
    if action == "stop" then
        return self:finish(false)
    end
    local nudge = NUDGES[action]
    if nudge then
        local settings = self.settings
        self:shift(Minimap.nudge(settings:get("minimap.x"), settings:get("minimap.y"), nudge[1], nudge[2]))
    end
    return nil
end

function MapPanel:follow(sample)
    if not (self.origin and sample) then
        self.look_yaw, self.look_pitch = nil, nil
        return
    end
    local yaw, pitch = sample.yaw, sample.pitch or 0.0
    if self.look_yaw then
        local settings = self.settings
        self:shift(Minimap.drag(
            settings:get("minimap.x"), settings:get("minimap.y"),
            Geometry.normalize_angle(yaw - self.look_yaw), Geometry.normalize_angle(pitch - self.look_pitch)
        ))
    end
    self.look_yaw, self.look_pitch = yaw, pitch
end

function MapPanel:markers(sample, entries, target, range)
    local now, step = sample.now, range / MARKER_STEPS
    local cell_x, cell_y = math.floor(sample.x / step), math.floor(sample.y / step)
    local kept = self.kept
    if now and kept and kept.entries == entries and kept.count == #entries and kept.target == target
        and kept.range == range and kept.cell_x == cell_x and kept.cell_y == cell_y
        and now >= kept.at and now - kept.at < MARKER_LIFE then
        return kept.markers
    end
    local markers = Minimap.markers(entries, sample.x, sample.y, range, target)
    self.kept = {
        entries = entries, count = #entries, target = target, range = range,
        cell_x = cell_x, cell_y = cell_y, at = now, markers = markers,
    }
    return markers
end

function MapPanel:view(sample, entries, target)
    local settings = self.settings
    if not (sample and settings:get("hud.minimap")) then
        return nil
    end
    local meters = settings:get("minimap.range")
    local range = meters * Geometry.WORLD_UNITS_PER_METER
    local map_x, map_y = Geometry.world_to_map(sample.x, sample.y)
    return {
        x = settings:get("minimap.x"),
        y = settings:get("minimap.y"),
        size = Minimap.size(settings:get("minimap.size")),
        window = Minimap.window(sample.x, sample.y, range),
        markers = self:markers(sample, entries, target, range),
        heading = sample.yaw,
        coordinates = string.format("%d, %d", math.floor(map_x + 0.5), math.floor(map_y + 0.5)),
        range_text = Format.distance(meters),
        placing = self.origin ~= nil,
    }
end

return MapPanel
