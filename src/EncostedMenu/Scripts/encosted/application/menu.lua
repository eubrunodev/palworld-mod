local Elements = require("encosted.domain.elements")
local Geometry = require("encosted.domain.geometry")
local Format = require("encosted.application.format")
local Hunting = require("encosted.application.hunting")
local Settings = require("encosted.application.settings")

local Menu = {}
Menu.__index = Menu

local MODES = { "foot", "flying" }
local MODE_LABELS = { foot = "On foot", flying = "Flying mount" }
local SOURCE_LABELS = { auto = "Automatic", aim = "Pal I aim at", view = "Pal in view", manual = "Manual elements" }
local SOURCE_HINTS = {
    auto = "Crosshair first, then the Pal fighting you, then the closest in view",
    aim = "Uses the Pal under your crosshair",
    view = "Uses the closest Pal near the center of the screen",
    manual = "Pick the enemy elements yourself to plan ahead",
}
local SOURCE_WAITING = { auto = "Look at a Pal", aim = "Aim at a Pal", view = "Look at a Pal" }
local SIZE_LABELS = { small = "Small", medium = "Medium", large = "Large" }
local DESTINATION_ROWS = 6
local HEIGHT_MIN, HEIGHT_MAX, HEIGHT_STEP = 20, 150, 10
local HINTS = "Up/Down select   Left/Right change   PgUp/PgDn page   Insert close"

