local Geometry = require("encosted.domain.geometry")

local Navigator = {}
Navigator.__index = Navigator

local DEFAULTS = {
    waypoint_radius = 60.0,
    turn_rate = 240.0,
    slow_turn_angle = 70.0,
    slow_turn_speed = 0.25,
    max_frame_time = 0.25,
    route_period = 0.75,
    route_timeout = 2.0,
    route_life = 4.0,
    goal_drift = 300.0,
    off_route = 400.0,
    stall_window = 2.0,
    stall_progress = 100.0,
    detour_seconds = 1.0,
    max_detours = 3,
    jump_window = 1.0,
    jump_distance = 60.0,
    wet_limit = 0.6,
    retreat_seconds = 12.0,
    dry_seconds = 0.6,
    crumb_spacing = 100.0,
    crumb_count = 40,
    feeler_life = 0.6,
    feeler_match = 20.0,
    footing_patience = 2.0,
}

local FEELER_ANGLES = { 0.0, 40.0, -40.0, 80.0, -80.0, 120.0, -120.0 }
local DETOUR_ANGLES = { 80.0, -80.0, 40.0, -40.0 }
local OVERSHOOT_REACH = 300.0
local OTHER_SIDE_COST = 60.0

local function mark(sample)
    return { time = sample.now, x = sample.x, y = sample.y }
end

local function gap(a, b)
    return Geometry.distance(a.x, a.y, b.x, b.y)
end

local function turn(from, to)
    return math.abs(Geometry.normalize_angle(to - from))
end

local function offset_from(point, from, to)
    local dx, dy = to.x - from.x, to.y - from.y
    local length = dx * dx + dy * dy
    if length <= 0.0 then
        return gap(point, from)
    end
    local share = ((point.x - from.x) * dx + (point.y - from.y) * dy) / length
    share = math.max(0.0, math.min(1.0, share))
    return Geometry.distance(point.x, point.y, from.x + dx * share, from.y + dy * share)
end

function Navigator.new(options)
    local self = setmetatable({ options = {}, crumbs = {}, feelers = {}, leg = 1, detours = 0 }, Navigator)
    for key, default in pairs(DEFAULTS) do
        self.options[key] = options and options[key] or default
    end
    return self
end

function Navigator:reset(sample)
    self.route, self.beyond, self.leg = nil, nil, 1
    self.heard, self.heard_at, self.asked_at = nil, nil, nil
    self.detours, self.detour, self.side = 0, nil, nil
    self.best, self.best_at = nil, sample.now
    self.blind_since = nil
    self.jump_mark = mark(sample)
    self.last_time = self.last_time or sample.now
end

