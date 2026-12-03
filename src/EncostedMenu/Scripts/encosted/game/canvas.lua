local Journal = require("encosted.game.journal")
local Locale = require("encosted.ui.locale")

local Canvas = {}
Canvas.__index = Canvas

local TAG = "[EncostedMenu] "
local REFERENCE_HEIGHT = 1080.0
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 1920.0, 1080.0
local FALLBACK_CHARACTER_WIDTH = 8.4
local GAME_FONT_SCALE = 0.7
local FONT_SCAN_INTERVAL = 60.0
local LOOKUP_RETRY, LOOKUP_RETRY_LIMIT = 15.0, 300.0
local LOAD_SPACING = 0.1
local LOAD_BACKOFF = 10.0
local LOAD_FAILURE_RETRY = 1800.0
local LOAD_STALL = 5.0
local LOAD_SLICE = 0.002
local QUICK_LOAD = 0.001
local SLOW_DRAW = 0.02
local LOAD_QUEUE_LIMIT = 32
local LOADS_ANNOUNCED = 5
local SLOW_LOAD = 0.05
local WIDTH_CACHE_LIMIT = 600
local BLEND_OPAQUE, BLEND_TRANSLUCENT = 0, 2
local WHITE = { R = 1.0, G = 1.0, B = 1.0, A = 1.0 }
local NO_PIVOT = { X = 0.0, Y = 0.0 }
local WHITE_TEXTURE = "/Engine/EngineResources/WhiteSquareTexture.WhiteSquareTexture"
local SQUARE_SHARE = 0.7

local font = nil
local polygon_texture = false
local polygons_work = true
local last_font_scan = -FONT_SCAN_INTERVAL
local textures = {}
local recent_widths, older_widths, recent_count, widths_font = {}, {}, 0, nil
local unsafe_flags, unsafe_internal_flags = nil, nil
local flags_readable = true

local drawing = false
local load_queue, load_queued = {}, {}
local load_scheduled_at = nil
local next_load_at = 0.0
local loads_started = 0
local loading_available = true
local loader_time, loader_runs, loader_worst = 0.0, 0, 0.0

local function unwrap(value)
    if type(value) == "userdata" or type(value) == "table" then
        local ok, inner = pcall(function() return value:get() end)
        if ok then
            return inner
        end
    end
    return value
end

local function usable(object)
    if object == nil then
        return false
    end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end

local function object_name(path)
    return path:match("%.([^%./]+)$") or path:match("([^/]+)$") or path
end

-- The game collects a texture nobody references within seconds, and the memory can go to
-- another object. A kept handle then still reports valid while pointing at that other
-- object, and drawing it crashed the render thread (a null read in RenderThread 0, twice,
-- right as the menu opened). So a kept texture is used only while it still has its name.
local function same_object(object, name)
    local ok, current = pcall(function() return object:GetFName():ToString() end)
    return ok and current == name
end

local function flag(table_, name, fallback)
    local value = type(table_) == "table" and tonumber(table_[name]) or nil
    return value or fallback
end

-- Flags of a texture that is half loaded or on its way out: its render resource can be
-- missing, and the render thread would read through a null pointer. The values come from
-- UE4SS's EObjectFlags and EInternalObjectFlags; the fallbacks are Unreal 5.1's.
local function unsafe_masks()
    if unsafe_flags == nil then
        local flags, internal = rawget(_G, "EObjectFlags"), rawget(_G, "EInternalObjectFlags")
        unsafe_flags = flag(flags, "RF_NeedLoad", 0x400) | flag(flags, "RF_NeedPostLoad", 0x1000)
            | flag(flags, "RF_NeedPostLoadSubobjects", 0x2000) | flag(flags, "RF_BeginDestroyed", 0x8000)
            | flag(flags, "RF_FinishDestroyed", 0x10000)
        unsafe_internal_flags = flag(internal, "Unreachable", 0x10000000) | flag(internal, "AsyncLoading", 0x8000000)
            | flag(internal, "PendingKill", 0x20000000) | flag(internal, "Async", 0)
    end
    return unsafe_flags, unsafe_internal_flags
end

local function drawable(object)
    if not flags_readable then
        return false
    end
    local flags, internal = unsafe_masks()
    local ok, unsafe = pcall(function()
        return object:HasAnyFlags(flags) or object:HasAnyInternalFlags(internal)
    end)
    if not ok then
        flags_readable = false
        Journal.note("textures", "flags", "texture flags cannot be read, icons are not drawn so a half loaded one cannot crash the game")
        return false
    end
    return unsafe ~= true
end

