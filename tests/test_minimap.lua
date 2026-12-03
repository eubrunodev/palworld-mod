local Expect = require("expect")
local FakeGame = require("fake_game")
local Autopilot = require("encosted.domain.autopilot")
local Catalog = require("encosted.domain.catalog")
local Geometry = require("encosted.domain.geometry")
local Minimap = require("encosted.domain.minimap")
local MapPanel = require("encosted.application.map_panel")
local Session = require("encosted.application.session")
local Settings = require("encosted.application.settings")
local MinimapView = require("encosted.ui.minimap_view")

local Tests = {}

local METER = Geometry.WORLD_UNITS_PER_METER
local MAP_TEXTURE = "T_WorldMap"

function Tests.the_window_is_centered_on_the_player_in_the_map_texture()
    local window = Minimap.window(-211552.453125, 262807.65625, 500.0 * METER)
    Expect.near(window.u + window.u_width / 2.0, 0.6814, 0.0001)
    Expect.near(window.v + window.v_height / 2.0, 0.3872, 0.0001)
    Expect.near(window.u_width, 1000.0 * METER / 1448800.0, 1e-9)
    Expect.near(window.v_height, window.u_width, 1e-9)
    Expect.near(window.left, 0.0)
    Expect.near(window.top, 0.0)
    Expect.near(window.width, 1.0)
    Expect.near(window.height, 1.0)
end

function Tests.the_window_is_cut_where_the_map_ends()
    local window = Minimap.window(349400.0 - 100.0 * METER, 0.0, 500.0 * METER)
    Expect.near(window.v, 0.0)
    Expect.near(window.top, 0.4)
    Expect.near(window.height, 0.6)
    Expect.near(window.left, 0.0)
    Expect.near(window.width, 1.0)
    Expect.equal(Minimap.window(349400.0 + 900.0 * METER, 0.0, 500.0 * METER), nil)
    Expect.equal(Minimap.window(0.0, -724400.0 - 900.0 * METER, 500.0 * METER), nil)
end

local function place(id, north, east, category)
    return { id = id, x = north * METER, y = east * METER, category = category or "pal_merchant" }
end

