local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")
local Chores = require("encosted.game.chores")
local Pals = require("encosted.game.pals")

-- The game side of breeding: reads the game's breeding tables, the Pals you own (Palbox,
-- party, base workers) and your breeding farms, and runs a breeding job: moves the two parents
-- into the farm's base, assigns them to the farm and adds a Cake from your inventory.
--
-- Kept light on purpose. Nothing is read unless the Breeding page is open or a job runs. Every
-- read is a chore, a few game calls a frame (game/chores.lua). Nothing searches objects by
-- class: bases come from the game's base list, works from the game's work registry by id,
-- and the farm model from its work, all looked up again by id each time they are used. No
-- function is called on a game object kept from an earlier frame; only ids are kept.
local Breeder = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local call, try, text, number, items = Unreal.call, Unreal.try, Unreal.text, Unreal.number, Unreal.items
local guid, guid_key = Unreal.guid, Unreal.guid_key

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local SLOTS_PER_PAGE = 30
local TABLES_CHORE, OWNED_CHORE, FARMS_CHORE = "breeding tables", "your Pals", "breeding farms"
local TABLES_RETRY = 60.0
local OWNED_INTERVAL, FARMS_INTERVAL = 20.0, 30.0
local STEP_INTERVAL = 0.5
local MOVE_TIMEOUT, ASSIGN_TIMEOUT, CAKE_TIMEOUT = 8.0, 6.0, 4.0
local WORK_IDS_PER_STEP = 8
local PREFIXES = { "boss_", "gym_", "raid_", "predator_", "summon_", "quest_" }

local REQUESTS = {
    move = { "RequestMoveCharacterToWorker_ToServer", { "BaseCampId", "SlotId", "ToContainerId", "ByMapObjectInstanceId" } },
    assign = { "RequestFixedAssignWorkInBaseCamp_ToServer", { "BaseCampId", "WorkId", "IndividualId" } },
    unassign = { "RequestUnassignWorkInBaseCamp_ToServer", { "BaseCampId", "WorkId", "IndividualId" } },
    cake = { "RequestFillSlotToTargetContainerFromInventory_ToServer", { "ToContainerId", "EnableFeedback" } },
}

local state = { tables = nil, owned = nil, farms = nil }
local job = nil

local function note(key, message)
    Journal.note("breeding", key, message)
end

local function due(last, now, interval)
    return not last or now < last or now - last >= interval
end

local function named(value)
    local found = text(value)
    if found == nil or found == "" or found == "None" then
        return nil
    end
    return found
end

local function utility()
    return Unreal.default_object(UTILITY_PATH)
end

local function property(object, name)
    return attempt(function() return object[name] end)
end

local function address(object)
    return attempt(function() return object:GetAddress() end)
end

-- ------------------------------------------------------------------ the breeding tables

local function prefixed(id)
    local lowered = id:lower()
    for _, prefix in ipairs(PREFIXES) do
        if lowered:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

local function species_entry(id, row)
    local function field(name)
        return attempt(function() return row[name] end)
    end
    local rank = number(field("CombiRank"))
    if rank == nil then
        return nil, false
    end
    local zukan = number(field("ZukanIndex"))
    if field("IsPal") ~= true or not zukan or zukan <= 0 or field("IsBoss") == true or prefixed(id) then
        return nil, true
    end
    local suffix = named(field("ZukanIndexSuffix"))
    return {
        id = id,
        rank = rank,
        priority = number(field("CombiDuplicatePriority")) or 0,
        ignore = field("IgnoreCombi") == true,
        tribe = number(field("Tribe")),
        zukan = zukan + (suffix and 0.5 or 0.0),
    }, true
end

local function read_uniques(table_)
    local list = {}
    local walked = attempt(function()
        table_:ForEachRow(function(_, row)
            local child = named(attempt(function() return row.ChildCharacterID end))
            local tribe_a = number(attempt(function() return row.ParentTribeA end))
            local tribe_b = number(attempt(function() return row.ParentTribeB end))
            if child and tribe_a and tribe_b then
                list[#list + 1] = {
                    tribe_a = tribe_a,
                    gender_a = number(attempt(function() return row.ParentGenderA end)) or 0,
                    tribe_b = tribe_b,
                    gender_b = number(attempt(function() return row.ParentGenderB end)) or 0,
                    child = child,
                }
            end
        end)
        return true
    end)
    return walked and list or nil
