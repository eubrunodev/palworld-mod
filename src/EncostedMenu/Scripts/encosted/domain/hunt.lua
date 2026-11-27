local Geometry = require("encosted.domain.geometry")

local Hunt = {}
Hunt.__index = Hunt

local DEFAULTS = {
    engage_distance = 800.0,
    resume_distance = 1300.0,
    order_distance = 2600.0,
    leash = 1.5,
    turn_rate = 240.0,
    slow_turn_angle = 70.0,
    slow_turn_speed = 0.25,
    max_frame_time = 0.25,
    stuck_window = 5.0,
    stuck_distance = 150.0,
    jump_window = 1.0,
    jump_distance = 60.0,
    skip_seconds = 45.0,
    stall_seconds = 40.0,
    health_step = 0.01,
    order_interval = 2.0,
    level_margin = 5,
    low_health = 0.35,
    partner_grace = 3.0,
}

local SEARCHING = { phase = "search" }

local function mark(sample)
    return { time = sample.now, x = sample.x, y = sample.y }
end

local function find(field, key)
    for _, prey in ipairs(field.prey or {}) do
        if prey.key == key then
            return prey
        end
    end
    return nil
end

function Hunt.new(options)
    local self = setmetatable({ options = {}, active = false, skipped = {} }, Hunt)
    for key, default in pairs(DEFAULTS) do
        self.options[key] = options and options[key] or default
    end
    return self
end

function Hunt:release()
    self.target = nil
    self.engaged = false
end

function Hunt:start(sample)
    self.active = true
    self.result = nil
    self.anchor = { x = sample.x, y = sample.y }
    self.last_time = sample.now
    self.partner_at = sample.now
    self.skipped = {}
    self:release()
end

function Hunt:stop(reason)
    self.active = false
    self.result = reason
    self:release()
end

function Hunt:lock(prey, sample)
    self.target = prey.key
    self.engaged = false
    self.lowest = prey.hp or 1.0
    self.progress_at = sample.now
    self.ordered_at = nil
    self.stuck_mark = mark(sample)
    self.jump_mark = mark(sample)
end

function Hunt:skip(key, now)
    self.skipped[key] = now + self.options.skip_seconds
    self:release()
end

function Hunt:wanted(prey, field, radius)
    if prey.alpha or self.skipped[prey.key] then
        return false
    end
    local partner = field.partner
    if partner and partner.level and prey.level and prey.level > partner.level + self.options.level_margin then
        return false
    end
    return Geometry.distance(self.anchor.x, self.anchor.y, prey.x, prey.y) <= radius
end

function Hunt:pick(sample, field, radius)
    for key, expiry in pairs(self.skipped) do
        if sample.now >= expiry then
            self.skipped[key] = nil
        end
    end
    local best, best_distance
    for _, prey in ipairs(field.prey or {}) do
        if self:wanted(prey, field, radius) then
            local distance = Geometry.distance(sample.x, sample.y, prey.x, prey.y)
            if not best or distance < best_distance then
                best, best_distance = prey, distance
            end
        end
    end
    return best
end

function Hunt:blocked(sample, jump_allowed)
    local options = self.options
    local stuck = self.stuck_mark
    if sample.now - stuck.time >= options.stuck_window then
        if Geometry.distance(sample.x, sample.y, stuck.x, stuck.y) < options.stuck_distance then
            return true, false
        end
        self.stuck_mark = mark(sample)
    end
    local jump = false
    local hop = self.jump_mark
    if sample.now - hop.time >= options.jump_window then
        jump = jump_allowed == true and Geometry.distance(sample.x, sample.y, hop.x, hop.y) < options.jump_distance
        self.jump_mark = mark(sample)
    end
    return false, jump
end

function Hunt:update(sample, field, behavior)
    if not self.active then
        return nil
    end
    local options, now = self.options, sample.now
    field = field or {}
    if field.health and field.health <= options.low_health then
        self:stop("low_health")
        return { finished = "low_health" }
    end
    if field.partner == false then
        if now - self.partner_at >= options.partner_grace then
            self:stop("no_partner")
            return { finished = "no_partner" }
        end
    else
        self.partner_at = now
    end

    local elapsed = math.max(0.0, math.min(options.max_frame_time, now - self.last_time))
    self.last_time = now

    local prey = self.target and find(field, self.target) or nil
    if self.target and not prey then
        self:release()
    end
    if not prey then
        prey = self:pick(sample, field, behavior.radius)
        if not prey then
            return SEARCHING
        end
        self:lock(prey, sample)
    end

    if Geometry.distance(self.anchor.x, self.anchor.y, prey.x, prey.y) > behavior.radius * options.leash then
        self:skip(prey.key, now)
        return SEARCHING
    end

    local distance = Geometry.distance(sample.x, sample.y, prey.x, prey.y)
    if distance <= options.engage_distance then
        self.engaged = true
    elseif distance > options.resume_distance and self.engaged then
        self.engaged = false
        self.stuck_mark, self.jump_mark = mark(sample), mark(sample)
    end

    if prey.hp and prey.hp < self.lowest - options.health_step then
        self.lowest, self.progress_at = prey.hp, now
    elseif prey.capturing or not prey.hp or not self.engaged then
        self.progress_at = now
    end
    if now - self.progress_at >= options.stall_seconds then
        self:skip(prey.key, now)
        return SEARCHING
    end

    local wanted = Geometry.yaw_to(sample.x, sample.y, prey.x, prey.y)
    local yaw = Geometry.step_angle(sample.yaw, wanted, options.turn_rate * elapsed)
    local forward, jump = 0.0, false
    if not self.engaged then
        local stuck
        stuck, jump = self:blocked(sample, behavior.jump)
        if stuck then
            self:skip(prey.key, now)
            return SEARCHING
        end
        local off_course = math.abs(Geometry.normalize_angle(wanted - yaw))
        forward = off_course > options.slow_turn_angle and options.slow_turn_speed or 1.0
    end

    local order
    if distance <= options.order_distance and (not self.ordered_at or now - self.ordered_at >= options.order_interval) then
        self.ordered_at = now
        order = prey.key
    end

    return {
        phase = self.engaged and "fight" or "approach",
        prey = prey,
        distance = distance,
        yaw = yaw,
        forward = forward,
        jump = jump,
        order = order,
    }
end

return Hunt
