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
local REACH_LABELS = { mine = "Up to my level", plus3 = "Up to 3 above", plus5 = "Up to 5 above", any = "Any level" }
local DESTINATION_ROWS = 6
local HEIGHT_MIN, HEIGHT_MAX, HEIGHT_STEP = 20, 150, 10
-- Each language by its own name, so it can be found whatever the menu is in now.
local LANGUAGE_NAMES = { pt = "Português", en = "English" }
local HINTS = "Up/Down select   Left/Right change   Mouse wheel page   Mouse button 4 close"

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
            seal = entry.seal,
            detail = entry.detail,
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

local function route_text(plan, planning)
    if not plan then
        return planning and "Working out the route" or "Waiting for your position"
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
    return { use, info("Route", route_text(context.plan, context.planning)), info("Statues unlocked", unlocked) }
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

local function reach_item(menu)
    local settings, dungeons = menu.settings, menu.dungeons
    local level = dungeons and dungeons.player_level
    local reach = settings:get("dungeon.reach")
    local item = {
        kind = "choice",
        label = "Dungeon level",
        description = level and string.format("Compared with your level, %d", level)
            or "Your level is not readable yet, so every dungeon is listed",
        value_text = REACH_LABELS[reach] or reach,
        change = function(step)
            settings:set("dungeon.reach", cycle(Settings.choices("dungeon.reach"), reach, step))
            menu.changed()
        end,
    }
    return item
end

local function dungeon_count_text(dungeons, reach)
    local summary = dungeons:summary(reach)
    if not summary then
        return "Not readable, known spots"
    end
    return string.format("%d of %d for you", summary.fitting, summary.open)
end

