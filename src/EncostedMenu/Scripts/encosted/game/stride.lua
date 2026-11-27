local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Stride = {}

local attempt, usable, number = Unreal.attempt, Unreal.usable, Unreal.number

local LIVE, RESTING = "MaxStepHeight", "DefaultMaxStepHeight"
local PROPERTIES = { LIVE, RESTING }
local RAISED, KEPT, FAILED = "raised", "kept", "failed"
local INTERVAL = 0.5
local TOLERANCE = 0.01
local UNDONE_LIMIT = 10

local state = { bodies = {} }

local function note(key, message)
    Journal.note("steps", key, message)
end

local function same(first, second)
    return first ~= nil and second ~= nil and math.abs(first - second) <= TOLERANCE
end

local function read(movement, property)
    return number(attempt(function() return movement[property] end))
end

local function write(movement, property, value)
    attempt(function() movement[property] = value end)
end

local function movement_of(actor)
    local found = attempt(function() return actor.CharacterMovement end)
    return usable(found) and found or nil
end

local function address(object)
    return attempt(function() return object:GetAddress() end)
end

local function release(role, announce)
    local entry = state.bodies[role]
    state.bodies[role] = nil
    if not entry or not usable(entry.movement) or same(entry.written, entry.original) then
        return
    end
    local restored = false
    for _, property in ipairs(PROPERTIES) do
        if same(read(entry.movement, property), entry.written) then
            write(entry.movement, property, entry.original)
            restored = true
        end
    end
    if restored and announce then
        note(role, string.format("%s step height back to %g cm", role, entry.original))
    end
end

local function measure(movement)
    local live, resting = read(movement, LIVE), read(movement, RESTING)
    if not live then
        return nil, false
    end
    if resting and resting > 0.0 then
        return resting, true
    end
    return live > 0.0 and live or nil, true
end

local function track(role, movement)
    local key = address(movement)
    local entry = state.bodies[role]
    if entry and entry.address == key then
        entry.movement = movement
        return entry
    end
    release(role)
    local original, readable = measure(movement)
    if not readable then
        note(role, role .. " step height not readable")
        return nil, FAILED
    end
    if not original then
        return nil
    end
    entry = { movement = movement, address = key, original = original }
    state.bodies[role] = entry
    return entry
end

local function raise(role, entry, height)
    local movement = entry.movement
    local target = math.max(entry.original, height) + 0.0
    local undone = false
    for _, property in ipairs(PROPERTIES) do
        local found = read(movement, property)
        local ours = same(found, entry.written)
        if found and found > 0.0 and not same(found, target) and (found < target or ours) then
            write(movement, property, target)
            undone = undone or (property == LIVE and same(entry.written, target))
        end
    end
    entry.undone = undone and (entry.undone or 0) + 1 or 0
    entry.written = target
    local live = read(movement, LIVE)
    if live and live > 0.0 and live < target - TOLERANCE then
        note(role, role .. " step height not writable")
        return FAILED
    end
    if entry.undone >= UNDONE_LIMIT then
        note(role, role .. " step height keeps being reset by the game")
        return FAILED
    end
    if same(target, entry.original) then
        note(role, string.format("%s step height is already %g cm", role, entry.original))
        return KEPT
    end
    note(role, string.format("%s step height raised from %g to %g cm", role, entry.original, target))
    return RAISED
end

local function tend(role, actor, height)
    local movement = movement_of(actor)
    if not movement then
        release(role)
        note(role, role .. " step height not readable")
        return FAILED
    end
    local entry, problem = track(role, movement)
    if not entry then
        return problem
    end
    return raise(role, entry, height), entry
end

local function report(status, entry)
    local known = state.report
    local original, height = entry and entry.original, entry and entry.written
    if known and known.status == status and known.original == original and known.height == height then
        return known
    end
    return { status = status, original = original, height = height }
end

local function sync(height)
    if not height then
        release("mount")
        release("player", true)
        return nil
    end
    local controller = Unreal.controller()
    local pawn = controller and Unreal.pawn_of(controller)
    if not pawn then
        return state.report
    end
    local mount = Unreal.mount_of(pawn)
    if mount then
        tend("mount", mount, height)
    else
        release("mount")
    end
    local status, entry = tend("player", pawn, height)
    if not status then
        return state.report
    end
    return report(status, entry)
end

function Stride.apply(now, height)
    local due = not state.at or now < state.at or now - state.at >= INTERVAL
    if height == state.height and not due then
        return state.report
    end
    state.at, state.height = now, height
    local ok, outcome = pcall(sync, height)
    if not ok then
        note("error", "step height update failed: " .. tostring(outcome))
        return state.report
    end
    state.report = outcome
    return outcome
end

return Stride
