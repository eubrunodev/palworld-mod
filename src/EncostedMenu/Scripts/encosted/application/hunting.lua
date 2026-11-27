local Capture = require("encosted.domain.capture")
local Geometry = require("encosted.domain.geometry")
local Hunt = require("encosted.domain.hunt")
local Paldex = require("encosted.domain.paldex")
local Format = require("encosted.application.format")

local Hunting = {}
Hunting.__index = Hunting

Hunting.RANGE = { min = 20, max = 100, step = 10 }
Hunting.WEAK = { min = 10, max = 50, step = 10 }

local METER = Geometry.WORLD_UNITS_PER_METER
local CENSUS_REACH = 2.5
local LARGEST_EFFORT = 5.0
local NOTICE_SECONDS = 6.0
local STOP_MESSAGES = {
    low_health = "Auto hunt stopped: your health is low",
    no_partner = "Auto hunt stopped: send out your partner Pal",
    mounted = "Auto hunt stopped: you are riding a Pal",
    deep_water = "Auto hunt stopped: you are in deep water",
}
local CAPTURE_MESSAGES = {
    empty = "Out of Pal Spheres",
    stalled = "Capture weakened paused: sphere throws are not going out. See UE4SS.log",
}
local NO_THROWER = "Capture weakened cannot throw spheres with this UE4SS build. See UE4SS.log"
local HEADINGS = {
    search = "AUTO HUNT - SEARCHING",
    survey = "AUTO HUNT - SEARCHING",
    approach = "AUTO HUNT - CLOSING IN",
    fight = "AUTO HUNT - PARTNER FIGHTING",
    retreat = "AUTO HUNT - LEAVING THE WATER",
}
local AROUND = "AUTO HUNT - GOING AROUND"
local AROUND_MODES = { swerve = true, detour = true }

local function clamp(value, limits)
    return math.max(limits.min, math.min(limits.max, value))
end

function Hunting.new(deps)
    local self = setmetatable({}, Hunting)
    self.settings = deps.settings
    self.paldex = deps.paldex or Paldex.new()
    self.notify = deps.notify or function() end
    self.hunt = deps.hunt or Hunt.new()
    self.capture = deps.capture or Capture.new()
    self.terrain = deps.terrain
    self.wanted = {}
    self.resting = true
    return self
end

function Hunting:active()
    return self.hunt.active
end

function Hunting:capturing()
    return self.settings:get("hunt.capture") == true
end

function Hunting:radius()
    return clamp(self.settings:get("hunt.range"), Hunting.RANGE)
end

function Hunting:threshold()
    return clamp(self.settings:get("hunt.capture_below"), Hunting.WEAK) / 100.0
end

function Hunting:stop()
    if not self.hunt.active then
        return false
    end
    self.hunt:stop("stopped")
    self.dismissed = true
    self.asking_routes, self.asking_feel = nil, nil
    return true
end

function Hunting:toggle(sample)
    if self.hunt.active then
        self:stop()
        return self.notify("Auto hunt off")
    end
    if not sample then
        return self.notify("No player position yet")
    end
    if sample.mounted then
        return self.notify("Get off your mount first")
    end
    self.hunt:start(sample)
    self.notify(string.format("Auto hunt on, looking within %d m", self:radius()))
end

function Hunting:request()
    local hunting = self.hunt.active
    local capturing = self:capturing() or self.capture.phase == "aim"
    if not (hunting or capturing) then
        return nil
    end
    local request = self.wanted
    request.census = hunting
    request.focus = hunting and self.hunt.target or nil
    request.reach = hunting and self:radius() * METER * CENSUS_REACH or nil
    request.aim = capturing and not hunting
    request.spheres = capturing
    request.routes = hunting and self.asking_routes or nil
    request.feel = hunting and self.asking_feel or nil
    return request
end

function Hunting:effort()
    local terrain = self.terrain
    if not terrain or terrain.size == 0 then
        return nil
    end
    self.weigh = self.weigh or function(from, to)
        local length = Geometry.distance(from.x, from.y, to.x, to.y)
        if length <= 0.0 then
            return 1.0
        end
        return math.min(LARGEST_EFFORT, terrain:line_effort(from, to) / length)
    end
    return self.weigh
