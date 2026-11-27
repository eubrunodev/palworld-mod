local Unreal = require("encosted.game.unreal")
local Ground = require("encosted.game.ground")
local Journal = require("encosted.game.journal")
local Pals = require("encosted.game.pals")

local Hunter = {}

local attempt, usable, unwrap = Unreal.attempt, Unreal.usable, Unreal.unwrap
local text, number, vector, default_object = Unreal.text, Unreal.number, Unreal.vector, Unreal.default_object

local UTILITY_PATH = "/Script/Pal.Default__PalUtility"
local PRESSED_EVENT = "OnPressedThrowPalButtonDelegate"
local RELEASED_EVENT = "OnReleasedThrowPalButtonDelegate"
local ATTACK_AGGRESSIVELY = 1
local DEFAULT_STANCE = 0
local CENSUS_INTERVAL = 1.0
local VITALS_INTERVAL = 0.5
local AIM_INTERVAL = 0.2
local BODY_INTERVAL = 0.1
local FEEL_INTERVAL = 0.2
local ROUTE_INTERVAL = 0.1
local ROUTE_REUSE = 0.3
local RETRY_INTERVAL = 30.0
local LIFT_PER_METER = 0.25
local LARGEST_LIFT = 6.0
local METER = 100.0

local function blank()
    return { actors = {}, routes = {} }
end

local state = blank()
local field = {}
local capturable = {}
local direct_orders = true
local stance = nil
local thrower, thrower_failed_at = nil, -RETRY_INTERVAL

local function note(key, message)
    Journal.note("hunt", key, message)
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

local function same(first, second)
    if not (usable(first) and usable(second)) then
        return false
    end
    local a, b = address(first), address(second)
    return a ~= nil and a == b
end

local function location_of(actor)
    return vector(attempt(function() return actor:K2_GetActorLocation() end))
end

local function distance_between(a, b)
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function health_of(component)
    local rate = component and number(attempt(function() return component:GetHPRate() end))
    if not rate then
        return nil
    end
    if rate > 1.5 then
        rate = rate / 100.0
    end
    return math.max(0.0, math.min(1.0, rate))
end

local function can_capture(id, context)
    local known = capturable[id]
    if known ~= nil then
        return known
    end
    local tool = utility()
    local ok, result = pcall(function() return tool:GetIsCharacterCaptureable(context, FName(id)) end)
    if not ok or type(result) ~= "boolean" then
        return nil
    end
    capturable[id] = result
    return result
end

local function read_vitals(entry, actor, component)
    local location = location_of(actor)
    if not location or attempt(function() return component:IsDead() end) == true then
        return false
    end
    entry.x, entry.y, entry.z = location.x, location.y, location.z
    entry.hp = health_of(component)
    entry.capturing = attempt(function() return component:GetIsCapturedProcessing() end) == true
    return true
end

local function entry_of(actor, pawn, context, now)
    if not Pals.is_monster(actor) then
        return nil
    end
    local pal = Pals.describe_target(actor, pawn, context, now)
    local key = pal and address(actor)
    local component = key and Pals.component_of(actor)
    if not component then
        return nil
    end
    local entry = { key = key, id = pal.id, name = pal.name, level = pal.level, capturable = can_capture(pal.id, context) }
    if not read_vitals(entry, actor, component) then
        return nil
    end
    return entry
end

