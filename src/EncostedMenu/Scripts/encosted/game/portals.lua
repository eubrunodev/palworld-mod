local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Portals = {}
Portals.__index = Portals

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local call, try = Unreal.call, Unreal.try
local text, number, vector, default_object = Unreal.text, Unreal.number, Unreal.vector, Unreal.default_object

local SUBSYSTEM_CLASS = "PalDungeonWorldSubsystem"
local MODEL_PATH = "/Script/Pal.Default__PalDungeonInstanceModel"
local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local READ_INTERVAL = 5.0
local STATIC_REFRESH = 60.0
local SEARCH_INTERVAL = 10.0
local PIN_RETRY = 10.0
local BOSS_DEAD = 1
local PIN_ICON = 0
local SAME_PIN = 150.0
local GUID_FIELDS = { "A", "B", "C", "D" }

local function note(key, message)
    Journal.note("dungeons", key, message)
end

local function due(last, now, interval)
    return not last or now < last or now - last >= interval
end

local function guid(value)
    local id = unwrap(value)
    if id == nil then
        return nil
    end
    local parts, blank = {}, true
    for _, field in ipairs(GUID_FIELDS) do
        local part = number(attempt(function() return id[field] end))
        if not part then
            return nil
        end
        part = math.floor(part) & 0xffffffff
        blank = blank and part == 0
        parts[#parts + 1] = string.format("%08x", part)
    end
    if blank then
        return nil
    end
    return table.concat(parts)
end

local function placed(position)
    if not position or (position.x == 0.0 and position.y == 0.0 and position.z == 0.0) then
        return nil
    end
    return position
end

local function walk(map, visit)
    if map == nil then
        return false
    end
    return attempt(function()
        map:ForEach(function(key, value)
            pcall(visit, key, unwrap(value))
        end)
        return true
    end) == true
end

local function translation(transform)
    return transform and placed(vector(attempt(function() return transform.Translation end))) or nil
end

local function marker_positions(subsystem)
    local positions = {}
    walk(attempt(function() return subsystem.MarkerPointDataMap end), function(key, data)
        local id = guid(key) or guid(attempt(function() return data.MarkerPointId end))
        local position = translation(attempt(function() return data.Transform end))
        if id and position then
            positions[id] = position
        end
    end)
    return positions
end

local function entrance_of(model, markers)
    local position = placed(vector(attempt(function() return model.RepFieldWarpPointLocation end)))
    if position then
        return position
    end
    position = translation(attempt(function() return model.FieldWarpPointTransform end))
    if position then
        return position
    end
    local marker = guid(attempt(function() return model.MarkerPointId end))
    return marker and markers()[marker] or nil
end

local function remaining(model, context)
    local tool = default_object(MODEL_PATH)
    if not tool then
        return nil
    end
    local at = call(model, "GetDisappearTimeAt")
    if at == nil then
        at = attempt(function() return model.DisappearTimeAt end)
    end
    local seconds = at ~= nil and number(call(tool, "CalcDisappearRemainSeconds", context, at))
    if not seconds or seconds <= 0.0 then
        return nil
    end
    return seconds
end

local function boss_state(model)
    local boss = number(call(model, "GetBossState"))
    if not boss then
        boss = number(attempt(function() return model.BossState end))
    end
    return boss
end

local function read_model(model, key, markers, context, now)
    if not usable(model) then
        return nil
    end
    local position = entrance_of(model, markers)
    if not position then
        return false
    end
    local level = number(call(model, "GetLevel"))
    if not level then
        level = number(attempt(function() return model.Level end))
    end
    local boss = boss_state(model)
    local name = text(call(model, "GetDungeonNameText"))
    local class = text(attempt(function() return model:GetFullName() end)) or ""
    local seconds = remaining(model, context)
    return {
        id = guid(attempt(function() return model.DungeonInstanceId end)) or guid(key),
        name = name ~= "" and name or nil,
        level = level and level > 0 and level or nil,
        defeated = boss == BOSS_DEAD,
        fixed = class:find("FixedDungeon", 1, true) ~= nil,
        closes_at = seconds and now + seconds or nil,
        x = position.x,
        y = position.y,
        z = position.z,
    }
end

-- There can be over a hundred open dungeons and a full read costs about ten game calls each,
-- which made the game stutter every READ_INTERVAL. What does not change while a dungeon is open
-- (entrance, name, level, closing time) is kept for STATIC_REFRESH seconds; only the boss state
-- is read again in between.
local function refreshed(known, model)
    local defeated = boss_state(model) == BOSS_DEAD
    if defeated == known.info.defeated then
        return known.info
    end
    local copy = {}
    for field, value in pairs(known.info) do
        copy[field] = value
    end
    copy.defeated = defeated
    known.info = copy
    return copy
end

local function player_level(controller)
    local pawn = Unreal.pawn_of(controller)
    local component = pawn and attempt(function() return pawn.CharacterParameterComponent end)
    if not usable(component) then
        return nil
    end
    local parameter = call(component, "GetIndividualParameter")
    local level = usable(parameter) and number(call(parameter, "GetLevel")) or nil
    if not level then
        level = number(call(component, "GetLevel"))
    end
    return level and level > 0 and level or nil
end

local function signature(info)
    local parts = { tostring(info.level), info.open and "open" or "unknown" }
    for _, found in ipairs(info.open or {}) do
        parts[#parts + 1] = string.format(
            "%s@%d,%d:%s:%s:%s:%s", tostring(found.id), found.x // 1, found.y // 1, tostring(found.level),
            tostring(found.defeated), tostring(found.name), found.closes_at and "t" or "-"
        )
    end
    return table.concat(parts, ";")
end

function Portals.new(storage)
    return setmetatable({ storage = storage }, Portals)
end

function Portals:subsystem(now)
    if usable(self.found) then
        return self.found
    end
    self.found = nil
    if not due(self.searched_at, now, SEARCH_INTERVAL) then
        return nil
    end
    self.searched_at = now
    local found = attempt(function() return FindFirstOf(SUBSYSTEM_CLASS) end)
    if usable(found) then
        self.found = found
    end
    return self.found
end

function Portals:read(controller, now)
    local level = player_level(controller)
    note("level", level and "player level readable" or "player level not readable")
    local subsystem = self:subsystem(now)
    if not subsystem then
        note("list", "dungeon list not readable, dungeon subsystem not found")
        return { level = level }
    end
    local markers
    local function lookup()
        markers = markers or marker_positions(subsystem)
        return markers
    end
    local open, hidden = {}, 0
    local known, seen = self.known or {}, {}
    local walked = walk(attempt(function() return subsystem.InstanceModelMap end), function(key, model)
        local place = usable(model) and attempt(function() return model:GetAddress() end)
        local cached = place and known[place]
        local found
        if cached and now >= cached.read_at and now - cached.read_at < STATIC_REFRESH then
            found = refreshed(cached, model)
        else
            found = read_model(model, key, lookup, controller, now)
            if found and place then
                known[place] = { info = found, read_at = now }
            end
        end
        if place then
            seen[place] = true
        end
        if found then
            open[#open + 1] = found
        elseif found == false then
            hidden = hidden + 1
        end
    end)
    if not walked then
        note("list", "dungeon list not readable")
        return { level = level }
    end
    for place in pairs(known) do
        if not seen[place] then
            known[place] = nil
        end
    end
    self.known = known
    table.sort(open, function(a, b)
        if a.x == b.x then
            return a.y < b.y
        end
        return a.x < b.x
    end)
    note("list", "dungeon list readable")
    note("hidden", hidden > 0 and (hidden .. " open dungeons without a readable entrance position") or "every open dungeon has an entrance position")
    return { open = open, level = level }
end

function Portals:sample(now, wanted)
    if not wanted then
        return nil
    end
    if self.info and not due(self.at, now, READ_INTERVAL) then
        return self.info
    end
    local controller = Unreal.controller()
    if not controller then
        return self.info
    end
    self.at = now
    local ok, info = pcall(self.read, self, controller, now)
    if not ok then
        note("error", "dungeon read failed: " .. tostring(info))
        info = {}
    end
    local mark = signature(info)
    if not self.info or mark ~= self.mark then
        self.info, self.mark = info, mark
    end
    return self.info
end

local function pin_line(position)
    return string.format("%d:%d:%d", position.x // 1, position.y // 1, position.z // 1)
end

local function near(list, position)
    for index, other in ipairs(list) do
        local dx, dy = other.x - position.x, other.y - position.y
        if dx * dx + dy * dy <= SAME_PIN * SAME_PIN then
            return index
        end
    end
    return nil
end

function Portals:remembered()
    if self.pinned then
        return self.pinned
    end
    self.pinned = {}
    local saved = self.storage and self.storage:read() or ""
    for line in saved:gmatch("[^\r\n]+") do
        local x, y, z = line:match("^(%-?%d+):(%-?%d+):(%-?%d+)$")
        if x then
            self.pinned[#self.pinned + 1] = { x = tonumber(x), y = tonumber(y), z = tonumber(z) }
        end
    end
    return self.pinned
end

function Portals:remember(list)
    self.pinned = list
    if not self.storage then
        return
    end
    local lines = {}
    for _, position in ipairs(list) do
        lines[#lines + 1] = pin_line(position)
    end
    self.storage:write(#lines > 0 and (table.concat(lines, "\n") .. "\n") or "")
end

local function location_manager(controller)
    local tool = default_object(UTILITY_PATH)
    local manager = tool and call(tool, "GetLocationManager", controller)
    return usable(manager) and manager or nil
end

local function custom_markers(manager)
    local list = {}
    local function keep(key, data)
        local position = vector(attempt(function() return data.IconLocation end))
        if position then
            position.key = unwrap(key)
            list[#list + 1] = position
        end
    end
    if walk(attempt(function() return manager.CustomMarkers end), keep) then
        return list
    end
    if walk(call(manager, "GetCustomMarkers"), keep) then
        return list
    end
    return nil
end

function Portals:sync(manager, wanted)
    local existing = custom_markers(manager)
    local remembered = self:remembered()
    local kept, complete = {}, true
    for _, position in ipairs(remembered) do
        if not near(wanted, position) then
            local index = existing and near(existing, position)
            if index then
                local removed = try(manager, "RemoveLocalCustomMarker", existing[index].key)
                if removed then
                    table.remove(existing, index)
                else
                    kept[#kept + 1] = position
                    complete = false
                end
            elseif not existing then
                kept[#kept + 1] = position
                complete = false
            end
        end
    end
    local added = 0
    for _, position in ipairs(wanted) do
        local present = existing and near(existing, position) or (not existing and near(remembered, position))
        if present then
            kept[#kept + 1] = position
        elseif try(manager, "AddLocalCustomMarker", { X = position.x, Y = position.y, Z = position.z }, PIN_ICON) then
            kept[#kept + 1] = position
            added = added + 1
        else
            complete = false
        end
    end
    self:remember(kept)
    if not existing then
        note("pins", "map pins added, but the game's pin list is not readable, so old pins cannot be removed")
    elseif complete then
        note("pins", "map pins in sync")
    else
        note("pins", "some map pins could not be added or removed")
    end
    return complete, added
end

function Portals:pin(now, wanted)
    if wanted == nil or (wanted == self.pin_wanted and self.pin_done) then
        return
    end
    if wanted ~= self.pin_wanted then
        self.pin_wanted, self.pin_done, self.pin_tried_at = wanted, false, nil
    end
    if #wanted == 0 and #self:remembered() == 0 then
        self.pin_done = true
        return
    end
    if not due(self.pin_tried_at, now, PIN_RETRY) then
        return
    end
    self.pin_tried_at = now
    local controller = Unreal.controller()
    local manager = controller and location_manager(controller)
    if not manager then
        note("pins", "map pins not available, location manager not found")
        return
    end
    local ok, complete = pcall(self.sync, self, manager, wanted)
    if not ok then
        note("pins", "map pins failed: " .. tostring(complete))
        return
    end
    self.pin_done = complete == true
end

return Portals