-- The three checks every kept texture goes through before each draw, in one protected call:
-- still an object, still the same object, and neither half loaded nor on its way out.
-- Returns true to draw, false to skip this frame, nil when the texture is gone.
local function whole(object, name, flags, internal)
    if not object:IsValid() or object:GetFName():ToString() ~= name then
        return nil
    end
    return not (object:HasAnyFlags(flags) or object:HasAnyInternalFlags(internal))
end

local function check(object, name)
    if flags_readable then
        local flags, internal = unsafe_masks()
        local ok, verdict = pcall(whole, object, name, flags, internal)
        if ok then
            return verdict
        end
    end
    if not (usable(object) and same_object(object, name)) then
        return nil
    end
    return drawable(object)
end

local font_name = nil

local function find_font()
    if usable(font) and same_object(font, font_name) then
        return font
    end
    font = nil
    local now = os.clock()
    if now - last_font_scan < FONT_SCAN_INTERVAL then
        return nil
    end
    last_font_scan = now
    pcall(function()
        for _, candidate in ipairs(FindAllOf("Font") or {}) do
            if usable(candidate) and candidate:GetFullName():lower():find("/game/", 1, true) then
                local name = candidate:GetFName():ToString()
                font, font_name = candidate, name
                break
            end
        end
    end)
    return font
end

-- Nothing is looked up or loaded while the HUD draws. The draw only asks for a texture, and
-- the views draw their fallback until it is there. Two things used to run inside the draw:
--   LoadAsset loads synchronously, and called from the draw inside a world it never returned
--   (the game froze at 100% CPU loading T_Plesiosaur_icon_normal).
--   StaticFindObject, for every texture the mod did not hold. In a four hour session the
--   draw stalled for about 50 ms in each half minute in which an icon the game had dropped
--   came back (527 times), and never otherwise. That lookup is the suspect: it is the only
--   thing the draw did differently then. What it costs now is in the perf line of UE4SS.log.
-- Both now run through ExecuteInGameThread, which UE4SS (DefaultExecuteInGameThreadMethod =
-- EngineTick) calls at the engine tick, outside the draw. A tick takes textures while they
-- come at once, as the ones already in memory do. One that had to be read from disk is the
-- last of its tick and is followed by a pause, longer the slower it was. If the callback
-- still lands inside the draw, it does nothing and the next frame asks again.
--
-- An icon is loaded with LoadAsset, which also finds one the game already holds. The game map
-- and the white square are only looked up, never loaded: the map is large, and the game loads
-- it for its own screens. A lookup that finds nothing waits longer each time before it tries
-- again, and an icon that cannot be loaded (the game has no such file) is left alone for half
-- an hour.
local function resolve(path, loadable)
    local name = object_name(path)
    local object
    if loadable then
        pcall(function() object = LoadAsset(path) end)
    else
        pcall(function() object = StaticFindObject(path) end)
    end
    if usable(object) and same_object(object, name) then
        return object, name
    end
    return nil, name
end

-- Returns the seconds it took, or nil when there was nothing to do.
local function load_one()
    local request = table.remove(load_queue, 1)
    if not request then
        return nil
    end
    local path = request.path
    load_queued[path] = nil
    local known = textures[path]
    if known and known.object and check(known.object, known.name) ~= nil then
        return 0.0
    end
    if request.loadable then
        loads_started = loads_started + 1
        if loads_started <= LOADS_ANNOUNCED then
            -- Printed before the call, so a load that never returns is named in UE4SS.log.
            print(TAG .. "textures: loading " .. path .. "\n")
        end
    end
    local started = os.clock()
    local object, name = resolve(path, request.loadable)
    local finished = os.clock()
    local spent = finished - started
    loader_time, loader_runs = loader_time + spent, loader_runs + 1
    loader_worst = math.max(loader_worst, spent)
    if object then
        textures[path] = { object = object, name = name }
        if spent >= SLOW_LOAD then
            Journal.note("textures", path, string.format("%s %s took %.0f ms", request.loadable and "loading" or "finding", path, spent * 1000.0))
        end
    elseif request.loadable then
        textures[path] = { retry_at = finished + LOAD_FAILURE_RETRY }
        Journal.note("textures", path, "could not load " .. path)
    else
        local wait = math.min(LOOKUP_RETRY_LIMIT, (known and known.wait or LOOKUP_RETRY / 2.0) * 2.0)
        textures[path] = { retry_at = finished + wait, wait = wait }
    end
    return spent
end

