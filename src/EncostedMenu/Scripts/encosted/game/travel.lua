local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")
local Chores = require("encosted.game.chores")

local Travel = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local call, try = Unreal.call, Unreal.try
local text, number, items, vector = Unreal.text, Unreal.number, Unreal.items, Unreal.vector

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local FAST_TRAVEL_LOCATION, BASE_CAMP_LOCATION = 3, 4
-- Everything used to be read again every 3 seconds, and one read walks every location on
-- the map: about 50 ms with the game stopped, twenty times a minute. Now each part has its
-- own pace. The unlocked statues are one short read of the player's record. The walk over
-- the map locations, which finds the bases, runs as a chore, a few locations a frame. With
-- the menu open the list is on screen, so both are read more often.
local RECORD_INTERVAL, RECORD_EAGER, RECORD_EMPTY = 15.0, 3.0, 3.0
local SURVEY_INTERVAL, SURVEY_EAGER, SURVEY_FIRST = 30.0, 6.0, 3.0
local RULES_INTERVAL, RULES_RETRY = 60.0, 5.0
-- The world settings are read from the objects that hold them. PalUtility:GetOptionWorldSettings
-- returns the whole 534 byte struct by value, which crashes UE4SS (see unreal.lua).
local SETTINGS_HOLDERS = { "PalOptionSubsystem", "PalOptionReplicator" }
local SETTINGS_PROPERTY = "OptionWorldSettings"
local SETTINGS_SEARCH_INTERVAL = 60.0
local CHORE = "map locations"

local state = {}

local function note(key, message)
    Journal.note("travel", key, message)
end

local function named(value)
    local id = text(value)
    if id == nil or id == "" or id == "None" then
        return nil
    end
    return id
end

local function due(last, now, interval)
    return not last or now < last or now - last >= interval
end

-- One protected pass over the list, instead of three protected reads for each statue.
local function quick_states(entries)
    local states, count = {}, 0
    for index = 1, #entries do
        local item = entries[index]
        local id = item.Key:ToString()
        if id ~= "" and id ~= "None" then
            states[id] = item.Value == true
            count = count + 1
        end
    end
    return states, count
end

local function careful_states(entries)
    local states, count = {}, 0
    for _, item in ipairs(items(entries)) do
        local id = named(attempt(function() return item.Key end))
        if id then
            states[id] = attempt(function() return item.Value end) == true
            count = count + 1
        end
    end
    return states, count
end

local function from_record(tool, context)
    local record = call(tool, "GetLocalRecordData", context)
    if not usable(record) then
        return nil
    end
    local flags = attempt(function() return record.FastTravelPointUnlockFlag end)
    local entries = flags and attempt(function() return flags.Items end)
    if entries == nil then
        return nil
    end
    local ok, states, count = pcall(quick_states, entries)
    if ok then
        return states, count
    end
    return careful_states(entries)
end

