local Text = {}

-- The text as it will be drawn: translated first, so it is cut and wrapped in its own words.
local function shown(canvas, text)
    if canvas.tr then
        return canvas:tr(text)
    end
    return text
end

local ELLIPSIS = "..."

function Text.right(canvas, text, right, y, size, color)
    canvas:text(text, right - canvas:text_width(text, size), y, size, color)
end

function Text.wrap(canvas, text, width, size)
    text = shown(canvas, text or "")
    local lines, current = {}, ""
    -- Words split on plain spaces only: %S treats byte 0xA0 as a space, and that byte is the
    -- second half of "à" in UTF-8, which came out as "�".
    for word in text:gmatch("[^ \t\n]+") do
        local candidate = current == "" and word or (current .. " " .. word)
        if current ~= "" and canvas:text_width(candidate, size) > width then
            lines[#lines + 1] = current
            current = word
        else
            current = candidate
        end
    end
    if current ~= "" then
        lines[#lines + 1] = current
    end
    return lines
end

-- Byte positions where each character of the text ends, so a cut never splits a UTF-8 character.
local function character_ends(text)
    local ends = {}
    for index = 1, #text do
        local next_byte = text:byte(index + 1)
        if next_byte == nil or next_byte < 0x80 or next_byte >= 0xC0 then
            ends[#ends + 1] = index
        end
    end
    return ends
end

-- The longest start of the text that fits with an ellipsis. Found by halving, so a long text
-- costs a handful of measures instead of one per character removed.
function Text.fit(canvas, text, width, size)
    text = shown(canvas, text or "")
    if canvas:text_width(text, size) <= width then
        return text
    end
    local ends = character_ends(text)
    local low, high = 0, #ends
    while low < high do
        local middle = (low + high + 1) // 2
        if canvas:text_width(text:sub(1, ends[middle]) .. ELLIPSIS, size) <= width then
            low = middle
        else
            high = middle - 1
        end
    end
    return (low > 0 and text:sub(1, ends[low]) or "") .. ELLIPSIS
end

return Text
