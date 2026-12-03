local Elements = require("encosted.domain.elements")
local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Route = require("encosted.domain.route")
local Teleports = require("encosted.domain.teleports")
local Advice = require("encosted.application.advice")
local Alerts = require("encosted.application.alerts")
local Hunting = require("encosted.application.hunting")
local MapPanel = require("encosted.application.map_panel")
local Menu = require("encosted.application.menu")
local Nursery = require("encosted.application.nursery")

local Session = {}
Session.__index = Session

local FAST_TRAVEL = "fast_travel"
local PLAN_GRID = 100.0 * Geometry.WORLD_UNITS_PER_METER
local TELEPORT_JUMP = 50.0 * Geometry.WORLD_UNITS_PER_METER
local STATUE_LEASH = 150.0 * Geometry.WORLD_UNITS_PER_METER
local PROMPT_SECONDS = 6.0
local NOTICE_SECONDS = 3.0
local HINT_SECONDS = 12.0
local TARGET_HOLD_SECONDS = 8.0
local BLIND_GRACE_SECONDS = 20.0
local BLIND_NOTICE_SECONDS = 10.0
local STRIDE_GRACE_SECONDS = 5.0
local MINIMUM_SPEED = 150.0
local SPEED_SMOOTHING = 0.1
local FINISH_MESSAGES = {
    arrived = "Arrived at %s",
    stuck = "Stuck on the way to %s",
}
local MENU_ACTIONS = {
    up = function(menu) menu:move(-1) end,
    down = function(menu) menu:move(1) end,
    climb = function(menu) menu:climb() end,
    confirm = function(menu) menu:confirm() end,
    left = function(menu) menu:change(-1) end,
    right = function(menu) menu:change(1) end,
    page_previous = function(menu) menu:turn_page(-1) end,
    page_next = function(menu) menu:turn_page(1) end,
}

function Session.new(deps)
    local self = setmetatable({}, Session)
    self.settings = deps.settings
    self.catalog = deps.catalog
    self.autopilot = deps.autopilot
    self.chart = deps.chart or Elements.new()
    self.paldex = deps.paldex or Paldex.new()
    self.teleports = deps.teleports or Teleports.new()
    self.terrain = deps.terrain
    self.spawns = deps.spawns
    self.dungeons = deps.dungeons
    self.save = deps.save or function() end
    self.route_cells = deps.route_cells
    self.now = 0.0
    self.speed = 0.0
    self.revision = 0
    self.network_version = 0
    self.base_entries = {}
    self.map_panel = MapPanel.new(self.settings)
    self:list_teleports()
    self:list_pals()
    self:list_dungeons()
    self.hunting = Hunting.new({
        settings = self.settings,
        paldex = self.paldex,
        terrain = self.terrain,
        notify = function(text, seconds) self:notify(text, seconds) end,
    })
    self.alerts = Alerts.new({ settings = self.settings, paldex = self.paldex })
    self.nursery = Nursery.new({
        settings = self.settings,
        paldex = self.paldex,
        notify = function(text, seconds) self:notify(text, seconds) end,
    })
    self.menu = Menu.new({
        settings = self.settings,
        catalog = self.catalog,
        spawns = self.spawns,
        dungeons = self.dungeons,
        alerts = self.alerts,
        version = deps.version,
        context = function() return self:context() end,
        select_destination = function(id) self:select_destination(id) end,
        toggle_autopilot = function() self:toggle_autopilot() end,
        hunting = function() return self.hunting:active() end,
        toggle_hunt = function() self:toggle_hunt() end,
        move_minimap = function() self:move_minimap() end,
        nursery = self.nursery,
        breed = function() self:breed() end,
        changed = function() self:persist() end,
    })
    return self
end

function Session:persist()
    self.revision = self.revision + 1
    self.save(self.settings:serialize())
end

function Session:notify(text, seconds)
    self.notice = { text = text, expires = self.now + (seconds or NOTICE_SECONDS) }
end

function Session:flying()
    return self.settings:get("pilot.mode") == "flying"
end

function Session:destination()
    local chosen = self.catalog:find(self.settings:get("pilot.destination"))
    if chosen then
        return chosen
    end
    if not self.sample then
        return nil
    end
    local nearest = self.catalog:nearest_first(self.sample.x, self.sample.y, self.settings:get("pilot.category"))[1]
    return nearest and nearest.entry or nil
end

function Session:list_teleports()
    if #self.teleports.points == 0 then
        return
    end
    self.catalog:add_category(FAST_TRAVEL, "Fast Travel", true)
    for _, point in ipairs(self.teleports.points) do
        point.entry = self.catalog:add({
            id = FAST_TRAVEL .. ":" .. point.id,
            name = point.name,
            category = FAST_TRAVEL,
            x = point.x,
            y = point.y,
        })
    end