function Navigator:hear(route, sample)
    if not route or route == self.heard then
        return
    end
    self.heard, self.heard_at = route, route.at
    self.best, self.best_at = nil, sample.now
    if route.none or #route.points == 0 then
        self.route, self.beyond, self.leg = nil, nil, 1
        return
    end
    local points = route.points
    local beyond, ahead = {}, 0.0
    for position = #points, 1, -1 do
        if position < #points then
            ahead = ahead + gap(points[position], points[position + 1])
        end
        beyond[position] = ahead
    end
    self.route, self.beyond, self.leg = route, beyond, math.min(2, #points)
end

function Navigator:advance(sample)
    local route = self.route
    if not route then
        return nil
    end
    local points, radius = route.points, self.options.waypoint_radius
    while points[self.leg] do
        local point = points[self.leg]
        local before = points[self.leg - 1] or route.from
        local away = gap(sample, point)
        local overshot = before ~= nil and away <= OVERSHOOT_REACH
            and (sample.x - point.x) * (point.x - before.x) + (sample.y - point.y) * (point.y - before.y) > 0.0
        if not (away <= radius or overshot) then
            break
        end
        self.leg = self.leg + 1
    end
    return points[self.leg]
end

function Navigator:remaining(sample, goal)
    local point = self:advance(sample)
    if not point then
        return gap(sample, goal)
    end
    return gap(sample, point) + self.beyond[self.leg]
end

function Navigator:bends(sample)
    local route = self.route
    if not route then
        return false
    end
    self:advance(sample)
    return route.points[self.leg + 1] ~= nil
end

function Navigator:astray(sample)
    local route = self.route
    local point = route and route.points[self.leg]
    if not point then
        return 0.0
    end
    return offset_from(sample, route.points[self.leg - 1] or route.from or point, point)
end

function Navigator:wants_route(sample, goal)
    local options, now, route = self.options, sample.now, self.route
    local asked = self.asked_at
    local waiting = asked ~= nil and (self.heard_at == nil or self.heard_at < asked)
    if waiting and now - asked < options.route_timeout then
        return true
    end
    if asked and now - asked < options.route_period then
        return false
    end
    local stale = waiting or self.heard_at == nil or now - self.heard_at >= options.route_life
    if not stale and route then
        stale = gap(route.to, goal) > options.goal_drift or self:astray(sample) > options.off_route
    end
    if stale then
        self.asked_at = now
    end
    return stale
end

function Navigator:heading(sample, goal)
    local point = self:advance(sample) or goal
    return Geometry.yaw_to(sample.x, sample.y, point.x, point.y)
end

function Navigator:feel(sample, goal)
    local base = self:heading(sample, goal)
    for position, angle in ipairs(FEELER_ANGLES) do
        self.feelers[position] = Geometry.normalize_angle(base + angle)
    end
    return self.feelers
end

function Navigator:footing(senses, yaw, now)
    local footing = senses.footing
    if not footing or now - footing.at > self.options.feeler_life then
        return nil
    end
    local found, nearest
    for _, probe in ipairs(footing.probes) do
        local off = turn(probe.yaw, yaw)
        if off <= self.options.feeler_match and (not nearest or off < nearest) then
            found, nearest = probe, off
        end
    end
    return found and found.clear, footing
end

function Navigator:hazard(footing)
    for _, probe in ipairs(footing and footing.probes or {}) do
        if probe.clear == false then
            return true
        end
    end
    return false
end

function Navigator:swerve(footing, wanted)
    local best, best_cost
    for _, probe in ipairs(footing.probes) do
        if probe.clear == true then
            local off = Geometry.normalize_angle(probe.yaw - wanted)
            local cost = math.abs(off)
            if self.side and off * self.side < 0.0 then
                cost = cost + OTHER_SIDE_COST
            end
            if not best or cost < best_cost then
                best, best_cost = probe, cost
            end
        end
    end
    if best then
        local off = Geometry.normalize_angle(best.yaw - wanted)
        self.side = off >= 0.0 and 1.0 or -1.0
    end
    return best and best.yaw or nil
end

function Navigator:soaked(senses)
    return senses.swimming == true or (senses.wet ~= nil and senses.wet >= self.options.wet_limit)
end

function Navigator:trail(sample, soaked, senses)
    if soaked or senses.falling == true then
        return
    end
    local crumbs, options = self.crumbs, self.options
    local last = crumbs[#crumbs]
    if last and gap(sample, last) < options.crumb_spacing then
        return
    end
    crumbs[#crumbs + 1] = { x = sample.x, y = sample.y }
    if #crumbs > options.crumb_count then
        table.remove(crumbs, 1)
    end
end

function Navigator:back_out(sample, soaked, elapsed)
    local options, now, retreat = self.options, sample.now, self.retreat
    if soaked then
        retreat.dry_since = nil
    else
        retreat.dry_since = retreat.dry_since or now
    end
    local dry = retreat.dry_since and now - retreat.dry_since >= options.dry_seconds
    if dry or now - retreat.since >= options.retreat_seconds then
        self.retreat = nil
        return { give_up = "water", mode = "retreat" }
    end
    local crumbs = self.crumbs
    while #crumbs > 1 and gap(sample, crumbs[#crumbs]) <= options.waypoint_radius do
        crumbs[#crumbs] = nil
    end
    local crumb = crumbs[#crumbs]
    local wanted = retreat.yaw
    if crumb and gap(sample, crumb) > options.waypoint_radius then
        wanted = Geometry.yaw_to(sample.x, sample.y, crumb.x, crumb.y)
    end
    local yaw = Geometry.step_angle(sample.yaw, wanted, options.turn_rate * elapsed)
    return {
        yaw = yaw,
        forward = turn(yaw, wanted) > options.slow_turn_angle and options.slow_turn_speed or 1.0,
        jump = false,
        mode = "retreat",
    }
end

function Navigator:stalled(sample, remaining)
    local options, now = self.options, sample.now
    if not self.best or remaining < self.best - options.stall_progress then
        self.best, self.best_at = remaining, now
        return false
    end
    return now - self.best_at >= options.stall_window
end

function Navigator:hop(sample, allowed)
    local options, hop = self.options, self.jump_mark
    if sample.now - hop.time < options.jump_window then
        return false
    end
    self.jump_mark = mark(sample)
    return allowed == true and gap(sample, hop) < options.jump_distance
end

function Navigator:step(sample, goal, senses, behavior)
    local options, now = self.options, sample.now
    if not self.last_time then
        self:reset(sample)
    end
    local elapsed = math.max(0.0, math.min(options.max_frame_time, now - self.last_time))
    self.last_time = now

    local soaked = self:soaked(senses)
    self:trail(sample, soaked or self.retreat ~= nil, senses)
    if soaked and not self.retreat then
        self.retreat = { since = now, yaw = Geometry.normalize_angle(sample.yaw + 180.0) }
        self.detour = nil
    end
    if self.retreat then
        return self:back_out(sample, soaked, elapsed)
    end

    local toward = Geometry.yaw_to(sample.x, sample.y, goal.x, goal.y)
    if behavior.hold then
        self.best, self.best_at, self.detour, self.blind_since = nil, now, nil, nil
        self.jump_mark = mark(sample)
        return { yaw = Geometry.step_angle(sample.yaw, toward, options.turn_rate * elapsed), forward = 0.0, jump = false, mode = "hold" }
    end

    local remaining = self:remaining(sample, goal)
    local wanted = self:heading(sample, goal)
    local mode = self.route and self.route.points[self.leg] and "route" or "direct"
    local jump = false

    local detour = self.detour
    if detour and now >= detour.ends then
        self.detour, detour = nil, nil
        self.best_at = now
    end
    if not detour and self:stalled(sample, remaining) then
        if self.detours >= options.max_detours then
            return { give_up = "blocked", mode = mode }
        end
        self.detours = self.detours + 1
        local angle = DETOUR_ANGLES[(self.detours - 1) % #DETOUR_ANGLES + 1]
        detour = { yaw = Geometry.normalize_angle(wanted + angle), ends = now + options.detour_seconds }
        self.detour = detour
        jump = behavior.jump == true
    end
    if detour then
        wanted, mode = detour.yaw, "detour"
    end

    local clear, footing = self:footing(senses, wanted, now)
    local halted = false
    if clear == false then
        local around = self:swerve(footing, wanted)
        if around then
            wanted, mode = around, "swerve"
            self.blind_since = nil
        else
            halted = true
            self.blind_since = self.blind_since or now
            if now - self.blind_since >= options.footing_patience then
                return { give_up = "ledge", mode = mode }
            end
        end
    else
        self.blind_since = nil
    end

    local yaw = Geometry.step_angle(sample.yaw, wanted, options.turn_rate * elapsed)
    local off_course = turn(yaw, wanted)
    local forward = off_course > options.slow_turn_angle and options.slow_turn_speed or 1.0
    local wary = halted or mode == "swerve" or self:hazard(footing)
    if halted or (mode == "swerve" and off_course > options.feeler_match) or self:footing(senses, yaw, now) == false then
        forward = 0.0
    end
    if wary then
        jump = false
        self.jump_mark = mark(sample)
    elseif not jump then
        jump = self:hop(sample, behavior.jump)
    end
    return {
        yaw = yaw,
        forward = forward,
        jump = jump,
        mode = mode,
        remaining = remaining,
    }
end

return Navigator