local function load_next()
    load_scheduled_at = nil
    if drawing then
        return
    end
    local total, slowest = 0.0, 0.0
    while total < LOAD_SLICE and slowest < QUICK_LOAD do
        local spent = load_one()
        if not spent then
            break
        end
        total, slowest = total + spent, math.max(slowest, spent)
    end
    if slowest >= QUICK_LOAD then
        next_load_at = os.clock() + math.max(LOAD_SPACING, slowest * LOAD_BACKOFF)
    end
end

local function request_texture(path, loadable, now)
    local known = textures[path]
    if known and known.retry_at and now < known.retry_at then
        return
    end
    if not loading_available then
        -- Nothing can run between frames in this UE4SS build, so nothing is loaded. A texture
        -- the game holds is still looked up here, rarely.
        local object, name = resolve(path, false)
        if object then
            textures[path] = { object = object, name = name }
        else
            local wait = math.min(LOOKUP_RETRY_LIMIT, (known and known.wait or LOOKUP_RETRY / 2.0) * 2.0)
            textures[path] = { retry_at = now + wait, wait = wait }
        end
        return
    end
    if load_queued[path] or #load_queue >= LOAD_QUEUE_LIMIT then
        return
    end
    load_queued[path] = true
    load_queue[#load_queue + 1] = { path = path, loadable = loadable == true }
end

local function schedule_load(now)
    if not loading_available or #load_queue == 0 or now < next_load_at then
        return
    end
    if load_scheduled_at and now - load_scheduled_at < LOAD_STALL then
        return
    end
    load_scheduled_at = now
    if not pcall(ExecuteInGameThread, load_next) then
        load_scheduled_at = nil
        loading_available = false
        load_queue, load_queued = {}, {}
        Journal.note("textures", "loader", "ExecuteInGameThread is not available, icons wait for the game to load them")
    end
end

-- A texture the mod holds and that is still whole is drawn right away. One it does not hold,
-- or that the game collected, or whose memory now holds another object, is asked for and
-- drawn once it arrives. One that is still loading or being collected is skipped until it is
-- whole again, or gone.
local function find_texture(path, loadable)
    local known = textures[path]
    if known and known.object then
        local verdict = check(known.object, known.name)
        if verdict ~= nil then
            return verdict and known.object or nil
        end
        textures[path] = nil
    end
    request_texture(path, loadable, os.clock())
    known = textures[path]
    if known and known.object and check(known.object, known.name) then
        return known.object
    end
    return nil
end

local function waiting_for(path)
    local known = textures[path]
    return loading_available and (load_queued[path] == true or known == nil or known.object ~= nil)
end

-- The HUD hook brackets each frame with these, so a load never runs inside the draw.
function Canvas.drawing_started()
    drawing = true
end

function Canvas.drawing_finished()
    schedule_load(os.clock())
    drawing = false
end

-- Time spent finding and loading textures between frames since the last call: seconds, how
-- many textures, and the slowest one.
function Canvas.loader_report()
    local time, runs, worst = loader_time, loader_runs, loader_worst
    loader_time, loader_runs, loader_worst = 0.0, 0, 0.0
    return time, runs, worst
end

-- Writing hud:DrawRect(...) makes UE4SS search the HUD's properties and functions by name on
-- every one of the ~200 draws in a frame, so the HUD's draw functions are looked up once and
-- kept for as long as the same HUD is being drawn. The canvas is asked for on every frame:
-- the game hands the HUD its canvas for each draw, and it may not be the same one.
local function method(object, name)
    local ok, found = pcall(function() return object[name] end)
    return ok and found or nil
end

local tools = nil

local function tools_of(hud)
    local ok, address = pcall(function() return hud:GetAddress() end)
    address = ok and address or nil
    if tools and address ~= nil and tools.address == address then
        return tools
    end
    tools = {
        address = address,
        draw_rect = method(hud, "DrawRect"),
        draw_line = method(hud, "DrawLine"),
        draw_text = method(hud, "DrawText"),
        draw_texture = method(hud, "DrawTexture"),
    }
    return tools
end

local function missing(name)
    return function() error(name .. " is not available") end
end

function Canvas.begin(hud, size_x, size_y)
    local width, height = tonumber(unwrap(size_x)), tonumber(unwrap(size_y))
    if not width or width <= 0 then
        width = FALLBACK_WIDTH
    end
    if not height or height <= 0 then
        height = FALLBACK_HEIGHT
    end
    local kept = tools_of(hud)
    local surface = method(hud, "Canvas")
    return setmetatable({
        hud = hud,
        surface = surface,
        draw_rect = kept.draw_rect or missing("DrawRect"),
        draw_line = kept.draw_line or missing("DrawLine"),
        draw_text = kept.draw_text or missing("DrawText"),
        draw_texture = kept.draw_texture or missing("DrawTexture"),
        draw_polygon = surface and method(surface, "K2_DrawPolygon") or missing("K2_DrawPolygon"),
        text_size = surface and method(surface, "K2_TextSize") or missing("K2_TextSize"),
        width = width,
        height = height,
        scale = height / REFERENCE_HEIGHT,
        font = find_font(),
    }, Canvas)
end

function Canvas:font_scale(size)
    return size * self.scale * (self.font and GAME_FONT_SCALE or 1.0)
end

function Canvas:rect(x, y, width, height, color)
    self.draw_rect(self.hud, color, x, y, width, height)
end

function Canvas:line(start_x, start_y, end_x, end_y, color, thickness)
    self.draw_line(self.hud, start_x, start_y, end_x, end_y, color, thickness)
end

local polygon_center, polygon_radius = { X = 0.0, Y = 0.0 }, { X = 0.0, Y = 0.0 }

function Canvas:polygon(center_x, center_y, radius, sides, color)
    if polygons_work then
        polygon_center.X, polygon_center.Y = center_x, center_y
        polygon_radius.X, polygon_radius.Y = radius, radius
        if pcall(self.draw_polygon, self.surface, polygon_texture or nil, polygon_center, polygon_radius, sides, color) then
            return
        end
        if polygon_texture == false then
            local texture = find_texture(WHITE_TEXTURE)
            if texture then
                polygon_texture = texture
                return self:polygon(center_x, center_y, radius, sides, color)
            end
            if not waiting_for(WHITE_TEXTURE) then
                polygons_work = false
            end
        else
            polygons_work = false
        end
    end
    local half = radius * SQUARE_SHARE
    self.draw_rect(self.hud, color, center_x - half, center_y - half, half * 2.0, half * 2.0)
end

-- Text in the language picked in Settings (ui/locale.lua). Every text drawn or measured
-- goes through here, so the rest of the mod stays in English.
function Canvas:tr(text)
    return Locale.text(text)
end

function Canvas:text(text, x, y, size, color)
    if text == nil or text == "" then
        return
    end
    self.draw_text(self.hud, Locale.text(text), color, x, y, self.font, self:font_scale(size), false)
end

local UNIT_SCALE = { X = 1.0, Y = 1.0 }

-- Width of the text at scale 1. Text drawn at another scale is the same glyphs scaled, so
-- one measure serves every size.
local function unit_width(self, text)
    local width = 0.0
    if self.font then
        pcall(function()
            local measured = self.text_size(self.surface, self.font, text, UNIT_SCALE)
            width = measured and measured.X or 0.0
        end)
    end
    if not width or width <= 0.0 then
        width = #text * FALLBACK_CHARACTER_WIDTH
    end
    return width
end

-- Measuring calls the game, so widths are kept. The cache has two generations: when the
-- recent one is full it becomes the older one, and a text still in use moves back to the
-- recent one. Emptying a single cache at once made the next frame measure every text on
-- screen again, a stall of up to 129 ms in the draw with the menu open.
function Canvas:text_width(text, size)
    if text == nil or text == "" then
        return 0.0
    end
    text = Locale.text(text)
    if widths_font ~= self.font then
        recent_widths, older_widths, recent_count, widths_font = {}, {}, 0, self.font
    end
    local width = recent_widths[text]
    if not width then
        width = older_widths[text] or unit_width(self, text)
        if recent_count >= WIDTH_CACHE_LIMIT then
            older_widths, recent_widths, recent_count = recent_widths, {}, 0
        end
        recent_widths[text] = width
        recent_count = recent_count + 1
    end
    return width * self:font_scale(size)
end

function Canvas:icon(path, x, y, size)
    if not path then
        return false
    end
    local texture = find_texture(path, true)
    if not texture then
        return false
    end
    local started = os.clock()
    local drawn = pcall(self.draw_texture, self.hud, texture, x, y, size, size, 0.0, 0.0, 1.0, 1.0, WHITE, BLEND_TRANSLUCENT, 1.0, false, 0.0, NO_PIVOT)
    local spent = os.clock() - started
    if spent >= SLOW_DRAW then
        Journal.note("textures", "draw:" .. path, string.format("drawing %s took %.0f ms", path, spent * 1000.0))
    end
    return drawn
end

function Canvas:region(path, x, y, width, height, u, v, u_width, v_height)
    local texture = path and find_texture(path)
    if not texture then
        return false
    end
    return (pcall(self.draw_texture, self.hud, texture, x, y, width, height, u, v, u_width, v_height, WHITE, BLEND_OPAQUE, 1.0, false, 0.0, NO_PIVOT))
end

return Canvas
