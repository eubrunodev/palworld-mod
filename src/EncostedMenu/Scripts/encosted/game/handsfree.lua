local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

-- Working at a bench normally means holding the interact button (F) until the item is done.
-- The game has its own switch for that, bIsToggleInteract in its control options: with it on,
-- one press starts the work and the character keeps going until the button is pressed again
-- or the character moves. This module turns that switch on in the game's memory while the
-- mod's option is on, and puts back what it found when the option goes off. Nothing is
-- written to the game's own settings file.
local Handsfree = {}

local attempt, usable, call = Unreal.attempt, Unreal.usable, Unreal.call

local SUBSYSTEM_CLASS = "PalOptionSubsystem"
local UI_UTILITY_PATH = "/Script/Pal.Default__PalUIUtility"
local FIELD = "bIsToggleInteract"
local GROUPS = { "KeyboardSettings", "PadSettings" }
local INTERVAL = 5.0
local SEARCH_INTERVAL = 60.0
local ON, FAILED = "on", "failed"

local state = { originals = {} }

local function note(key, message)
    Journal.note("work", key, message)
end

local function subsystem(now)
    return Unreal.first_of(SUBSYSTEM_CLASS, now, SEARCH_INTERVAL)
end

local function read(options, group)
    local value = attempt(function() return options[group][FIELD] end)
    if type(value) == "boolean" then
        return value
    end
    return nil
end

local function write(options, group, value)
    attempt(function() options[group][FIELD] = value end)
end

-- What the game itself answers when its screens ask whether interact is a toggle.
local function confirmed()
    local utility = Unreal.default_object(UI_UTILITY_PATH)
    if not utility then
        return nil
    end
    local answer = call(utility, "IsToggleInteract", Unreal.controller())
    if type(answer) ~= "boolean" then
        answer = call(utility, "IsToggleInteract")
    end
    return type(answer) == "boolean" and answer or nil
end

local function restore(options)
    for _, group in ipairs(GROUPS) do
        local original = state.originals[group]
        state.originals[group] = nil
        if original == false and options and read(options, group) == true then
            write(options, group, false)
            note(group, "work button back to hold in " .. group)
        end
    end
end

local function enforce(options)
    local held = false
    for _, group in ipairs(GROUPS) do
        local current = read(options, group)
        if current ~= nil then
            if state.originals[group] == nil then
                state.originals[group] = current
            end
            if not current then
                write(options, group, true)
                current = read(options, group)
            end
            if current then
                held = true
                note(group, state.originals[group] and ("work button was already a toggle in " .. group)
                    or ("work button set to toggle in " .. group))
            else
                note(group, "work button option not writable in " .. group)
            end
        end
    end
    if not held then
        note("option", "work button option not found in this game version")
        return FAILED
    end
    if not state.checked then
        local answer = confirmed()
        if answer ~= nil then
            state.checked = true
            note("check", answer and "the game confirms the work button is a toggle"
                or "the game still reports the work button as hold")
        end
    end
    return ON
end

local function sync(now, wanted)
    if not wanted then
        if next(state.originals) then
            restore(subsystem(now))
        end
        return nil
    end
    local options = subsystem(now)
    if not options then
        return state.report
    end
    return enforce(options)
end

-- wanted: true while the mod's option is on. Returns "on", "failed" or nil.
function Handsfree.apply(now, wanted)
    wanted = wanted == true
    local due = not state.at or now < state.at or now - state.at >= INTERVAL
    if wanted == state.wanted and not due then
        return state.report
    end
    if not wanted and not state.wanted and not next(state.originals) then
        state.wanted, state.report = false, nil
        return nil
    end
    state.at, state.wanted = now, wanted
    local ok, outcome = pcall(sync, now, wanted)
    if not ok then
        note("error", "work button update failed: " .. tostring(outcome))
        return state.report
    end
    state.report = outcome
    return outcome
end

return Handsfree
