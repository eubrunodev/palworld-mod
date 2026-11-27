local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")
local Targeting = require("encosted.domain.targeting")

local Pals = {}

local attempt, usable = Unreal.attempt, Unreal.usable
local text, number, items, vector, default_object = Unreal.text, Unreal.number, Unreal.items, Unreal.vector, Unreal.default_object

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local STATICS_PATH = "/Script/Engine.Default__GameplayStatics"
local MONSTER_CLASS_PATH = "/Script/Pal.PalMonsterCharacter"
local MONSTER_CLASS = "PalMonsterCharacter"
local HOLDER_CLASS = "PalOtomoHolderComponentBase"
local DEFAULT_PARTY_SIZE, LARGEST_PARTY_SIZE = 5, 10
local PARTY_INTERVAL = 1.0
local TARGET_INTERVALS = { auto = 0.2, aim = 0.2, view = 0.5 }
local VIEW_INTERVAL = 0.5
local SEARCH_INTERVAL = 5.0
local RETRY_INTERVAL = 30.0
local ELEMENT_IDS = { "neutral", "fire", "water", "grass", "electric", "ice", "ground", "dark", "dragon" }
local ELEMENT_NUMBERS = {}
for number, id in ipairs(ELEMENT_IDS) do
    ELEMENT_NUMBERS[id] = number
end

local searched_monsters, search_worked, monsters_searched_at = nil, false, -SEARCH_INTERVAL
local fallback_holder, holder_searched_at = nil, -RETRY_INTERVAL
local species_elements, species_names = {}, {}
local skill_table, skills_checked_at = nil, -RETRY_INTERVAL
local chart_trusted, chart_failed_at = false, -RETRY_INTERVAL
local state = {}

local function note(key, message)
    Journal.note("battle", key, message)
end

local function same(first, second)
    if not (first and second) then
        return false
    end
    local a = attempt(function() return first:GetAddress() end)
    local b = attempt(function() return second:GetAddress() end)
    return a ~= nil and a == b
end

local function utility()
    return default_object(UTILITY_PATH)
end

local function distance_between(a, b)
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function location_of(actor)
    return vector(attempt(function() return actor:K2_GetActorLocation() end))
end

local function database(context)
    local tool = utility()
    local found = tool and attempt(function() return tool:GetDatabaseCharacterParameter(context) end)
    return usable(found) and found or nil
end