local function census(controller, pawn, origin, reach, now)
    local listed, readable = Pals.monsters(controller, now)
    note("prey", readable and "wild Pals readable" or "wild Pals not readable")
    local prey, actors = {}, {}
    for _, actor in ipairs(listed) do
        local location = usable(actor) and location_of(actor)
        if location and distance_between(origin, location) <= reach then
            local entry = entry_of(actor, pawn, controller, now)
            if entry then
                prey[#prey + 1] = entry
                actors[entry.key] = actor
            end
        end
    end
    return prey, actors
end

local function refresh(key)
    local prey = state.prey
    if not prey then
        return
    end
    for index, entry in ipairs(prey) do
        if entry.key == key then
            local actor = state.actors[key]
            local component = usable(actor) and Pals.component_of(actor)
            if not (component and read_vitals(entry, actor, component)) then
                table.remove(prey, index)
                state.actors[key] = nil
            end
            return
        end
    end
end

local function plan(controller, pawn, origin, keys, now)
    if not due(state.routed_at, now, ROUTE_INTERVAL) then
        return
    end
    for _, key in ipairs(keys) do
        local known, actor = state.routes[key], state.actors[key]
        if usable(actor) and (not known or now < known.at or now - known.at >= ROUTE_REUSE) then
            local goal = location_of(actor)
            if goal then
                state.routed_at = now
                local route = Ground.route(controller, pawn, origin, goal, now)
                if route then
                    route.at = now
                    state.routes[key] = route
                end
                return
            end
        end
    end
end

local function survey(controller, pawn, origin, request, now)
    if due(state.body_at, now, BODY_INTERVAL) then
        state.body_at = now
        state.wet, state.swimming, state.falling = Ground.body(controller, pawn)
    end
    if request.routes then
        plan(controller, pawn, origin, request.routes, now)
    end
    if request.feel and due(state.feel_at, now, FEEL_INTERVAL) then
        state.feel_at = now
        state.footing = Ground.footing(pawn, origin, request.feel, now)
    end
end

local function read_partner(controller, now)
    local holder = Pals.holder(controller, now)
    if not holder then
        note("partner", "partner Pal not readable, Pal holder component not found")
        return nil
    end
    local ok, partner = pcall(function() return holder:TryGetSpawnedOtomo() end)
    if not ok then
        note("partner", "partner Pal not readable")
        return nil
    end
    note("partner", "partner Pal readable")
    local component = usable(partner) and Pals.component_of(partner)
    if not component or attempt(function() return component:IsDead() end) == true then
        return false
    end
    local parameter = attempt(function() return component:GetIndividualParameter() end)
    return { level = usable(parameter) and number(attempt(function() return parameter:GetLevel() end)) or nil }
end

local function sphere_ids(selector)
    local ids, seen = {}, {}
    local function add(value)
        local id = text(unwrap(value))
        if id and id ~= "" and id ~= "None" and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local map = attempt(function() return selector.spawnedBallMap end)
    if map == nil then
        map = attempt(function() return selector:GetPalSphereActorMap() end)
    end
    if map ~= nil then
        attempt(function() map:ForEach(function(key) add(key) end) end)
    end
    local out = {}
    if attempt(function()
        selector:GetNowEquipedBallItemID(out)
        return true
    end) then
        add(out.OutBallItemID)
    end
    add(attempt(function() return selector.NowEquipBallItemID end))
    return ids
end

local function count_spheres(controller)
    local tool = utility()
    local inventory = tool and attempt(function() return tool:GetLocalInventoryData(controller) end)
    local selector = attempt(function() return controller:GetLoadoutSelectorComponent() end)
    if not (usable(inventory) and usable(selector)) then
        note("spheres", "sphere count not readable")
        return nil
    end
    local ids = sphere_ids(selector)
    if #ids == 0 then
        note("spheres", "sphere count not readable, no sphere type found in the loadout")
        return nil
    end
    local total = 0
    for _, id in ipairs(ids) do
        local count = number(attempt(function() return inventory:CountItemNum(FName(id)) end))
        if not count then
            note("spheres", "sphere count not readable")
            return nil
        end
        total = total + count
    end
    note("spheres", "sphere count readable")
    return total
end

local function read_aimed(controller, pawn, origin, now)
    local actor = unwrap(Pals.aimed(pawn))
    if not usable(actor) then
        return nil
    end
    local entry = entry_of(actor, pawn, controller, now)
    if not entry then
        return nil
    end
    entry.distance = distance_between(origin, entry)
    return entry
end

local function scan(now, request)
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    local origin = pawn and location_of(pawn)
    if not origin then
        state = blank()
        return nil
    end
    if not request.census then
        if state.prey then
            state.prey, state.actors, state.routes, state.census_at = nil, {}, {}, nil
            state.footing, state.wet, state.swimming, state.falling = nil, nil, nil, nil
        end
    else
        if due(state.census_at, now, CENSUS_INTERVAL) then
            state.census_at = now
            state.prey, state.actors = census(controller, pawn, origin, request.reach, now)
            for key in pairs(state.routes) do
                if not state.actors[key] then
                    state.routes[key] = nil
                end
            end
        elseif request.focus then
            refresh(request.focus)
        end
        survey(controller, pawn, origin, request, now)
    end
    if due(state.vitals_at, now, VITALS_INTERVAL) then
        state.vitals_at = now
        state.health = health_of(Pals.component_of(pawn))
        state.partner, state.spheres = nil, nil
        if request.census then
            state.partner = read_partner(controller, now)
        end
        if request.spheres then
            state.spheres = count_spheres(controller)
        end
    end
    if not request.aim then
        state.aimed, state.aim_at = nil, nil
    elseif due(state.aim_at, now, AIM_INTERVAL) then
        state.aim_at = now
        state.aimed = read_aimed(controller, pawn, origin, now)
    end
    if thrower == false and now - thrower_failed_at >= RETRY_INTERVAL then
        thrower = nil
    end
    field.prey, field.partner, field.health = state.prey, state.partner, state.health
    field.spheres, field.aimed, field.thrower = state.spheres, state.aimed, thrower
    field.routes = request.census and Ground.routing(now) and state.routes or nil
    field.footing, field.wet, field.swimming, field.falling = state.footing, state.wet, state.swimming, state.falling
    return field
end

function Hunter.sample(now, request)
    if not request then
        if state.vitals_at then
            state = blank()
        end
        return nil
    end
    local ok, result = pcall(scan, now, request)
    if ok then
        return result
    end
    note("scan", "hunt scan failed: " .. tostring(result))
    return nil
end

local function rouse(holder)
    if stance then
        return
    end
    local current = number(attempt(function() return holder:GetOtomoOrder() end))
    if current == ATTACK_AGGRESSIVELY then
        return
    end
    if pcall(function() holder:RequestSetOtomoOrder(ATTACK_AGGRESSIVELY) end) then
        stance = { previous = current or DEFAULT_STANCE }
        note("order", "partner set to attack aggressively while hunting")
    else
        note("order", "partner orders not available")
    end
end

local function order(controller, key, now)
    local actor = state.actors[key]
    local holder = Pals.holder(controller, now)
    if not (usable(actor) and holder) then
        return
    end
    local function ordered()
        return same(attempt(function() return holder:GetDirectOrderTarget() end), actor)
    end
    if direct_orders then
        if ordered() then
            return
        end
        if not pcall(function() holder:SetDirectOrderTarget_ToServer(actor) end) then
            direct_orders = false
        elseif ordered() then
            return note("order", "partner attack order accepted")
        end
    end
    rouse(holder)
end

local function stand_down(controller, now)
    local changed = stance
    stance = nil
    local holder = changed and Pals.holder(controller, now)
    if holder then
        attempt(function() holder:RequestSetOtomoOrder(changed.previous) end)
    end
end

local function eye(controller, pawn)
    local manager = attempt(function() return controller.PlayerCameraManager end)
    local origin = usable(manager) and vector(attempt(function() return manager:GetCameraLocation() end))
    return origin or location_of(pawn)
end

local function aim(controller, pawn, key)
    local actor = state.actors[key]
    local target = usable(actor) and location_of(actor)
    local origin = target and eye(controller, pawn)
    if not origin then
        return
    end
    local dx, dy, dz = target.x - origin.x, target.y - origin.y, target.z - origin.z
    local flat = math.sqrt(dx * dx + dy * dy)
    if flat <= 0.0 then
        return
    end
    local lift = math.min(LARGEST_LIFT, flat / METER * LIFT_PER_METER)
    local rotation = { Pitch = math.deg(math.atan(dz, flat)) + lift, Yaw = math.deg(math.atan(dy, dx)), Roll = 0.0 }
    attempt(function() controller:SetControlRotation(rotation) end)
end

local function throw(controller, phase, now)
    if thrower == false then
        return
    end
    local event = phase == "press" and PRESSED_EVENT or RELEASED_EVENT
    if pcall(function() controller[event]:Broadcast() end) then
        thrower = true
        return note("throw", "sphere throw button reachable")
    end
    thrower, thrower_failed_at = false, now
    note("throw", "sphere throw not available, this UE4SS build cannot send the throw button event")
end

function Hunter.apply(actions, now)
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    if not pawn then
        return false
    end
    if actions.stand_down then
        stand_down(controller, now)
    end
    if actions.order then
        order(controller, actions.order, now)
    end
    if actions.aim then
        aim(controller, pawn, actions.aim)
    end
    if actions.throw then
        throw(controller, actions.throw, now)
    end
    return true
end

return Hunter
