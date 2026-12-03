local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")
local Pals = require("encosted.game.pals")
local Rarity = require("encosted.domain.rarity")

local Lookout = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local call, try = Unreal.call, Unreal.try
local text, number, items, vector, default_object = Unreal.text, Unreal.number, Unreal.items, Unreal.vector, Unreal.default_object

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local CLASS_FOLDER = "/Script/Pal."
local RARE_INTERVAL = 2.0
local CAMP_INTERVAL = 2.0
local SURVEYS_PER_CENSUS = 2
local EGG_INTERVAL = 10.0
local EGG_WATCH_RETRY = 30.0
local EGG_SEARCH_INTERVAL = 60.0
local EGG_DOUBT_INTERVAL = 600.0
local INVADER_ENEMY = 1
local EGG_CLASSES = {
    "PalMapObjectHatchingEggModel",
    "PalMapObjectMultiHatchingEggModel",
    "PalMapObjectMultiHatchingEggWithBreedModel",
}

local function blank()
    return { verdicts = {}, models = {}, workers = {}, turn = 0, surveys = 0 }
end

local state = blank()
local report = {}

local function note(key, message)
    Journal.note("alerts", key, message)
end

local function due(last, now, interval)
    return not last or now < last or now - last >= interval
end

local function utility()
    return default_object(UTILITY_PATH)
end

local function address(object)
    return attempt(function() return object:GetAddress() end)
end

local function named(value)
    local found = text(value)
    if found == nil or found == "" or found == "None" then
        return nil
    end
    return found
end