local function dungeon_picker_items(menu, category)
    local dungeons = menu.dungeons
    if not dungeons or category ~= dungeons.CATEGORY then
        return {}
    end
    local level = dungeons.player_level
    local items = {
        reach_item(menu),
        info("Your level", level and tostring(level) or "Not readable"),
        info("Open now", dungeon_count_text(dungeons, menu.settings:get("dungeon.reach"))),
    }
    if #menu.catalog:in_category(category) == 0 then
        items[#items + 1] = info("Nearest", "None at this level")
    end
    return items
end

local function dungeon_map_items(menu)
    if not menu.dungeons then
        return {}
    end
    local reach = reach_item(menu)
    reach.section = "Dungeons"
    return {
        reach,
        toggle(menu, "dungeon.minimap", "On the minimap", "Marks the open dungeons at your level on the minimap"),
        toggle(
            menu, "dungeon.pins", "Pin on the game map",
            "Puts a pin on the game's own map at each open dungeon at your level, and takes it off when it closes"
        ),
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
    for _, row in ipairs(dungeon_picker_items(menu, category)) do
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

local function step_hint(stride)
    if stride and stride.status == "failed" then
        return "Not available in this game version. See UE4SS.log"
    end
    if stride and stride.status == "kept" then
        return string.format("The game already allows %d cm for this character", math.floor(stride.original + 0.5))
    end
    if stride and stride.original then
        return string.format(
            "The tallest ledge walked over without a jump. The game's own is %d cm", math.floor(stride.original + 0.5)
        )
    end
    return "The tallest ledge walked over without a jump"
end

local function step_over_item(menu)
    local item = toggle(
        menu, "move.step_over", "Step over ledges",
        "You and the Pal you ride walk over small steps instead of stopping at them"
    )
    item.section = "Movement"
    return item
end

local function step_height_item(menu)
    return setting_choice(
        menu, "move.step_height", "Step height", step_hint(menu.context().stride),
        string.format("%d cm", menu.settings:get("move.step_height"))
    )
end

local function work_item(menu)
    local description = "Press the work button once at a bench and your character keeps working. Press it again or walk away to stop"
    if menu.context().work == "failed" then
        description = "Not available in this game version. See UE4SS.log"
    end
    local item = toggle(menu, "work.toggle", "Work without holding", description)
    item.section = "Work"
    return item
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
        about = "Auto hunt walks to wild Pals near where you turned it on and tells your partner to attack. It follows the game's own paths around walls and water, picks the Pal with the shortest walk, backs out of deep water and stays off ledges. It skips Alpha Pals, Pals standing next to one and Pals more than 5 levels above your partner, and stops when your health is low. Capture weakened presses the game's own throw button: every throw uses one of your spheres and the normal catch odds. Without auto hunt it throws at the Pal under your crosshair. Work without holding switches the game's own work button from hold to toggle, for crafting, building and anything else you hold the button for.",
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
                step_over_item(menu),
                step_height_item(menu),
                work_item(menu),
                planned("Pick up nearby drops", "Collects what is on the ground around you"),
                planned("Auto run", "Keeps moving forward until you press the key again"),
            }
        end,
    },
    {
        id = "breeding",
        label = "Breeding",
        subtitle = "Which Pals the ones you own can make, and breeding them for you.",
        about = "The list comes from your Palbox, your party and your bases, with the game's own breeding table. Breed puts the two parents in a breeding farm at one of your bases and adds a Cake from your bag. Nothing is read while this page is closed.",
        build = function(menu)
            if not menu.nursery then
                return { info("Breeding", "Not available") }
            end
            return menu.nursery:items(menu)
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
            local rows = {
                card,
                toggle(menu, "hud.arrow", "Direction arrow", "Points to the destination from the camera"),
                toggle(menu, "hud.coordinates", "Show coordinates", "Your map position in a screen corner"),
                minimap,
                {
                    kind = "action",
                    label = "Move minimap",
                    description = "It follows your mouse until you press mouse button 4 or Insert. The arrow keys nudge it",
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
            }
            for _, row in ipairs(dungeon_map_items(menu)) do
                rows[#rows + 1] = row
            end
            rows[#rows + 1] = planned("Map markers", "Merchants, Alpha bosses, effigies and eggs on the map")
            return rows
        end,
    },
    {
        id = "alerts",
        label = "Alerts",
        subtitle = "On-screen notices. They inform, they never change the game.",
        about = "Notices show on the right of the screen while you play, with this menu closed. Rare Pals are the ones loaded around you. Bases, workers and eggs are read from all your bases, wherever you are.",
        build = function(menu)
            local settings = menu.settings
            local status = menu.alerts and menu.alerts:status() or {}
            local rare = toggle(menu, "alerts.rare", "Rare Pal nearby", "Lucky, Alpha and Predator Pals close to you")
            local range = setting_choice(
                menu, "alerts.rare_range", "Rare Pal range", "How far around you it looks",
                string.format("%d m", settings:get("alerts.rare_range"))
            )
            local now = info("Rare Pals", status.rare or "Off")
            rare.section, now.section = "Notify me", "Right now"
            return {
                rare,
                toggle(menu, "alerts.raid", "Base under attack", "Raids and enemies inside any of your bases"),
                toggle(menu, "alerts.care", "Worker needs care", "Sick, hurt, hungry or stressed workers"),
                toggle(menu, "alerts.egg", "Egg ready", "When an incubator finishes hatching"),
                range,
                setting_choice(
                    menu, "alerts.seconds", "Show for", "How long each notice stays on screen",
                    string.format("%d s", settings:get("alerts.seconds"))
                ),
                now,
                info("Bases", status.raid or "Off"),
                info("Workers", status.care or "Off"),
                info("Eggs", status.egg or "Off"),
                {
                    kind = "action",
                    label = "Test notices",
                    description = "Closes the menu and shows a sample of each notice that is on",
                    change = function()
                        if menu.alerts then
                            menu.alerts:demo()
                        end
                        if menu:is_open() then
                            menu:toggle()
                        end
                    end,
                },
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
            local button = toggle(menu, "hud.menu_button", "Menu button on screen", "Shows in the top left corner which button opens this menu")
            local keys = info("Open and close the menu", "Mouse button 4 or Insert")
            button.section, keys.section = "Menu", "Keys"
            local language = setting_choice(
                menu, "ui.language", "Language", "The language of this menu and the mod's notices",
                LANGUAGE_NAMES[menu.settings:get("ui.language")] or menu.settings:get("ui.language")
            )
            return {
                button,
                toggle(menu, "hud.hint", "Show hint on world load", "Reminds you which key opens the menu"),
                language,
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
                info("Switch page", "Mouse wheel or PgUp/PgDn"),
                info("Open and close with a controller", "Hold D-pad up"),
                info("Move in the menu with a controller", "D-pad, A, B"),
                info("Switch page with a controller", "Up to the page names"),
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
    self.dungeons = deps.dungeons
    self.alerts = deps.alerts
    self.context = deps.context
    self.select_destination = deps.select_destination
    self.toggle_autopilot = deps.toggle_autopilot
    self.hunting = deps.hunting or function() return false end
    self.toggle_hunt = deps.toggle_hunt or function() end
    self.move_minimap = deps.move_minimap or function() end
    self.nursery = deps.nursery
    self.breed = deps.breed or function() end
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
    self.on_tabs = false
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
    if self.on_tabs then
        if step > 0 and current then
            self.on_tabs = false
            self.selection[self:page().id] = first_selectable(items, 1, 1)
        end
        return
    end
    if not current then
        return
    end
    local next_index = first_selectable(items, (current - 1 + step) % #items + 1, step)
    self.selection[self:page().id] = next_index or current
end

-- Up on a controller. From the first row it goes to the page names, where left and right
-- switch page, so no shoulder button is needed (LB also calls your Pal in the game).
-- The keyboard's up keeps wrapping around to the last row.
function Menu:climb()
    if self.on_tabs then
        return
    end
    local items = self:items()
    local current = self:selected(items)
    if not current or current == first_selectable(items, 1, 1) then
        self.on_tabs = true
        return
    end
    self:move(-1)
end

function Menu:change(step)
    if self.on_tabs then
        self:turn_page(step)
        return
    end
    local items = self:items()
    local current = self:selected(items)
    if current then
        items[current].change(step)
    end
end

-- A on a controller: enters the list from the page names, changes the row forward otherwise.
function Menu:confirm()
    if self.on_tabs then
        self:move(1)
        return
    end
    self:change(1)
end

function Menu:turn_page(step)
    self.page_index = (self.page_index - 1 + step) % #PAGES + 1
end

function Menu:view()
    local page = self:page()
    local items = self:items()
    local current = self:selected(items)
    local on_tabs = self.on_tabs or current == nil
    if on_tabs then
        current = nil
    end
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
    if page.id == "breeding" and self.nursery then
        route, context.destination = nil, self.nursery:highlight()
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
        tabs_focused = on_tabs,
        device = self.device or "keys",
        version = self.version,
    }
end

return Menu
