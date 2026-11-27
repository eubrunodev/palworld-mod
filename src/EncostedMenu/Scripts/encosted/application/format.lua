local Format = {}

function Format.distance(meters)
    if meters >= 1000.0 then
        return string.format("%.1f km", meters / 1000.0)
    end
    return string.format("%d m", math.floor(meters + 0.5))
end

function Format.duration(seconds)
    local total = math.max(0, math.floor(seconds + 0.5))
    return string.format("%d:%02d", total // 60, total % 60)
end

return Format
