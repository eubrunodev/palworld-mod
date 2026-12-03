local FakeHunt = require("fake_hunt")
local FakeBreeding = require("fake_breeding")

local FakeGame = {}

local HUD_HOOK = "/Game/Pal/Blueprint/UI/BP_PalHUD_InGame.BP_PalHUD_InGame_C:ReceiveDrawHUD"
local KEY_NAMES = { "XBUTTON_ONE", "INS", "F8", "F9", "F10","UP_ARROW", "DOWN_ARROW", "LEFT_ARROW", "RIGHT_ARROW", "PAGE_UP", "PAGE_DOWN" }

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local STATICS_PATH = "/Script/Engine.Default__GameplayStatics"
local MONSTER_CLASS_PATH = "/Script/Pal.PalMonsterCharacter"
local SKILL_POWER = 50
local SUPPORT_SKILL = 30
local METER = 100.0

local addresses = 0

local function object(fields)
    addresses = addresses + 1
    fields.address = addresses
    fields.IsValid = function() return true end
    fields.GetAddress = function(self) return self.address end
    fields.HasAnyFlags = fields.HasAnyFlags or function() return false end
    fields.HasAnyInternalFlags = fields.HasAnyInternalFlags or function() return false end
    if fields.path and not fields.GetFName then
        local short = fields.path:match("%.([^%./]+)$") or fields.path
        fields.GetFName = function() return { ToString = function() return short end } end
    end
    return fields
end

local function wrapped(value)
    return { get = function() return value end }
end

local STEP_PROPERTIES = { MaxStepHeight = true, DefaultMaxStepHeight = true }

local function stepping(height, locked)
    if height == false then
        return nil
    end
    local heights = { MaxStepHeight = height or 45.0, DefaultMaxStepHeight = height or 45.0 }
    if not locked then
        return object(heights)
    end
    return setmetatable(object({}), {
        __index = heights,
        __newindex = function(self, key, value)
            if not STEP_PROPERTIES[key] then
                rawset(self, key, value)
            end
        end,
    })
end

local function name(value)
    return { ToString = function() return value end }
end

local function individual(spec)
    return object({
        SaveParameter = {
            CharacterID = name(spec.id),
            NickName = name(spec.nickname or ""),
            Level = spec.level,
            EquipWaza = spec.skills or {},
        },
        GetLevel = function() return spec.level end,
        IsDead = function() return spec.fainted == true end,
        GetEquipWaza = function() return spec.skills or {} end,
    })
end

local function character(spec, parameter)
    return object({
        spec = spec,
        K2_GetActorLocation = function() return { X = spec.x, Y = spec.y, Z = spec.z or 0.0 } end,
        CharacterParameterComponent = object({
            ElementType1 = spec.elements[1] or 0,
            ElementType2 = spec.elements[2] or 0,
            IndividualParameter = parameter,
            GetIndividualParameter = function() return parameter end,
            IsPlayersOtomo = function() return spec.own == true end,
            IsDead = function() return spec.fainted == true end,
        }),
    })
end

