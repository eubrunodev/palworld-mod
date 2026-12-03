-- The game's breeding side, faked: the character tables, the Palbox, bases with workers, a
-- breeding farm and the server requests that move and assign Pals.
local FakeBreeding = {}

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local MALE, FEMALE = 1, 2

local addresses = 500000
local function object(fields)
    addresses = addresses + 1
    fields.address = addresses
    fields.IsValid = function() return true end
    fields.GetAddress = function(self) return self.address end
    return fields
end

local function name(value)
    return { ToString = function() return value end }
end

local guids = 0
local function new_guid()
    guids = guids + 1
    return { A = guids, B = 7, C = 7, D = 7 }
end

local function same_guid(a, b)
    return a and b and a.A == b.A and a.B == b.B and a.C == b.C and a.D == b.D
end

-- Species used by the tests: id, rank, tribe, Paldex number, and flags.
FakeBreeding.SPECIES = {
    { id = "SheepBall", rank = 1470, tribe = 1, zukan = 1 },
    { id = "PinkCat", rank = 1460, tribe = 2, zukan = 2 },
    { id = "ChickenPal", rank = 1500, tribe = 3, zukan = 3 },
    { id = "Kitsunebi", rank = 1400, tribe = 4, zukan = 5 },
    { id = "Penguin", rank = 1350, tribe = 5, zukan = 10 },
    { id = "Anubis", rank = 570, tribe = 6, zukan = 100 },
    { id = "Kitsunebi_Ice", rank = 1390, tribe = 7, zukan = 5, suffix = "B" },
    { id = "BOSS_SheepBall", rank = 1470, tribe = 1, zukan = 1, boss = true },
    { id = "Male_Scholar01", rank = 9999, tribe = 90, zukan = -1, human = true },
}
-- Foxparks + Pengullet make Foxparks Cryst, but only from a male Foxparks.
FakeBreeding.UNIQUE = {
    { tribe_a = 4, gender_a = MALE, tribe_b = 5, gender_b = 0, child = "Kitsunebi_Ice" },
}

local function table_of(rows, world, kind)
    return object({
        ForEachRow = function(_, callback)
            world.table_walks[kind] = (world.table_walks[kind] or 0) + 1
            for _, row in ipairs(rows) do
                callback(name(row.name), row.data)
            end
        end,
        FindRow = function(_, wanted)
            for _, row in ipairs(rows) do
                if row.name == wanted then
                    return row.data
                end
            end
            return nil
        end,
    })
end

local function monster_rows(species)
    local rows = {}
    for _, spec in ipairs(species) do
        rows[#rows + 1] = {
            name = spec.id,
            data = {
                IsPal = spec.human ~= true,
                IsBoss = spec.boss == true,
                ZukanIndex = spec.zukan,
                ZukanIndexSuffix = spec.suffix or "",
                CombiRank = spec.rank,
                CombiDuplicatePriority = spec.priority or 0,
                IgnoreCombi = spec.ignore == true,
                Tribe = spec.tribe,
            },
        }
    end
    return rows
end

local function unique_rows(list)
    local rows = {}
    for _, unique in ipairs(list) do
        rows[#rows + 1] = {
            name = unique.child,
            data = {
                ParentTribeA = unique.tribe_a, ParentGenderA = unique.gender_a,
                ParentTribeB = unique.tribe_b, ParentGenderB = unique.gender_b,
                ChildCharacterID = name(unique.child),
            },
        }
    end
    return rows
end

-- A container of slots, like the Palbox or a base's workers.
local function container(world, size)
    local box = object({ id = { ID = new_guid() }, slots = {} })
    for index = 0, size - 1 do
        local slot = object({ SlotIndex = index, container = box })
        slot.ContainerId = box.id
        slot.GetHandle = function(self) return self.Handle end
        slot.GetSlotId = function(self) return { ContainerId = box.id, SlotIndex = self.SlotIndex } end
        box.slots[index] = slot
    end
    box.Num = function() return size end
    box.Get = function(_, index)
        world.slot_reads = world.slot_reads + 1
        -- Each read of a slot and its Pal costs the game some time.
        world.time = world.time + (world.slot_cost or 0.0)
        return box.slots[index]
    end
    box.GetId = function() return box.id end
    box.FindEmptySlot = function()
        for index = 0, size - 1 do
            if not box.slots[index].Handle then
                return box.slots[index]
            end
        end
        return nil
    end
    return box
