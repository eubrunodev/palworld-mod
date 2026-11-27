local Geometry = require("encosted.domain.geometry")
local Navigator = require("encosted.domain.navigator")

local Hunt = {}
Hunt.__index = Hunt

local DEFAULTS = {
    engage_distance = 800.0,
    resume_distance = 1300.0,
    order_distance = 2600.0,
    leash = 1.5,
    turn_rate = 240.0,
    max_frame_time = 0.25,
    skip_seconds = 45.0,
    unreachable_seconds = 20.0,
    stall_seconds = 40.0,
    health_step = 0.01,
    order_interval = 2.0,
    level_margin = 5,
    low_health = 0.35,
    partner_grace = 3.0,
    candidates = 3,
    survey_seconds = 1.0,
    survey_life = 2.0,
    survey_drift = 300.0,
    unknown_penalty = 1.5,
    danger_radius = 1200.0,
    reach_slack = 1.6,
}

local SEARCHING = { phase = "search" }

local function find(field, key)
    for _, prey in ipairs(field.prey or {}) do
        if prey.key == key then
            return prey
        end
    end
    return nil
end

local function gap(a, b)
    return Geometry.distance(a.x, a.y, b.x, b.y)
end

function Hunt.new(options)
    local self = setmetatable({ options = {}, active = false, skipped = {} }, Hunt)
    for key, default in pairs(DEFAULTS) do
        self.options[key] = options and options[key] or default
    end
    self.steering = options and options.navigator or nil
    self.navigator = Navigator.new(self.steering)
    self.ask = {}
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
    self.survey_at = nil
    self.navigator = Navigator.new(self.steering)
    self.navigator:reset(sample)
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
    self.survey_at = nil
    self.navigator:reset(sample)
end

function Hunt:skip(key, now, seconds)
    self.skipped[key] = now + (seconds or self.options.skip_seconds)
    self:release()
end

function Hunt:threatening(prey, field)
    if prey.alpha then
        return true
    end
    local partner = field.partner
    return partner and partner.level and prey.level and prey.level > partner.level + self.options.level_margin or false
end

function Hunt:wanted(prey, field, radius, threats)
    if self.skipped[prey.key] or self:threatening(prey, field) then
        return false
    end
    for _, threat in ipairs(threats) do
        if gap(threat, prey) <= self.options.danger_radius then
            return false
        end
    end
    return gap(self.anchor, prey) <= radius
end

function Hunt:candidates(sample, field, behavior)
    for key, expiry in pairs(self.skipped) do
        if sample.now >= expiry then
            self.skipped[key] = nil
        end
    end
    local threats = {}
    for _, prey in ipairs(field.prey or {}) do
        if self:threatening(prey, field) then
            threats[#threats + 1] = prey
        end
    end
    local list = {}
    for _, prey in ipairs(field.prey or {}) do
        if self:wanted(prey, field, behavior.radius, threats) then
            local rough = gap(sample, prey)
            if behavior.effort then
                rough = rough * math.max(1.0, behavior.effort(sample, prey))
            end
            list[#list + 1] = { prey = prey, rough = rough }
        end
    end
    table.sort(list, function(a, b) return a.rough < b.rough end)
    for position = #list, self.options.candidates + 1, -1 do
        list[position] = nil
    end
    return list
end

function Hunt:unreachable(route)
    return route ~= nil and not route.none and route.gap ~= nil and route.gap > self.options.engage_distance
end

function Hunt:surveyed(route, prey, sample)
    local options = self.options
    if not route or sample.now - route.at > options.survey_life then
        return nil
    end
    if route.none then
        return route
    end
    if gap(route.to, prey) > options.survey_drift or gap(route.from, sample) > options.survey_drift then
        return nil
    end
    return route
end

function Hunt:choose(sample, field, behavior)
    local list = self:candidates(sample, field, behavior)
    if #list == 0 then
        self.survey_at = nil
        return nil
    end
    local routes, options, now = field.routes, self.options, sample.now
    if not routes then
        return list[1].prey
    end
    self.survey_at = self.survey_at or now
    local missing = {}
    local best, best_cost
    for _, candidate in ipairs(list) do
        local prey = candidate.prey
        local route = self:surveyed(routes[prey.key], prey, sample)
        local cost
        if not route then
            missing[#missing + 1] = prey.key
            cost = candidate.rough * options.unknown_penalty
        elseif route.none then
            cost = candidate.rough * options.unknown_penalty
        elseif self:unreachable(route) then
            self.skipped[prey.key] = now + options.unreachable_seconds
        else
            cost = route.length
        end
        if cost and (not best or cost < best_cost) then
            best, best_cost = prey, cost
        end
    end
    if #missing > 0 and now - self.survey_at < options.survey_seconds then
        return nil, missing
    end
    if not best then
        self.survey_at = nil
    end
    return best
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

    local prey = self.target and find(field, self.target) or nil
    if self.target and not prey then
        self:release()
    end
    if not prey then
        local survey
        prey, survey = self:choose(sample, field, behavior)
        if not prey then
            return survey and { phase = "survey", routes = survey } or SEARCHING
        end
        self:lock(prey, sample)
    end

    if gap(self.anchor, prey) > behavior.radius * options.leash then
        self:skip(prey.key, now)
        return SEARCHING
    end

    local navigator = self.navigator
    local route = field.routes and field.routes[prey.key] or nil
    if self:unreachable(route) and gap(route.to, prey) <= options.survey_drift then
        self:skip(prey.key, now, options.unreachable_seconds)
        return SEARCHING
    end
    navigator:hear(route, sample)

    local distance = gap(sample, prey)
    local travel = navigator:remaining(sample, prey)
    if distance <= options.engage_distance and travel <= options.engage_distance * options.reach_slack then
        self.engaged = true
    elseif distance > options.resume_distance or travel > options.resume_distance * options.reach_slack then
        self.engaged = false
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

    local move = navigator:step(sample, prey, field, { hold = self.engaged, jump = behavior.jump })
    if move.give_up then
        if move.give_up == "water" and navigator:soaked(field) then
            self:stop("deep_water")
            return { finished = "deep_water" }
        end
        self:skip(prey.key, now)
        return SEARCHING
    end

    local order
    if distance <= options.order_distance and (not self.ordered_at or now - self.ordered_at >= options.order_interval) then
        self.ordered_at = now
        order = prey.key
    end

    local phase = self.engaged and "fight" or "approach"
    if move.mode == "retreat" then
        phase = "retreat"
    end
    local routes
    if field.routes and navigator:wants_route(sample, prey) then
        routes = self.ask
        routes[1] = prey.key
    end
    return {
        phase = phase,
        mode = move.mode,
        prey = prey,
        distance = distance,
        travel = travel,
        blocked = navigator:bends(sample),
        yaw = move.yaw,
        forward = move.forward,
        jump = move.jump,
        order = order,
        routes = routes,
        feel =not self.engaged and move.mode ~= "retreat" and navigator:feel(sample, prey) or nil,
    }
end

return Hunt
