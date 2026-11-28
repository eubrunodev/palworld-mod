local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")
local Pals = require("encosted.game.pals")
local Rarity = require("encosted.domain.rarity")

local Lookout = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local call, try = Unreal.call, Unreal.try
local text, number, items, vector, default_object = Unreal.text, Unreal.number, Unreal.items, Unreal.vector, Unreal.default_object

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local STATICS_PATH = "/Script/Engine.Default__GameplayStatics"
local MONSTER_CLASS_PATH = "/Script/Pal.PalMonsterCharacter"
local MONSTER_CLASS = "PalMonsterCharacter"
local SEARCH_INTERVAL = 15.0
local RARE_INTERVAL = 2.0
local CAMP_INTERVAL = 2.0
local WORKER_INTERVAL = 0.5
local EGG_INTERVAL = 10.0
local EGG_SEARCH_INTERVAL = 20.0
local INVADER_ENEMY = 1
local EGG_CLASSES = {
    "PalMapObjectHatchingEggModel",
    "PalMapObjectMultiHatchingEggModel",
    "PalMapObjectMultiHatchingEggWithBreedModel",
}

local function blank()
    return { verdicts = {}, models = {}, workers = {}, turn = 0 }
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

local function wild_actors(controller, tool, now)
    local listed = {}
    local listing = tool and try(tool, "GetPalCharacters", controller, listed)
    listed = items(listed)
    if #listed > 0 then
        return listed
    end
    local statics, class = default_object(STATICS_PATH), default_object(MONSTER_CLASS_PATH)
    local found = {}
    if statics and class and try(statics, "GetAllActorsOfClass", controller, class, found) then
        return items(found)
    end
    if listing then
        return listed
    end
    if due(state.searched_at, now, SEARCH_INTERVAL) then
        state.searched_at = now
        local ok, found = pcall(FindAllOf, MONSTER_CLASS)
        state.searched = ok and (type(found) == "table" and found or {}) or false
    end
    return state.searched
end

local function scan_rare(controller, pawn, tool, reach, now)
    local origin = location_of(pawn)
    if not origin then
        return nil
    end
    local listed = wild_actors(controller, tool, now)
    if not listed then
        note("rare", "wild Pals not readable")
        return false
    end
    note("rare", "wild Pals readable")
    local found, seen = {}, {}
    for _, actor in ipairs(listed) do
        local location = usable(actor) and location_of(actor)
        local key = location and distance_between(origin, location) <= reach and address(actor)
        if key then
            seen[key] = true
            local verdict = state.verdicts[key]
            if verdict == nil then
                verdict = judge(actor, tool)
                state.verdicts[key] = verdict
            end
            if verdict then
                found[#found + 1] = {
                    key = key,
                    id = verdict.id,
                    lucky = verdict.lucky,
                    level = verdict.level,
                    x = location.x,
                    y = location.y,
                    z = location.z,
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
                name = named(call(model, "GetBaseCampName")),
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
        local progress = attempt(function() return slot.WorkProgress end)
        local done = id ~= nil
        if usable(progress) then
            local completed = call(progress, "IsCompleted")
            if completed ~= nil then
                done = completed == true and (id ~= nil or usable(attempt(function() return slot.PalEggData end)))
            end
        end
        if done then
            ready[#ready + 1] = id or ""
        end
    end
    return ready
end

local function read_incubator(model, key)
    local camp = call(model, "GetBaseCampModelBelongTo")
    local position = position_of(model)
    return {
        key = key,
        camp = usable(camp) and named(call(camp, "GetBaseCampName")) or nil,
        camp_key = usable(camp) and address(camp) or nil,
        x = position and position.x or nil,
        y = position and position.y or nil,
        ready = ready_slots(model),
    }
end

-- FindAllOf walks every object in the game, tens of milliseconds inside a world, so searching
-- all incubator classes every scan made the game stutter. The first scan searches every class;
-- after that one class is searched again every EGG_SEARCH_INTERVAL seconds, in turn, and the
-- incubators already found are read again on every scan.
local function search_eggs(now)
    local classes
    if not state.egg_models then
        state.egg_models, state.egg_turn = {}, 0
        classes = EGG_CLASSES
    elseif due(state.egg_searched_at, now, EGG_SEARCH_INTERVAL) then
        state.egg_turn = state.egg_turn % #EGG_CLASSES + 1
        classes = { EGG_CLASSES[state.egg_turn] }
    else
        return
    end
    state.egg_searched_at = now
    for _, class in ipairs(classes) do
        local ok, listed = pcall(FindAllOf, class)
        if ok then
            state.egg_models[class] = type(listed) == "table" and listed or {}
            state.eggs_searchable = true
        end
    end
end

local function scan_eggs(now)
    search_eggs(now)
    if not state.eggs_searchable then
        note("eggs", "incubators not readable")
        return false
    end
    local found, seen = {}, {}
    for _, class in ipairs(EGG_CLASSES) do
        for _, model in ipairs(state.egg_models[class] or {}) do
            local key = usable(model) and address(model)
            if key and not seen[key] then
                seen[key] = true
                found[#found + 1] = read_incubator(model, key)
            end
        end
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
            state.rare_at = now
            report.rare = scan_rare(controller, pawn, tool, request.rare, now)
            report.rare_at = now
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
        if request.workers and state.readable and due(state.workers_at, now, WORKER_INTERVAL) then
            state.workers_at = now
            census_next_camp()
            changed = true
        end
        if changed then
            report.camps = state.readable and camp_report(request.workers) or false
            report.camps_at = now
        end
    elseif state.camps_at then
        state.camps_at, state.workers_at, state.models, state.workers = nil, nil, {}, {}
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