end

function Session:list_pals()
    local spawns = self.spawns
    if not spawns or spawns:count() == 0 then
        return
    end
    self.catalog:add_provider(spawns.CATEGORY, spawns.LABEL, {
        list = function() return spawns:entries(self.settings:get("pilot.pal")) end,
        find = function(id) return spawns:find(id) end,
    })
end

function Session:list_dungeons()
    local dungeons = self.dungeons
    if not dungeons then
        return
    end
    self.catalog:add_provider(dungeons.CATEGORY, dungeons.LABEL, {
        list = function() return dungeons:entries(self.settings:get("dungeon.reach"), self.now) end,
        find = function(id) return dungeons:find(id) end,
    })
end

function Session:wants_dungeons()
    return self.dungeons ~= nil
end

function Session:observe_dungeons(info)
    if not self.dungeons or info == nil or info == self.dungeon_info then
        return
    end
    self.dungeon_info = info
    self.dungeons:observe(info)
end

local NO_PINS = {}

function Session:dungeon_pins()
    if not self.dungeons then
        return nil
    end
    if not self.settings:get("dungeon.pins") then
        return NO_PINS
    end
    return self.dungeons:pins(self.settings:get("dungeon.reach"))
end

function Session:map_entries()
    local dungeons = self.dungeons
    if not (dungeons and self.settings:get("dungeon.minimap")) then
        return self.catalog.entries
    end
    local key = table.concat({ dungeons.version, self.revision, self.network_version }, "|")
    if self.map_key ~= key then
        local list = {}
        for _, entry in ipairs(self.catalog.entries) do
            list[#list + 1] = entry
        end
        for _, entry in ipairs(dungeons:entries(self.settings:get("dungeon.reach"))) do
            list[#list + 1] = entry
        end
        self.map_list, self.map_key = list, key
    end
    return self.map_list
end

function Session:wants_teleports()
    return self.settings:get("pilot.fast_travel") == true and #self.teleports.points > 0
end

function Session:list_bases()
    for _, entry in ipairs(self.base_entries) do
        self.catalog:remove(entry.id)
    end
    self.base_entries = {}
    for _, base in ipairs(self.teleports.bases) do
        base.entry = self.catalog:add({
            id = FAST_TRAVEL .. ":" .. base.id,
            name = base.name,
            category = FAST_TRAVEL,
            x = base.x,
            y = base.y,
        })
        self.base_entries[#self.base_entries + 1] = base.entry
    end
end

function Session:learn(network)
    if network == self.network then
        return
    end
    self.network = network
    self.network_version = self.network_version + 1
    self.teleports:update(network and network.states or nil)
    self.teleports:set_rules(network and network.rules or nil)
    self.teleports:set_bases(network and network.bases or nil)
    self:list_bases()
    for _, point in ipairs(self.teleports.points) do
        if point.entry then
            point.entry.warning = self.teleports:unlocked(point) == false and "not unlocked yet" or nil
        end
    end
end

function Session:uses_terrain()
    return self.terrain ~= nil and not self:flying() and self.settings:get("pilot.terrain") == true
end

function Session:measure()
    if not self:uses_terrain() then
        return nil
    end
    local terrain = self.terrain
    return function(from, to)
        local path = terrain:path(from, to, false)
        if path then
            return path.effort, path.length
        end
        local distance = Geometry.distance(from.x, from.y, to.x, to.y)
        return distance, distance
    end
end

function Session:waypoints(sample, target)
    if not self:uses_terrain() then
        return nil
    end
    local path = self.terrain:path(sample, target, true)
    return path and path.points or nil
end

function Session:plan_key(sample, target)
    local cell = self.terrain and self.terrain:index_of(sample.x, sample.y)
        or (math.floor(sample.x / PLAN_GRID) .. ":" .. math.floor(sample.y / PLAN_GRID))
    return table.concat({
        tostring(target.id), tostring(cell), tostring(self.revision), tostring(self.network_version),
        tostring(self:wants_teleports()), tostring(self:uses_terrain()),
    }, "|")
end

function Session:plan(sample, target)
    local key = self:plan_key(sample, target)
    if self.planned_key ~= key then
        self.planned = Route.plan(self.teleports, sample, target, self:wants_teleports(), self:measure())
        self.planned_key = key
    end
    return self.planned
end

local function straight(from, to)
    local distance = Geometry.distance(from.x, from.y, to.x, to.y)
    return distance, distance
end

-- Starts one measurement of a walk and returns the function that carries it on: it opens at
-- most `cells` terrain cells a call and returns true, the effort and the length when done.
function Session:measure_in_steps(cells)
    local terrain = self:uses_terrain() and self.terrain or nil
    return function(from, to)
        local step = terrain and terrain:path_in_steps(from, to, cells)
        return function()
            if not step then
                return true, straight(from, to)
            end
            local done, path = step()
            if not done then
                return false
            end
            if path then
                return true, path.effort, path.length
            end
            return true, straight(from, to)
        end
    end
end

-- The route the menu shows. On foot it compares up to seven walks planned over the terrain,
-- which took 100 to 350 ms and froze the game as the menu opened. With `route_cells` set, it
-- is planned a little on each frame the menu asks for it, and nil is returned until it is
-- ready. A trip that starts (F8) still plans at once: it needs the answer to set off.
function Session:route_preview(sample, target)
    if not self.route_cells then
        return self:plan(sample, target)
    end
    local key = self:plan_key(sample, target)
    if self.planned_key == key then
        self.planning = nil
        return self.planned
    end
    local planning = self.planning
    if not planning or planning.key ~= key then
        planning = {
            key = key,
            step = Route.planner(self.teleports, sample, target, self:wants_teleports(), self:measure_in_steps(self.route_cells)),
        }
        self.planning = planning
    end
    -- The menu asks several times a frame. One step a frame is enough.
    if planning.stepped_at == self.now then
        return nil
    end
    planning.stepped_at = self.now
    local plan = planning.step()
    if not plan then
        return nil
    end
    self.planned, self.planned_key, self.planning = plan, key, nil
    return plan
end

function Session:travelling()
    return self.autopilot.active or self.trip ~= nil
end

function Session:halt()
    if self.autopilot.active then
        self.autopilot:stop("stopped")
    end
    self.trip = nil
end

function Session:embark(target, sample)
    local plan = self:plan(sample, target)
    self.speed = 0.0
    if plan.kind ~= "teleport" then
        self.trip = nil
        self.autopilot:start(target, sample, self:waypoints(sample, target))
        return self:notify("Heading to " .. target.name)
    end
    local exit_x, exit_y = Geometry.world_to_map(plan.exit.x, plan.exit.y)
    self.trip = {
        destination = target,
        entry = plan.entry,
        exit = plan.exit,
        view = {
            stage = "to_entry",
            entry = plan.entry.name,
            entry_is_base = plan.entry.base == true,
            exit = plan.exit.name,
            exit_coordinates = string.format("%d, %d", math.floor(exit_x + 0.5), math.floor(exit_y + 0.5)),
            destination = target.name,
        },
    }
    self.autopilot:start(plan.entry.entry, sample, self:waypoints(sample, plan.entry.entry))
    self:notify("Heading to the fast travel at " .. plan.entry.name)
end

function Session:conclude(outcome, sample)
    local trip = self.trip
    if outcome == "arrived" and trip and trip.view.stage == "to_entry" then
        trip.view.stage = "at_entry"
        trip.last = { x = sample.x, y = sample.y }
        return self:notify("Fast travel to " .. trip.exit.name, PROMPT_SECONDS)
    end
    self.trip = nil
    local message = FINISH_MESSAGES[outcome] or "Autopilot off"
    self:notify(string.format(message, self.autopilot.target.name))
end

function Session:await_teleport(sample)
    local trip = self.trip
    local step = Geometry.distance(trip.last.x, trip.last.y, sample.x, sample.y)
    trip.last.x, trip.last.y = sample.x, sample.y
    if step > TELEPORT_JUMP then
        trip.view.stage = "to_destination"
        self.speed = 0.0
        self.autopilot:start(trip.destination, sample, self:waypoints(sample, trip.destination))
        return self:notify("Continuing to " .. trip.destination.name)
    end
    if Geometry.distance(trip.entry.x, trip.entry.y, sample.x, sample.y) > STATUE_LEASH then
        self.trip = nil
        self:notify("Trip cancelled")
    end
end

function Session:context()
    local sample, destination = self.sample, self:destination()
    return {
        x = sample and sample.x or nil,
        y = sample and sample.y or nil,
        destination = destination,
        active = self:travelling(),
        matchup = self.advice,
        plan = sample and destination and self:route_preview(sample, destination) or nil,
        planning = self.planning ~= nil,
        statues = #self.teleports.points,
        statues_unlocked = self.teleports:known() and self.teleports:unlocked_count() or nil,
        stride = self.stride,
        work = self.work,
    }
end

function Session:scout_source()
    if not self.settings:get("battle.card") then
        return nil
    end
    return self.settings:get("battle.source")
end

function Session:manual_target()
    if not self.manual or self.manual_revision ~= self.revision then
        local elements = { self.settings:get("battle.manual_first") }
        local second = self.settings:get("battle.manual_second")
        if Elements.is_element(second) and second ~= elements[1] then
            elements[2] = second
        end
        self.manual = { manual = true, elements = elements }
        self.manual_revision = self.revision
    end
    return self.manual
end

function Session:sighted(scout, now)
    if scout and scout.target then
        self.sighting = scout.target
        self.sighted_at = now
    elseif self.sighting and now - self.sighted_at > TARGET_HOLD_SECONDS then
        self.sighting = nil
    end
    return self.sighting
end

function Session:watch_blindness(scout, now)
    if not (scout and scout.blind) then
        self.blind_since = nil
        return
    end
    self.blind_since = self.blind_since or now
    if not self.blind_reported and now - self.blind_since >= BLIND_GRACE_SECONDS then
        self.blind_reported = true
        self:notify("Matchup card cannot find Pals in this game version. See UE4SS.log", BLIND_NOTICE_SECONDS)
    end
end

function Session:advise(scout, now)
    local source = self:scout_source()
    self:watch_blindness(source and scout or nil, now)
    local target
    if source == "manual" then
        self.sighting = nil
        target = self:manual_target()
    elseif source then
        target = self:sighted(scout, now)
    else
        self.sighting = nil
    end
    if not target then
        self.advice, self.advised_target = nil, nil
        return nil
    end
    local party = scout and scout.party or nil
    local stale = self.advised_target ~= target or self.advised_party ~= party or self.advised_revision ~= self.revision
    if stale then
        self.advice = Advice.build(self.chart, self.paldex, party, target)
        self.advised_target, self.advised_party, self.advised_revision = target, party, self.revision
    end
    return self.advice
end

function Session:select_destination(id)
    self.settings:set("pilot.destination", id)
    self:persist()
    local target = self.catalog:find(id)
    if target and self:travelling() and self.sample then
        self:embark(target, self.sample)
    end
end

function Session:toggle_autopilot()
    if self:travelling() then
        self:halt()
        return self:notify("Autopilot off")
    end
    local sample, target = self.sample, self:destination()
    if not sample then
        return self:notify("No player position yet")
    end
    if not target then
        return self:notify("No destination available")
    end
    if self:flying() and sample.mounted == false then
        return self:notify("Mount your flying Pal first")
    end
    self.hunting:stop()
    self:embark(target, sample)
end

function Session:toggle_hunt()
    self.hunting:toggle(self.sample)
    if self.hunting:active() then
        self:halt()
    end
end

function Session:hunt_request()
    return self.hunting:request()
end

function Session:step_height()
    if not self.settings:get("move.step_over") then
        return nil
    end
    return self.settings:get("move.step_height")
end

-- True while the game's work button should be a toggle instead of a hold.
function Session:hands_free()
    return self.settings:get("work.toggle") == true
end

-- "on" or "failed", as reported by the game side, or nil while the option is off.
function Session:observe_work(status)
    self.work = status
end

function Session:watch_stride(stride, now)
    self.stride = stride
    if not (stride and stride.status == "failed") then
        self.stride_failing_since = nil
        return
    end
    self.stride_failing_since = self.stride_failing_since or now
    if not self.stride_reported and now - self.stride_failing_since >= STRIDE_GRACE_SECONDS then
        self.stride_reported = true
        self:notify("Step height cannot be changed in this game version. See UE4SS.log", BLIND_NOTICE_SECONDS)
    end
end

function Session:move_minimap()
    if self:travelling() then
        return self:notify("Stop autopilot before moving the minimap")
    end
    if self.hunting:active() then
        return self:notify("Stop the hunt before moving the minimap")
    end
    self.map_panel:start()
    if self.menu:is_open() then
        self.menu:toggle()
    end
end

function Session:map_target()
    if self.autopilot.active then
        return self.autopilot.target
    end
    return self.catalog:find(self.settings:get("pilot.destination"))
end

function Session:handle(action)
    if self.map_panel:moving() then
        local outcome = self.map_panel:press(action)
        if outcome then
            self:persist()
            self:notify(outcome)
        end
        if action ~= "autopilot" then
            return
        end
    end
    if action == "menu" then
        return self.menu:toggle()
    end
    if action == "autopilot" then
        return self:toggle_autopilot()
    end
    if action == "hunt" then
        return self:toggle_hunt()
    end
    if action == "stop" then
        self:halt()
        self.hunting:stop()
        return self:notify("Everything stopped")
    end
    local operation = MENU_ACTIONS[action]
    if operation and self.menu:is_open() then
        operation(self.menu)
    end
end

function Session:track_speed(sample)
    local previous = self.sample
    if not (previous and sample) then
        return
    end
    local elapsed = sample.now - previous.now
    if elapsed <= 0.0 then
        return
    end
    local current = Geometry.distance(previous.x, previous.y, sample.x, sample.y) / elapsed
    self.speed = self.speed + (current - self.speed) * SPEED_SMOOTHING
end

function Session:travel(sample, command)
    local target = self.autopilot.target
    local goal = self.autopilot.waypoints and self.autopilot.waypoints[self.autopilot.leg] or target
    local wanted = Geometry.yaw_to(sample.x, sample.y, goal.x, goal.y)
    local bearing = Geometry.yaw_to(sample.x, sample.y, target.x, target.y)
    return {
        name = target.name,
        category_label = target.category_label,
        icon = target.icon,
        verified = target.verified,
        distance_m = command.distance / Geometry.WORLD_UNITS_PER_METER,
        eta_s = command.distance / math.max(self.speed, MINIMUM_SPEED),
        cardinal = Geometry.cardinal(bearing),
        relative = Geometry.normalize_angle(wanted - sample.yaw),
        progress = self.autopilot:progress(command.distance),
        flying = self:flying(),
        show_card = self.settings:get("hud.target_card"),
        show_arrow = self.settings:get("hud.arrow"),
    }
end

function Session:breeding_page_open()
    return self.menu:is_open() and self.menu:page().id == "breeding"
end

function Session:breeding_request()
    return self.nursery:request(self:breeding_page_open())
end

function Session:observe_breeding(report)
    self.nursery:observe(report)
end

function Session:breed()
    self.breed_command = self.nursery:start() or self.breed_command
end

function Session:lookout_request()
    return self.alerts:request()
end

function Session:frame(sample, now, scout, network, field, stride, report)
    self.now = now
    self:watch_stride(stride, now)
    self:track_speed(sample)
    self.sample = sample
    if sample and not self.first_seen then
        self.first_seen = now
    end
    self:learn(self:wants_teleports() and network or nil)

    local command
    if self.autopilot.active then
        if not sample then
            self.autopilot:stop("no_player")
            self.trip = nil
        else
            command = self.autopilot:update(sample, {
                flying = self:flying(),
                jump = self.settings:get("pilot.jump"),
                stop_when_stuck = self.settings:get("pilot.stop_when_stuck"),
                cruise_height = self.settings:get("pilot.cruise_height") * Geometry.WORLD_UNITS_PER_METER,
            })
            if command.finished then
                self:conclude(command.finished, sample)
                command = nil
            end
        end
    elseif sample and self.trip and self.trip.view.stage == "at_entry" then
        self:await_teleport(sample)
    end
    local hunt_command, hunt_actions, hunt_card = self.hunting:frame(sample, now, field)

    local coordinates
    if sample and self.settings:get("hud.coordinates") then
        local map_x, map_y = Geometry.world_to_map(sample.x, sample.y)
        coordinates = { x = math.floor(map_x + 0.5), y = math.floor(map_y + 0.5) }
    end

    self.map_panel:follow(sample)
    local matchup = self:advise(scout, now)
    local menu_open = self.menu:is_open()
    self.alerts:frame(report, sample, now, menu_open)
    self.nursery:frame()
    local breed = self.breed_command
    self.breed_command = nil
    return {
        alerts = self.alerts:view(),
        command = command or hunt_command,
        actions = hunt_actions,
        hunt = hunt_card,
        travel = command and self:travel(sample, command) or nil,
        trip = self.trip and self.trip.view or nil,
        matchup = matchup,
        menu = menu_open and self.menu:view() or nil,
        notice = self.notice and now < self.notice.expires and self.notice.text or nil,
        coordinates = coordinates,
        minimap = self.map_panel:view(sample, self:map_entries(), self:map_target()),
        hint = not menu_open and self.settings:get("hud.hint") and self.first_seen ~= nil
            and now - self.first_seen < HINT_SECONDS,
        launcher = not menu_open and self.settings:get("hud.menu_button") and { device = self.device } or nil,
        breed = breed,
    }
end

function Session:menu_open()
    return self.menu:is_open()
end

-- "pad" or "keys": which buttons the menu and the on-screen button show.
function Session:use_device(device)
    self.device = device
    self.menu.device = device
end

return Session