local function count(array)
    if array == nil then
        return nil
    end
    return attempt(function() return #array end)
end

local function location_of(actor)
    return vector(call(actor, "K2_GetActorLocation"))
end

-- Only for a base model the game listed in this same frame. Never for a model kept from an
-- earlier frame: see read_incubator.
local function position_of(model)
    local transform = call(model, "GetTransform")
    return transform and vector(attempt(function() return transform.Translation end)) or nil
end

local function distance_between(a, b)
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function wild_parameter(actor, tool)
    if not Pals.is_monster(actor) then
        return false
    end
    local component = Pals.component_of(actor)
    if not component then
        return nil
    end
    if call(component, "IsPlayersOtomo") == true then
        return false
    end
    if tool and call(tool, "IsBaseCampPal", actor) == true then
        return false
    end
    if call(component, "IsDead") == true then
        return false
    end
    local parameter = call(component, "GetIndividualParameter")
    if not usable(parameter) then
        parameter = attempt(function() return component.IndividualParameter end)
    end
    return usable(parameter) and parameter or nil
end

local function judge(actor, tool)
    local parameter = wild_parameter(actor, tool)
    if not parameter then
        return parameter
    end
    local save = attempt(function() return parameter.SaveParameter end)
    local id = save and named(attempt(function() return save.CharacterID end))
    if not id then
        return nil
    end
    local lucky = call(parameter, "IsRarePal") == true
        or attempt(function() return save.IsRarePal end) == true
    if not Rarity.of(id, lucky) then
        return false
    end
    local level = number(call(parameter, "GetLevel"))
        or number(attempt(function() return save.Level end))
    return { id = id, lucky = lucky, level = level }
end

-- The characters around come from the roster the battle card and auto hunt also use, with
-- where each stood when it was listed. So this asks the game nothing about the ones out of
-- range, and judges each Pal in range only once.
local function scan_rare(controller, pawn, tool, reach, now)
    local origin = location_of(pawn)
    if not origin then
        return nil
    end
    local around = Pals.roster(controller, now)
    if not around then
        return nil, true
    end
    if not around.readable then
        note("rare", "wild Pals not readable")
        return false
    end
    note("rare", "wild Pals readable")
    local found, seen = {}, {}
    for _, listed in ipairs(around.list) do
        local actor = listed.actor
        local key = distance_between(origin, listed) <= reach and usable(actor) and address(actor)
        if key then
            seen[key] = true
            local verdict = state.verdicts[key]
            if verdict == nil then
                verdict = Pals.still_character(actor) and judge(actor, tool)
                state.verdicts[key] = verdict
            end
            if verdict then
                found[#found + 1] = {
                    key = key,
                    id = verdict.id,
                    lucky = verdict.lucky,
                    level = verdict.level,
                    x = listed.x,
                    y = listed.y,
                    z = listed.z,
                }
            end
        end
    end
    for key in pairs(state.verdicts) do
        if not seen[key] then
            state.verdicts[key] = nil
        end
    end
    return found
end

local function camp_models(tool, controller)
    local manager = tool and call(tool, "GetBaseCampManager", controller)
    if not usable(manager) then
        return nil
    end
    local ids = {}
    if not try(manager, "GetBaseCampIds", ids) then
        return nil
    end
    local models = {}
    for _, id in ipairs(items(ids)) do
        local out = {}
        call(manager, "TryGetModel", id, out)
        local model = unwrap(out.OutModel)
        if usable(model) then
            models[#models + 1] = model
        end
    end
    return models
end

local function raids(tool, controller)
    local manager = tool and call(tool, "GetInvaderManager", controller)
    if not usable(manager) then
        note("raids", "raids not readable, only enemies inside the base are seen")
        return {}
    end
    local found = {}
    local function keep(value)
        local incident = unwrap(value)
        if not usable(incident) then
            return
        end
        if number(attempt(function() return incident.InvaderType end)) ~= INVADER_ENEMY then
            return
        end
        local camp = call(incident, "GetTargetCampModel")
        local key = usable(camp) and address(camp)
        if key then
            found[key] = attempt(function() return incident.bIsArrived end) == true and "arrived" or "coming"
        end
    end
    local incidents = attempt(function() return manager.Incidents end)
    if incidents == nil or not attempt(function()
        incidents:ForEach(function(_, value) keep(value) end)
        return true
    end) then
        note("raids", "raids not readable, only enemies inside the base are seen")
        return {}
    end
    note("raids", "raids readable")
    return found
end

local function enemies_at(model)
    local observer = call(model, "GetEnemyObserver")
    if not usable(observer) then
        observer = attempt(function() return model.EnemyObserver end)
    end
    if not usable(observer) then
        return nil, nil
    end
    local battle = call(observer, "IsBattleMode") == true
    return count(attempt(function() return observer.EnemyList end)), battle
end

local function read_worker(parameter)
    local save = attempt(function() return parameter.SaveParameter end)
    local id = save and named(attempt(function() return save.CharacterID end))
    if not id then
        return nil
    end
    local sanity
    local value = number(call(parameter, "GetSanityValue"))
    local most = number(call(parameter, "GetMaxSanityValue"))
    if value and most and most > 0 then
        sanity = value / most
    else
        sanity = number(call(parameter, "GetSanityRate"))
        if sanity and sanity > 1.5 then
            sanity = sanity / 100.0
        end
    end
    return {
        key = address(parameter),
        id = id,
        nickname = named(attempt(function() return save.NickName end)),
        sick = number(call(parameter, "GetWorkerSick")) or 0,
        hunger = number(call(parameter, "GetHungerType")) or 0,
        health = number(call(parameter, "GetPhysicalHealth")) or 0,
        sanity = sanity,
        fainted = call(parameter, "IsDead") == true,
    }
end

local function worker_slots(director)
    local slots = {}
    if try(director, "GetCharacterHandleSlots", slots) then
        return slots
    end
    local container = attempt(function() return director.CharacterContainer end)
    return usable(container) and call(container, "GetSlots") or nil
end

local function workers_of(model)
    local director = attempt(function() return model.WorkerDirector end)
    local slots = usable(director) and worker_slots(director)
    if slots == nil or slots == false then
        return nil
    end
    local list = {}
    for _, slot in ipairs(items(slots)) do
        local handle = usable(slot) and call(slot, "GetHandle")
        local parameter = usable(handle) and call(handle, "TryGetIndividualParameter")
        local worker = usable(parameter) and read_worker(parameter)
        if worker then
            list[#list + 1] = worker
        end
    end
    return list
end

local function survey_camps(tool, controller)
    local models = camp_models(tool, controller)
    if not models then
        note("camps", "bases not readable")
        state.models = {}
        return false
    end
    note("camps", "bases readable")
    local attacks = raids(tool, controller)
    local camps = {}
    for _, model in ipairs(models) do
        local key = address(model)
        local position = position_of(model)
        if key and position then
            local enemies, battle = enemies_at(model)
            camps[#camps + 1] = {
                key = key,
                model = model,
                name = Unreal.base_name(call(model, "GetBaseCampName")),
                x = position.x,
                y = position.y,
                z = position.z,
                enemies = enemies,
                battle = battle,
                raid = attacks[key],
            }
        end
    end
    table.sort(camps, function(a, b)
        if a.x == b.x then
            return a.y < b.y
        end
        return a.x < b.x
    end)
    state.models = camps
    return true
end

-- Reads the workers of one base, in turn. It runs right after survey_camps, in the same
-- frame, so the base model is the one the game listed just now and not one kept from before:
-- a base can be taken apart at any moment, and calling into a model that is gone can close
-- the game.
local function census_next_camp()
    local camps = state.models
    if #camps == 0 then
        return
    end
    state.turn = state.turn % #camps + 1
    local camp = camps[state.turn]
    if not usable(camp.model) then
        return
    end
    local workers = workers_of(camp.model)
    note("workers", workers and "workers readable" or "workers not readable")
    state.workers[camp.key] = workers or false
end

local function camp_report(wants_workers)
    local list = {}
    for _, camp in ipairs(state.models) do
        local workers = nil
        if wants_workers then
            workers = state.workers[camp.key]
        end
        list[#list + 1] = {
            key = camp.key,
            name = camp.name,
            x = camp.x,
            y = camp.y,
            z = camp.z,
            enemies = camp.enemies,
            battle = camp.battle,
            raid = camp.raid,
            workers = workers,
        }
    end
    return list
end

local function hatched(record)
    local save = attempt(function() return record.HatchedCharacterSaveParameter end)
    return save and named(attempt(function() return save.CharacterID end)) or nil
end

local function ready_slots(model)
    local ready = {}
    local single = hatched(model)
    if single then
        ready[1] = single
    end
    local slots = attempt(function() return model.RepInfoArray.Items end)
    for _, slot in ipairs(items(slots)) do
        local id = hatched(slot)
        if id then
            ready[#ready + 1] = id
        end
    end
    return ready
end

-- Only properties are read from an incubator, never its functions. The list of incubators is
-- up to a minute old, and one taken apart in that time is still a valid object for a while:
-- GetTransform on it stops the whole game with "MapObjectModel is unregistered or destroyed"
-- (LowLevelFatalError, 2026-12-01, when a base was dismantled). That is why the notice no
-- longer says which base the incubator belongs to.
local function read_incubator(model, key)
    return { key = key, ready = ready_slots(model) }
end

-- Incubators are learned as the game creates them (NotifyOnNewObject), from the moment the mod
-- loads, so no search is needed. Searching by class walks every object in the game, about
-- 50 ms with the game stopped, and it used to run every 20 seconds.
--
-- A search still runs in two cases. Once per class when a world loads, if the game has not
-- announced any incubator yet. And later only while the announcements look broken: every
-- EGG_SEARCH_INTERVAL when a search found incubators the game never announced, or every
-- EGG_DOUBT_INTERVAL while neither has found any.
local watch = { tracked = {}, announced = 0, registered = {} }

-- Called by the game while it creates the object, so it only keeps the handle.
local function track(model, announced)
    if model == nil then
        return
    end
    watch.tracked[#watch.tracked + 1] = { model = model }
    if announced then
        watch.announced = watch.announced + 1
    end
end

local function announce(created)
    track(created, true)
    return false
end

local function watch_classes(now)
    if watch.complete or not due(watch.tried_at, now, EGG_WATCH_RETRY) then
        return
    end
    watch.tried_at = now
    local missing = false
    for _, class in ipairs(EGG_CLASSES) do
        if not watch.registered[class] then
            local ok = pcall(NotifyOnNewObject, CLASS_FOLDER .. class, announce)
            watch.registered[class] = ok
            missing = missing or not ok
        end
    end
    watch.complete = not missing
    note("egg_watch", missing and "new incubators cannot be watched, searching for them instead"
        or "new incubators are announced by the game")
end

local function search_class(class)
    local ok, listed = pcall(FindAllOf, class)
    if not ok then
        return
    end
    watch.searchable = true
    for _, model in ipairs(type(listed) == "table" and listed or {}) do
        track(model, false)
    end
end

local function search_eggs(now)
    if not state.eggs_searched then
        state.eggs_searched = true
        if watch.announced == 0 then
            watch.searched_at, watch.turn = now, 0
            for _, class in ipairs(EGG_CLASSES) do
                search_class(class)
            end
        end
        return
    end
    if watch.announced > 0 then
        return
    end
    local unannounced = #watch.tracked > 0
    if not due(watch.searched_at, now, unannounced and EGG_SEARCH_INTERVAL or EGG_DOUBT_INTERVAL) then
        return
    end
    watch.searched_at = now
    watch.turn = (watch.turn or 0) % #EGG_CLASSES + 1
    search_class(EGG_CLASSES[watch.turn])
    if unannounced then
        note("egg_watch", "incubators are found by searching, the game does not announce them")
    end
end

local function name_of(model)
    local ok, name = pcall(function() return model:GetFName():ToString() end)
    return ok and name or nil
end

-- Drops the incubators that are gone and the ones listed twice. A kept model must still carry
-- the name it had: the game hands the memory of a freed object to another one.
local function live_incubators()
    local kept, seen = {}, {}
    for _, entry in ipairs(watch.tracked) do
        if not entry.key then
            entry.model = unwrap(entry.model)
        end
        local model = entry.model
        local key = usable(model) and address(model)
        local name = key and name_of(model)
        if key and not seen[key] and (entry.name == nil or entry.name == name) then
            entry.name, entry.key = name, key
            seen[key] = true
            kept[#kept + 1] = entry
        end
    end
    watch.tracked = kept
    return kept
end

local function scan_eggs(now)
    watch_classes(now)
    search_eggs(now)
    if not (watch.complete or watch.searchable) then
        note("eggs", "incubators not readable")
        return false
    end
    local found = {}
    for _, entry in ipairs(live_incubators()) do
        found[#found + 1] = read_incubator(entry.model, entry.key)
    end
    note("eggs", "incubators readable")
    return found
end

local function scan(now, request)
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    if not pawn then
        return nil
    end
    local tool = utility()
    if request.rare then
        if due(state.rare_at, now, RARE_INTERVAL) then
            local found, waiting = scan_rare(controller, pawn, tool, request.rare, now)
            if not waiting then
                state.rare_at = now
                report.rare, report.rare_at = found, now
            end
        end
    elseif state.rare_at then
        state.rare_at, state.verdicts, report.rare, report.rare_at = nil, {}, nil, nil
    end
    if request.camps then
        local changed = false
        if due(state.camps_at, now, CAMP_INTERVAL) then
            state.camps_at = now
            state.readable = survey_camps(tool, controller)
            changed = true
        end
        if changed and request.workers and state.readable then
            if state.surveys % SURVEYS_PER_CENSUS == 0 then
                census_next_camp()
            end
            state.surveys = state.surveys + 1
        end
        if changed then
            report.camps = state.readable and camp_report(request.workers) or false
            report.camps_at = now
        end
    elseif state.camps_at then
        state.camps_at, state.surveys, state.models, state.workers = nil, 0, {}, {}
        report.camps, report.camps_at = nil, nil
    end
    if request.eggs then
        if due(state.eggs_at, now, EGG_INTERVAL) then
            state.eggs_at = now
            report.eggs = scan_eggs(now)
            report.eggs_at = now
        end
    elseif state.eggs_at then
        state.eggs_at, report.eggs, report.eggs_at = nil, nil, nil
    end
    return report
end

function Lookout.sample(now, request)
    if not request then
        if next(report) ~= nil then
            state, report = blank(), {}
        end
        return nil
    end
    local ok, result = pcall(scan, now, request)
    if ok then
        return result
    end
    note("scan", "alert scan failed: " .. tostring(result))
    return nil
end

return Lookout