end

local function pal(spec)
    local parameter = object({
        SaveParameter = {
            CharacterID = name(spec.id),
            Gender = spec.gender,
            Level = spec.level or 10,
            NickName = name(spec.nickname or ""),
        },
    })
    local handle = object({
        spec = spec,
        id = { InstanceId = new_guid(), PlayerUId = new_guid() },
        TryGetIndividualParameter = function() return parameter end,
    })
    return handle
end

local function put(box, index, handle)
    box.slots[index].Handle = handle
end

function FakeBreeding.install(world, options)
    local spec = options.breeding
    if not spec then
        return
    end
    local utility = StaticFindObject(UTILITY_PATH)
    local controller = package.loaded.UEHelpers.GetPlayerController()
    world.table_walks, world.slot_reads, world.requests, world.cakes = {}, 0, {}, spec.cakes or 0

    local database = object({
        MonsterParameterDataTable = table_of(monster_rows(spec.species or FakeBreeding.SPECIES), world, "monsters"),
        PalCombiUniqueDataTable = table_of(unique_rows(spec.unique or FakeBreeding.UNIQUE), world, "unique"),
    })
    local original_database = utility.GetDatabaseCharacterParameter
    utility.GetDatabaseCharacterParameter = function(...)
        if spec.tables == false then
            return original_database(...)
        end
        local found = original_database(...)
        found.MonsterParameterDataTable = database.MonsterParameterDataTable
        found.PalCombiUniqueDataTable = database.PalCombiUniqueDataTable
        return found
    end

    -- The Palbox.
    world.box = container(world, spec.box_size or 60)
    for index, entry in ipairs(spec.box or {}) do
        put(world.box, entry.slot or (index - 1), pal(entry))
    end
    local storage = object({ TargetContainer = world.box })
    world.inventory = object({
        RequestFillSlotToTargetContainerFromInventory_ToServer = function(_, container_id)
            world.requests[#world.requests + 1] = "cake"
            if world.cakes > 0 and world.farm and same_guid(container_id.ID, world.farm.item_box.id.ID) then
                world.cakes = world.cakes - 1
                world.farm.cake = true
            end
        end,
    })
    controller.PlayerState = object({ PalStorage = storage, InventoryData = world.inventory })

    -- One base with workers and, unless left out, a breeding farm.
    local base_id = new_guid()
    world.workers = container(world, spec.worker_slots or 10)
    for index, entry in ipairs(spec.workers or {}) do
        put(world.workers, index - 1, pal(entry))
    end
    local works = {}
    local work_ids = {}
    for _ = 1, spec.other_works or 5 do
        local id = new_guid()
        works[#works + 1] = object({ Id = id, AssignDefineDataId = name("Handcraft") })
        work_ids[#work_ids + 1] = id
    end
    if spec.farm ~= false then
        local farm = { cake = spec.cake == true, assigned = {} }
        farm.item_box = object({ id = { ID = new_guid() } })
        farm.item_box.GetId = function() return farm.item_box.id end
        farm.model = object({
            GetFullName = function() return "PalMapObjectBreedFarmModel /Game/Pal/Maps/MainWorld:Farm" end,
            BreedItemContainer = farm.item_box,
            BreedProgressTime = 0.0,
            BreedRequiredRealTime = 300.0,
            HasConsumableBreedItem = function() return farm.cake end,
        })
        farm.id = new_guid()
        farm.model_id = new_guid()
        -- In the game the work's cached model was not the farm (2026-12-02): the farm is found
        -- in the map object registry by id.
        farm.work = object({
            Id = farm.id,
            AssignDefineDataId = name("BreedFarm"),
            OwnerMapObjectConcreteModelId = farm.model_id,
            CachedOwnerMapObjectConcreteModel = object({ GetFullName = function() return "PalMapObjectWorkeeModel /Game:Other" end }),
            GetAssignedCharacters = function(_, out)
                local list = {}
                for _, handle in ipairs(farm.assigned) do
                    list[#list + 1] = object({ Handle = handle })
                end
                out.IndividualSlots = list
            end,
        })
        for index, entry in ipairs(spec.farm_pals or {}) do
            local handle = pal(entry)
            put(world.workers, (spec.workers and #spec.workers or 0) + index - 1, handle)
            farm.assigned[#farm.assigned + 1] = handle
        end
        works[#works + 1] = farm.work
        work_ids[#work_ids + 1] = farm.id
        world.farm = farm
    end
    local base = object({
        Id = base_id,
        OwnerMapObjectInstanceId = new_guid(),
        WorkerDirector = object({ CharacterContainer = world.workers }),
        WorkCollection = object({ WorkIds = work_ids }),
        GetBaseCampName = function() return name("Farmhouse") end,
    })
    world.base_model = base
    utility.GetBaseCampManager = function()
        return object({
            GetBaseCampIds = function(_, out) out[1] = base_id end,
            TryGetModel = function(_, id, out)
                world.base_lookups = (world.base_lookups or 0) + 1
                if same_guid(id, base_id) and not world.base_gone then
                    out.OutModel = base
                    return true
                end
                return false
            end,
        })
    end
    utility.GetMapObjectManager = function()
        return object({
            FindConcreteModel = function(_, id)
                if world.farm and same_guid(id, world.farm.model_id) then
                    return world.farm.model
                end
                return nil
            end,
        })
    end
    utility.GetWorkProgressManager = function()
        return object({
            GetWork = function(_, id)
                world.work_lookups = (world.work_lookups or 0) + 1
                for _, work in ipairs(works) do
                    if same_guid(work.Id, id) then
                        return work
                    end
                end
                return nil
            end,
        })
    end

    local function find_handle(key_guid)
        for _, box in ipairs({ world.box, world.workers }) do
            for index = 0, box.Num() - 1 do
                local handle = box.slots[index].Handle
                if handle and same_guid(handle.id.InstanceId, key_guid) then
                    return handle, box.slots[index]
                end
            end
        end
        return nil
    end

    local network = object({
        RequestMoveCharacterToWorker_ToServer = function(_, camp, slot_id, to_container, by)
            world.requests[#world.requests + 1] = "move"
            assert(same_guid(camp, base_id), "moved to another base")
            assert(same_guid(by, base.OwnerMapObjectInstanceId), "not through the base's Palbox")
            assert(same_guid(to_container.ID, world.workers.id.ID), "not to the base's workers")
            if spec.refuse_moves then
                return
            end
            local from
            for _, box in ipairs({ world.box }) do
                if same_guid(box.id.ID, slot_id.ContainerId.ID) then
                    from = box.slots[slot_id.SlotIndex]
                end
            end
            local empty = world.workers.FindEmptySlot()
            if from and from.Handle and empty then
                empty.Handle, from.Handle = from.Handle, nil
            end
        end,
        RequestFixedAssignWorkInBaseCamp_ToServer = function(_, camp, work_id, individual)
            world.requests[#world.requests + 1] = "assign"
            assert(same_guid(camp, base_id))
            assert(world.farm and same_guid(work_id, world.farm.id), "assigned to another work")
            local handle, slot = find_handle(individual.InstanceId)
            assert(handle and slot.container == world.workers, "assigned a Pal that is not a worker of this base")
            table.insert(world.farm.assigned, handle)
        end,
        RequestUnassignWorkInBaseCamp_ToServer = function(_, _, _, individual)
            world.requests[#world.requests + 1] = "unassign"
            for index, handle in ipairs(world.farm.assigned) do
                if same_guid(handle.id.InstanceId, individual.InstanceId) then
                    table.remove(world.farm.assigned, index)
                    return
                end
            end
        end,
    })
    controller.Transmitter = object({ BaseCamp = network })

    function world.assigned_ids()
        local list = {}
        for _, handle in ipairs(world.farm and world.farm.assigned or {}) do
            list[#list + 1] = handle.spec.id
        end
        table.sort(list)
        return table.concat(list, ",")
    end

    function world.box_ids()
        local list = {}
        for index = 0, world.box.Num() - 1 do
            local handle = world.box.slots[index].Handle
            if handle then
                list[#list + 1] = handle.spec.id
            end
        end
        return table.concat(list, ",")
    end
end

FakeBreeding.MALE, FakeBreeding.FEMALE = MALE, FEMALE

return FakeBreeding