end

function Hunting:survey(field)
    for _, prey in ipairs(field and field.prey or {}) do
        if prey.alpha == nil then
            prey.alpha = Paldex.species(prey.id) ~= prey.id
        end
    end
    return field
end

function Hunting:card(outcome, field, throwing)
    local prey = outcome.prey
    local spheres = self:capturing() and field and field.spheres or nil
    local details = {}
    if not prey then
        details[1] = string.format("Within %d m", self:radius())
    else
        local walking = outcome.phase == "approach" and outcome.travel or outcome.distance
        details[1] = Format.distance(walking / METER)
        if prey.hp then
            details[2] = string.format("Health %d%%", math.floor(prey.hp * 100.0 + 0.5))
        end
    end
    if spheres then
        details[#details + 1] = string.format("Spheres %d", spheres)
    end
    local card = { heading = HEADINGS[outcome.phase], detail = table.concat(details, "   ") }
    if not prey then
        card.name = "Looking for wild Pals"
        return card
    end
    if prey.capturing then
        card.heading = "AUTO HUNT - CAPTURING"
    elseif throwing then
        card.heading = "AUTO HUNT - THROWING SPHERE"
    elseif outcome.phase == "approach" and (AROUND_MODES[outcome.mode] or outcome.blocked) then
        card.heading = AROUND
    end
    local name = prey.name or self.paldex:name(prey.id)
    card.name = prey.level and string.format("%s Lv %d", name, math.floor(prey.level)) or name
    card.icon = self.paldex:icon(prey.id)
    card.health = prey.hp
    card.weak = self:capturing() and prey.hp ~= nil and prey.hp <= self:threshold()
    return card
end

function Hunting:pursue(sample, field)
    self.asking_routes, self.asking_feel = nil, nil
    if not sample then
        self.hunt:stop("no_player")
        return nil, nil, { stand_down = true }
    end
    if sample.mounted then
        self.hunt:stop("mounted")
        self.notify(STOP_MESSAGES.mounted, NOTICE_SECONDS)
        return nil, nil, { stand_down = true }
    end
    local outcome = self.hunt:update(sample, self:survey(field), {
        radius = self:radius() * METER,
        jump = self.settings:get("pilot.jump"),
        effort = self:effort(),
    })
    self.asking_routes, self.asking_feel = outcome.routes, outcome.feel
    if outcome.finished then
        self.notify(STOP_MESSAGES[outcome.finished] or "Auto hunt off", NOTICE_SECONDS)
        return nil, nil, { stand_down = true }
    end
    local prey = outcome.prey
    if not prey then
        return outcome
    end
    prey.distance, prey.blocked = outcome.distance, outcome.blocked
    local command = { yaw = outcome.yaw, forward = outcome.forward, vertical = 0.0, jump = outcome.jump }
    return outcome, command, outcome.order and { order = outcome.order } or nil
end

function Hunting:frame(sample, now, field)
    local outcome, command, actions, quarry
    if self.hunt.active then
        outcome, command, actions = self:pursue(sample, field)
        quarry = outcome and outcome.prey or nil
    elseif field then
        quarry = field.aimed
    end
    if self.dismissed then
        self.dismissed = false
        actions = actions or {}
        actions.stand_down = true
    end

    local capturing = self:capturing()
    local armed = capturing and not (field and field.thrower == false)
    if capturing and not armed and not self.thrower_reported then
        self.thrower_reported = true
        self.notify(NO_THROWER, NOTICE_SECONDS)
    end
    local throwing = false
    if armed or self.capture.phase == "aim" then
        self.resting = false
        local action = self.capture:update(now, armed and quarry or nil, field and field.spheres, self:threshold())
        if action then
            if action.event then
                self.notify(CAPTURE_MESSAGES[action.event], NOTICE_SECONDS)
            end
            if action.throw then
                actions = actions or {}
                actions.throw = action.throw
            end
            if action.aim then
                throwing = true
                if self.hunt.active then
                    actions = actions or {}
                    actions.aim = action.aim
                    command = nil
                end
            end
        end
    elseif not self.resting then
        self.resting = true
        self.capture:reset()
    end

    return command, actions, outcome and self:card(outcome, field, throwing) or nil
end

return Hunting
