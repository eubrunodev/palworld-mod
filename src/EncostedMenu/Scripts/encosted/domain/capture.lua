local Capture = {}
Capture.__index = Capture

local DEFAULTS = {
    aim_seconds = 0.5,
    cooldown = 4.0,
    range = 1500.0,
    verdict_seconds = 2.5,
    patience = 3,
    retry_seconds = 60.0,
}

local function weakened(quarry, threshold, range)
    return quarry ~= nil
        and quarry.hp ~= nil and quarry.hp > 0.0 and quarry.hp <= threshold
        and not quarry.capturing and not quarry.blocked and quarry.capturable ~= false
        and quarry.distance ~= nil and quarry.distance <= range
end

function Capture.new(options)
    local self = setmetatable({ options = {}, phase = "idle", misses = 0, empty = false }, Capture)
    for key, default in pairs(DEFAULTS) do
        self.options[key] = options and options[key] or default
    end
    return self
end

function Capture:reset()
    self.misses, self.empty, self.pending, self.paused_until = 0, false, nil, nil
end

function Capture:judge(now, spheres)
    local pending = self.pending
    if not pending then
        return nil
    end
    if spheres == nil or pending.spheres == nil then
        self.pending = nil
        return nil
    end
    if spheres < pending.spheres then
        self.pending, self.misses = nil, 0
        return nil
    end
    if now - pending.at < self.options.verdict_seconds then
        return nil
    end
    self.pending = nil
    self.misses = self.misses + 1
    if self.misses < self.options.patience then
        return nil
    end
    self.misses = 0
    self.paused_until = now + self.options.retry_seconds
    return "stalled"
end

function Capture:update(now, quarry, spheres, threshold)
    local options = self.options
    local event = self:judge(now, spheres)
    if self.phase == "aim" then
        if now - self.pressed_at < options.aim_seconds then
            return { aim = self.key, event = event }
        end
        self.phase, self.released_at = "cooldown", now
        self.pending = { at = now, spheres = self.carried }
        return { throw = "release", aim = self.key, event = event }
    end
    local quiet = event and { event = event } or nil
    if self.phase == "cooldown" then
        if now - self.released_at < options.cooldown then
            return quiet
        end
        self.phase = "idle"
    end
    if self.paused_until then
        if now < self.paused_until then
            return quiet
        end
        self.paused_until = nil
    end
    if not weakened(quarry, threshold, options.range) then
        return quiet
    end
    if spheres ~= nil and spheres <= 0 then
        if self.empty then
            return quiet
        end
        self.empty = true
        return { event = "empty" }
    end
    self.empty = false
    self.phase, self.pressed_at, self.key, self.carried = "aim", now, quarry.key, spheres
    return { throw = "press", aim = quarry.key, event = event }
end

return Capture
