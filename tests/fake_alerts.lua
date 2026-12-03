local FakeAlerts = {}

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local METER = 100.0
local INVADER_ENEMY, VISITOR = 1, 2
local SINGLE_CLASS = "PalMapObjectHatchingEggModel"
local MULTI_CLASS = "PalMapObjectMultiHatchingEggModel"

local addresses = 100000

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

local function wrapped(value)
    return { get = function() return value end }
end

local function sized(count)
    return setmetatable({}, { __len = function() return count() end })
end

local function worker_slot(worker)
    if worker.slot then
        return worker.slot
    end
    worker.parameter = object({
        SaveParameter = { CharacterID = name(worker.id), NickName = name(worker.nickname or "") },
        GetWorkerSick = function() return worker.sick or 0 end,
        GetHungerType = function() return worker.hunger or 0 end,
        GetPhysicalHealth = function() return worker.health or 0 end,
        GetSanityValue = function() return worker.sanity or 100.0 end,
        GetMaxSanityValue = function() return 100.0 end,
        IsDead = function() return worker.fainted == true end,
    })
    local handle = object({ TryGetIndividualParameter = function() return worker.parameter end })
    worker.slot = object({ GetHandle = function() return handle end })
    return worker.slot
end

local function camp_model(camp, world)
    camp.x = world.x + (camp.ahead or 0.0) * METER
    camp.y = world.y + (camp.side or 0.0) * METER
    camp.workers = camp.workers or {}
    local observer = object({
        EnemyList = sized(function() return camp.enemies or 0 end),
        IsBattleMode = function() return camp.battle == true or (camp.enemies or 0) > 0 end,
    })
    local director = object({
        GetCharacterHandleSlots = function(_, out)
            world.worker_reads = world.worker_reads + 1
            for index, worker in ipairs(camp.workers) do
                out[index] = worker_slot(worker)
            end
        end,
    })
    return object({
        GetTransform = function() return { Translation = { X = camp.x, Y = camp.y, Z = 0.0 } } end,
        GetBaseCampName = function() return name(camp.name or "") end,
        GetEnemyObserver = function() return observer end,
        EnemyObserver = observer,
        WorkerDirector = director,
    })
end

local function hatched(id)
    return { CharacterID = name(id or "None") }
end

local function incubator_model(incubator, models, world)
    local fields = {
        -- The real game stops with a fatal error when these are called on an incubator that
        -- was taken apart, so the mod must never call them.
        GetBaseCampModelBelongTo = function()
            world.incubator_calls = (world.incubator_calls or 0) + 1
            return models[incubator.camp]
        end,
        GetTransform = function()
            world.incubator_calls = (world.incubator_calls or 0) + 1
            return { Translation = { X = 0.0, Y = 0.0, Z = 0.0 } }
        end,
    }
    if incubator.multi then
        fields.RepInfoArray = setmetatable({}, {
            __index = function(_, key)
                if key ~= "Items" then
                    return nil
                end
                local slots = {}
                for _, id in ipairs(incubator.ready or {}) do
                    slots[#slots + 1] = {
                        WorkProgress = object({ IsCompleted = function() return true end }),
                        PalEggData = object({}),
                        HatchedCharacterSaveParameter = hatched(id),
                    }
                end
                for _ = 1, incubator.waiting or 0 do
                    slots[#slots + 1] = {
                        WorkProgress = object({ IsCompleted = function() return false end }),
                        PalEggData = object({}),
                        HatchedCharacterSaveParameter = hatched(nil),
                    }
                end
                return slots
            end,
        })
    else
        fields.HatchedCharacterSaveParameter = setmetatable({}, {
            __index = function(_, key)
                if key == "CharacterID" then
                    return name((incubator.ready or {})[1] or "None")
                end
                return nil
            end,
        })
    end
    return object(fields)
end

function FakeAlerts.install(world, options)
    local utility = StaticFindObject(UTILITY_PATH)
    world.worker_reads, world.invader_reads = 0, 0
    for _, actor in ipairs(world.wild or {}) do
        local parameter = actor.CharacterParameterComponent.IndividualParameter
        parameter.IsRarePal = function() return actor.spec.lucky == true end
    end
    if not utility then
        return
    end

    world.camps = options.camps or {}
    local models = {}
    for index, camp in ipairs(world.camps) do
        models[index] = camp_model(camp, world)
    end
    if options.camps then
        local manager = object({
            GetBaseCampIds = function(_, out)
                for index in ipairs(models) do
                    out[index] = { index = index }
                end
            end,
            TryGetModel = function(_, id, out)
                out.OutModel = models[id.index]
                return out.OutModel ~= nil
            end,
            GetNearestBaseCamp = function() return models[1] end,
        })
        utility.GetBaseCampManager = function() return manager end
    end
    if options.invaders ~= false then
        utility.GetInvaderManager = function()
            world.invader_reads = world.invader_reads + 1
            return object({
                Incidents = {
                    ForEach = function(_, callback)
                        for index, camp in ipairs(world.camps) do
                            if camp.raid or camp.visitor then
                                callback(wrapped("guid"), wrapped(object({
                                    InvaderType = camp.raid and INVADER_ENEMY or VISITOR,
                                    bIsArrived = camp.raid == "arrived",
                                    GetTargetCampModel = function() return models[index] end,
                                })))
                            end
                        end
                    end,
                },
            })
        end
    end

    world.incubators = options.incubators or {}
    local singles, multis = {}, {}
    for _, incubator in ipairs(world.incubators) do
        local list = incubator.multi and multis or singles
        list[#list + 1] = incubator_model(incubator, models, world)
    end
    -- A new incubator, built while the mod is running: the game announces it.
    function world.build_incubator(incubator)
        world.incubators[#world.incubators + 1] = incubator
        local model = incubator_model(incubator, models, world)
        local list = incubator.multi and multis or singles
        list[#list + 1] = model
        world.announce("/Script/Pal." .. (incubator.multi and MULTI_CLASS or SINGLE_CLASS), model)
        return incubator
    end

    local previous = FindAllOf
    FindAllOf = function(class)
        if class == SINGLE_CLASS or class == MULTI_CLASS then
            world.searches[class] = (world.searches[class] or 0) + 1
            local list = class == SINGLE_CLASS and singles or multis
            return #list > 0 and list or nil
        end
        return previous(class)
    end
end

return FakeAlerts
