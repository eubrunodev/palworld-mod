local FakeDungeons = {}

local METER = 100.0
local SUBSYSTEM_CLASS = "PalDungeonWorldSubsystem"
local MODEL_PATH = "/Script/Pal.Default__PalDungeonInstanceModel"
local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local ORIGIN = { X = 0.0, Y = 0.0, Z = 0.0 }

local function valid()
    return true
end

local function name(value)
    return { ToString = function() return value end }
end

local function wrapped(value)
    return { get = function() return value end }
end

local function map_of(pairs_now)
    return {
        ForEach = function(_, callback)
            for _, pair in ipairs(pairs_now()) do
                callback(wrapped(pair[1]), wrapped(pair[2]))
            end
        end,
    }
end

function FakeDungeons.install(world, options)
    local serial = 0
    local function guid()
        serial = serial + 1
        return { A = serial, B = -1, C = 0, D = 7 }
    end
    local markers = {}
    world.dungeons, world.pins, world.subsystem_searches, world.dungeon_name_reads = {}, {}, 0, 0
    world.player_level = options.player_level or 30

    function world.open_dungeon(spec)
        local id, marker = guid(), guid()
        local spot = { X = world.x + (spec.north or 0.0) * METER, Y = world.y + (spec.east or 0.0) * METER, Z = 0.0 }
        local model = {
            IsValid = valid,
            GetAddress = function() return 0x5000 + id.A end,
            Level = spec.level,
            DungeonInstanceId = id,
            MarkerPointId = marker,
            GetLevel = function() return spec.level end,
            GetDungeonNameText = function()
                world.dungeon_name_reads = world.dungeon_name_reads + 1
                return name(spec.name or "")
            end,
            GetBossState = function() return spec.defeated and 1 or 0 end,
            GetDisappearTimeAt = function() return { Seconds = spec.seconds } end,
            GetFullName = function()
                return (spec.fixed and "PalDungeonInstanceModelFixedDungeon" or "PalDungeonInstanceModel") .. " /Engine/Transient.Dungeon"
            end,
        }
        if spec.position == "transform" then
            model.RepFieldWarpPointLocation = ORIGIN
            model.FieldWarpPointTransform = { Translation = spot }
        elseif spec.position == "marker" then
            model.RepFieldWarpPointLocation = ORIGIN
            markers[#markers + 1] = { marker, { Transform = { Translation = spot } } }
        elseif spec.position ~= "none" then
            model.RepFieldWarpPointLocation = spot
        end
        world.dungeons[#world.dungeons + 1] = { id = id, model = model, spot = spot }
        return spot
    end

    function world.close_dungeon(index)
        table.remove(world.dungeons, index)
    end

    for _, spec in ipairs(options.dungeons or {}) do
        world.open_dungeon(spec)
    end

    local subsystem = {
        IsValid = valid,
        InstanceModelMap = map_of(function()
            local list = {}
            for _, dungeon in ipairs(world.dungeons) do
                list[#list + 1] = { dungeon.id, dungeon.model }
            end
            return list
        end),
        MarkerPointDataMap = map_of(function() return markers end),
    }
    local find_first = FindFirstOf
    FindFirstOf = function(class)
        if class ~= SUBSYSTEM_CLASS then
            return find_first(class)
        end
        world.subsystem_searches = world.subsystem_searches + 1
        if options.dungeons == false then
            return nil
        end
        return subsystem
    end

    local model_tool = {
        IsValid = valid,
        CalcDisappearRemainSeconds = function(_, _, at) return at.Seconds end,
    }
    local find = StaticFindObject
    StaticFindObject = function(path)
        if path == MODEL_PATH then
            return model_tool
        end
        return find(path)
    end

    local controller = package.loaded.UEHelpers.GetPlayerController()
    local component = controller.Pawn.CharacterParameterComponent
    if options.player_level ~= false then
        component.GetIndividualParameter = function()
            return { IsValid = valid, GetLevel = function() return world.player_level end }
        end
    end

    local utility = find(UTILITY_PATH)
    if utility then
        local original = utility.GetLocationManager
        utility.GetLocationManager = function(...)
            local manager = original and original(...) or { IsValid = valid }
            if options.pins == false then
                return manager
            end
            manager.AddLocalCustomMarker = function(_, location, icon)
                local key = guid()
                world.pins[#world.pins + 1] = { key = key, x = location.X, y = location.Y, z = location.Z, icon = icon }
                return key
            end
            manager.RemoveLocalCustomMarker = function(_, key)
                for index, pin in ipairs(world.pins) do
                    if pin.key == key then
                        table.remove(world.pins, index)
                        return
                    end
                end
                error("unknown marker")
            end
            if options.pin_list ~= false then
                manager.CustomMarkers = map_of(function()
                    local list = {}
                    for _, pin in ipairs(world.pins) do
                        list[#list + 1] = { pin.key, { IconLocation = { X = pin.x, Y = pin.y, Z = pin.z }, IconType = pin.icon } }
                    end
                    return list
                end)
            end
            return manager
        end
    end

    function world.place_pin(x, y)
        world.pins[#world.pins + 1] = { key = guid(), x = x, y = y, z = 0.0, icon = 3 }
    end

    return world
end

return FakeDungeons
