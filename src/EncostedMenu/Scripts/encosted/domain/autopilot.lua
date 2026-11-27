local Geometry = require("encosted.domain.geometry")

local Autopilot = {}
Autopilot.__index = Autopilot

local DEFAULTS = {
    arrival_radius = 400.0,
    waypoint_radius = 3000.0,
    turn_rate = 240.0,
    stuck_window = 5.0,
    stuck_distance = 150.0,
    jump_window = 1.0,
    jump_distance = 60.0,
    climb_step = 2000.0,
    altitude_tolerance = 200.0,
    max_frame_time = 0.25,
    slow_turn_angle = 70.0,
    slow_turn_speed = 0.25,
}

local function mark(sample)
    return { time = sample.now, x = sample.x, y = sample.y }
end

function Autopilot.new(options)
    local self = setmetatable({ options = {}, active = false }, Autopilot)
    for key, default in pairs(DEFAULTS) do
        self.options[key] = options and options[key] or default
    end
    return self
end

function Autopilot:start(target, sample, waypoints)
    self.active = true
    self.target = target
    self.result = nil
    self.last_time = sample.now
    self.stuck_mark = mark(sample)
    self.jump_mark = mark(sample)
    self.base_z = sample.z
    self.extra_climb = 0.0
    self.waypoints = waypoints or {}
    self.leg = 1
    self.beyond = {}
    local ahead, after = 0.0, target
    for position = #self.waypoints, 1, -1 do
        local waypoint = self.waypoints[position]
        ahead = ahead + Geometry.distance(waypoint.x, waypoint.y, after.x, after.y)
        self.beyond[position] = ahead
        after = waypoint
    end
    self.initial_distance = Geometry.distance(sample.x, sample.y, after.x, after.y) + ahead
end

function Autopilot:heading(sample)
    local waypoints, radius = self.waypoints, self.options.waypoint_radius
    while waypoints[self.leg] do
        local waypoint = waypoints[self.leg]
        local following = waypoints[self.leg + 1] or self.target
        local reached = Geometry.distance(sample.x, sample.y, waypoint.x, waypoint.y) <= radius
        local passed = Geometry.distance(sample.x, sample.y, following.x, following.y)
            < Geometry.distance(waypoint.x, waypoint.y, following.x, following.y)
        if not (reached or passed) then
            break
        end
        self.leg = self.leg + 1
    end
    local goal = waypoints[self.leg] or self.target
    local remaining = Geometry.distance(sample.x, sample.y, goal.x, goal.y) + (self.beyond[self.leg] or 0.0)
    return goal, remaining
end

function Autopilot:stop(reason)
    self.active = false
    self.result = reason
end

function Autopilot:progress(distance)
    if not self.initial_distance or self.initial_distance <= 0.0 then
        return 1.0
    end
    return math.max(0.0, math.min(1.0, 1.0 - distance / self.initial_distance))
end

function Autopilot:update(sample, behavior)
    if not self.active then
        return nil
    end
    local options = self.options
    local straight = Geometry.distance(sample.x, sample.y, self.target.x, self.target.y)
    if straight <= options.arrival_radius then
        self:stop("arrived")
        return { finished = "arrived", distance = straight }
    end
    local goal, distance = self:heading(sample)

    local stuck = self.stuck_mark
    if sample.now - stuck.time >= options.stuck_window then
        if Geometry.distance(sample.x, sample.y, stuck.x, stuck.y) < options.stuck_distance then
            if behavior.flying then
                self.extra_climb = self.extra_climb + options.climb_step
            elseif behavior.stop_when_stuck then
                self:stop("stuck")
                return { finished = "stuck", distance = distance }
            end
        end
        self.stuck_mark = mark(sample)
    end

    local jump = false
    local hop = self.jump_mark
    if sample.now - hop.time >= options.jump_window then
        local barely_moved = Geometry.distance(sample.x, sample.y, hop.x, hop.y) < options.jump_distance
        jump = barely_moved and behavior.jump == true and not behavior.flying
        self.jump_mark = mark(sample)
    end

    local elapsed = math.max(0.0, math.min(options.max_frame_time, sample.now - self.last_time))
    self.last_time = sample.now
    local wanted = Geometry.yaw_to(sample.x, sample.y, goal.x, goal.y)
    local yaw = Geometry.step_angle(sample.yaw, wanted, options.turn_rate * elapsed)
    local off_course = math.abs(Geometry.normalize_angle(wanted - yaw))

    local vertical = 0.0
    if behavior.flying then
        local wanted_z = self.base_z + (behavior.cruise_height or 0.0) + self.extra_climb
        if sample.z < wanted_z - options.altitude_tolerance then
            vertical = 1.0
        elseif sample.z > wanted_z + options.altitude_tolerance * 3.0 then
            vertical = -1.0
        end
    end

    return {
        yaw = yaw,
        forward = off_course > options.slow_turn_angle and options.slow_turn_speed or 1.0,
        vertical = vertical,
        jump = jump,
        distance = distance,
    }
end

return Autopilot
