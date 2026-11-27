local Expect = require("expect")
local Catalog = require("encosted.domain.catalog")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

local DATA = {
    categories = {
        black_marketeer = { label = "Black Marketeer", icon = "/Game/Black" },
        pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" },
    },
    destinations = {
        { id = "near", name = "Near", category = "pal_merchant", map_x = 0.0, map_y = 10.0, verified = true },
        { id = "middle", name = "Middle", category = "black_marketeer", map_x = 50.0, map_y = 0.0, verified = false },
        { id = "far", name = "Far", category = "pal_merchant", map_x = 0.0, map_y = -200.0, verified = true },
    },
}

function Tests.entries_carry_world_position_label_and_icon()
    local entry = Catalog.new(DATA):find("middle")
    local x, y = Geometry.map_to_world(50.0, 0.0)
    Expect.near(entry.x, x)
    Expect.near(entry.y, y)
    Expect.equal(entry.category_label, "Black Marketeer")
    Expect.equal(entry.icon, "/Game/Black")
    Expect.equal(entry.verified, false)
end

function Tests.a_category_kept_apart_is_listed_only_when_asked_for()
    local catalog = Catalog.new(DATA)
    catalog:add_category("fast_travel", "Fast Travel", true)
    local x, y = Geometry.map_to_world(0.0, 1.0)
    local statue = catalog:add({ id = "fast_travel:A", name = "Statue", category = "fast_travel", x = x, y = y })
    Expect.equal(statue.category_label, "Fast Travel")
    Expect.equal(statue.verified, true)
    Expect.near(statue.map_x, 0.0, 1e-6)
    Expect.near(statue.map_y, 1.0, 1e-6)
    Expect.equal(catalog:find("fast_travel:A"), statue)
    Expect.equal(#catalog:in_category("all"), 3)
    Expect.equal(#catalog:in_category(nil), 3)
    Expect.equal(#catalog:in_category("fast_travel"), 1)
    Expect.equal(catalog:nearest_first(x, y, "all")[1].entry.id, "near")
    Expect.equal(catalog:nearest_first(x, y, "fast_travel")[1].entry.id, "fast_travel:A")
    Expect.equal(table.concat(catalog:category_ids(), ","), "black_marketeer,fast_travel,pal_merchant")
    Expect.equal(#Catalog.new(DATA):category_ids(), 2)
end

function Tests.a_provider_supplies_a_category_without_filling_the_entry_list()
    local catalog = Catalog.new(DATA)
    local x, y = Geometry.map_to_world(0.0, 3.0)
    local offered = {
        { id = "pal:Fox:1", name = "Fox", category = "pal", x = x, y = y },
        { id = "pal:Fox:2", name = "Fox", category = "pal", x = x + 90000.0, y = y },
    }
    catalog:add_provider("pal", "Pal", {
        list = function() return offered end,
        find = function(id)
            for _, entry in ipairs(offered) do
                if entry.id == id then
                    return entry
                end
            end
        end,
    })
    Expect.equal(#catalog.entries, 3)
    Expect.equal(#catalog:in_category("pal"), 2)
    Expect.equal(#catalog:in_category("all"), 3)
    Expect.equal(catalog:category_label("pal"), "Pal")
    Expect.equal(catalog:find("pal:Fox:2"), offered[2])
    Expect.equal(catalog:find("pal:Fox:9"), nil)
    Expect.equal(catalog:find(nil), nil)
    Expect.equal(catalog:find("near").name, "Near")
    Expect.equal(catalog:nearest_first(x, y, "pal")[1].entry.id, "pal:Fox:1")
    Expect.equal(table.concat(catalog:category_ids(), ","), "black_marketeer,pal,pal_merchant")
end

function Tests.entries_can_be_taken_out_again()
    local catalog = Catalog.new(DATA)
    catalog:add_category("fast_travel", "Fast Travel", true)
    catalog:add({ id = "fast_travel:base:1", name = "Base 1", category = "fast_travel", x = 0.0, y = 0.0 })
    Expect.equal(#catalog.entries, 4)
    catalog:remove("fast_travel:base:1")
    catalog:remove("fast_travel:base:1")
    catalog:remove("never there")
    Expect.equal(#catalog.entries, 3)
    Expect.equal(catalog:find("fast_travel:base:1"), nil)
    Expect.equal(#catalog:in_category("fast_travel"), 0)
end

function Tests.nearest_first_sorts_by_distance()
    local catalog = Catalog.new(DATA)
    local x, y = Geometry.map_to_world(0.0, 0.0)
    local list = catalog:nearest_first(x, y, "all")
    Expect.equal(list[1].entry.id, "near")
    Expect.equal(list[2].entry.id, "middle")
    Expect.equal(list[3].entry.id, "far")
    Expect.near(list[1].distance, 4590.0, 0.01)
end

function Tests.category_filter_keeps_only_that_category()
    local catalog = Catalog.new(DATA)
    local x, y = Geometry.map_to_world(0.0, 0.0)
    local list = catalog:nearest_first(x, y, "pal_merchant")
    Expect.equal(#list, 2)
    Expect.equal(list[2].entry.id, "far")
    Expect.equal(#catalog:in_category("black_marketeer"), 1)
end

function Tests.categories_are_listed_in_a_stable_order()
    local ids = Catalog.new(DATA):category_ids()
    Expect.equal(table.concat(ids, ","), "black_marketeer,pal_merchant")
end

function Tests.shipped_data_loads()
    local catalog = Catalog.new(require("encosted.data.destinations"))
    Expect.truthy(#catalog.entries >= 20)
    local seen = {}
    for _, entry in ipairs(catalog.entries) do
        Expect.falsy(seen[entry.id], "duplicate id " .. entry.id)
        seen[entry.id] = true
        Expect.truthy(entry.icon, "missing icon for " .. entry.id)
    end
end

return Tests