function Tests.markers_put_north_up_and_east_right()
    local markers = Minimap.markers({ place("north", 250, 0), place("east", 0, 100), place("far", 0, 900) }, 0.0, 0.0, 500.0 * METER)
    Expect.equal(#markers, 2)
    Expect.near(markers[1].x, 0.0)
    Expect.near(markers[1].y, -0.5)
    Expect.near(markers[2].x, 0.2)
    Expect.near(markers[2].y, 0.0)
    Expect.equal(markers[1].chosen, false)
    Expect.equal(markers[1].category, "pal_merchant")
end

function Tests.the_chosen_destination_is_kept_on_the_edge_and_listed_last()
    local far, near = place("far", -2000, 1000, "black_marketeer"), place("near", 100, 100)
    local markers = Minimap.markers({ far, near }, 0.0, 0.0, 500.0 * METER, far)
    Expect.equal(#markers, 2)
    Expect.equal(markers[1].chosen, false)
    local chosen = markers[2]
    Expect.equal(chosen.chosen, true)
    Expect.equal(chosen.edge, true)
    Expect.near(chosen.y, 1.0)
    Expect.near(chosen.x, 0.5)
    local outside = Minimap.markers({ near }, 0.0, 0.0, 500.0 * METER, place("elsewhere", 100, -100))
    Expect.equal(#outside, 2)
    Expect.equal(outside[2].edge, false)
    Expect.near(outside[2].x, -0.2)
end

function Tests.looking_around_drags_the_minimap()
    local x, y = Minimap.drag(0.5, 0.5, 13.0, 0.0)
    Expect.near(x, 0.6)
    Expect.near(y, 0.5)
    x, y = Minimap.drag(0.5, 0.5, 0.0, 13.0)
    Expect.near(x, 0.5)
    Expect.near(y, 0.3)
    x, y = Minimap.drag(0.95, 0.05, 40.0, 40.0)
    Expect.near(x, 1.0)
    Expect.near(y, 0.0)
    x, y = Minimap.drag(0.5, 0.5, 170.0, 0.0)
    Expect.near(x, 0.5)
    Expect.near(y, 0.5)
end

function Tests.arrow_keys_nudge_and_stop_at_the_screen_edge()
    local x, y = Minimap.nudge(0.5, 0.5, 1, -1)
    Expect.near(x, 0.52)
    Expect.near(y, 0.46)
    x, y = Minimap.nudge(0.0, 1.0, -1, 1)
    Expect.near(x, 0.0)
    Expect.near(y, 1.0)
end

function Tests.placement_keeps_the_panel_on_screen()
    local x, y = Minimap.place(0.0, 0.0, 1920.0, 1080.0, 240.0, 266.0, 24.0)
    Expect.near(x, 24.0)
    Expect.near(y, 24.0)
    x, y = Minimap.place(1.0, 1.0, 1920.0, 1080.0, 240.0, 266.0, 24.0)
    Expect.near(x, 1920.0 - 240.0 - 24.0)
    Expect.near(y, 1080.0 - 266.0 - 24.0)
    x, y = Minimap.place(7.0, -3.0, 1920.0, 1080.0, 240.0, 266.0, 24.0)
    Expect.near(x, 1920.0 - 240.0 - 24.0)
    Expect.near(y, 24.0)
    Expect.equal(Minimap.size("large"), 320.0)
    Expect.equal(Minimap.size("unknown"), Minimap.size("medium"))
end

local function sample_at(map_x, map_y, time, extra)
    local x, y = Geometry.map_to_world(map_x, map_y)
    local sample = { now = time or 1.0, x = x, y = y, z = 0.0, yaw = 0.0, pitch = 0.0, mounted = false }
    for key, value in pairs(extra or {}) do
        sample[key] = value
    end
    return sample
end

function Tests.the_panel_describes_what_to_draw()
    local settings = Settings.new({ ["minimap.range"] = 1000, ["minimap.size"] = "large", ["minimap.x"] = 0.25, ["minimap.y"] = 0.75 })
    local panel = MapPanel.new(settings)
    Expect.equal(panel:view(nil, {}, nil), nil)
    local view = panel:view(sample_at(75.4, -439.6, 1.0, { yaw = 90.0 }), {}, nil)
    Expect.equal(view.coordinates, "75, -440")
    Expect.equal(view.range_text, "1.0 km")
    Expect.equal(view.size, 320.0)
    Expect.near(view.x, 0.25)
    Expect.near(view.y, 0.75)
    Expect.near(view.heading, 90.0)
    Expect.equal(view.placing, false)
    Expect.near(view.window.u_width, 2000.0 * METER / 1448800.0, 1e-9)
    settings:toggle("hud.minimap")
    Expect.equal(panel:view(sample_at(0, 0), {}, nil), nil)
end

function Tests.saved_minimap_options_are_validated()
    local settings = Settings.new(Settings.parse("minimap.range=750\nminimap.size=huge\nminimap.x=0.4\nminimap.y=abc\nhud.minimap=false\n"))
    Expect.equal(settings:get("minimap.range"), 500)
    Expect.equal(settings:get("minimap.size"), "medium")
    Expect.near(settings:get("minimap.x"), 0.4)
    Expect.near(settings:get("minimap.y"), 0.0)
    Expect.equal(settings:get("hud.minimap"), false)
    local kept = Settings.new(Settings.parse(settings:serialize()))
    Expect.near(kept:get("minimap.x"), 0.4)
    Expect.equal(Settings.new():get("hud.minimap"), true)
    Expect.near(Settings.new():get("minimap.x"), 1.0)
end

local DATA = {
    categories = {
        black_marketeer = { label = "Black Marketeer", icon = "/Game/Black" },
        pal_merchant = { label = "Pal Merchant", icon = "/Game/Pal" },
    },
    destinations = {
        { id = "near", name = "Near", category = "pal_merchant", map_x = 0.0, map_y = 10.0, verified = true },
        { id = "far", name = "Far", category = "black_marketeer", map_x = 0.0, map_y = -900.0, verified = false },
    },
}

local function build(values)
    local saved = {}
    local session = Session.new({
        settings = Settings.new(values),
        catalog = Catalog.new(DATA),
        autopilot = Autopilot.new(),
        version = "test",
        save = function(text) saved[#saved + 1] = text end,
    })
    return session, saved
end

local function open_move_row(session, time)
    session:handle("menu")
    local view
    for _ = 1, 12 do
        view = session:frame(sample_at(0, 0, time), time).menu
        if view.title == "Map & Radar" then
            break
        end
        session:handle("page_next")
    end
    Expect.equal(view.title, "Map & Radar")
    for _ = 1, 12 do
        view = session:frame(sample_at(0, 0, time), time).menu
        if view.items[view.selected].label == "Move minimap" then
            return view
        end
        session:handle("down")
    end
    error("the Move minimap row was never selected")
end

function Tests.the_minimap_is_part_of_every_frame_and_marks_the_destination()
    local session = build()
    local state = session:frame(sample_at(0, 0, 1.0), 1.0)
    Expect.equal(state.minimap.coordinates, "0, 0")
    Expect.equal(state.minimap.range_text, "500 m")
    Expect.equal(#state.minimap.markers, 1)
    Expect.equal(state.minimap.markers[1].chosen, false)
    session:select_destination("far")
    state = session:frame(sample_at(0, 0, 1.1), 1.1)
    Expect.equal(#state.minimap.markers, 2)
    Expect.equal(state.minimap.markers[2].chosen, true)
    Expect.equal(state.minimap.markers[2].edge, true)
    Expect.near(state.minimap.markers[2].y, 1.0)
    session.settings:toggle("hud.minimap")
    Expect.equal(session:frame(sample_at(0, 0, 1.2), 1.2).minimap, nil)
    Expect.equal(session:frame(nil, 1.3).minimap, nil)
end

function Tests.the_map_page_lists_the_minimap_options()
    local session, saved = build()
    local view = open_move_row(session, 1.0)
    local labels = {}
    for _, item in ipairs(view.items) do
        labels[item.label] = item
    end
    Expect.equal(labels["Minimap"].on, true)
    Expect.equal(labels["Minimap"].section, "Minimap")
    Expect.equal(labels["Minimap size"].value_text, "Medium")
    Expect.equal(labels["Minimap zoom"].value_text, "500 m")
    Expect.equal(labels["Move minimap"].kind, "action")
    Expect.equal(labels["Map markers"].kind, "planned")
    session:handle("down")
    session:handle("right")
    session:handle("down")
    session:handle("left")
    Expect.equal(session.settings:get("minimap.size"), "large")
    Expect.equal(session.settings:get("minimap.range"), 250)
    Expect.contains(saved[#saved], "minimap.range=250")
    Expect.contains(saved[#saved], "minimap.size=large")
end

function Tests.moving_follows_the_camera_and_insert_places_it()
    local session, saved = build({ ["minimap.x"] = 0.5, ["minimap.y"] = 0.5 })
    open_move_row(session, 1.0)
    session:handle("right")
    local state = session:frame(sample_at(0, 0, 1.1), 1.1)
    Expect.equal(state.menu, nil)
    Expect.equal(state.minimap.placing, true)
    Expect.near(state.minimap.x, 0.5)
    state = session:frame(sample_at(0, 0, 1.2, { yaw = 13.0, pitch = -6.5 }), 1.2)
    Expect.near(state.minimap.x, 0.6)
    Expect.near(state.minimap.y, 0.6)
    state = session:frame(sample_at(0, 0, 1.3, { yaw = 0.0, pitch = 353.5 }), 1.3)
    Expect.near(state.minimap.x, 0.5)
    Expect.near(state.minimap.y, 0.6)
    Expect.equal(#saved, 0)
    session:handle("menu")
    state = session:frame(sample_at(0, 0, 1.4, { yaw = 30.0 }), 1.4)
    Expect.equal(state.notice, "Minimap placed")
    Expect.equal(state.menu, nil)
    Expect.equal(state.minimap.placing, false)
    Expect.near(state.minimap.x, 0.5)
    Expect.near(Settings.new(Settings.parse(saved[#saved])):get("minimap.y"), 0.6)
    session:handle("menu")
    Expect.truthy(session:frame(sample_at(0, 0, 1.5), 1.5).menu)
end

function Tests.arrow_keys_move_it_and_f10_puts_it_back()
    local session, saved = build({ ["minimap.x"] = 0.5, ["minimap.y"] = 0.5, ["hud.minimap"] = false })
    open_move_row(session, 1.0)
    session:handle("right")
    Expect.equal(session.settings:get("hud.minimap"), true)
    session:handle("left")
    session:handle("left")
    session:handle("down")
    session:handle("page_next")
    local state = session:frame(sample_at(0, 0, 1.1), 1.1)
    Expect.near(state.minimap.x, 0.46)
    Expect.near(state.minimap.y, 0.54)
    Expect.equal(state.menu, nil)
    session:handle("stop")
    state = session:frame(sample_at(0, 0, 1.2), 1.2)
    Expect.equal(state.notice, "Minimap put back")
    Expect.equal(state.minimap, nil)
    Expect.near(session.settings:get("minimap.x"), 0.5)
    Expect.near(session.settings:get("minimap.y"), 0.5)
    Expect.contains(saved[#saved], "hud.minimap=false")
    session:handle("menu")
    Expect.equal(session:frame(sample_at(0, 0, 1.3), 1.3).menu.title, "Map & Radar")
end

function Tests.the_minimap_cannot_be_moved_while_autopilot_steers_the_camera()
    local session = build()
    session:frame(sample_at(0, 0, 1.0), 1.0)
    session:handle("autopilot")
    open_move_row(session, 1.1)
    session:handle("right")
    local state = session:frame(sample_at(0, 0, 1.2), 1.2)
    Expect.equal(state.notice, "Stop autopilot before moving the minimap")
    Expect.equal(state.minimap.placing, false)
    Expect.truthy(state.menu)
end

function Tests.f8_while_moving_places_it_and_starts_the_autopilot()
    local session, saved = build()
    open_move_row(session, 1.0)
    session:handle("right")
    session:frame(sample_at(0, 0, 1.1), 1.1)
    session:handle("up")
    session:handle("autopilot")
    local state = session:frame(sample_at(0, 0, 1.2, { yaw = 20.0 }), 1.2)
    Expect.equal(state.minimap.placing, false)
    Expect.equal(session.autopilot.active, true)
    Expect.contains(saved[#saved], "minimap.x=1.0")
    Expect.near(state.minimap.x, 1.0)
end

local function recording_canvas(width, height, map_available)
    local canvas = { width = width, height = height, scale = height / 1080.0, texts = {}, rects = {}, regions = {}, lines = 0, polygons = {} }
    function canvas:rect(x, y, rect_width, rect_height, color)
        self.rects[#self.rects + 1] = { x = x, y = y, width = rect_width, height = rect_height, color = color }
    end
    function canvas:line()
        self.lines = self.lines + 1
    end
    function canvas:polygon(x, y, radius)
        self.polygons[#self.polygons + 1] = { x = x, y = y, radius = radius }
    end
    function canvas:text(text, x, y, size)
        self.texts[#self.texts + 1] = { text = text, x = x, y = y, size = size }
    end
    function canvas:text_width(text, size)
        return #text * 9.0 * size
    end
    function canvas:region(path, x, y, region_width, region_height, u, v, u_width, v_height)
        if not map_available then
            return false
        end
        self.regions[#self.regions + 1] = { path = path, x = x, y = y, width = region_width, height = region_height, u = u, v = v, u_width = u_width, v_height = v_height }
        return true
    end
    function canvas:shows(text)
        for _, entry in ipairs(self.texts) do
            if entry.text == text then
                return true
            end
        end
        return false
    end
    return canvas
end

local function panel_view(extra)
    local settings = Settings.new(extra)
    local far = place("far", -2000, 1000, "black_marketeer")
    local world_x, world_y = Geometry.map_to_world(75.0, -440.0)
    far.x, far.y = far.x + world_x, far.y + world_y
    local near = { id = "near", x = world_x + 100.0 * METER, y = world_y + 100.0 * METER, category = "pal_merchant" }
    return MapPanel.new(settings):view(sample_at(75.0, -440.0, 1.0, { yaw = 45.0 }), { near, far }, far)
end

function Tests.the_view_draws_the_game_map_the_player_and_the_markers()
    local canvas = recording_canvas(1920.0, 1080.0, true)
    local minimap = panel_view()
    MinimapView.draw(canvas, minimap)
    local x, y, size = MinimapView.bounds(canvas, minimap)
    Expect.near(size, 240.0)
    Expect.near(x, 1920.0 - 240.0 - 24.0)
    Expect.near(y, 24.0)
    Expect.equal(#canvas.regions, 1)
    local region = canvas.regions[1]
    Expect.contains(region.path, MAP_TEXTURE)
    Expect.near(region.x, x)
    Expect.near(region.y, y)
    Expect.near(region.width, size)
    Expect.near(region.height, size)
    Expect.near(region.u, minimap.window.u, 1e-9)
    Expect.near(region.v_height, minimap.window.v_height, 1e-9)
    for _, text in ipairs({ "N", "75, -440", "500 m" }) do
        Expect.truthy(canvas:shows(text), "missing text: " .. text)
    end
    Expect.falsy(canvas:shows("MOVING THE MINIMAP"))
    Expect.equal(#canvas.polygons, 4)
    Expect.equal(canvas.lines, 9)
    Expect.near(canvas.polygons[1].x, x + size / 2.0 + 0.2 * size / 2.0)
    Expect.near(canvas.polygons[1].y, y + size / 2.0 - 0.2 * size / 2.0)
    local chosen = canvas.polygons[#canvas.polygons]
    Expect.truthy(chosen.y + chosen.radius <= y + size + 0.5, "edge marker leaves the map")
    Expect.truthy(chosen.y >= y + size - 20.0, "edge marker should sit on the south edge")
end

function Tests.the_view_falls_back_to_a_grid_when_the_map_texture_is_missing()
    local with_map, without = recording_canvas(1920.0, 1080.0, true), recording_canvas(1920.0, 1080.0, false)
    MinimapView.draw(with_map, panel_view())
    MinimapView.draw(without, panel_view())
    Expect.equal(#without.regions, 0)
    Expect.equal(#without.rects, #with_map.rects + 6)
    Expect.truthy(without:shows("75, -440"))
    Expect.equal(without.lines, with_map.lines)
end

function Tests.the_view_stays_on_screen_wherever_it_is_dragged()
    for _, screen in ipairs({ { 1920.0, 1080.0 }, { 1280.0, 720.0 }, { 1280.0, 1024.0 }, { 3840.0, 2160.0 }, { 640.0, 360.0 } }) do
        for _, size in ipairs(Minimap.SIZES) do
            for _, spot in ipairs({ { 0.0, 0.0 }, { 1.0, 0.0 }, { 0.0, 1.0 }, { 1.0, 1.0 }, { 0.37, 0.61 } }) do
                local canvas = recording_canvas(screen[1], screen[2], true)
                MinimapView.draw(canvas, panel_view({ ["minimap.size"] = size, ["minimap.x"] = spot[1], ["minimap.y"] = spot[2] }))
                for _, rect in ipairs(canvas.rects) do
                    Expect.truthy(rect.x >= 0 and rect.y >= 0, "rect starts off screen")
                    Expect.truthy(rect.x + rect.width <= canvas.width + 0.5, "rect too wide")
                    Expect.truthy(rect.y + rect.height <= canvas.height + 0.5, "rect too tall")
                end
                local frame = canvas.rects[1]
                for _, entry in ipairs(canvas.texts) do
                    Expect.truthy(entry.x >= frame.x and entry.y >= frame.y, "text outside the minimap: " .. entry.text)
                    Expect.truthy(entry.x + #entry.text * 9.0 * entry.size <= frame.x + frame.width + 0.5, "text too wide: " .. entry.text)
                end
            end
        end
    end
end

function Tests.the_view_scales_with_the_screen()
    local reference, large = recording_canvas(1920.0, 1080.0, true), recording_canvas(3840.0, 2160.0, true)
    MinimapView.draw(reference, panel_view())
    MinimapView.draw(large, panel_view())
    Expect.near(large.rects[1].width, reference.rects[1].width * 2.0, 0.01)
    Expect.near(large.regions[1].width, reference.regions[1].width * 2.0, 0.01)
end

function Tests.the_view_shows_how_to_place_it_while_moving()
    local settings = Settings.new()
    local panel = MapPanel.new(settings)
    panel:start()
    local moving, still = recording_canvas(1920.0, 1080.0, true), recording_canvas(1920.0, 1080.0, true)
    MinimapView.draw(moving, panel:view(sample_at(0, 0), {}, nil))
    panel:finish(true)
    MinimapView.draw(still, panel:view(sample_at(0, 0), {}, nil))
    Expect.truthy(moving:shows("MOVING THE MINIMAP"))
    Expect.truthy(moving:shows("Move the mouse or press the arrow keys"))
    Expect.falsy(still:shows("MOVING THE MINIMAP"))
    Expect.truthy(moving.rects[1].width > still.rects[1].width)
    Expect.truthy(moving.rects[1].color ~= still.rects[1].color)
end

function Tests.nothing_is_drawn_without_a_minimap()
    local canvas = recording_canvas(1920.0, 1080.0, true)
    MinimapView.draw(canvas, nil)
    Expect.equal(#canvas.rects + #canvas.texts + #canvas.regions + #canvas.polygons + canvas.lines, 0)
end

local function boot(options)
    options = options or {}
    options.x, options.y = Geometry.map_to_world(75.0, -440.0)
    local world = FakeGame.install(options)
    FakeGame.load_mod(TEST_ROOT)
    return world
end

local function logged(world, fragment)
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then
            return true
        end
    end
    return false
end

local function drew_the_map(world)
    for _, path in ipairs(world.textures) do
        if path:find(MAP_TEXTURE, 1, true) then
            return true
        end
    end
    return false
end

local function press_until(world, code, fragment)
    for _ = 1, 12 do
        world.frame()
        if world.shows(fragment) then
            return
        end
        world.press(code)
    end
    error("never saw " .. fragment)
end

function Tests.in_game_the_minimap_shows_without_any_key()
    local world = boot()
    world.frame()
    world.frame()
    Expect.truthy(drew_the_map(world), "the map texture was not drawn")
    Expect.truthy(world.shows("500 m"))
    Expect.falsy(world.shows("MOVING THE MINIMAP"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_the_minimap_is_dragged_with_the_camera_and_saved()
    local world = boot()
    world.frame()
    world.press("INS")
    press_until(world, "PAGE_DOWN", "Minimap zoom")
    press_until(world, "DOWN_ARROW", "It follows your mouse")
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("MOVING THE MINIMAP"))
    Expect.falsy(world.shows("ENCOSTED"))
    for _ = 1, 13 do
        world.yaw, world.pitch = world.yaw - 2.0, world.pitch - 1.0
        world.frame()
    end
    Expect.equal(world.saved(), nil)
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Minimap placed"))
    Expect.falsy(world.shows("MOVING THE MINIMAP"))
    Expect.falsy(world.shows("ENCOSTED"))
    local kept = Settings.new(Settings.parse(world.saved()))
    Expect.near(kept:get("minimap.x"), 0.8)
    Expect.near(kept:get("minimap.y"), 0.2)
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_a_missing_map_texture_leaves_the_rest_working()
    local world = boot({ textures = false })
    world.run(0.5)
    Expect.falsy(drew_the_map(world))
    Expect.truthy(world.shows("500 m"))
    Expect.truthy(world.shows("75, -440"))
    Expect.falsy(logged(world, "frame error"))
end

function Tests.in_game_the_saved_spot_and_the_off_switch_are_respected()
    local settings_file = TEST_ROOT .. "/src/EncostedMenu/settings.txt"
    local world = boot({ files = { [settings_file] = "hud.minimap=false\n" } })
    world.frame()
    Expect.falsy(drew_the_map(world))
    Expect.falsy(world.shows("500 m"))
    world = boot({ files = { [settings_file] = "minimap.range=2000\nminimap.x=0.1\nminimap.y=0.9\n" } })
    world.frame()
    world.frame()
    Expect.truthy(drew_the_map(world))
    Expect.truthy(world.shows("2.0 km"))
end

return Tests