local function element_list(first, second)
    local list = {}
    for _, value in ipairs({ number(first) or 0, number(second) or 0 }) do
        local id = ELEMENT_IDS[value]
        if id and id ~= list[1] then
            list[#list + 1] = id
        end
    end
    return list
end

local function component_of(actor)
    local component = actor and attempt(function() return actor.CharacterParameterComponent end)
    return usable(component) and component or nil
end

local function actor_elements(actor)
    local component = component_of(actor)
    if not component then
        return nil
    end
    return element_list(
        attempt(function() return component.ElementType1 end),
        attempt(function() return component.ElementType2 end)
    )
end

local function database_elements(id, context)
    local source = database(context)
    if not source then
        return nil
    end
    local first, second = {}, {}
    if attempt(function()
        source:GetElementType(FName(id), first, second)
        return true
    end) then
        local list = element_list(first.Element1, second.Element2)
        if #list > 0 then
            return list
        end
    end
    local row = attempt(function() return source.MonsterParameterDataTable:FindRow(id) end)
    if row then
        return element_list(
            attempt(function() return row.ElementType1 end),
            attempt(function() return row.ElementType2 end)
        )
    end
    return nil
end

local function elements_of(id, actor, context)
    local known = species_elements[id]
    if known then
        return known
    end
    local list = actor_elements(actor)
    if not list or #list == 0 then
        list = database_elements(id, context)
    end
    if list and #list > 0 then
        species_elements[id] = list
        note("elements", "Pal elements readable")
        return list
    end
    note("elements:" .. id, "Pal elements not readable for " .. id)
    return {}
end

local function name_of(id, context)
    local known = species_names[id]
    if known ~= nil then
        return known or nil
    end
    local source = database(context)
    if not source then
        return nil
    end
    local out = {}
    local found = nil
    if attempt(function()
        source:GetLocalizedCharacterName(FName(id), out)
        return true
    end) then
        found = text(out.OutText)
    end
    if found == "" or found == "None" then
        found = nil
    end
    species_names[id] = found or false
    return found
end

local function skills_known(context, now)
    if skill_table then
        return skill_table
    end
    if now - skills_checked_at < RETRY_INTERVAL then
        return nil
    end
    skills_checked_at = now
    local tool = utility()
    local source = tool and attempt(function() return tool:GetWazaDatabase(context) end)
    local rows = usable(source) and attempt(function() return source.WazaDataTable end)
    local built, count = {}, 0
    if usable(rows) then
        attempt(function()
            rows:ForEachRow(function(_, row)
                local id = attempt(function() return number(row.WazaType) end)
                local element = ELEMENT_IDS[attempt(function() return number(row.Element) end) or 0]
                if id and element then
                    built[id] = { element = element, power = attempt(function() return number(row.Power) end) or 0 }
                    count = count + 1
                end
            end)
        end)
    end
    if count > 0 then
        skill_table = built
        note("skills", string.format("skill table loaded, %d skills", count))
    else
        note("skills", "skill table not readable, using Pal elements instead of equipped skills")
    end
    return skill_table
end

local function skills_of(parameter, save, context, now)
    local known = skills_known(context, now)
    if not known then
        return nil
    end
    local equipped = attempt(function() return parameter:GetEquipWaza() end)
    if equipped == nil and save then
        equipped = attempt(function() return save.EquipWaza end)
    end
    local list = {}
    for _, value in ipairs(items(equipped)) do
        local skill = known[tonumber(value) or -1]
        if skill then
            list[#list + 1] = skill
        end
    end
    return list
end

local function describe(parameter, actor, context, now)
    local save = attempt(function() return parameter.SaveParameter end)
    local id = save and text(attempt(function() return save.CharacterID end))
    if (not id or id == "" or id == "None") and actor then
        local tool = utility()
        id = tool and text(attempt(function() return tool:GetCharacterIDFromCharacter(actor) end))
    end
    if not id or id == "" or id == "None" then
        return nil
    end
    local nickname = save and text(attempt(function() return save.NickName end))
    if nickname == "" then
        nickname = nil
    end
    local level = number(attempt(function() return parameter:GetLevel() end))
    if not level and save then
        level = number(attempt(function() return save.Level end))
    end
    return {
        id = id,
        name = name_of(id, context),
        nickname = nickname,
        level = level,
        elements = elements_of(id, actor, context),
        skills = skills_of(parameter, save, context, now),
        fainted = attempt(function() return parameter:IsDead() end) == true,
    }
end

local function find_holder(context, now)
    local tool = utility()
    local found = tool and attempt(function() return tool:GetOtomoHolderComponent(context) end)
    if usable(found) then
        return found
    end
    if usable(fallback_holder) then
        return fallback_holder
    end
    fallback_holder = nil
    if now - holder_searched_at < RETRY_INTERVAL then
        return nil
    end
    holder_searched_at = now
    for _, candidate in ipairs(attempt(function() return FindAllOf(HOLDER_CLASS) end) or {}) do
        if usable(candidate) and attempt(function() return candidate:IsControlledByPlayer() end) == true then
            fallback_holder = candidate
            return candidate
        end
    end
    return nil
end

local function read_party(context, now)
    local holder = find_holder(context, now)
    if not holder then
        note("party", "party not readable, Pal holder component not found")
        return nil
    end
    local size = number(attempt(function() return holder:GetMaxOtomoNum() end))
    if not size or size < 1 or size > LARGEST_PARTY_SIZE then
        size = DEFAULT_PARTY_SIZE
    end
    local summoned = attempt(function() return holder:TryGetSpawnedOtomo() end)
    local party = {}
    for index = 0, size - 1 do
        local slot = attempt(function() return holder:GetOtomoIndividualCharacterSlot(index) end)
        local handle = usable(slot) and attempt(function() return slot:GetHandle() end)
        local parameter = usable(handle) and attempt(function() return handle:TryGetIndividualParameter() end)
        if usable(parameter) then
            local actor = attempt(function() return handle:TryGetIndividualActor() end)
            if not usable(actor) then
                actor = nil
            end
            local pal = describe(parameter, actor, context, now)
            if pal then
                pal.slot = index + 1
                pal.active = same(actor, summoned)
                party[#party + 1] = pal
            end
        end
    end
    note("party", "party readable")
    return party
end

local function describe_target(actor, pawn, context, now)
    if not usable(actor) or same(actor, pawn) then
        return nil
    end
    local component = component_of(actor)
    if not component then
        return nil
    end
    if attempt(function() return component:IsPlayersOtomo() end) == true then
        return nil
    end
    local tool = utility()
    if tool and attempt(function() return tool:IsBaseCampPal(actor) end) == true then
        return nil
    end
    if attempt(function() return component:IsDead() end) == true then
        return nil
    end
    local parameter = attempt(function() return component:GetIndividualParameter() end)
    if not usable(parameter) then
        parameter = attempt(function() return component.IndividualParameter end)
    end
    if not usable(parameter) then
        return nil
    end
    return describe(parameter, actor, context, now)
end

local function aimed(pawn)
    local component = component_of(pawn)
    if not component then
        note("aim", "aim target not readable, player parameter component not found")
        return nil, false
    end
    local ok, actor = pcall(function() return component:GetReticleTargetActor() end)
    if not ok then
        ok, actor = pcall(function() return component.ReticleTargetActor:get() end)
    end
    if ok then
        note("aim", "aim target readable")
        return actor, true
    end
    note("aim", "aim target not readable")
    return nil, false
end

local function fighting(pawn, context, now)
    local tool = utility()
    local manager = tool and attempt(function() return tool:GetBattleManager(context) end)
    local enemies = {}
    if not (usable(manager) and attempt(function()
        manager:GetConflictEnemies(pawn, enemies, false)
        return true
    end)) then
        note("fight", "enemies in battle not readable")
        return nil, false
    end
    note("fight", "enemies in battle readable")
    local origin = location_of(pawn)
    local nearby = {}
    for _, actor in ipairs(items(enemies)) do
        local location = usable(actor) and location_of(actor)
        if location then
            nearby[#nearby + 1] = { actor = actor, distance = origin and distance_between(origin, location) or 0.0 }
        end
    end
    table.sort(nearby, function(a, b) return a.distance < b.distance end)
    for _, enemy in ipairs(nearby) do
        local target = describe_target(enemy.actor, pawn, context, now)
        if target then
            return target, true
        end
    end
    return nil, true
end

local function listed_monsters(context)
    local tool = utility()
    local listed = {}
    if tool and attempt(function()
        tool:GetPalCharacters(context, listed)
        return true
    end) then
        listed = items(listed)
        if #listed > 0 then
            return listed
        end
    end
    local statics, class = default_object(STATICS_PATH), default_object(MONSTER_CLASS_PATH)
    listed = {}
    if statics and class and attempt(function()
        statics:GetAllActorsOfClass(context, class, listed)
        return true
    end) then
        listed = items(listed)
        if #listed > 0 then
            return listed
        end
    end
    return nil
end

local function monsters(context, now)
    local listed = listed_monsters(context)
    if listed then
        note("view", "Pals in view readable")
        return listed, true
    end
    if now < monsters_searched_at or now - monsters_searched_at >= SEARCH_INTERVAL then
        monsters_searched_at = now
        local ok, found = pcall(FindAllOf, MONSTER_CLASS)
        searched_monsters, search_worked = ok and found or nil, ok
        if ok and found then
            note("view", "Pals in view readable by object search")
        elseif not ok then
            note("view", "Pals in view not readable")
        end
    end
    return searched_monsters or {}, search_worked
end

local function is_monster(actor)
    local tool = utility()
    if not tool then
        return true
    end
    local ok, result = pcall(function() return tool:IsPalMonster(actor) end)
    return not ok or result ~= false
end

local function camera(controller, pawn)
    local origin, rotation
    local manager = attempt(function() return controller.PlayerCameraManager end)
    if usable(manager) then
        origin = vector(attempt(function() return manager:GetCameraLocation() end))
        rotation = attempt(function() return manager:GetCameraRotation() end)
    end
    local yaw = rotation and attempt(function() return rotation.Yaw end)
    if not (origin and type(yaw) == "number") then
        origin = vector(attempt(function() return pawn:K2_GetActorLocation() end))
        rotation = attempt(function() return controller:GetControlRotation() end)
        yaw = rotation and attempt(function() return rotation.Yaw end)
    end
    if not (origin and type(yaw) == "number") then
        return nil
    end
    local pitch = attempt(function() return rotation.Pitch end)
    return origin, Targeting.direction(yaw, type(pitch) == "number" and pitch or 0.0)
end

local function viewed(controller, pawn, now)
    local origin, forward = camera(controller, pawn)
    if not origin then
        note("camera", "camera not readable")
        return nil, false
    end
    local listed, readable = monsters(controller, now)
    local candidates = {}
    for _, actor in ipairs(listed) do
        local location = usable(actor) and location_of(actor)
        if location then
            location.actor = actor
            candidates[#candidates + 1] = location
        end
    end
    for _, ranked in ipairs(Targeting.rank(origin, forward, candidates)) do
        local actor = ranked.candidate.actor
        local target = is_monster(actor) and describe_target(actor, pawn, controller, now)
        if target then
            return target, true
        end
    end
    return nil, readable
end

local function due(last, now, interval)
    return not last or now < last or now - last >= interval
end

local function find_target(source, controller, pawn, now)
    local readable = false
    if source ~= "view" then
        local actor, ok = aimed(pawn)
        readable = ok
        local target = describe_target(actor, pawn, controller, now)
        if target or source == "aim" then
            return target, readable
        end
        local enemy, fight_readable = fighting(pawn, controller, now)
        if enemy then
            return enemy, true
        end
        readable = readable or fight_readable
    end
    if source ~= state.source or due(state.view_at, now, VIEW_INTERVAL) then
        state.view_at = now
        state.view_target, state.view_readable = viewed(controller, pawn, now)
    end
    return state.view_target, readable or state.view_readable == true
end

local function scan(now, source)
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    if not pawn then
        state = {}
        return nil
    end
    local changed = false
    if due(state.party_at, now, PARTY_INTERVAL) then
        state.party_at = now
        state.party = read_party(controller, now)
        changed = true
    end
    local interval = TARGET_INTERVALS[source]
    if not interval then
        if state.target or state.blind then
            state.target, state.blind = nil, false
            changed = true
        end
    elseif source ~= state.source or due(state.target_at, now, interval) then
        state.target_at = now
        local target, readable = find_target(source, controller, pawn, now)
        state.target, state.blind = target, not readable
        changed = true
    end
    state.source = source
    if changed or not state.scout then
        state.scout = { party = state.party, target = state.target, blind = state.blind == true }
    end
    return state.scout
end

function Pals.sample(now, source)
    if not source then
        return nil
    end
    local ok, result = pcall(scan, now, source)
    if ok then
        return result
    end
    note("scan", "battle scan failed: " .. tostring(result))
    return nil
end

local function game_multiplier(tool, context, attack, first, second)
    local ok, value = pcall(function()
        return tool:GetElementMultiplay(context, ELEMENT_NUMBERS[attack], ELEMENT_NUMBERS[first], ELEMENT_NUMBERS[second] or 0)
    end)
    value = ok and tonumber(value) or nil
    if value and value > 0.0 then
        return value
    end
    return nil
end

function Pals.multiplier(attack, first, second)
    local now = os.clock()
    if now >= chart_failed_at and now - chart_failed_at < RETRY_INTERVAL then
        return nil
    end
    local tool, context = utility(), Unreal.controller()
    if not (tool and context) then
        return nil
    end
    if not chart_trusted then
        local strong = game_multiplier(tool, context, "fire", "grass", nil)
        local plain = game_multiplier(tool, context, "fire", "neutral", nil)
        if not (strong and plain and strong > plain) then
            chart_failed_at = now
            note("chart", "game element chart not readable, using the built-in chart")
            return nil
        end
        chart_trusted = true
        note("chart", "using the game's own element chart")
    end
    local value = game_multiplier(tool, context, attack, first, second)
    if not value then
        chart_failed_at = now
        chart_trusted = false
    end
    return value
end

Pals.monsters, Pals.is_monster, Pals.describe_target = monsters, is_monster, describe_target
Pals.component_of, Pals.holder, Pals.aimed = component_of, find_holder, aimed

return Pals
