local Journal = require("encosted.game.journal")

local Canvas = {}
Canvas.__index = Canvas

local TAG = "[EncostedMenu] "
local REFERENCE_HEIGHT = 1080.0
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 1920.0, 1080.0
local FALLBACK_CHARACTER_WIDTH = 8.4
local GAME_FONT_SCALE = 0.7
local FONT_SCAN_INTERVAL = 10.0
local TEXTURE_RETRY_INTERVAL = 15.0
local LOAD_SPACING = 0.1
local LOAD_BACKOFF = 10.0
local LOAD_FAILURE_RETRY = 120.0
local LOAD_STALL = 5.0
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
local widths, width_count = {}, 0

local drawing = false
local load_queue, load_queued = {}, {}
local load_scheduled_at = nil
local next_load_at = 0.0
local loads_started = 0
local loading_available = true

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

local function find_font()
    if usable(font) then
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
                font = candidate
                break
            end
        end
    end)
    return font
end

-- Never call LoadAsset while the HUD draws: UE4SS loads synchronously, and called from the
-- draw inside a world it never returned (the game froze at 100% CPU loading
-- T_Plesiosaur_icon_normal). The draw only asks for a texture. The load runs through
-- ExecuteInGameThread, which UE4SS (DefaultExecuteInGameThreadMethod = EngineTick) calls at
-- the engine tick, outside the draw. One texture is loaded at a time with a pause after each,
-- longer after a slow one, so loading a page of icons does not stall a frame. If the callback
-- still lands inside the draw, it does nothing and the next frame asks again.
local function load_next()
    load_scheduled_at = nil
    if drawing then
        return
    end
    local path = table.remove(load_queue, 1)
    if not path then
        return
    end
    load_queued[path] = nil
    local known = textures[path]
    if known and known.object and usable(known.object) then
        return
    end
    loads_started = loads_started + 1
    if loads_started <= LOADS_ANNOUNCED then
        -- Printed before the call, so a load that never returns is named in UE4SS.log.
        print(TAG .. "textures: loading " .. path .. "\n")
    end
    local started = os.clock()
    local object
    pcall(function() object = LoadAsset(path) end)
    if not usable(object) then
        pcall(function() object = StaticFindObject(path) end)
    end
    local finished = os.clock()
    local spent = finished - started
    next_load_at = finished + math.max(LOAD_SPACING, spent * LOAD_BACKOFF)
    if usable(object) then
        textures[path] = { object = object }
        if spent >= SLOW_LOAD then
            Journal.note("textures", path, string.format("loading %s took %.0f ms", path, spent * 1000.0))
        end
        return
    end
    textures[path] = { retry_at = finished + LOAD_FAILURE_RETRY }
    Journal.note("textures", path, "could not load " .. path)
end

local function request_load(path)
    if not loading_available or load_queued[path] or #load_queue >= LOAD_QUEUE_LIMIT then
        return
    end
    load_queued[path] = true
    load_queue[#load_queue + 1] = path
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

-- A texture the game holds in memory is drawn right away. One it does not is asked for when
-- `loadable`, and looked up again every TEXTURE_RETRY_INTERVAL in case the game loads it for
-- its own UI; the views draw their fallback meanwhile. A texture the game collected is
-- looked up again on the next draw.
local function find_texture(path, loadable)
    local known = textures[path]
    if known and known.object then
        if usable(known.object) then
            return known.object
        end
        known = nil
    end
    local now = os.clock()
    if known and now < known.retry_at then
        return nil
    end
    local object
    pcall(function() object = StaticFindObject(path) end)
    if usable(object) then
        textures[path] = { object = object }
        return object
    end
    textures[path] = { retry_at = now + TEXTURE_RETRY_INTERVAL }
    if loadable then
        request_load(path)
    end
    return nil
end

-- The HUD hook brackets each frame with these, so a load never runs inside the draw.
function Canvas.drawing_started()
    drawing = true
end

function Canvas.drawing_finished()
    schedule_load(os.clock())
    drawing = false
end

-- The draw functions are looked up once a frame. Writing hud:DrawRect(...) makes UE4SS search
-- the HUD's properties and functions by name on every one of the ~200 draws in a frame.
local function method(object, name)
    local ok, found = pcall(function() return object[name] end)
    return ok and found or nil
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
    local surface = method(hud, "Canvas")
    return setmetatable({
        hud = hud,
        surface = surface,
        draw_rect = method(hud, "DrawRect") or missing("DrawRect"),
        draw_line = method(hud, "DrawLine") or missing("DrawLine"),
        draw_text = method(hud, "DrawText") or missing("DrawText"),
        draw_texture = method(hud, "DrawTexture") or missing("DrawTexture"),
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
            polygon_texture = find_texture(WHITE_TEXTURE) or nil
            if polygon_texture then
                return self:polygon(center_x, center_y, radius, sides, color)
            end
        end
        polygons_work = false
    end
    local half = radius * SQUARE_SHARE
    self.draw_rect(self.hud, color, center_x - half, center_y - half, half * 2.0, half * 2.0)
end

function Canvas:text(text, x, y, size, color)
    if text == nil or text == "" then
        return
    end
    self.draw_text(self.hud, text, color, x, y, self.font, self:font_scale(size), false)
end

function Canvas:text_width(text, size)
    if text == nil or text == "" then
        return 0.0
    end
    local scale = self:font_scale(size)
    local key = string.format("%s|%.3f", text, scale)
    local cached = widths[key]
    if cached then
        return cached
    end
    local width = 0.0
    if self.font then
        pcall(function()
            local measured = self.text_size(self.surface, self.font, text, { X = scale, Y = scale })
            width = measured and measured.X or 0.0
        end)
    end
    if not width or width <= 0.0 then
        width = #text * FALLBACK_CHARACTER_WIDTH * scale
    end
    if width_count >= WIDTH_CACHE_LIMIT then
        widths, width_count = {}, 0
    end
    widths[key] = width
    width_count = width_count + 1
    return width
end

function Canvas:icon(path, x, y, size)
    if not path then
        return false
    end
    local texture = find_texture(path, true)
    if not texture then
        return false
    end
    return (pcall(self.draw_texture, self.hud, texture, x, y, size, size, 0.0, 0.0, 1.0, 1.0, WHITE, BLEND_TRANSLUCENT, 1.0, false, 0.0, NO_PIVOT))
end

function Canvas:region(path, x, y, width, height, u, v, u_width, v_height)
    local texture = path and find_texture(path)
    if not texture then
        return false
    end
    return (pcall(self.draw_texture, self.hud, texture, x, y, width, height, u, v, u_width, v_height, WHITE, BLEND_OPAQUE, 1.0, false, 0.0, NO_PIVOT))
end

return Canvas
