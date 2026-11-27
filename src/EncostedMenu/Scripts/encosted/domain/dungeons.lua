local Geometry = require("encosted.domain.geometry")

local Dungeons = {}
Dungeons.__index = Dungeons

local CATEGORY, LABEL, REALM_LABEL = "dungeon", "Dungeon", "Sealed Realm"
local MATCH_RADIUS = 80.0 * Geometry.WORLD_UNITS_PER_METER
local TOUGH_LEVELS = 5
local REACH = { mine = 0, plus3 = 3, plus5 = 5, any = math.huge }

Dungeons.CATEGORY = CATEGORY
Dungeons.LABEL = LABEL
Dungeons.REACHES = { "mine", "plus3", "plus5", "any" }
Dungeons.TOUGH_LEVELS = TOUGH_LEVELS

local function spot_name(source, paldex)
    if source.kind == "sealed_realm" then
        local boss = paldex and paldex:name(source.boss) or source.boss
        return REALM_LABEL .. " (" .. tostring(boss) .. ")"
    end
    if source.region then
        return source.region .. " dungeon"
    end
    return LABEL
end

function Dungeons.new(data, paldex)
    local self = setmetatable({ spots = {}, listed = {}, by_id = {}, version = 0, filtered = {} }, Dungeons)
    for _, source in ipairs(data and data.spots or {}) do
        local realm = source.kind == "sealed_realm"
        self.spots[#self.spots + 1] = {
            id = source.id,
            realm = realm,
            name = spot_name(source, paldex),
            icon = realm and paldex and paldex:icon(source.boss) or nil,
            x = source.x,
            y = source.y,
            z = source.z or 0.0,
        }
    end
    self:observe(nil)
    return self
end

function Dungeons:count()
    return #self.spots
end

function Dungeons:spot_near(x, y)
    local best, best_distance = nil, MATCH_RADIUS
    for _, spot in ipairs(self.spots) do
        local distance = Geometry.distance(x, y, spot.x, spot.y)
        if distance <= best_distance then
            best, best_distance = spot, distance
        end
    end
    return best
end

local function plural(count, word)
    return count == 1 and ("1 " .. word) or (count .. " " .. word .. "s")
end

function Dungeons.closing_text(seconds)
    if seconds == nil then
        return nil
    end
    if seconds < 60.0 then
        return "closes in under a minute"
    end
    local minutes = math.floor(seconds / 60.0)
    if minutes < 60 then
        return "closes in " .. minutes .. " min"
    end
    return string.format("closes in %d h %02d min", minutes // 60, minutes % 60)
end

function Dungeons.gap_text(gap)
    if not gap or gap <= 0 then
        return nil
    end
    return plural(gap, "level") .. " above you"
end

local function classify(entry, player)
    entry.gap = nil
    entry.warning = nil
    entry.seal = nil
    if not entry.level then
        entry.category = CATEGORY .. "_unknown"
        entry.warning = entry.live and "level not readable" or "level unknown, may be closed now"
        if entry.realm and not entry.live then
            entry.warning = "level unknown"
        end
        return
    end
    if not player then
        entry.category = CATEGORY
        return
    end
    entry.gap = entry.level - player
    if entry.gap <= 0 then
        entry.category = CATEGORY
        return
    end
    entry.category = entry.gap > TOUGH_LEVELS and (CATEGORY .. "_hard") or (CATEGORY .. "_tough")
    entry.warning = Dungeons.gap_text(entry.gap)
    entry.seal = "!"
end

local function title_with_level(level, title)
    if level then
        return string.format("Lv %d %s", level, title)
    end
    return title
end

local function make_entry(fields)
    local map_x, map_y = Geometry.world_to_map(fields.x, fields.y)
    fields.name = title_with_level(fields.level, fields.title)
    fields.category_label = fields.realm and REALM_LABEL or LABEL
    fields.map_x, fields.map_y = map_x, map_y
    fields.verified = true
    return fields
end

local function live_id(found)
    if found.id and found.id ~= "" then
        return CATEGORY .. ":" .. found.id
    end
    return string.format("%s:%d:%d", CATEGORY, math.floor(found.x / 100.0), math.floor(found.y / 100.0))
end

function Dungeons:from_game(open)
    local listed = {}
    for _, found in ipairs(open) do
        if type(found.x) == "number" and type(found.y) == "number" then
            local spot = self:spot_near(found.x, found.y)
            local realm = found.fixed == true or (spot ~= nil and spot.realm)
            listed[#listed + 1] = make_entry({
                id = live_id(found),
                title = found.name or (spot and spot.name) or (realm and REALM_LABEL or LABEL),
                level = found.level,
                realm = realm,
                icon = spot and spot.icon or nil,
                live = true,
                defeated = found.defeated == true,
                closes_at = found.closes_at,
                x = found.x,
                y = found.y,
                z = found.z or 0.0,
            })
        end
    end
    return listed
end

function Dungeons:from_spots()
    local listed = {}
    for _, spot in ipairs(self.spots) do
        listed[#listed + 1] = make_entry({
            id = CATEGORY .. ":" .. spot.id,
            title = spot.name,
            realm = spot.realm,
            icon = spot.icon,
            live = false,
            x = spot.x,
            y = spot.y,
            z = spot.z,
        })
    end
    return listed
end

function Dungeons:observe(info)
    info = info or {}
    self.player_level = type(info.level) == "number" and math.floor(info.level) or nil
    self.readable = type(info.open) == "table"
    self.listed = self.readable and self:from_game(info.open) or self:from_spots()
    self.by_id = {}
    for _, entry in ipairs(self.listed) do
        classify(entry, self.player_level)
        self.by_id[entry.id] = entry
    end
    self.version = self.version + 1
    self.filtered = {}
    self.detail_second = nil
end

function Dungeons:fits(entry, reach)
    if entry.defeated then
        return false
    end
    local above = REACH[reach] or REACH.mine
    if above == math.huge or not entry.gap then
        return true
    end
    return entry.gap <= above
end

function Dungeons:refresh_details(now)
    local second = math.floor(now)
    if self.detail_second == second then
        return
    end
    self.detail_second = second
    for _, entry in ipairs(self.listed) do
        entry.detail = entry.closes_at and Dungeons.closing_text(entry.closes_at - now) or nil
    end
end

function Dungeons:entries(reach, now)
    if now then
        self:refresh_details(now)
    end
    local cached = self.filtered[reach or "mine"]
    if cached then
        return cached
    end
    local list = {}
    for _, entry in ipairs(self.listed) do
        if self:fits(entry, reach) then
            list[#list + 1] = entry
        end
    end
    self.filtered[reach or "mine"] = list
    return list
end

function Dungeons:pins(reach)
    local key = "pins:" .. tostring(reach or "mine")
    local cached = self.filtered[key]
    if cached then
        return cached
    end
    local list = {}
    for _, entry in ipairs(self:entries(reach)) do
        if entry.live then
            list[#list + 1] = { x = entry.x, y = entry.y, z = entry.z }
        end
    end
    self.filtered[key] = list
    return list
end

function Dungeons:summary(reach)
    if not self.readable then
        return nil
    end
    local open = 0
    for _, entry in ipairs(self.listed) do
        if not entry.defeated then
            open = open + 1
        end
    end
    return { open = open, fitting = #self:entries(reach) }
end

function Dungeons:find(id)
    return self.by_id[id]
end

return Dungeons