local function cycle(list, current, step)
    local index = 1
    for position, value in ipairs(list) do
        if value == current then
            index = position
        end
    end
    return list[(index - 1 + step) % #list + 1]
end

local function step_within(value, step, limits)
    return math.max(limits.min, math.min(limits.max, value + step * limits.step))
end

local function planned(label, description)
    return { kind = "planned", label = label, description = description }
end

local function info(label, value_text)
    return { kind = "info", label = label, value_text = value_text }
end

local function toggle(menu, key, label, description)
    return {
        kind = "toggle",
        label = label,
        description = description,
        on = menu.settings:get(key) == true,
        change = function()
            menu.settings:toggle(key)
            menu.changed()
        end,
    }
end

local function destination_rows(menu, context, category)
    local rows = {}
    local listed
    if context.x then
        listed = menu.catalog:nearest_first(context.x, context.y, category)
    else
        listed = {}
        for _, entry in ipairs(menu.catalog:in_category(category)) do
            listed[#listed + 1] = { entry = entry }
        end
    end
    for index = 1, math.min(DESTINATION_ROWS, #listed) do
        local entry, distance = listed[index].entry, listed[index].distance
        local detail, distance_text, cardinal
        if distance then
            cardinal = Geometry.cardinal(Geometry.yaw_to(context.x, context.y, entry.x, entry.y))
            distance_text = Format.distance(distance / Geometry.WORLD_UNITS_PER_METER)
            detail = distance_text .. "  " .. cardinal
        end
        rows[#rows + 1] = {
            kind = "destination",
            label = entry.category_label .. " - " .. entry.name,
            name = entry.name,
            category = entry.category,
            category_label = entry.category_label,
            distance_text = distance_text,
            cardinal = cardinal,
            value_text = detail,
            warning = entry.warning or (not entry.verified and "unverified spot" or nil),
            description = entry.note,
            marked = context.destination ~= nil and context.destination.id == entry.id,
            icon = entry.icon,
            change = function()
                menu.select_destination(entry.id)
            end,
        }
    end
    return rows
end

local DIRECT_REASONS = {
    off = "Direct",
    unknown = "Direct, statue list not readable",
    none_unlocked = "Direct, no statue unlocked yet",
    walking_is_shorter = "Direct, walking is shorter",
    disabled_in_world = "Direct, fast travel is off in this world",
}

local function route_text(plan)
    if not plan then
        return "Waiting for your position"
    end
    if plan.kind ~= "teleport" then
        return DIRECT_REASONS[plan.reason] or "Direct"
    end
    local shorter = math.max(0.0, plan.direct - plan.walk)
    return string.format(
        "%s > %s, saves %s",
        plan.entry.name, plan.exit.name, Format.distance(shorter / Geometry.WORLD_UNITS_PER_METER)
    )
end

local function fast_travel_items(menu, context)
    local use = toggle(
        menu, "pilot.fast_travel", "Use fast travel",
        "Goes through the nearest statue when that makes the trip shorter"
    )
    use.section = "Fast travel"
    local unlocked = "Not readable"
    if not menu.settings:get("pilot.fast_travel") then
        unlocked = "Off"
    elseif context.statues_unlocked then
        unlocked = string.format("%d of %d", context.statues_unlocked, context.statues or 0)
    end
    return { use, info("Route", route_text(context.plan)), info("Statues unlocked", unlocked) }
end

local function pal_picker_items(menu, category)
    local spawns, settings = menu.spawns, menu.settings
    if not spawns or category ~= spawns.CATEGORY then
        return {}
    end
    local current = spawns:resolve(settings:get("pilot.pal"))
    if not current then
        return {}
    end
    local function pick(chosen)
        settings:set("pilot.pal", chosen.code)
        settings:set("pilot.destination", "")
        menu.changed()
    end
    return {
        {
            kind = "choice",
            label = "Letter",
            description = "Jumps to the first Pal that starts with the next letter",
            value_text = current.letter,
            change = function(step) pick(spawns:jump(current.code, step)) end,
        },
        {
            kind = "choice",
            label = "Pal",
            description = "The Pal to look for. The list below shows where it appears, nearest first",
            value_text = current.name,
            change = function(step) pick(spawns:step(current.code, step)) end,
        },
    }
end

local function autopilot_items(menu)
    local settings, context = menu.settings, menu.context()
    local category = settings:get("pilot.category")
    local mode = settings:get("pilot.mode")
    local height = settings:get("pilot.cruise_height")
    local items = {
        {
            kind = "action",
            launch = true,
            running = context.active == true,
            label = context.active and "Stop autopilot" or "Start autopilot",
            description = context.destination and ("Destination: " .. context.destination.name)
                or "Waiting for your position",
            change = function()
                menu.toggle_autopilot()
            end,
        },
        {
            kind = "choice",
            section = "Destination",
            label = "Show",
            description = "Which destinations to list",
            value_text = category == "all" and "All" or menu.catalog:category_label(category),
            change = function(step)
                settings:set("pilot.category", cycle(menu.categories, category, step))
                settings:set("pilot.destination", "")
                menu.changed()
            end,
        },
    }
    for _, row in ipairs(pal_picker_items(menu, category)) do
        items[#items + 1] = row
    end
    for _, row in ipairs(destination_rows(menu, context, category)) do
        items[#items + 1] = row
    end
    items[#items + 1] = {
        kind = "choice",
        section = "Travel",
        label = "Travel mode",
        description = "Flying needs you already riding a flying Pal",
        value_text = MODE_LABELS[mode] or mode,
        change = function(step)
            settings:set("pilot.mode", cycle(MODES, mode, step))
            menu.changed()
        end,
    }
    items[#items + 1] = {
        kind = "number",
        label = "Cruise height",
        description = "How high above the start point to fly",
        value_text = string.format("%d m", height),
        change = function(step)
            settings:set("pilot.cruise_height", math.max(HEIGHT_MIN, math.min(HEIGHT_MAX, height + step * HEIGHT_STEP)))
            menu.changed()
        end,
    }
    items[#items + 1] = toggle(menu, "pilot.jump", "Jump low obstacles", "Hops when the character stops making progress")
    items[#items + 1] = toggle(menu, "pilot.stop_when_stuck", "Stop when stuck", "Gives up after 5 s without moving")
    items[#items + 1] = toggle(
        menu, "pilot.terrain", "Avoid sea and mountains",
        "On foot, plans the walk around water and steep ground instead of a straight line"
    )
    for _, row in ipairs(fast_travel_items(menu, context)) do
        items[#items + 1] = row
    end
    items[#items + 1] = planned("Summon my flying mount", "Calls and mounts your flying Pal before leaving")
    items[#items + 1] = planned("Land on arrival", "Comes down and dismounts at the destination")
    items[#items + 1] = planned("Sprint while stamina lasts", "Drops to a walk when stamina runs out")
    items[#items + 1] = planned("Stop when taking damage", "Hands control back if something attacks you")
    return items
end

local function setting_choice(menu, key, label, description, value_text)
    local settings = menu.settings
    return {
        kind = "choice",
        label = label,
        description = description,
        value_text = value_text,
        change = function(step)
            settings:set(key, cycle(Settings.choices(key), settings:get(key), step))
            menu.changed()
        end,
    }
end

local function battle_items(menu)
    local settings, context = menu.settings, menu.context()
    local source = settings:get("battle.source")
    local items = {
        toggle(menu, "battle.card", "Matchup card", "Ranks your party against the Pal you are about to fight"),
        setting_choice(menu, "battle.source", "Enemy", SOURCE_HINTS[source], SOURCE_LABELS[source] or source),
    }
    if source == "manual" then
        local second = settings:get("battle.manual_second")
        items[#items + 1] = setting_choice(
            menu, "battle.manual_first", "Enemy element", "The element shown next to the enemy name",
            Elements.label(settings:get("battle.manual_first"))
        )
        items[#items + 1] = setting_choice(
            menu, "battle.manual_second", "Second element", "Leave on None for a single element Pal",
            second == "none" and "None" or Elements.label(second)
        )
    end
    local advice = context.matchup
    if not settings:get("battle.card") then
        items[#items + 1] = info("Target", "Card is off")
    elseif advice then
        items[#items + 1] = info("Target", advice.title .. " - " .. advice.elements)
        items[#items + 1] = info("Weakness", advice.weak_to)
        items[#items + 1] = info("Best pick", advice.summary)
    else
        items[#items + 1] = info("Target", SOURCE_WAITING[source] or "Not available")
    end
    return items
end

local PAGES = {
    {
        id = "autopilot",
        label = "Autopilot",
        subtitle = "Pick a destination and your character goes there on its own.",
        about = "Autopilot turns toward the destination and goes in a straight line. Flying passes over cliffs and water. On foot it cannot go around them, so it stops when stuck.",
        build = autopilot_items,
    },
    {
        id = "battle",
        label = "Battle",
        subtitle = "Which of your Pals to send out against the one in front of you.",
        about = "The card shows on its own on the left of the screen while you play, with this menu closed. It compares elements and uses the skills your Pals have equipped when it can read them. It only informs, damage and stats are never changed. Level and stats are not compared.",
        build = battle_items,
    },
    {
        id = "automation",
        label = "Automation",
        subtitle = "Repetitive tasks done for you, using what you already have.",
        about = "Auto hunt walks to wild Pals near where you turned it on and tells your partner to attack. It skips Alpha Pals and Pals more than 5 levels above your partner, and stops when your health is low. Capture weakened presses the game's own throw button: every throw uses one of your spheres and the normal catch odds. Without auto hunt it throws at the Pal under your crosshair.",
        build = function(menu)
            local settings = menu.settings
            local range, below = settings:get("hunt.range"), settings:get("hunt.capture_below")
            return {
                {
                    kind = "toggle",
                    section = "Hunting",
                    label = "Auto hunt",
                    description = "Walks to wild Pals nearby and lets your partner fight",
                    on = menu.hunting() == true,
                    change = function()
                        menu.toggle_hunt()
                    end,
                },
                toggle(menu, "hunt.capture", "Capture weakened", "Throws the spheres you already carry"),
                {
                    kind = "number",
                    label = "Hunt range",
                    description = "How far from your starting spot it looks for wild Pals",
                    value_text = string.format("%d m", range),
                    change = function(step)
                        settings:set("hunt.range", step_within(range, step, Hunting.RANGE))
                        menu.changed()
                    end,
                },
                {
                    kind = "number",
                    label = "Capture below",
                    description = "Throws a sphere once the wild Pal is under this much health",
                    value_text = string.format("%d%%", below),
                    change = function(step)
                        settings:set("hunt.capture_below", step_within(below, step, Hunting.WEAK))
                        menu.changed()
                    end,
                },
                planned("Pick up nearby drops", "Collects what is on the ground around you"),
                planned("Auto run", "Keeps moving forward until you press the key again"),
            }
        end,
    },
    {
        id = "map",
        label = "Map & Radar",
        subtitle = "On-screen info while you play.",
        about = "The target card and the arrow show while autopilot is running. The minimap is cut from the game's own map and stays where you put it. Coordinates use the same numbers as the in-game map.",
        build = function(menu)
            local settings = menu.settings
            local card = toggle(menu, "hud.target_card", "Target card", "Shows who you are heading to, with distance and time")
            local minimap = toggle(menu, "hud.minimap", "Minimap", "A small map of where you are, with your heading and the destinations nearby")
            card.section, minimap.section = "On screen", "Minimap"
            return {
                card,
                toggle(menu, "hud.arrow", "Direction arrow", "Points to the destination from the camera"),
                toggle(menu, "hud.coordinates", "Show coordinates", "Your map position in a screen corner"),
                minimap,
                {
                    kind = "action",
                    label = "Move minimap",
                    description = "It follows your mouse until you press Insert. The arrow keys nudge it",
                    change = function()
                        menu.move_minimap()
                    end,
                },
                setting_choice(
                    menu, "minimap.size", "Minimap size", "How big it is drawn on screen",
                    SIZE_LABELS[settings:get("minimap.size")]
                ),
                setting_choice(
                    menu, "minimap.range", "Minimap zoom", "How far around you it shows",
                    Format.distance(settings:get("minimap.range"))
                ),
                planned("Map markers", "Merchants, Alpha bosses, effigies and eggs on the map"),
            }
        end,
    },
    {
        id = "alerts",
        label = "Alerts",
        subtitle = "On-screen notices. They inform, they never change the game.",
        about = "Alerts will read what the game already knows and tell you right away.",
        build = function()
            return {
                planned("Rare Pal nearby", "Notifies when a Lucky or an Alpha shows up"),
                planned("Base under attack", "Notifies even when you are far away"),
                planned("Worker sick, hungry or stressed", "Tells you which Pal and which base"),
                planned("Egg ready", "Notifies when the incubator finishes"),
            }
        end,
    },
    {
        id = "base",
        label = "Base",
        subtitle = "How your bases are doing without walking there.",
        about = "The summary will show how many workers are sick, hungry or idle at each base.",
        build = function()
            return {
                planned("Worker panel", "Lists who is sick, hungry or idle"),
                planned("Find stuck Pal", "Shows where a Pal is stuck in the base"),
            }
        end,
    },
    {
        id = "settings",
        label = "Settings",
        subtitle = "Hotkeys and hints.",
        about = "Hotkeys only work while the game is focused.",
        build = function(menu)
            local hint = toggle(menu, "hud.hint", "Show hint on world load", "Reminds you which key opens the menu")
            local keys = info("Open and close the menu", "Insert")
            hint.section, keys.section = "Menu", "Keys"
            return {
                hint,
                {
                    kind = "action",
                    label = "Restore defaults",
                    description = "Puts every option back to its starting value",
                    change = function()
                        menu.settings:reset()
                        menu.changed()
                    end,
                },
                keys,
                info("Toggle autopilot", "F8"),
                info("Toggle auto hunt", "F9"),
                info("Stop everything now", "F10"),
            }
        end,
    },
}

function Menu.new(deps)
    local self = setmetatable({}, Menu)
    self.settings = deps.settings
    self.catalog = deps.catalog
    self.spawns = deps.spawns
    self.context = deps.context
    self.select_destination = deps.select_destination
    self.toggle_autopilot = deps.toggle_autopilot
    self.hunting = deps.hunting or function() return false end
    self.toggle_hunt = deps.toggle_hunt or function() end
    self.move_minimap = deps.move_minimap or function() end
    self.changed = deps.changed or function() end
    self.version = deps.version or ""
    self.categories = { "all" }
    for _, id in ipairs(self.catalog:category_ids()) do
        self.categories[#self.categories + 1] = id
    end
    self.open = false
    self.page_index = 1
    self.selection = {}
    return self
end

function Menu:is_open()
    return self.open
end

function Menu:toggle()
    self.open = not self.open
end

function Menu:page()
    return PAGES[self.page_index]
end

function Menu:items()
    return self:page().build(self)
end

local function first_selectable(items, from, step)
    local count = #items
    for offset = 0, count - 1 do
        local index = (from - 1 + offset * step) % count + 1
        if items[index].change then
            return index
        end
    end
    return nil
end

function Menu:selected(items)
    if #items == 0 then
        return nil
    end
    local wanted = math.max(1, math.min(#items, self.selection[self:page().id] or 1))
    return first_selectable(items, wanted, 1)
end

function Menu:move(step)
    local items = self:items()
    local current = self:selected(items)
    if not current then
        return
    end
    local next_index = first_selectable(items, (current - 1 + step) % #items + 1, step)
    self.selection[self:page().id] = next_index or current
end

function Menu:change(step)
    local items = self:items()
    local current = self:selected(items)
    if current then
        items[current].change(step)
    end
end

function Menu:turn_page(step)
    self.page_index = (self.page_index - 1 + step) % #PAGES + 1
end

function Menu:view()
    local page = self:page()
    local items = self:items()
    local current = self:selected(items)
    local pages = {}
    for index, candidate in ipairs(PAGES) do
        pages[#pages + 1] = { id = candidate.id, label = candidate.label, active = index == self.page_index }
    end
    for index, item in ipairs(items) do
        item.active = index == current
    end
    local context = self.context()
    local route
    if context.destination and context.x then
        local target = context.destination
        local distance = Geometry.distance(context.x, context.y, target.x, target.y)
        local bearing = Geometry.yaw_to(context.x, context.y, target.x, target.y)
        route = {
            distance_text = Format.distance(distance / Geometry.WORLD_UNITS_PER_METER),
            cardinal = Geometry.cardinal(bearing),
            bearing = bearing,
            mode = MODE_LABELS[self.settings:get("pilot.mode")],
        }
    end
    return {
        page_id = page.id,
        route = route,
        title = page.label,
        subtitle = page.subtitle,
        about = page.about,
        pages = pages,
        items = items,
        selected = current,
        destination = context.destination,
        hints = HINTS,
        version = self.version,
    }
end

return Menu
