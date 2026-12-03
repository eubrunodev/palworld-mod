-- The text the mod draws, in the language picked in Settings.
--
-- The mod is written in English. Every string is translated where it is drawn
-- (game/canvas.lua and ui/text.lua call Locale.text), by the dictionary of that language:
-- an exact match first, then patterns for text built from pieces ("Heading to Lamball").
-- A pattern's captures are translated too, so "Weak to Fire, Water" comes out whole. Text the
-- dictionary does not know, such as Pal and place names, is drawn as it is.
--
-- Translating at the draw keeps the rest of the mod in English, including UE4SS.log and the
-- tests. Results are kept, so a text on screen costs one table lookup a frame.
local Locale = {}

local CACHE_LIMIT = 800
local MAX_DEPTH = 4

local language = "en"
local dictionaries = {}
local recent, older, recent_count = {}, {}, 0

function Locale.use(code)
    code = code or "en"
    if code ~= language then
        language = code
        recent, older, recent_count = {}, {}, 0
    end
end

function Locale.current()
    return language
end

local function dictionary()
    if language == "en" then
        return nil
    end
    local found = dictionaries[language]
    if found == nil then
        local ok, loaded = pcall(require, "encosted.ui.locale_" .. language)
        found = ok and type(loaded) == "table" and loaded or false
        dictionaries[language] = found
    end
    return found or nil
end

local translate

local function apply(words, pattern, replacement, text, depth)
    local captures = { text:match(pattern) }
    if #captures == 0 then
        return nil
    end
    for index, capture in ipairs(captures) do
        captures[index] = translate(words, tostring(capture), depth + 1)
    end
    return (replacement:gsub("%%(%d)", function(index)
        return captures[tonumber(index)] or ""
    end))
end

function translate(words, text, depth)
    local exact = words.exact[text]
    if exact then
        return exact
    end
    if depth > MAX_DEPTH then
        return text
    end
    for _, rule in ipairs(words.patterns) do
        local result = apply(words, rule[1], rule[2], text, depth)
        if result then
            return result
        end
    end
    return text
end

function Locale.text(text)
    if text == nil or text == "" then
        return text
    end
    local words = dictionary()
    if not words then
        return text
    end
    local known = recent[text]
    if known then
        return known
    end
    known = older[text] or translate(words, text, 0)
    if recent_count >= CACHE_LIMIT then
        older, recent, recent_count = recent, {}, 0
    end
    recent[text] = known
    recent_count = recent_count + 1
    return known
end

-- string.upper leaves accented letters alone in UTF-8 text ("criação" became "CRIAçãO").
local ACCENTS = {
    ["á"] = "Á", ["à"] = "À", ["â"] = "Â", ["ã"] = "Ã", ["é"] = "É", ["ê"] = "Ê", ["í"] = "Í",
    ["ó"] = "Ó", ["ô"] = "Ô", ["õ"] = "Õ", ["ú"] = "Ú", ["ü"] = "Ü", ["ç"] = "Ç",
}

function Locale.upper(text)
    local upper = (text or ""):upper()
    for lower, capital in pairs(ACCENTS) do
        upper = upper:gsub(lower, capital)
    end
    return upper
end

Locale.LANGUAGES = { "pt", "en" }
Locale.NAMES = { pt = "Português", en = "English" }

return Locale