end

-- The monster table has about a thousand rows. Walking it only collects the row names and
-- rows, which is quick; each row is read in a later step.
local function tables_chore(controller, now)
    local tool = utility()
    local database = tool and call(tool, "GetDatabaseCharacterParameter", controller)
    local monsters = usable(database) and property(database, "MonsterParameterDataTable")
    local uniques = usable(database) and property(database, "PalCombiUniqueDataTable")
    if not (usable(monsters) and usable(uniques)) then
        note("tables", "breeding data not readable, the game's character tables were not found")
        state.tables = { failed_at = now }
        return nil
    end
    local rows, index, species, unique_rows, use_find = nil, 0, {}, nil, false
    return function()
        if not rows then
            rows = {}
            local walked = attempt(function()
                monsters:ForEachRow(function(name, row) rows[#rows + 1] = { name = named(name), row = row } end)
                return true
            end)
            unique_rows = read_uniques(uniques)
            if not walked or #rows == 0 or not unique_rows then
                note("tables", "breeding data not readable, the game's character tables cannot be walked")
                state.tables = { failed_at = now }
                return true
            end
            return false
        end
        index = index + 1
        local item = rows[index]
        if not item then
            state.tables = { species = species, uniques = unique_rows, version = (state.tables and state.tables.version or 0) + 1 }
            note("tables", string.format("breeding data readable, %d Pals and %d special pairs", #species, #unique_rows))
            return true
        end
        if item.name then
            local row = use_find and attempt(function() return monsters:FindRow(item.name) end) or item.row
            local entry, readable = species_entry(item.name, row)
            if not readable and not use_find then
                use_find = true
                entry = species_entry(item.name, attempt(function() return monsters:FindRow(item.name) end))
            end
            if entry then
                species[#species + 1] = entry
            end
        end
        return false
    end
end

-- ------------------------------------------------------------------ owned Pals

local function instance_key(handle)
    local id = property(handle, "id")
    if id == nil then
        id = call(handle, "GetIndividualID")
    end
    local key = id ~= nil and guid_key(guid(attempt(function() return id.InstanceId end)))
    if key then
        return key
    end
    local place = address(handle)
    return place and ("@" .. tostring(place)) or nil
end

local function handle_of(slot)
    local handle = property(slot, "Handle")
    if not usable(handle) then
        handle = call(slot, "GetHandle")
    end
    return usable(handle) and handle or nil
end

-- One Pal from a slot, or nil for an empty slot.
local function read_slot(slot, place)
    if not usable(slot) then
        return nil
    end
    local handle = handle_of(slot)
    local parameter = handle and call(handle, "TryGetIndividualParameter")
    if not usable(parameter) then
        return nil
    end
    local save = property(parameter, "SaveParameter")
    local id = save and named(attempt(function() return save.CharacterID end))
    if not id then
        return nil
    end
    return {
        key = instance_key(handle),
        id = id,
        gender = number(attempt(function() return save.Gender end)),
        level = number(attempt(function() return save.Level end)),
        nickname = named(attempt(function() return save.NickName end)),
        place = place,
    }
end

local function player_state(controller)
    local found = property(controller, "PlayerState")
    return usable(found) and found or nil
end

local function box_container(controller)
    local ps = player_state(controller)
    local storage = ps and property(ps, "PalStorage")
    if not usable(storage) and ps then
        storage = call(ps, "GetPalStorage")
    end
    if not usable(storage) then
        return nil
    end
    local container = property(storage, "TargetContainer")
    if not usable(container) then
        container = call(storage, "GetContainer")
    end
    return usable(container) and container or nil
end

local function base_manager(controller)
    local tool = utility()
    local manager = tool and call(tool, "GetBaseCampManager", controller)
    return usable(manager) and manager or nil
end

local function base_ids(manager)
    local out = {}
    if not try(manager, "GetBaseCampIds", out) then
        return nil
    end
    local list = {}
    for _, value in ipairs(items(out)) do
        local id = guid(value)
        if id then
            list[#list + 1] = id
        end
    end
    return list
end

-- The base with this id as the game lists it right now, or nil.
local function base_model(manager, id)
    local out = {}
    if not manager or not id then
        return nil
    end
    call(manager, "TryGetModel", id, out)
    local model = unwrap(out.OutModel)
    return usable(model) and model or nil
end

local function base_name(model)
    return Unreal.base_name(call(model, "GetBaseCampName")) or "your base"
end

local function worker_container(model)
    local director = property(model, "WorkerDirector")
    local container = usable(director) and property(director, "CharacterContainer")
    return usable(container) and container or nil
end

local function owned_chore(controller, now)
    local sources = {}
    local box = box_container(controller)
    if box then
        sources[#sources + 1] = { kind = "box", container = box, count = number(call(box, "Num")) or 0 }
    else
        note("box", "Palbox not readable")
    end
    local holder = Pals.holder(controller, now)
    if holder then
        sources[#sources + 1] = { kind = "party", holder = holder, count = number(call(holder, "GetMaxOtomoNum")) or 5 }
    end
    local manager = base_manager(controller)
    for _, id in ipairs(manager and base_ids(manager) or {}) do
        sources[#sources + 1] = { kind = "base", id = id }
    end
    local list, counts = {}, { box = 0, party = 0, base = 0 }
    local source_index, slot_index = 1, 0
    return function()
        local source = sources[source_index]
        if not source then
            state.owned = { list = list, counts = counts, version = (state.owned and state.owned.version or 0) + 1, at = now }
            note("owned", box and "Palbox readable" or "Palbox not readable, only your party and bases are counted")
            return true
        end
        if source.kind == "base" and not source.container then
            local model = base_model(manager, source.id)
            source.container = model and worker_container(model)
            source.name = model and base_name(model)
            source.count = source.container and number(call(source.container, "Num")) or 0
        end
        if slot_index >= (source.count or 0) then
            source_index, slot_index = source_index + 1, 0
            return false
        end
        local slot
        if source.kind == "party" then
            slot = usable(source.holder) and call(source.holder, "GetOtomoIndividualCharacterSlot", slot_index)
        elseif usable(source.container) then
            slot = call(source.container, "Get", slot_index)
        end
        local place = { kind = source.kind, index = slot_index, base = source.id, base_name = source.name }
        if source.kind == "box" then
            place.page = slot_index // SLOTS_PER_PAGE + 1
        end
        local pal = read_slot(slot, place)
        if pal then
            list[#list + 1] = pal
            counts[source.kind] = counts[source.kind] + 1
        end
        slot_index = slot_index + 1
        return false
    end
end

-- ------------------------------------------------------------------ breeding farms

local function work_manager(controller)
    local tool = utility()
    local manager = tool and call(tool, "GetWorkProgressManager", controller)
    return usable(manager) and manager or nil
end

local function work_of(manager, id)
    local work = manager and id and call(manager, "GetWork", id)
    return usable(work) and work or nil
end

local function class_of(object)
    return text(attempt(function() return object:GetFullName() end)) or ""
end

-- The farm's own model, found in the game's map object registry by the id its work keeps.
-- In the game the work's cached model was not the farm: it had none of the farm's fields
-- (2026-12-02), so the registry comes first and a model that is not a breeding farm is not
-- used.
local function farm_model(work, controller)
    local id = guid(property(work, "OwnerMapObjectConcreteModelId"))
    local tool = utility()
    local manager = id and tool and call(tool, "GetMapObjectManager", controller)
    local model = usable(manager) and call(manager, "FindConcreteModel", id) or nil
    if not usable(model) then
        model = property(work, "CachedOwnerMapObjectConcreteModel")
    end
    if not usable(model) then
        return nil
    end
    local class = class_of(model)
    if class ~= "" and not class:find("BreedFarm", 1, true) then
        note("farm_model", "the breeding farm's model is not readable, the game gave " .. class:match("^(%S+)"))
        return nil
    end
    return model
end

-- In the game the farm's work is the one whose assign define id names breeding (2026-12-02).
local function is_breeding(work)
    local define = named(property(work, "AssignDefineDataId"))
    return define ~= nil and define:lower():find("breed", 1, true) ~= nil
end

local function assigned_slots(work)
    local out = {}
    if not try(work, "GetAssignedCharacters", out) then
        return {}
    end
    local value = out.IndividualSlots
    if value == nil then
        value = out
    end
    return items(value)
end

local function has_cake(model)
    local answer = Unreal.call_tiny(model, "HasConsumableBreedItem")
    if type(answer) == "boolean" then
        return answer
    end
    return nil
end

-- What a farm is doing now. Called only on a work and model looked up in this same step.
local function farm_status(work, controller)
    local model = farm_model(work, controller)
    local assigned = {}
    for _, slot in ipairs(assigned_slots(work)) do
        local pal = read_slot(slot, { kind = "base" })
        if pal then
            assigned[#assigned + 1] = pal
        end
    end
    local cake = model and has_cake(model)
    local progress = model and number(property(model, "BreedProgressTime"))
    local required = model and number(property(model, "BreedRequiredRealTime"))
    return { assigned = assigned, cake = cake, progress = progress, required = required }
end

local function farms_chore(controller, now)
    local manager, works = base_manager(controller), work_manager(controller)
    if not (manager and works) then
        note("farms", "breeding farms not readable, the base or work list was not found")
        state.farms = { list = {}, version = (state.farms and state.farms.version or 0) + 1, failed = true, at = now }
        return nil
    end
    local bases = base_ids(manager) or {}
    local list = {}
    local base_index, work_index, current = 1, 0, nil
    return function()
        if not current then
            local id = bases[base_index]
            if not id then
                state.farms = { list = list, version = (state.farms and state.farms.version or 0) + 1, at = now }
                note("farms", #list > 0 and "breeding farms readable" or "no breeding farm found in your bases")
                return true
            end
            local model = base_model(manager, id)
            local collection = model and property(model, "WorkCollection")
            if not usable(collection) and model then
                collection = call(model, "GetWorkCollection")
            end
            local ids = {}
            if usable(collection) then
                for _, value in ipairs(items(property(collection, "WorkIds"))) do
                    ids[#ids + 1] = guid(value)
                end
            end
            current = { id = id, name = model and base_name(model), works = ids }
            work_index = 0
            return false
        end
        for _ = 1, WORK_IDS_PER_STEP do
            work_index = work_index + 1
            local work_id = current.works[work_index]
            if not work_id then
                current, base_index = nil, base_index + 1
                return false
            end
            local work = work_of(works, work_id)
            if work and is_breeding(work) then
                local farm = farm_status(work, controller)
                farm.base, farm.base_name, farm.work = current.id, current.name, work_id
                farm.key = guid_key(work_id)
                list[#list + 1] = farm
                return false
            end
        end
        return false
    end
end

-- ------------------------------------------------------------------ the breeding job

local function finish(outcome, message)
    job.done, job.outcome, job.message = true, outcome, message
    note("job", message)
end

local function find_in_container(container, key)
    local count = number(call(container, "Num")) or 0
    for index = 0, count - 1 do
        local slot = call(container, "Get", index)
        local handle = usable(slot) and handle_of(slot)
        if handle and instance_key(handle) == key then
            return slot, handle
        end
    end
    return nil
end

-- The parent's slot right now, checked against the Pal it should hold.
local function current_slot(controller, pal, now)
    local place = pal.place or {}
    local slot
    if place.kind == "box" then
        local box = box_container(controller)
        slot = box and call(box, "Get", place.index)
    elseif place.kind == "party" then
        local holder = Pals.holder(controller, now)
        slot = holder and call(holder, "GetOtomoIndividualCharacterSlot", place.index)
    end
    local handle = usable(slot) and handle_of(slot)
    if handle and instance_key(handle) == pal.key then
        return slot
    end
    return nil
end

local function network_base_camp(controller)
    local transmitter = property(controller, "Transmitter")
    local component = usable(transmitter) and property(transmitter, "BaseCamp")
    if not usable(component) and usable(transmitter) then
        component = call(transmitter, "GetBaseCamp")
    end
    return usable(component) and component or nil
end

local function send(object, kind, ...)
    local request = REQUESTS[kind]
    local ok, problem = Unreal.request(object, request[1], request[2], ...)
    if not ok then
        note("request:" .. kind, request[1] .. " failed: " .. tostring(problem))
    end
    return ok
end

local function name_of(pal)
    return pal.name or pal.id
end

local function step_move(controller, now)
    local manager = base_manager(controller)
    local base = base_model(manager, job.farm.base)
    local container = base and worker_container(base)
    if not container then
        return finish("failed", "The base with the breeding farm is gone")
    end
    local waiting = false
    for _, pal in ipairs(job.parents) do
        if not find_in_container(container, pal.key) then
            waiting = true
            if not pal.sent_at then
                if pal.place and pal.place.kind == "base" then
                    return finish("failed", string.format("%s works at %s. Put it in the Palbox first", name_of(pal), pal.place.base_name or "another base"))
                end
                local slot = current_slot(controller, pal, now)
                if not slot then
                    return finish("failed", string.format("%s is not where it was. Open the Breeding page again", name_of(pal)))
                end
                if not usable(call(container, "FindEmptySlot")) then
                    return finish("failed", "No free worker spot at " .. job.farm.base_name)
                end
                local network = network_base_camp(controller)
                local sent = network and send(network, "move", property(base, "Id"), call(slot, "GetSlotId"),
                    call(container, "GetId"), property(base, "OwnerMapObjectInstanceId"))
                if not sent then
                    return finish("failed", "The game did not take the request to move " .. name_of(pal) .. ". See UE4SS.log")
                end
                pal.sent_at = now
            elseif now - pal.sent_at > MOVE_TIMEOUT then
                return finish("failed", string.format("The game did not move %s to %s. Stand at that base's Palbox and try again", name_of(pal), job.farm.base_name))
            end
        end
    end
    if not waiting then
        job.stage, job.stage_at = "assign", now
    end
end

local function step_assign(controller, now)
    local base = base_model(base_manager(controller), job.farm.base)
    local work = work_of(work_manager(controller), job.farm.work)
    local container = base and worker_container(base)
    if not (work and container) then
        return finish("failed", "The breeding farm is gone")
    end
    local parents, assigned = {}, {}
    for _, pal in ipairs(job.parents) do
        parents[pal.key] = pal
    end
    for _, slot in ipairs(assigned_slots(work)) do
        local handle = usable(slot) and handle_of(slot)
        local key = handle and instance_key(handle)
        if key then
            assigned[key] = true
            if not parents[key] and not job.unassigned then
                send(network_base_camp(controller), "unassign", property(base, "Id"), job.farm.work, property(handle, "id"))
            end
        end
    end
    job.unassigned = true
    local missing = false
    for _, pal in ipairs(job.parents) do
        if not assigned[pal.key] then
            missing = true
            if not pal.assigned_at then
                local _, handle = find_in_container(container, pal.key)
                local sent = handle and send(network_base_camp(controller), "assign", property(base, "Id"), job.farm.work, property(handle, "id"))
                if not sent then
                    return finish("failed", "The game did not take the request to put " .. name_of(pal) .. " in the breeding farm. See UE4SS.log")
                end
                pal.assigned_at = now
            elseif now - pal.assigned_at > ASSIGN_TIMEOUT then
                return finish("failed", "The game did not put " .. name_of(pal) .. " in the breeding farm")
            end
        end
    end
    if not missing then
        job.stage, job.stage_at = "cake", now
    end
end

local function step_cake(controller, now)
    local work = work_of(work_manager(controller), job.farm.work)
    if not work then
        return finish("failed", "The breeding farm is gone")
    end
    local model = farm_model(work, controller)
    if not model then
        return finish("breeding", string.format("Parents are in the breeding farm at %s. Check that it has a Cake", job.farm.base_name))
    end
    if has_cake(model) == true then
        return finish("breeding", string.format("Breeding %s at %s", job.child_name, job.farm.base_name))
    end
    if not job.cake_sent_at then
        job.cake_sent_at = now
        local ps = player_state(controller)
        local inventory = ps and property(ps, "InventoryData")
        if not usable(inventory) and ps then
            inventory = call(ps, "GetInventoryData")
        end
        -- In the game the Cake box's id could not be read this way (2026-12-02), so the farm's
        -- item container module is tried next, and UE4SS.log says which piece was missing.
        local box = property(model, "BreedItemContainer")
        local id = usable(box) and Unreal.call_tiny(box, "GetId") or nil
        if id == nil and usable(box) then
            id = property(box, "ID")
        end
        local module = nil
        if id == nil then
            module = Unreal.call_tiny(model, "GetItemContainerModule")
            id = usable(module) and Unreal.call_tiny(module, "GetContainerId") or nil
        end
        if not usable(inventory) then
            note("cake", "Cake not added, your inventory is not readable")
        elseif id == nil then
            note("cake", string.format("Cake not added, the farm's Cake box is not readable (box %s, module %s)",
                usable(box) and class_of(box):match("^(%S*)") or "missing",
                usable(module) and class_of(module):match("^(%S*)") or "missing"))
        else
            send(inventory, "cake", id, false)
        end
        return
    end
    if now - job.cake_sent_at > CAKE_TIMEOUT then
        finish("no_cake", string.format("Parents are in the farm at %s. Put a Cake in the farm to start", job.farm.base_name))
    end
end

local STEPS = { move = step_move, assign = step_assign, cake = step_cake }

local function advance_job(controller, now)
    if job.done or not due(job.step_at, now, STEP_INTERVAL) then
        return
    end
    job.step_at = now
    if now - job.started > MOVE_TIMEOUT + ASSIGN_TIMEOUT + CAKE_TIMEOUT + 10.0 then
        return finish("failed", "Breeding took too long and was stopped")
    end
    STEPS[job.stage](controller, now)
end

-- command: { child_name, farm = a farm as sample reported it, parents = { father, mother } }.
function Breeder.start(command, now)
    if job and not job.done then
        return false
    end
    job = {
        child_name = command.child_name,
        farm = command.farm,
        parents = { command.father, command.mother },
        stage = "move",
        started = now,
        stage_at = now,
    }
    for _, pal in ipairs(job.parents) do
        pal.sent_at, pal.assigned_at = nil, nil
    end
    note("job", string.format("breeding %s at %s started", command.child_name, command.farm.base_name or "a base"))
    return true
end

local function job_report()
    if not job then
        return nil
    end
    return { stage = job.stage, done = job.done == true, outcome = job.outcome, message = job.message, started = job.started }
end

local function scan(now, request)
    local controller = Unreal.controller()
    if not controller then
        return nil
    end
    if job and not job.done then
        advance_job(controller, now)
    end
    if request then
        local tables = state.tables
        if request.tables and not Chores.busy(TABLES_CHORE) and (not tables or (tables.failed_at and due(tables.failed_at, now, TABLES_RETRY))) then
            state.tables = state.tables or { reading = true }
            local chore = tables_chore(controller, now)
            if chore then
                Chores.start(TABLES_CHORE, chore)
            end
        end
        if request.owned and not Chores.busy(OWNED_CHORE) and (request.refresh or not state.owned or due(state.owned.at, now, OWNED_INTERVAL)) then
            state.owned = state.owned or { reading = true, at = now }
            state.owned.at = now
            Chores.start(OWNED_CHORE, owned_chore(controller, now))
        end
        if request.farms and not Chores.busy(FARMS_CHORE) and (request.refresh or not state.farms or due(state.farms.at, now, FARMS_INTERVAL)) then
            state.farms = state.farms or { reading = true }
            state.farms.at = now
            local chore = farms_chore(controller, now)
            if chore then
                Chores.start(FARMS_CHORE, chore)
            end
        end
    end
    return { tables = state.tables, owned = state.owned, farms = state.farms, job = job_report() }
end

-- request: { tables, owned, farms, refresh } while the Breeding page is open, else nil.
function Breeder.sample(now, request)
    if not request and not (job and not job.done) then
        return job and { job = job_report() } or nil
    end
    local ok, result = pcall(scan, now, request)
    if ok then
        return result
    end
    note("scan", "breeding read failed: " .. tostring(result))
    if job and not job.done then
        finish("failed", "Breeding stopped on an error. See UE4SS.log")
    end
    return nil
end

return Breeder
