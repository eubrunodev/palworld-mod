local Geometry = require("encosted.domain.geometry")
local Paldex = require("encosted.domain.paldex")
local Rarity = require("encosted.domain.rarity")
local Format = require("encosted.application.format")

local Alerts = {}
Alerts.__index = Alerts

Alerts.RANGES = { 50, 100, 150, 250 }
Alerts.SECONDS = { 5, 8, 12, 20 }

local METER = Geometry.WORLD_UNITS_PER_METER
local VISIBLE = 3
local WAITING = 12
local STRESSED = 0.5
local FORGET = { rare = 120.0, raid = 60.0, care = 120.0 }
local SETTINGS = { rare = "alerts.rare", raid = "alerts.raid", care = "alerts.care", egg = "alerts.egg" }
local RARE_TITLES = { lucky = "LUCKY PAL", alpha = "ALPHA PAL", predator = "PREDATOR PAL" }
local RARE_LABELS = { lucky = "Lucky", alpha = "Alpha", predator = "Predator" }
local SICKNESS = { "Cold", "Sprain", "Overeating", "Ulcer", "Fracture", "Weakened", "Depressed", "Element sickness" }
local HURT = { "Hurt", "Badly hurt" }
local FAINTED_HEALTH = 3
local HUNGER = { "Hungry", "Starving" }

function Alerts.new(deps)
    local self = setmetatable({}, Alerts)
    self.settings = deps.settings
    self.paldex = deps.paldex or Paldex.new()
    self.now = 0.0
    self.latches = { rare = {}, raid = {}, care = {} }
    self.hatched = {}
    self.tracked = {}
    self.waiting = {}
    self.shown = {}
    return self
end

function Alerts:enabled(kind)
    return self.settings:get(SETTINGS[kind]) == true
end

function Alerts:request()
    local rare, raid, care, egg = self:enabled("rare"), self:enabled("raid"), self:enabled("care"), self:enabled("egg")
    if not (rare or raid or care or egg) then
        return nil
    end
    return {
        rare = rare and self.settings:get("alerts.rare_range") * METER or nil,
        camps = raid or care,
        workers = care,
        eggs = egg,
    }
end

function Alerts:rise(kind, id, now)
    local latch = self.latches[kind]
    local fresh = latch[id] == nil
    latch[id] = now
    return fresh
end

function Alerts:forget(kind, now)
    local latch, limit = self.latches[kind], FORGET[kind]
    for id, seen in pairs(latch) do
        if now < seen or now - seen > limit then
            latch[id] = nil
        end
    end
end

