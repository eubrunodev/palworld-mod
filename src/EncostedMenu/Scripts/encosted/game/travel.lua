local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Travel = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local text, number, items, vector = Unreal.text, Unreal.number, Unreal.items, Unreal.vector

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local FAST_TRAVEL_LOCATION, BASE_CAMP_LOCATION = 3, 4
local INTERVAL = 3.0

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

local function from_record(tool, context)
    local record = attempt(function() return tool:GetLocalRecordData(context) end)
    if not usable(record) then
        return nil
    end
    local flags = attempt(function() return record.FastTravelPointUnlockFlag end)
    local entries = flags and attempt(function() return flags.Items end)
    if entries == nil then
        return nil
    end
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

local function map_locations(tool, context)
    local manager = attempt(function() return tool:GetLocationManager(context) end)
    if not usable(manager) then
        return nil
    end
    local locations = attempt(function() return manager.LocationMapCombined end)
    if locations == nil then
        locations = attempt(function() return manager:GetLocationMap() end)
    end
    if locations == nil then
        return nil
    end
    local list = {}
    local function keep(value)
        local location = unwrap(value)
        if usable(location) then
            list[#list + 1] = { object = location, kind = number(attempt(function() return location:GetType() end)) }
        end
    end
    local walked = attempt(function()
        locations:ForEach(function(_, value) keep(value) end)
        return true
    end)
    if not walked and type(locations) == "table" then
        for _, value in pairs(locations) do
            keep(value)
        end
    end
    return list
end

local function statues_shown(locations)
    local states, count = {}, 0
    for _, location in ipairs(locations) do
        if location.kind == FAST_TRAVEL_LOCATION then
            local id = named(attempt(function() return location.object.FastTravelPointID end))
            if id then
                states[id] = attempt(function() return location.object:ShouldDisplay() end) == true
                count = count + 1
            end
        end
    end
    return states, count
end

local function base_name(manager, position)
    if not manager then
        return nil
    end
    local model = attempt(function()
        return manager:GetNearestBaseCamp({ X = position.x, Y = position.y, Z = position.z })
    end)
    return usable(model) and named(attempt(function() return model:GetBaseCampName() end)) or nil
end

local function bases_on_map(locations, tool, context, manager)
    local player = attempt(function() return tool:GetLocalPlayerUID(context) end)
    local bases = {}
    for _, location in ipairs(locations) do
        if location.kind == BASE_CAMP_LOCATION then
            local object = location.object
            local foreign = player ~= nil and attempt(function() return object:IsSameGuildWithPlayer(player) end) == false
            local closed = attempt(function() return object:IsEnableFastTravel() end) == false
            local position = vector(attempt(function() return object:GetLocation() end))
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
    if not attempt(function()
        manager:GetBaseCampIds(ids)
        return true
    end) then
        return nil
    end
    local bases = {}
    for _, id in ipairs(items(ids)) do
        local out = {}
        attempt(function() manager:TryGetModel(id, out) end)
        local model = unwrap(out.OutModel)
        if usable(model) then
            local transform = attempt(function() return model:GetTransform() end)
            local position = transform and vector(attempt(function() return transform.Translation end))
            if position then
                position.name = named(attempt(function() return model:GetBaseCampName() end))
                bases[#bases + 1] = position
            end
        end
    end
    return bases
end

local function read_bases(locations, tool, context)
    local manager = attempt(function() return tool:GetBaseCampManager(context) end)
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

local function read_rules(tool, context)
    local settings = attempt(function() return tool:GetOptionWorldSettings(context) end)
    local enabled = settings and attempt(function() return settings.bEnableFastTravel end)
    if type(enabled) ~= "boolean" then
        return nil
    end
    return {
        enabled = enabled,
        only_bases = attempt(function() return settings.bEnableFastTravelOnlyBaseCamp end) == true,
    }
end

local function read_states(locations, tool, context)
    local states, count = from_record(tool, context)
    if states and count > 0 then
        note("list", "fast travel list readable")
        return states
    end
    local shown, shown_count
    if locations then
        shown, shown_count = statues_shown(locations)
    end
    if shown and shown_count > 0 then
        note("list", "fast travel list read from the map locations")
        return shown
    end
    if states or shown then
        note("list", "fast travel list readable, nothing unlocked yet")
        return states or shown
    end
    note("list", "fast travel list not readable")
    return nil
end

local function read(context)
    local tool = Unreal.default_object(UTILITY_PATH)
    if not tool then
        note("list", "fast travel list not readable, game utility not found")
        return {}
    end
    local locations = map_locations(tool, context)
    return {
        states = read_states(locations, tool, context),
        bases = read_bases(locations, tool, context),
        rules = read_rules(tool, context),
    }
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

function Travel.sample(now, wanted)
    if not wanted then
        return nil
    end
    if state.info and now >= state.at and now - state.at < INTERVAL then
        return state.info
    end
    local controller = Unreal.controller()
    if not controller then
        return state.info
    end
    state.at = now
    local ok, info = pcall(read, controller)
    if not ok then
        note("error", "fast travel read failed: " .. tostring(info))
        info = {}
    end
    local mark = signature(info)
    if not state.info or mark ~= state.mark then
        state.info, state.mark = info, mark
    end
    return state.info
end

return Travel
