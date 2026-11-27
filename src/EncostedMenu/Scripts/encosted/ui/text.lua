local Text = {}

local ELLIPSIS = "..."

function Text.right(canvas, text, right, y, size, color)
    canvas:text(text, right - canvas:text_width(text, size), y, size, color)
end

function Text.wrap(canvas, text, width, size)
    local lines, current = {}, ""
    for word in text:gmatch("%S+") do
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

local function without_last_character(text)
    local last = #text
    while last > 1 do
        local byte = text:byte(last)
        if byte < 0x80 or byte >= 0xC0 then
            break
        end
        last = last - 1
    end
    return text:sub(1, last - 1)
end

function Text.fit(canvas, text, width, size)
    if canvas:text_width(text, size) <= width then
        return text
    end
    local clipped = text
    while #clipped > 0 and canvas:text_width(clipped .. ELLIPSIS, size) > width do
        clipped = without_last_character(clipped)
    end
    return clipped .. ELLIPSIS
end

return Text