function Alerts:push(toast)
    for index = #self.waiting, 1, -1 do
        if self.waiting[index].id == toast.id then
            table.remove(self.waiting, index)
        end
    end
    for index = #self.shown, 1, -1 do
        if self.shown[index].id == toast.id then
            table.remove(self.shown, index)
        end
    end
    self.waiting[#self.waiting + 1] = toast
    while #self.waiting > WAITING do
        table.remove(self.waiting, 1)
    end
end

function Alerts:pal_name(id, nickname, level)
    local name = nickname or (id ~= "" and self.paldex:name(id)) or "New Pal"
    if level then
        return string.format("%s Lv %d", name, level)
    end
    return name
end

function Alerts:pal_icon(id)
    if not id or id == "" then
        return nil
    end
    return self.paldex:icon(id)
end

function Alerts:watch_rare(list, now)
    self.rare = list
    self.tracked = {}
    if not list then
        return
    end
    for _, pal in ipairs(list) do
        self.tracked[pal.key] = pal
        local kind = Rarity.of(pal.id, pal.lucky)
        pal.kind = kind
        if kind and self:rise("rare", pal.key .. ":" .. pal.id, now) and self:enabled("rare") then
            self:push({
                id = "rare:" .. pal.key,
                kind = "rare",
                title = RARE_TITLES[kind],
                name = self:pal_name(pal.id, nil, pal.level),
                icon = self:pal_icon(pal.id),
                track = pal.key,
                x = pal.x,
                y = pal.y,
            })
        end
    end
    self:forget("rare", now)
end

local function camp_names(camps)
    for index, camp in ipairs(camps) do
        camp.label = camp.name or ("Base " .. index)
    end
end

local function attack_note(camp)
    if camp.raid == "coming" then
        return "Raid on the way"
    end
    if camp.raid then
        return "Raid at the base"
    end
    local enemies = camp.enemies or 0
    if enemies == 1 then
        return "1 enemy inside"
    end
    if enemies > 1 then
        return string.format("%d enemies inside", enemies)
    end
    return "Fighting at the base"
end

local function attacked(camp)
    return camp.raid ~= nil or camp.battle == true or (camp.enemies or 0) > 0
end

local function troubles(worker)
    local list = {}
    local health = worker.health or 0
    if worker.fainted or health >= FAINTED_HEALTH then
        list[#list + 1] = "Fainted"
    elseif HURT[health] then
        list[#list + 1] = HURT[health]
    end
    if (worker.sick or 0) > 0 then
        list[#list + 1] = SICKNESS[worker.sick] or "Sick"
    end
    if HUNGER[worker.hunger or 0] then
        list[#list + 1] = HUNGER[worker.hunger]
    end
    if worker.sanity and worker.sanity < STRESSED then
        list[#list + 1] = "Stressed"
    end
    return list
end

local function joined(words, limit)
    local picked = {}
    for index = 1, math.min(limit, #words) do
        picked[index] = index == 1 and words[index] or words[index]:lower()
    end
    return table.concat(picked, ", ")
end

function Alerts:watch_raids(camps, now)
    for _, camp in ipairs(camps) do
        if attacked(camp) and self:rise("raid", camp.key, now) and self:enabled("raid") then
            self:push({
                id = "raid:" .. camp.key,
                kind = "raid",
                title = "BASE UNDER ATTACK",
                name = camp.label,
                note = attack_note(camp),
                x = camp.x,
                y = camp.y,
            })
        end
    end
    self:forget("raid", now)
end

function Alerts:care_toast(camp, fresh)
    if #fresh == 1 then
        local worker = fresh[1].worker
        return {
            id = "care:" .. camp.key .. ":" .. tostring(worker.key),
            kind = "care",
            title = "WORKER NEEDS CARE",
            name = self:pal_name(worker.id, worker.nickname),
            note = joined(fresh[1].problems, 2) .. " - " .. camp.label,
            icon = self:pal_icon(worker.id),
        }
    end
    local words, known = {}, {}
    for _, entry in ipairs(fresh) do
        for _, problem in ipairs(entry.problems) do
            if not known[problem] then
                known[problem] = true
                words[#words + 1] = problem
            end
        end
    end
    return {
        id = "care:" .. camp.key,
        kind = "care",
        title = "WORKERS NEED CARE",
        name = string.format("%d workers", #fresh),
        note = joined(words, 2) .. " - " .. camp.label,
        count = #fresh,
    }
end

function Alerts:watch_care(camps, now)
    for _, camp in ipairs(camps) do
        local fresh = {}
        for _, worker in ipairs(camp.workers or {}) do
            local problems, new = troubles(worker), {}
            worker.problems = problems
            for _, problem in ipairs(problems) do
                if self:rise("care", camp.key .. ":" .. tostring(worker.key) .. ":" .. problem, now) then
                    new[#new + 1] = problem
                end
            end
            if #new > 0 then
                fresh[#fresh + 1] = { worker = worker, problems = new }
            end
        end
        if #fresh > 0 and self:enabled("care") then
            self:push(self:care_toast(camp, fresh))
        end
    end
    self:forget("care", now)
end

function Alerts:watch_camps(camps, now)
    self.camps = camps
    if not camps then
        return
    end
    camp_names(camps)
    self:watch_raids(camps, now)
    local read = false
    for _, camp in ipairs(camps) do
        read = read or camp.workers ~= nil
    end
    if read then
        self:watch_care(camps, now)
    end
end

function Alerts:camp_label(incubator)
    if incubator.camp then
        return incubator.camp
    end
    for _, camp in ipairs(self.camps or {}) do
        if camp.key == incubator.camp_key then
            return camp.label
        end
    end
    return "Incubator"
end

function Alerts:watch_eggs(incubators, now)
    self.eggs = incubators
    if not incubators then
        return
    end
    local seen, fresh, order = {}, {}, {}
    for _, incubator in ipairs(incubators) do
        seen[incubator.key] = true
        local before = self.hatched[incubator.key] or 0
        local ready = incubator.ready or {}
        self.hatched[incubator.key] = #ready
        if #ready > before then
            local label = self:camp_label(incubator)
            if not fresh[label] then
                fresh[label] = {}
                order[#order + 1] = label
            end
            for index = before + 1, #ready do
                fresh[label][#fresh[label] + 1] = ready[index]
            end
        end
    end
    for key in pairs(self.hatched) do
        if not seen[key] then
            self.hatched[key] = nil
        end
    end
    if not self:enabled("egg") then
        return
    end
    for _, label in ipairs(order) do
        local ids = fresh[label]
        local single = #ids == 1
        self:push({
            id = "egg:" .. label .. ":" .. tostring(now),
            kind = "egg",
            title = single and "EGG READY" or "EGGS READY",
            name = single and self:pal_name(ids[1]) or string.format("%d Pals", #ids),
            note = label,
            icon = single and self:pal_icon(ids[1]) or nil,
            count = not single and #ids or nil,
        })
    end
end

function Alerts:tick(now, held)
    local elapsed = self.ticked and math.max(0.0, now - self.ticked) or 0.0
    self.ticked = now
    local kept = {}
    for _, toast in ipairs(self.shown) do
        if held then
            toast.expires = toast.expires + elapsed
        end
        if now < toast.expires and self:enabled(toast.kind) then
            kept[#kept + 1] = toast
        end
    end
    self.shown = kept
    if held then
        return
    end
    local seconds = self.settings:get("alerts.seconds")
    while #self.shown < VISIBLE and #self.waiting > 0 do
        local toast = table.remove(self.waiting, 1)
        if self:enabled(toast.kind) then
            toast.span, toast.expires = seconds, now + seconds
            self.shown[#self.shown + 1] = toast
        end
    end
end

function Alerts:frame(report, sample, now, held)
    self.now = now
    if sample then
        self.sample = sample
    end
    if report then
        if report.rare_at ~= self.rare_at then
            self.rare_at = report.rare_at
            self:watch_rare(report.rare, now)
        end
        if report.camps_at ~= self.camps_at then
            self.camps_at = report.camps_at
            self:watch_camps(report.camps, now)
        end
        if report.eggs_at ~= self.eggs_at then
            self.eggs_at = report.eggs_at
            self:watch_eggs(report.eggs, now)
        end
    end
    self:tick(now, held)
end

function Alerts:bearing(x, y)
    local sample = self.sample
    if not (sample and x and y) then
        return nil
    end
    local distance = Geometry.distance(sample.x, sample.y, x, y)
    local cardinal = Geometry.cardinal(Geometry.yaw_to(sample.x, sample.y, x, y))
    return Format.distance(distance / METER) .. " " .. cardinal, distance
end

function Alerts:detail(toast)
    local x, y = toast.x, toast.y
    local tracked = toast.track and self.tracked[toast.track]
    if tracked then
        x, y = tracked.x, tracked.y
    end
    local where = self:bearing(x, y)
    if toast.note and where then
        return toast.note .. " - " .. where
    end
    return toast.note or where or ""
end

function Alerts:view()
    if #self.shown == 0 then
        return nil
    end
    local list = {}
    for _, toast in ipairs(self.shown) do
        local span = toast.span
        list[#list + 1] = {
            kind = toast.kind,
            title = toast.title,
            name = toast.name,
            detail = self:detail(toast),
            icon = toast.icon,
            count = toast.count,
            left = span > 0 and math.max(0.0, math.min(1.0, (toast.expires - self.now) / span)) or 0.0,
        }
    end
    return list
end

function Alerts:rare_status()
    local list = self.rare
    if list == false then
        return "Not readable"
    end
    if list == nil then
        return "Looking"
    end
    local best, best_distance
    for _, pal in ipairs(list) do
        local _, distance = self:bearing(pal.x, pal.y)
        if pal.kind and (not best_distance or (distance or 0.0) < best_distance) then
            best, best_distance = pal, distance or 0.0
        end
    end
    if not best then
        return "None nearby"
    end
    local where = self:bearing(best.x, best.y)
    local name = RARE_LABELS[best.kind] .. " " .. self:pal_name(best.id)
    return where and (name .. "  " .. where) or name
end

function Alerts:raid_status()
    local camps = self.camps
    if camps == false then
        return "Not readable"
    end
    if camps == nil then
        return "Looking"
    end
    if #camps == 0 then
        return "No base yet"
    end
    local hit = {}
    for _, camp in ipairs(camps) do
        if attacked(camp) then
            hit[#hit + 1] = camp
        end
    end
    if #hit == 1 then
        return hit[1].label .. " under attack"
    end
    if #hit > 1 then
        return string.format("%d bases under attack", #hit)
    end
    return "All quiet"
end

function Alerts:care_status()
    local camps = self.camps
    if camps == false then
        return "Not readable"
    end
    if camps == nil then
        return "Looking"
    end
    local workers, needy, read, unreadable = 0, 0, false, false
    for _, camp in ipairs(camps) do
        if camp.workers == false then
            unreadable = true
        elseif camp.workers then
            read = true
            for _, worker in ipairs(camp.workers) do
                workers = workers + 1
                if #(worker.problems or troubles(worker)) > 0 then
                    needy = needy + 1
                end
            end
        end
    end
    if not read then
        return (unreadable and "Not readable") or (#camps == 0 and "No base yet") or "Looking"
    end
    if needy > 0 then
        return string.format("%d need care", needy)
    end
    return workers == 0 and "No workers" or "All well"
end

function Alerts:egg_status()
    local incubators = self.eggs
    if incubators == false then
        return "Not readable"
    end
    if incubators == nil then
        return "Looking"
    end
    if #incubators == 0 then
        return "No incubator"
    end
    local ready = 0
    for _, incubator in ipairs(incubators) do
        ready = ready + #(incubator.ready or {})
    end
    if ready == 0 then
        return "None ready"
    end
    return string.format("%d ready", ready)
end

function Alerts:status()
    local function either(kind, read)
        if not self:enabled(kind) then
            return "Off"
        end
        return read(self)
    end
    return {
        rare = either("rare", Alerts.rare_status),
        raid = either("raid", Alerts.raid_status),
        care = either("care", Alerts.care_status),
        egg = either("egg", Alerts.egg_status),
    }
end

function Alerts:demo()
    local samples = {
        { kind = "rare", title = "LUCKY PAL", name = self:pal_name("SheepBall", nil, 12), note = "42 m NE", icon = self:pal_icon("SheepBall") },
        { kind = "raid", title = "BASE UNDER ATTACK", name = "Base 1", note = "Raid on the way - 1.2 km SE" },
        { kind = "care", title = "WORKER NEEDS CARE", name = self:pal_name("ChickenPal"), note = "Hungry - Base 1", icon = self:pal_icon("ChickenPal") },
        { kind = "egg", title = "EGG READY", name = self:pal_name("Kitsunebi"), note = "Base 1", icon = self:pal_icon("Kitsunebi") },
    }
    for _, toast in ipairs(samples) do
        if self:enabled(toast.kind) then
            toast.id = "demo:" .. toast.kind
            self:push(toast)
        end
    end
end

return Alerts
