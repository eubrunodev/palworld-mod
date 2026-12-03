local Dungeons = require("encosted.domain.dungeons")
local Elements = require("encosted.domain.elements")
local Minimap = require("encosted.domain.minimap")
local Alerts = require("encosted.application.alerts")

local Settings = {}
Settings.__index = Settings

local DEFAULTS = {
    ["pilot.mode"] = "foot",
    ["pilot.category"] = "all",
    ["pilot.destination"] = "",
    ["pilot.cruise_height"] = 60,
    ["pilot.jump"] = true,
    ["pilot.stop_when_stuck"] = true,
    ["pilot.fast_travel"] = true,
    ["pilot.terrain"] = true,
    ["pilot.pal"] = "",
    ["hud.target_card"] = true,
    ["hud.arrow"] = true,
    ["hud.coordinates"] = true,
    ["hud.hint"] = true,
    ["hud.menu_button"] = true,
    ["hud.minimap"] = true,
    ["minimap.size"] = "medium",
    ["minimap.range"] = 500,
    ["minimap.x"] = 1.0,
    ["minimap.y"] = 0.0,
    ["battle.card"] = true,
    ["battle.source"] = "auto",
    ["battle.manual_first"] = "fire",
    ["battle.manual_second"] = "none",
    ["hunt.capture"] = false,
    ["hunt.range"] = 40,
    ["hunt.capture_below"] = 30,
    ["move.step_over"] = true,
    ["move.step_height"] = 70,
    ["work.toggle"] = false,
    ["breed.show"] = "new",
    -- Portuguese unless chosen otherwise. The tests set ENCOSTED_DEFAULT_LANGUAGE to "en".
    ["ui.language"] = rawget(_G, "ENCOSTED_DEFAULT_LANGUAGE") or "pt",
    ["dungeon.reach"] = "mine",
    ["dungeon.minimap"] = true,
    ["dungeon.pins"] = false,
    ["alerts.rare"] = true,
    ["alerts.raid"] = true,
    ["alerts.care"] = true,
    ["alerts.egg"] = true,
    ["alerts.rare_range"] = 150,
    ["alerts.seconds"] = 8,
}

local STEP_HEIGHTS = { 50, 60, 70, 80, 90, 100 }

local SECOND_ELEMENTS = { "none" }
for _, element in ipairs(Elements.ORDER) do
    SECOND_ELEMENTS[#SECOND_ELEMENTS + 1] = element
end

local CHOICES = {
    ["minimap.size"] = Minimap.SIZES,
    ["minimap.range"] = Minimap.RANGES,
    ["battle.source"] = { "auto", "aim", "view", "manual" },
    ["battle.manual_first"] = Elements.ORDER,
    ["battle.manual_second"] = SECOND_ELEMENTS,
    ["move.step_height"] = STEP_HEIGHTS,
    ["breed.show"] = { "new", "ready", "game" },
    ["ui.language"] = { "pt", "en" },
    ["dungeon.reach"] = Dungeons.REACHES,
    ["alerts.rare_range"] = Alerts.RANGES,
    ["alerts.seconds"] = Alerts.SECONDS,
}

local function allowed(key, value)
    local choices = CHOICES[key]
    if not choices then
        return true
    end
    for _, choice in ipairs(choices) do
        if choice == value then
            return true
        end
    end
    return false
end

function Settings.choices(key)
    return CHOICES[key]
end

function Settings.new(values)
    local self = setmetatable({ values = {} }, Settings)
    for key, default in pairs(DEFAULTS) do
        local value = values and values[key]
        if type(value) == type(default) and allowed(key, value) then
            self.values[key] = value
        else
            self.values[key] = default
        end
    end
    return self
end

function Settings:get(key)
    return self.values[key]
end

function Settings:set(key, value)
    if DEFAULTS[key] == nil or type(value) ~= type(DEFAULTS[key]) or not allowed(key, value) then
        return false
    end
    self.values[key] = value
    return true
end

function Settings:toggle(key)
    if type(DEFAULTS[key]) ~= "boolean" then
        return false
    end
    self.values[key] = not self.values[key]
    return true
end

function Settings:reset()
    for key, default in pairs(DEFAULTS) do
        self.values[key] = default
    end
end

function Settings:serialize()
    local keys = {}
    for key in pairs(self.values) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local lines = {}
    for _, key in ipairs(keys) do
        lines[#lines + 1] = key .. "=" .. tostring(self.values[key])
    end
    return table.concat(lines, "\n") .. "\n"
end

function Settings.parse(text)
    local values = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local key, raw = line:match("^%s*([%w%._]+)%s*=%s*(.-)%s*$")
        local default = DEFAULTS[key or ""]
        if type(default) == "boolean" then
            values[key] = raw == "true"
        elseif type(default) == "number" then
            values[key] = tonumber(raw) or default
        elseif type(default) == "string" then
            values[key] = raw
        end
    end
    return values
end

return Settings