-- Every location on the map, as the game holds them. Quick: nothing is asked of them yet.
local function raw_locations(tool, context)
    local manager = call(tool, "GetLocationManager", context)
    if not usable(manager) then
        return nil
    end
    local locations = attempt(function() return manager.LocationMapCombined end)
    if locations == nil then
        locations = call(manager, "GetLocationMap")
    end
    if locations == nil then
        return nil
    end
    local found = {}
    local walked = attempt(function()
        locations:ForEach(function(_, value) found[#found + 1] = unwrap(value) end)
        return true
    end)
    if not walked and type(locations) == "table" then
        for _, value in pairs(locations) do
            found[#found + 1] = unwrap(value)
        end
    end
    return found
end

local function shown_statue(location, shown)
    local object = location.object
    local id = usable(object) and named(attempt(function() return object.FastTravelPointID end))
    if id then
        shown.states[id] = call(object, "ShouldDisplay") == true
        shown.count = shown.count + 1
    end
end

local function base_name(manager, position)
    if not manager then
        return nil
    end
    local model = call(manager, "GetNearestBaseCamp", { X = position.x, Y = position.y, Z = position.z })
    return usable(model) and Unreal.base_name(call(model, "GetBaseCampName")) or nil
end

local function bases_on_map(locations, tool, context, manager)
    local player = call(tool, "GetLocalPlayerUID", context)
    local bases = {}
    for _, location in ipairs(locations) do
        if location.kind == BASE_CAMP_LOCATION and usable(location.object) then
            local object = location.object
            local foreign = player ~= nil and call(object, "IsSameGuildWithPlayer", player) == false
            local closed = call(object, "IsEnableFastTravel") == false
            local position = vector(call(object, "GetLocation"))
            if position and not foreign and not closed then
                position.name = base_name(manager, position)
                bases[#bases + 1] = position
            end
        end
    end
    return bases
end

local function bases_from_models(manager)
    local ids = {}
    if not try(manager, "GetBaseCampIds", ids) then
        return nil
    end
    local bases = {}
    for _, id in ipairs(items(ids)) do
        local out = {}
        call(manager, "TryGetModel", id, out)
        local model = unwrap(out.OutModel)
        if usable(model) then
            local transform = call(model, "GetTransform")
            local position = transform and vector(attempt(function() return transform.Translation end))
            if position then
                position.name = Unreal.base_name(call(model, "GetBaseCampName"))
                bases[#bases + 1] = position
            end
        end
    end
    return bases
end

local function read_bases(locations, tool, context)
    local manager = call(tool, "GetBaseCampManager", context)
    manager = usable(manager) and manager or nil
    local bases = locations and bases_on_map(locations, tool, context, manager) or nil
    if (not bases or #bases == 0) and manager then
        bases = bases_from_models(manager) or bases
    end
    if not bases then
        note("bases", "bases not readable")
        return nil
    end
    table.sort(bases, function(a, b)
        if a.x == b.x then
            return a.y < b.y
        end
        return a.x < b.x
    end)
    note("bases", "bases readable")
    return bases
end

-- A holder is only looked for when the ones before it gave nothing: each search for a class
-- that is not there walks every object in the game.
local function read_rules(now)
    for _, class in ipairs(SETTINGS_HOLDERS) do
        local holder = Unreal.first_of(class, now, SETTINGS_SEARCH_INTERVAL)
        local settings = holder and attempt(function() return holder[SETTINGS_PROPERTY] end)
        local enabled = settings and attempt(function() return settings.bEnableFastTravel end)
        if type(enabled) == "boolean" then
            note("rules", "world fast travel settings readable")
            return {
                enabled = enabled,
                only_bases = attempt(function() return settings.bEnableFastTravelOnlyBaseCamp end) == true,
            }
        end
    end
    note("rules", "world fast travel settings not readable, assuming fast travel is on")
    return nil
end

local function unlocked_states()
    local record, shown = state.record, state.shown
    if record and record.count > 0 then
        note("list", "fast travel list readable")
        return record.states
    end
    if shown and shown.count > 0 then
        note("list", "fast travel list read from the map locations")
        return shown.states
    end
    if record or shown then
        note("list", "fast travel list readable, nothing unlocked yet")
        return record and record.states or shown.states
    end
    note("list", "fast travel list not readable")
    return nil
end

local function signature(info)
    local parts = {}
    for id, unlocked in pairs(info.states or {}) do
        parts[#parts + 1] = id:lower() .. "=" .. tostring(unlocked)
    end
    table.sort(parts)
    parts[#parts + 1] = info.states and "known" or "unknown"
    for _, base in ipairs(info.bases or {}) do
        parts[#parts + 1] = string.format("%s@%d,%d", tostring(base.name), base.x // 1, base.y // 1)
    end
    parts[#parts + 1] = info.rules and (tostring(info.rules.enabled) .. tostring(info.rules.only_bases)) or "norules"
    return table.concat(parts, ";")
end

local function publish()
    state.dirty = false
    local info = {}
    if state.tool_found ~= false then
        info = { states = unlocked_states(), bases = state.bases, rules = state.rules }
    end
    local mark = signature(info)
    if not state.info or mark ~= state.mark then
        state.info, state.mark = info, mark
    end
end

local function read_record(context)
    local tool = Unreal.default_object(UTILITY_PATH)
    state.tool_found = tool ~= nil
    if not tool then
        note("list", "fast travel list not readable, game utility not found")
        state.record = nil
        return
    end
    local states, count = from_record(tool, context)
    state.record = states and { states = states, count = count } or nil
end

local function address(object)
    return attempt(function() return object:GetAddress() end)
end

-- The base locations among the ones the game lists right now. The kinds were asked over the
-- last second or so, and a base can be taken apart in that time, so the bases are only read
-- from locations that are still in the game's list at this moment.
local function current_bases(tool, context, list)
    local kinds = {}
    for _, entry in ipairs(list) do
        if entry.kind == BASE_CAMP_LOCATION and entry.key then
            kinds[entry.key] = true
        end
    end
    local current = {}
    if next(kinds) then
        for _, location in ipairs(raw_locations(tool, context) or {}) do
            local key = usable(location) and address(location)
            if key and kinds[key] then
                current[#current + 1] = { object = location, kind = BASE_CAMP_LOCATION }
            end
        end
    end
    return current
end

-- The chore: walks the map locations for the bases and, while the player's record names no
-- unlocked statue, for the statues the map shows. Asking each location for its kind is what
-- takes long, so each step asks one. The last step reads the bases in one go.
local function survey(context, owner)
    local tool, found, list, shown
    local started, index = false, 0
    return function()
        if not started then
            started = true
            tool = Unreal.default_object(UTILITY_PATH)
            if not tool then
                return true
            end
            found = raw_locations(tool, context)
            if found then
                list = {}
                if not (owner.record and owner.record.count > 0) then
                    shown = { states = {}, count = 0 }
                end
            end
            return false
        end
        index = index + 1
        local location = nil
        if found and index <= #found then
            location = found[index]
        end
        if location ~= nil then
            if usable(location) then
                local entry = { object = location, kind = number(call(location, "GetType")) }
                list[#list + 1] = entry
                if entry.kind == BASE_CAMP_LOCATION then
                    entry.key = address(location)
                elseif shown and entry.kind == FAST_TRAVEL_LOCATION then
                    shown_statue(entry, shown)
                end
            end
            return false
        end
        if owner == state and usable(context) then
            state.shown = shown
            state.bases = read_bases(list and current_bases(tool, context, list), tool, context)
            state.surveyed = true
            state.dirty = true
        end
        return true
    end
end

local function read_parts(controller, now, eager)
    if state.controller ~= controller then
        state = { controller = controller, info = state.info, mark = state.mark }
    end
    if due(state.rules_at, now, state.rules and RULES_INTERVAL or RULES_RETRY) then
        state.rules_at = now
        state.rules = read_rules(now)
        state.dirty = true
    end
    local filled = state.record and state.record.count > 0
    if due(state.record_at, now, not filled and RECORD_EMPTY or eager and RECORD_EAGER or RECORD_INTERVAL) then
        state.record_at = now
        read_record(controller)
        state.dirty = true
    end
    local pace = not state.surveyed and SURVEY_FIRST or eager and SURVEY_EAGER or SURVEY_INTERVAL
    if not Chores.busy(CHORE) and due(state.survey_at, now, pace) then
        state.survey_at = now
        Chores.start(CHORE, survey(controller, state))
    end
    if state.dirty or not state.info then
        publish()
    end
end

-- wanted: fast travel is on in the mod. eager: the menu is open, so the list is on screen.
function Travel.sample(now, wanted, eager)
    if not wanted then
        return nil
    end
    local controller = Unreal.controller()
    if not controller then
        return state.info
    end
    local ok, problem = pcall(read_parts, controller, now, eager == true)
    if not ok then
        note("error", "fast travel read failed: " .. tostring(problem))
        if not state.info then
            state.info, state.mark = {}, signature({})
        end
    end
    return state.info
end

return Travel
