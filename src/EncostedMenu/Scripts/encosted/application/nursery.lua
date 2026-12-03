local Breeding = require("encosted.domain.breeding")

-- The Breeding page: every Pal in the game with the parents that make it (from the game's own
-- breeding tables), which ones the Pals you own can make now, and the button that puts two
-- parents to work in a breeding farm. The game reads come from game/breeder.lua; this keeps
-- what was read, plans a little each frame and builds the menu rows.
local Nursery = {}
Nursery.__index = Nursery

local PAIRS_PER_FRAME = 250
-- What the list shows: Pals you can make now and do not have yet, every Pal you can make now,
-- or every Pal in the game with the parents each one needs.
local SHOW_ORDER = { "new", "ready", "game" }
local SHOW_LABELS = { new = "New (%d)", ready = "Can make (%d)", game = "Whole game (%d)" }

function Nursery.new(deps)
    local self = setmetatable({}, Nursery)
    self.settings = deps.settings
    self.paldex = deps.paldex
    self.notify = deps.notify or function() end
    self.revision = 0
    self.results = nil
    self.seen = {}
    return self
end

function Nursery:name(id)
    return self.paldex and self.paldex:name(id) or tostring(id)
end

function Nursery:icon(id)
    return self.paldex and self.paldex:icon(id) or nil
end

-- What the game side should read: everything while the page is open, nothing otherwise.
function Nursery:request(page_open)
    if not page_open then
        self.was_open = false
        return nil
    end
    local refresh = not self.was_open or self.refresh_needed == true
    self.was_open, self.refresh_needed = true, false
    return { tables = true, owned = true, farms = true, refresh = refresh }
end

-- What the plan depends on: each species you own, by gender, and where the Pal used as a
-- parent is. The box is read again every 20 seconds while the page is open; the plan is only
-- made again when this changed.
local function plan_mark(owned)
    local parts = {}
    for _, pal in ipairs(owned or {}) do
        local place = pal.place or {}
        parts[#parts + 1] = table.concat({ tostring(pal.id), tostring(pal.gender), tostring(pal.key),
            tostring(place.kind), tostring(place.index), tostring(pal.level) }, ":")
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

function Nursery:replan(force)
    if not (self.data and self.owned) then
        return
    end
    local mark = plan_mark(self.owned)
    if not force and mark == self.plan_mark and (self.results or self.planner) then
        return
    end
    self.plan_mark = mark
    for _, pal in ipairs(self.owned) do
        pal.name = pal.name or self:name(pal.id)
    end
    self.planner = self.data:planner(self.owned, PAIRS_PER_FRAME)
end

function Nursery:observe(report)
    if not report then
        return
    end
    local tables = report.tables
    if tables and tables.version and tables.version ~= self.tables_version then
        self.tables_version = tables.version
        self.data = Breeding.new(tables.species, tables.uniques)
        self:replan(true)
    end
    self.tables_failed = tables ~= nil and tables.failed_at ~= nil and not self.data
    local owned = report.owned
    if owned and owned.version and owned.version ~= self.owned_version then
        self.owned_version = owned.version
        self.owned, self.counts = owned.list, owned.counts
        self:replan()
    end
    local farms = report.farms
    if farms and farms.version and farms.version ~= self.farms_version then
        self.farms_version = farms.version
        self.farms = farms.list
        for _, farm in ipairs(self.farms or {}) do
            for _, pal in ipairs(farm.assigned or {}) do
                pal.name = pal.name or self:name(pal.id)
            end
        end
        self.farms_failed = farms.failed == true
        self.revision = self.revision + 1
    end
    local job = report.job
    if job then
        local mark = tostring(job.started) .. tostring(job.done) .. tostring(job.message)
        if mark ~= self.job_mark then
            self.job_mark = mark
            self.job = job
            self.revision = self.revision + 1
            if job.done and job.message then
                self.notify(job.message, 8.0)
                -- Pals moved: read the box and the farms again.
                self.refresh_needed = true
            end
        end
    end
end