local function install_pals(world, options, pawn, controller)
    local species = {}
    local monsters = {}
    local summoned = nil

    local slots = {}
    for index, spec in ipairs(options.party or {}) do
        species[spec.id] = spec.elements
        local parameter = individual(spec)
        local actor = nil
        if spec.summoned then
            spec.own, spec.x, spec.y = true, world.x + 2.0 * METER, world.y
            actor = character(spec, parameter)
            summoned = actor
            monsters[#monsters + 1] = actor
        end
        local handle = object({
            TryGetIndividualParameter = function() return parameter end,
            TryGetIndividualActor = function() return actor end,
        })
        slots[index - 1] = object({ GetHandle = function() return handle end })
    end
    local empty_slot = object({ GetHandle = function() return nil end })
    local holder = object({
        GetMaxOtomoNum = function() return 5 end,
        GetOtomoIndividualCharacterSlot = function(_, index) return slots[index] or empty_slot end,
        TryGetSpawnedOtomo = function() return summoned end,
        IsControlledByPlayer = function() return true end,
    })

    world.wild = {}
    for index, spec in ipairs(options.wild or {}) do
        species[spec.id] = spec.elements
        spec.x = world.x + (spec.ahead or 10.0) * METER
        spec.y = world.y + (spec.side or 0.0) * METER
        local actor = character(spec, individual(spec))
        world.wild[index] = actor
        monsters[#monsters + 1] = actor
    end

    local database = object({
        GetElementType = function(_, row, first, second)
            local elements = species[row:ToString()] or {}
            first.Element1 = elements[1] or 0
            second.Element2 = elements[2] or 0
        end,
        GetLocalizedCharacterName = function(_, id, out)
            local known = (options.localized or {})[id:ToString()]
            if not known then
                error("no localized name")
            end
            out.OutText = name(known)
        end,
    })
    local skill_rows = object({
        ForEachRow = function(_, callback)
            for element = 1, 9 do
                callback("Row" .. element, { WazaType = 10 + element, Element = element, Power = SKILL_POWER })
            end
            callback("Support", { WazaType = SUPPORT_SKILL, Element = 2, Power = 0 })
        end,
    })
    local skills = object({ WazaDataTable = skill_rows })
    local utility = object({
        GetOtomoHolderComponent = function()
            if options.holder == false or options.holder == "search" then
                return nil
            end
            return holder
        end,
        GetDatabaseCharacterParameter = function() return database end,
        GetWazaDatabase = function()
            if options.skills == false then
                return nil
            end
            return skills
        end,
        IsBaseCampPal = function(_, actor) return actor.spec ~= nil and actor.spec.base == true end,
        IsPalMonster = function(_, actor) return actor.spec ~= nil and actor.spec.human ~= true end,
        GetCharacterIDFromCharacter = function(_, actor) return name(actor.spec.id) end,
        GetLocalRecordData = function()
            if options.record == false then
                return nil
            end
            local flags = setmetatable({}, {
                __index = function(_, key)
                    if key ~= "Items" then
                        return nil
                    end
                    local entries = {}
                    for _, id in ipairs(world.unlocked) do
                        entries[#entries + 1] = { Key = name(id), Value = true }
                    end
                    for _, id in ipairs(options.locked or {}) do
                        entries[#entries + 1] = { Key = name(id), Value = false }
                    end
                    return entries
                end,
            })
            return object({ FastTravelPointUnlockFlag = flags })
        end,
        GetLocationManager = function()
            if not (options.locations or options.bases) then
                return nil
            end
            -- A location is one object for as long as it exists, as in the game.
            world.location_objects = world.location_objects or {}
            local made = world.location_objects
            local function location(kind, id, shown)
                local key = kind .. ":" .. id
                if not made[key] then
                    made[key] = { shown = shown }
                    made[key].object = wrapped(object({
                        GetType = function() return kind end,
                        FastTravelPointID = name(id),
                        ShouldDisplay = function() return made[key].shown end,
                    }))
                end
                made[key].shown = shown
                return made[key].object
            end
            local function base_location(base)
                if not made[base] then
                    made[base] = wrapped(object({
                        GetType = function() return 4 end,
                        GetLocation = function() return { X = base.x, Y = base.y, Z = base.z or 0.0 } end,
                        IsSameGuildWithPlayer = function() return base.foreign ~= true end,
                        IsEnableFastTravel = function() return base.closed ~= true end,
                    }))
                end
                return made[base]
            end
            return object({
                LocationMapCombined = {
                    ForEach = function(_, callback)
                        world.location_walks = world.location_walks + 1
                        callback(wrapped("guid"), location(4, "None", true))
                        for _, base in ipairs(world.bases) do
                            callback(wrapped("guid"), base_location(base))
                        end
                        if not options.locations then
                            return
                        end
                        for _, id in ipairs(world.unlocked) do
                            callback(wrapped("guid"), location(3, id, true))
                        end
                        for _, id in ipairs(options.locked or {}) do
                            callback(wrapped("guid"), location(3, id, false))
                        end
                    end,
                },
            })
        end,
        GetLocalPlayerUID = function() return { A = 1, B = 2, C = 3, D = 4 } end,
        GetOptionWorldSettings = function()
            world.oversized_calls = world.oversized_calls + 1
            error("GetOptionWorldSettings needs 534 bytes of parameters and closes the game under UE4SS")
        end,
        GetBaseCampManager = function()
            if options.base_manager == false then
                return nil
            end
            local models = {}
            for index, base in ipairs(options.base_models or world.bases) do
                models[index] = object({
                    GetTransform = function() return { Translation = { X = base.x, Y = base.y, Z = base.z or 0.0 } } end,
                    GetBaseCampName = function() return name(base.name or "") end,
                    x = base.x,
                    y = base.y,
                })
            end
            if #models == 0 and not options.base_models then
                return nil
            end
            return object({
                GetBaseCampIds = function(_, out)
                    for index in ipairs(models) do
                        out[index] = { index = index }
                    end
                end,
                TryGetModel = function(_, id, out)
                    out.OutModel = models[id.index]
                    return out.OutModel ~= nil
                end,
                GetNearestBaseCamp = function(_, position)
                    local best, best_distance
                    for _, model in ipairs(models) do
                        local distance = (model.x - position.X) ^ 2 + (model.y - position.Y) ^ 2
                        if not best_distance or distance < best_distance then
                            best, best_distance = model, distance
                        end
                    end
                    return best
                end,
            })
        end,
        GetBattleManager = function()
            if options.battle == false then
                return nil
            end
            return object({
                GetConflictEnemies = function(_, _, out)
                    for index, actor in ipairs(world.fighting) do
                        out[index] = actor
                    end
                    return #world.fighting > 0
                end,
            })
        end,
    })
    if options.pal_list ~= false then
        utility.GetPalCharacters = function(_, _, out)
            world.listings.game = world.listings.game + 1
            for index, actor in ipairs(monsters) do
                out[index] = wrapped(actor)
            end
        end
    end
    local statics = nil
    if options.actor_list ~= false then
        statics = object({
            GetAllActorsOfClass = function(_, _, class, out)
                assert(class.path == MONSTER_CLASS_PATH, "unexpected actor class")
                world.listings.engine = world.listings.engine + 1
                for index, actor in ipairs(monsters) do
                    out[index] = actor
                end
            end,
        })
    end
    if options.game_chart then
        utility.GetElementMultiplay = function(_, _, attack, first, second)
            return options.game_chart(attack, first, second)
        end
    end

    local player_component = object({})
    if options.reticle ~= false then
        player_component.GetReticleTargetActor = function() return world.aimed end
    end
    pawn.CharacterParameterComponent = player_component
    controller.PlayerCameraManager = object({
        GetCameraLocation = function() return { X = world.x, Y = world.y, Z = world.z } end,
        GetCameraRotation = function() return { Pitch = 0.0, Yaw = world.yaw, Roll = 0.0 } end,
    })

    function world.aim(index)
        world.aimed = index and world.wild[index] or nil
    end

    function world.fight(index)
        world.fighting = index and { world.wild[index] } or {}
    end

    world.unlocked = {}
    for _, id in ipairs(options.unlocked or {}) do
        world.unlocked[#world.unlocked + 1] = id
    end
    world.bases = {}
    for _, base in ipairs(options.bases or {}) do
        world.bases[#world.bases + 1] = base
    end

    function world.teleport(x, y, loading_frames)
        controller.Pawn = nil
        for _ = 1, loading_frames or 0 do
            world.frame()
        end
        world.x, world.y = x, y
        controller.Pawn = pawn
    end

    return {
        utility = options.utility ~= false and utility or nil,
        statics = statics,
        monster_class = object({ path = MONSTER_CLASS_PATH }),
        monsters = monsters,
        holders = options.holder ~= false and { holder } or {},
    }
end

function FakeGame.install(options)
    local world = {
        time = 100.0,
        x = options.x,
        y = options.y,
        z = options.z or 0.0,
        yaw = options.yaw or 0.0,
        pitch = options.pitch or 0.0,
        speed = options.speed or 600.0,
        climb_speed = options.climb_speed or 400.0,
        blocked = options.blocked == true,
        mounted = options.mounted == true,
        jumps = 0,
        oversized_calls = 0,
        sync_loads = 0,
        lookups_while_drawing = 0,
        location_walks = 0,
        loads_while_drawing = 0,
        loaded_textures = {},
        game_thread = {},
        drawing = false,
        pad = { down = {}, pressed = {}, since = {}, analog = {} },
        input_disabled = false,
        controller_searches = 0,
        texts = {},
        rects = 0,
        lines = 0,
        textures = {},
        searches = {},
        listings = { game = 0, engine = 0 },
        fighting = {},
        hooks = {},
        binds = {},
        files = options.files or {},
        logs = {},
    }

    world.movement = {
        player = stepping(options.step_height, options.steps_locked),
        mount = stepping(options.mount_step_height),
    }
    local mount = object({
        CharacterMovement = world.movement.mount,
        AddMovementInput = function(_, direction) world.input = direction end,
    })
    local pawn = object({
        CharacterMovement = world.movement.player,
        K2_GetActorLocation = function() return { X = world.x, Y = world.y, Z = world.z } end,
        AddMovementInput = function(_, direction) world.input = direction end,
        Jump = function() world.jumps = world.jumps + 1 end,
        GetAttachParentActor = function()
            if world.mounted then
                return mount
            end
            return { IsValid = function() return false end }
        end,
        DisableInput = function() world.input_disabled = true end,
        EnableInput = function() world.input_disabled = false end,
    })
    local controller = object({
        Pawn = pawn,
        GetControlRotation = function() return { Pitch = world.pitch, Yaw = world.yaw, Roll = 0.0 } end,
        SetControlRotation = function(_, rotation) world.yaw = rotation.Yaw end,
        DisableInput = function() world.controller_input_disabled = true end,
        EnableInput = function() world.controller_input_disabled = false end,
    })
    if options.pad ~= false then
        local function key_name(key)
            return key.KeyName:ToString()
        end
        controller.IsInputKeyDown = function(_, key) return world.pad.down[key_name(key)] == true end
        controller.WasInputKeyJustPressed = function(_, key) return world.pad.pressed[key_name(key)] == true end
        controller.GetInputKeyTimeDown = function(_, key)
            local since = world.pad.since[key_name(key)]
            return since and world.time - since or 0.0
        end
        controller.GetInputAnalogKeyState = function(_, key) return world.pad.analog[key_name(key)] or 0.0 end
    end
    local hud = object({
        PlayerOwner = options.hud_owner ~= false and controller or nil,
        Canvas = object({
            K2_TextSize = function(_, _, text, scale)
                world.text_measures = (world.text_measures or 0) + 1
                return { X = #text * 9.0 * scale.X, Y = 20.0 * scale.Y }
            end,
        }),
        DrawRect = function() world.rects = world.rects + 1 end,
        DrawLine = function() world.lines = world.lines + 1 end,
        DrawText = function(_, text) world.texts[#world.texts + 1] = text end,
        DrawTexture = function(_, texture)
            if texture.reused then
                world.stale_draws = world.stale_draws + 1
            end
            if world.textures_half_loaded then
                world.half_loaded_draws = world.half_loaded_draws + 1
            end
            world.textures[#world.textures + 1] = texture.path
        end,
    })

    -- A texture handle. world.reuse_textures() simulates the game collecting every texture
    -- and giving the memory to other objects: old handles stay valid but carry another name.
    -- world.textures_half_loaded makes every texture report the flags of a texture still loading.
    world.stale_draws, world.half_loaded_draws = 0, 0
    local handles = {}
    local function texture(path)
        local short = path:match("%.([^%./]+)$") or path
        local handle = object({
            path = path,
            HasAnyFlags = function() return world.textures_half_loaded == true end,
        })
        handle.GetFName = function(self)
            local current = self.reused and "SomeOtherObject" or short
            return { ToString = function() return current end }
        end
        handles[#handles + 1] = handle
        return handle
    end
    function world.reuse_textures()
        for _, handle in ipairs(handles) do
            handle.reused = true
        end
    end

    local pals = install_pals(world, options, pawn, controller)

    FName = name
    Key = {}
    for _, key_name in ipairs(KEY_NAMES) do
        Key[key_name] = key_name
    end
    ModifierKey = { SHIFT = "SHIFT", CONTROL = "CONTROL", ALT = "ALT" }
    RegisterKeyBind = function(code, _, callback) world.binds[code] = callback end
    RegisterHook = function(name, callback)
        world.hooks[name] = callback
        return 1, 2
    end
    -- The game announces a new object of a watched class to whoever asked for that class.
    world.watched = {}
    NotifyOnNewObject = function(class, callback)
        if options.announcements == false then
            error("NotifyOnNewObject is not available")
        end
        world.watched[class] = world.watched[class] or {}
        table.insert(world.watched[class], callback)
    end
    function world.announce(class, created)
        for _, callback in ipairs(world.watched[class] or {}) do
            callback(created)
        end
    end
    local option_subsystem = object({
        OptionWorldSettings = {
            bEnableFastTravel = options.fast_travel ~= false,
            bEnableFastTravelOnlyBaseCamp = options.only_bases == true,
        },
        KeyboardSettings = { MouseSensitivity = 1.0, bIsToggleInteract = options.toggle_interact == true },
        PadSettings = { bEnableVibration = true },
    })
    if options.toggle_option == false then
        option_subsystem.KeyboardSettings.bIsToggleInteract = nil
    end
    world.game_options = option_subsystem
    FindFirstOf = function(class)
        if class == "PalOptionSubsystem" and options.world_settings ~= false then
            return option_subsystem
        end
        return nil
    end
    ExecuteWithDelay = function() end
    -- UE4SS runs these at the next engine tick, before the frame is drawn.
    ExecuteInGameThread = function(callback) world.game_thread[#world.game_thread + 1] = callback end
    if options.game_thread == false then
        ExecuteInGameThread = nil
    end
    FindAllOf = function(class)
        if class == "Font" then
            return { object({
                GetFullName = function() return "Font /Game/Pal/Font/Main.Main" end,
                GetFName = function() return { ToString = function() return "Main" end } end,
            }) }
        end
        world.searches[class] = (world.searches[class] or 0) + 1
        if class == "PalMonsterCharacter" then
            if options.search == false then
                error("object search unavailable")
            end
            return pals.monsters
        end
        if class == "PalOtomoHolderComponentBase" then
            return pals.holders
        end
        return {}
    end
    StaticFindObject = function(path)
        if world.drawing and path:find("/Texture", 1, true) then
            world.lookups_while_drawing = world.lookups_while_drawing + 1
        end
        if path == UTILITY_PATH then
            return pals.utility
        end
        if path == STATICS_PATH then
            return pals.statics
        end
        if path == MONSTER_CLASS_PATH then
            return pals.monster_class
        end
        if options.textures == false then
            return nil
        end
        if options.textures == "later" and not world.textures_in_memory and not world.loaded_textures[path] then
            return nil
        end
        return texture(path)
    end
    LoadAsset = function(path)
        world.sync_loads = world.sync_loads + 1
        if world.drawing then
            world.loads_while_drawing = world.loads_while_drawing + 1
        end
        if options.textures == false then
            return nil
        end
        if options.textures == "later" and not world.loaded_textures[path] then
            -- Reading a texture from disk takes a few milliseconds of the game's time.
            world.time = world.time + 0.004
        end
        world.loaded_textures[path] = true
        return texture(path)
    end
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
    os.clock = function() return world.time end
    io.open = function(path, mode)
        if mode == "w" then
            return {
                write = function(_, text) world.files[path] = text end,
                close = function() end,
            }
        end
        local text = world.files[path]
        if not text then
            return nil
        end
        return {
            read = function() return text end,
            close = function() end,
        }
    end
    package.loaded.UEHelpers = {
        GetPlayerController = function()
            world.controller_searches = world.controller_searches + 1
            return controller
        end,
    }

    function world.respawn()
        world.movement.player = stepping(options.step_height, options.steps_locked)
        pawn.CharacterMovement = world.movement.player
    end

    function world.press(code)
        local callback = world.binds[code]
        assert(callback, "no key bound for " .. tostring(code))
        callback()
    end

    -- Controller buttons, by Unreal key name. A tap is seen as "just pressed" for one frame.
    function world.tap(button)
        world.pad.pressed[button] = true
    end

    function world.hold(button)
        world.pad.down[button] = true
        world.pad.pressed[button] = true
        world.pad.since[button] = world.time
    end

    function world.release(button)
        world.pad.down[button] = nil
        world.pad.since[button] = nil
    end

    function world.axis(name, value)
        world.pad.analog[name] = value
    end

    function world.frame(elapsed)
        world.time = world.time + (elapsed or 1.0 / 60.0)
        local ticked = world.game_thread
        world.game_thread = {}
        for _, callback in ipairs(ticked) do
            callback()
        end
        world.texts, world.rects, world.lines, world.textures = {}, 0, 0, {}
        world.input = nil
        world.drawing = true
        world.hooks[HUD_HOOK](wrapped(hud), wrapped(1920), wrapped(1080))
        world.drawing = false
        world.pad.pressed = {}
        if world.input then
            local step = elapsed or 1.0 / 60.0
            if not world.blocked then
                world.x = world.x + world.input.X * world.speed * step
                world.y = world.y + world.input.Y * world.speed * step
            end
            world.z = world.z + world.input.Z * world.climb_speed * step
        end
    end

    function world.run(seconds, stop_when)
        local frames = math.floor(seconds * 60.0)
        for _ = 1, frames do
            world.frame()
            if stop_when and stop_when() then
                return true
            end
        end
        return false
    end

    function world.shows(fragment)
        for _, text in ipairs(world.texts) do
            if text:find(fragment, 1, true) then
                return true
            end
        end
        return false
    end

    function world.saved()
        for path, text in pairs(world.files) do
            if path:find("settings.txt", 1, true) then
                return text
            end
        end
        return nil
    end

    FakeHunt.install(world, options, { pawn = pawn, controller = controller, pals = pals })
    FakeBreeding.install(world, options)
    return world
end

function FakeGame.load_mod(root)
    for name in pairs(package.loaded) do
        if name:find("^encosted%.") then
            package.loaded[name] = nil
        end
    end
    dofile(root .. "/src/EncostedMenu/Scripts/main.lua")
end

return FakeGame
