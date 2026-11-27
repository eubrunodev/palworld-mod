local Canvas = {}
Canvas.__index = Canvas

local REFERENCE_HEIGHT = 1080.0
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 1920.0, 1080.0
local FALLBACK_CHARACTER_WIDTH = 8.4
local GAME_FONT_SCALE = 0.7
local FONT_SCAN_INTERVAL = 10.0
local TEXTURE_RETRY_INTERVAL = 15.0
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

local function find_texture(path)
    local now = os.clock()
    local known = textures[path]
    if known then
        if usable(known.object) then
            return known.object
        end
        if now - known.checked_at < TEXTURE_RETRY_INTERVAL then
            return nil
        end
    end
    local object
    pcall(function() object = StaticFindObject(path) end)
    if not usable(object) then
        pcall(function() LoadAsset(path) end)
        pcall(function() object = StaticFindObject(path) end)
    end
    textures[path] = { object = usable(object) and object or nil, checked_at = now }
    return textures[path].object
end

function Canvas.begin(hud, size_x, size_y)
    local width, height = tonumber(unwrap(size_x)), tonumber(unwrap(size_y))
    if not width or width <= 0 then
        width = FALLBACK_WIDTH
    end
    if not height or height <= 0 then
        height = FALLBACK_HEIGHT
    end
    return setmetatable({
        hud = hud,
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
    self.hud:DrawRect(color, x, y, width, height)
end

function Canvas:line(start_x, start_y, end_x, end_y, color, thickness)
    self.hud:DrawLine(start_x, start_y, end_x, end_y, color, thickness)
end

local polygon_center, polygon_radius = { X = 0.0, Y = 0.0 }, { X = 0.0, Y = 0.0 }

function Canvas:polygon(center_x, center_y, radius, sides, color)
    if polygons_work then
        local surface = self.hud.Canvas
        polygon_center.X, polygon_center.Y = center_x, center_y
        polygon_radius.X, polygon_radius.Y = radius, radius
        local drawn = pcall(function()
            surface:K2_DrawPolygon(polygon_texture or nil, polygon_center, polygon_radius, sides, color)
        end)
        if drawn then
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
    self.hud:DrawRect(color, center_x - half, center_y - half, half * 2.0, half * 2.0)
end

function Canvas:text(text, x, y, size, color)
    if text == nil or text == "" then
        return
    end
    self.hud:DrawText(text, color, x, y, self.font, self:font_scale(size), false)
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
            local measured = self.hud.Canvas:K2_TextSize(self.font, text, { X = scale, Y = scale })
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
    local texture = find_texture(path)
    if not texture then
        return false
    end
    return pcall(function()
        self.hud:DrawTexture(texture, x, y, size, size, 0.0, 0.0, 1.0, 1.0, WHITE, BLEND_TRANSLUCENT, 1.0, false, 0.0, NO_PIVOT)
    end)
end

function Canvas:region(path, x, y, width, height, u, v, u_width, v_height)
    local texture = path and find_texture(path)
    if not texture then
        return false
    end
    return (pcall(function()
        self.hud:DrawTexture(texture, x, y, width, height, u, v, u_width, v_height, WHITE, BLEND_OPAQUE, 1.0, false, 0.0, NO_PIVOT)
    end))
end

return Canvas