-- One planning step a frame, so a box of hundreds of Pals never stalls the game.
function Nursery:frame()
    if not self.planner then
        return
    end
    local results = self.planner()
    if results then
        self.planner = nil
        self.results = results
        self.revision = self.revision + 1
    end
end

function Nursery:busy()
    return self.job ~= nil and not self.job.done
end

local function place_text(place)
    if not place then
        return ""
    end
    if place.kind == "box" then
        return "Palbox page " .. tostring(place.page or 1)
    end
    if place.kind == "party" then
        return "with you"
    end
    return "at " .. (place.base_name or "a base")
end

local function parent_text(pal, gender)
    local level = pal.level and (", Lv " .. math.floor(pal.level)) or ""
    return string.format("%s (%s%s, %s)", pal.nickname or pal.name or pal.id, gender, level, place_text(pal.place))
end

local function shown(result, show)
    if show == "game" then
        return true
    end
    if show == "ready" then
        return result.ready
    end
    return result.ready and not result.owned
end

function Nursery:visible(show)
    show = show or self.settings:get("breed.show")
    local list = {}
    for _, result in ipairs(self.results or {}) do
        if shown(result, show) then
            list[#list + 1] = result
        end
    end
    return list
end

function Nursery:count(show)
    local count = 0
    for _, result in ipairs(self.results or {}) do
        if shown(result, show) then
            count = count + 1
        end
    end
    return count
end

function Nursery:missing_text(result)
    local parts = {}
    for _, need in ipairs(result.missing or {}) do
        local name = self:name(need.entry.id)
        if need.other_gender then
            parts[#parts + 1] = (need.gender == "male" and "a male " or "a female ") .. name
        else
            parts[#parts + 1] = name
        end
    end
    return table.concat(parts, ", ")
end

function Nursery:pair_text(result)
    if result.ready then
        return string.format("%s + %s", parent_text(result.father, "male"), parent_text(result.mother, "female"))
    end
    return string.format("Parents: %s (male) + %s (female). You need: %s",
        self:name(result.father_species.id), self:name(result.mother_species.id), self:missing_text(result))
end

function Nursery:chosen_result(list)
    for _, result in ipairs(list) do
        if result.child.key == self.chosen then
            return result
        end
    end
    return list[1]
end

-- The farm a job would use: one that already has a Cake, then the one with the fewest Pals.
function Nursery:farm()
    local best
    for _, farm in ipairs(self.farms or {}) do
        if not best then
            best = farm
        else
            local cake, best_cake = farm.cake == true, best.cake == true
            if cake ~= best_cake then
                if cake then
                    best = farm
                end
            elseif #(farm.assigned or {}) < #(best.assigned or {}) then
                best = farm
            end
        end
    end
    return best
end

local function farm_text(farm)
    local pals = {}
    for _, pal in ipairs(farm.assigned or {}) do
        pals[#pals + 1] = pal.name or pal.id
    end
    local doing = #pals > 0 and table.concat(pals, " + ") or "empty"
    local cake = farm.cake == false and ", no Cake" or ""
    return string.format("%s: %s%s", farm.base_name or "base", doing, cake)
end

-- Starts breeding the chosen Pal. Returns the command for the game side, or nil.
function Nursery:start()
    if self:busy() then
        return nil
    end
    local result = self:chosen_result(self:visible())
    local farm = self:farm()
    if not result then
        self.notify("Nothing to breed yet")
        return nil
    end
    if not result.ready then
        self.notify("You need: " .. self:missing_text(result), 6.0)
        return nil
    end
    if not farm then
        self.notify(self.farms_failed and "Breeding farms not readable. See UE4SS.log" or "Build a Breeding Farm at one of your bases first")
        return nil
    end
    self.command = {
        child_name = self:name(result.child.id),
        farm = farm,
        father = result.father,
        mother = result.mother,
    }
    self.job = { done = false, stage = "move" }
    self.revision = self.revision + 1
    self.notify("Taking the parents of " .. self.command.child_name .. " to " .. (farm.base_name or "your base"))
    return self.command
end

function Nursery:take_command()
    local command = self.command
    self.command = nil
    return command
end

function Nursery:choose(key)
    self.chosen = key
    self.revision = self.revision + 1
end

local function count_text(counts)
    if not counts then
        return "Reading your Pals"
    end
    return string.format("%d in the Palbox, %d with you, %d at bases", counts.box or 0, counts.party or 0, counts.base or 0)
end

function Nursery:launch_item(menu, chosen, farm)
    local item = { kind = "action", launch = true, running = self:busy() }
    if self:busy() then
        item.label = "Breeding..."
        item.description = "Moving the parents to the breeding farm"
        item.change = function() end
        return item
    end
    if not chosen then
        item.label = "Nothing to breed yet"
        item.description = self.results and "Your Pals cannot make any Pal with this filter. Show every Pal you can make"
            or "Working out what your Pals can make"
        return item
    end
    local name = self:name(chosen.child.id)
    item.label = "Breed " .. name
    item.change = function() menu.breed() end
    if not chosen.ready then
        item.description = self:pair_text(chosen)
        return item
    end
    local where = farm and ("the breeding farm at " .. (farm.base_name or "your base")) or "a breeding farm"
    item.description = string.format("Puts %s and %s in %s and adds a Cake from your bag. The egg appears next to the farm",
        parent_text(chosen.father, "male"), parent_text(chosen.mother, "female"), where)
    return item
end

-- The page's rows, built again only when something they show has changed.
function Nursery:items(menu)
    local show = self.settings:get("breed.show")
    local key = table.concat({ self.revision, tostring(self.chosen), show, tostring(self.results ~= nil) }, "|")
    if self.rows and self.rows_key == key then
        return self.rows
    end
    local list = self:visible()
    local chosen = self:chosen_result(list)
    local farm = self:farm()
    local rows = { self:launch_item(menu, chosen, farm) }
    local status
    if self.tables_failed then
        status = "Breeding data not readable in this game version. See UE4SS.log"
    elseif not self.data then
        status = "Reading the game's breeding data"
    elseif not self.results then
        status = "Working out what your Pals can make"
    else
        status = string.format("%d Pals, %d you do not have", self:count("ready"), self:count("new"))
    end
    local can = { kind = "info", label = "You can make", value_text = status, section = "Your Pals" }
    rows[#rows + 1] = can
    rows[#rows + 1] = { kind = "info", label = "Pals read", value_text = count_text(self.counts) }
    rows[#rows + 1] = {
        kind = "info",
        label = "Breeding farm",
        value_text = farm and farm_text(farm) or (self.farms and "None built yet" or "Looking for it"),
    }
    rows[#rows + 1] = {
        kind = "choice",
        label = "Show",
        description = "Which Pals to list",
        value_text = string.format(SHOW_LABELS[show] or "%d", self:count(show)),
        change = function(step)
            local index = 1
            for position, value in ipairs(SHOW_ORDER) do
                if value == show then
                    index = position
                end
            end
            self.settings:set("breed.show", SHOW_ORDER[(index - 1 + (step or 1)) % #SHOW_ORDER + 1])
            menu.changed()
            self.revision = self.revision + 1
        end,
    }
    for index, result in ipairs(list) do
        local child_key = result.child.key
        local tag = nil
        if not result.ready then
            tag = "NEED"
        elseif not result.owned then
            tag = "NEW"
        end
        rows[#rows + 1] = {
            kind = "pal",
            section = index == 1 and "Pick one" or nil,
            label = self:name(result.child.id),
            name = self:name(result.child.id),
            icon = self:icon(result.child.id),
            value_text = tag,
            marked = chosen ~= nil and chosen.child.key == child_key,
            description = self:pair_text(result),
            change = function() self:choose(child_key) end,
        }
    end
    self.rows, self.rows_key = rows, key
    return rows
end

-- The big portrait on the right of the menu: the Pal the button would make.
function Nursery:highlight()
    local chosen = self:chosen_result(self:visible())
    if not chosen then
        return nil
    end
    return {
        name = self:name(chosen.child.id),
        icon = self:icon(chosen.child.id),
        category_label = string.format("%s + %s", self:name(chosen.father_species.id), self:name(chosen.mother_species.id)),
    }
end

return Nursery
