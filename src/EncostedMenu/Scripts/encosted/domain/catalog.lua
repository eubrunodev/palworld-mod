local Geometry = require("encosted.domain.geometry")

local Catalog = {}
Catalog.__index = Catalog

function Catalog.new(data)
    local self = setmetatable({ entries = {}, by_id = {}, categories = {} }, Catalog)
    for id, category in pairs(data.categories or {}) do
        self.categories[id] = category
    end
    for _, source in ipairs(data.destinations or {}) do
        local category = self.categories[source.category] or {}
        local x, y = Geometry.map_to_world(source.map_x, source.map_y)
        local entry = {
            id = source.id,
            name = source.name,
            category = source.category,
            category_label = category.label or source.category,
            icon = category.icon,
            map_x = source.map_x,
            map_y = source.map_y,
            x = x,
            y = y,
            verified = source.verified == true,
        }
        self.entries[#self.entries + 1] = entry
        self.by_id[entry.id] = entry
    end
    return self
end

function Catalog:add_category(id, label, apart)
    self.categories[id] = { label = label, apart = apart == true }
end

function Catalog:add(source)
    local category = self.categories[source.category] or {}
    local map_x, map_y = Geometry.world_to_map(source.x, source.y)
    local entry = {
        id = source.id,
        name = source.name,
        category = source.category,
        category_label = category.label or source.category,
        icon = category.icon,
        map_x = map_x,
        map_y = map_y,
        x = source.x,
        y = source.y,
        verified = true,
    }
    self.entries[#self.entries + 1] = entry
    self.by_id[entry.id] = entry
    return entry
end

function Catalog:add_provider(id, label, provider)
    self.categories[id] = { label = label, apart = true, provider = provider }
end

function Catalog:remove(id)
    if not self.by_id[id] then
        return
    end
    self.by_id[id] = nil
    for position, entry in ipairs(self.entries) do
        if entry.id == id then
            table.remove(self.entries, position)
            return
        end
    end
end

function Catalog:find(id)
    local known = self.by_id[id]
    if known or id == nil then
        return known
    end
    for _, category in pairs(self.categories) do
        local found = category.provider and category.provider.find(id)
        if found then
            return found
        end
    end
    return nil
end

function Catalog:category_ids()
    local ids = {}
    for id in pairs(self.categories) do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    return ids
end

function Catalog:category_label(id)
    local category = self.categories[id]
    return category and category.label or id
end

function Catalog:in_category(category)
    local chosen = self.categories[category]
    if chosen and chosen.provider then
        return chosen.provider.list()
    end
    local list = {}
    local everything = category == nil or category == "all"
    for _, entry in ipairs(self.entries) do
        local own = self.categories[entry.category]
        if (everything and not (own and own.apart)) or entry.category == category then
            list[#list + 1] = entry
        end
    end
    return list
end

function Catalog:nearest_first(x, y, category)
    local list = {}
    for _, entry in ipairs(self:in_category(category)) do
        list[#list + 1] = { entry = entry, distance = Geometry.distance(x, y, entry.x, entry.y) }
    end
    table.sort(list, function(a, b)
        if a.distance == b.distance then
            return a.entry.id < b.entry.id
        end
        return a.distance < b.distance
    end)
    return list
end

return Catalog
