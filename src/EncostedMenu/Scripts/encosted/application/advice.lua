local Elements = require("encosted.domain.elements")
local Matchup = require("encosted.domain.matchup")

local Advice = {}

local VERDICT_LABELS = { strong = "STRONG", even = "EVEN", weak = "WEAK", fainted = "FAINTED", unknown = "UNKNOWN" }
local HEADINGS = { strong = "BEST PICK", even = "SAFEST PICK", weak = "LEAST RISKY" }
local NOTES = {
    even = "No Pal in your party has the edge here.",
    weak = "Bad matchup for your whole party.",
}

function Advice.multiplier_text(value)
    local digits = string.format("%.2f", value):gsub("0+$", "")
    digits = digits:gsub("%.$", "")
    return "x" .. digits
end

local function species_name(paldex, pal)
    return pal.name or paldex:name(pal.id)
end

local function with_level(name, level)
    if level then
        return string.format("%s Lv %d", name, math.floor(level))
    end
    return name
end

local function row(paldex, entry)
    local pal = entry.pal
    local species = species_name(paldex, pal)
    local name = species
    if pal.nickname and pal.nickname ~= species then
        name = pal.nickname .. " (" .. species .. ")"
    end
    local detail
    if entry.ratio then
        detail = string.format(
            "Deals %s with %s, takes %s",
            Advice.multiplier_text(entry.dealt),
            Elements.label(entry.dealt_element),
            Advice.multiplier_text(entry.taken)
        )
    elseif entry.verdict == "fainted" then
        detail = "Fainted, revive it first"
    else
        detail = "Elements not read yet"
    end
    local place = pal.active and "ALREADY OUT" or (pal.slot and ("SLOT " .. pal.slot) or nil)
    local heading = HEADINGS[entry.verdict] or "PICK"
    return {
        slot = pal.slot,
        label = with_level(name, pal.level),
        icon = paldex:icon(pal.id),
        verdict = entry.verdict,
        verdict_label = VERDICT_LABELS[entry.verdict] or "UNKNOWN",
        detail = detail,
        heading = place and (heading .. " - " .. place) or heading,
        active = pal.active == true,
    }
end

function Advice.build(chart, paldex, party, target)
    if not Matchup.known(target) then
        return nil
    end
    local ranking = Matchup.rank(chart, party, target)
    local rows = {}
    for _, entry in ipairs(ranking.entries) do
        rows[#rows + 1] = row(paldex, entry)
    end
    local best = ranking.best and table.remove(rows, 1) or nil
    local weak_to = Elements.labels(chart:weaknesses(target.elements))
    local resists = Elements.labels(chart:resistances(target.elements))
    local name = target.manual and "Manual target" or species_name(paldex, target)

    local note
    if party == nil then
        note = "Could not read your party yet."
    elseif #party == 0 then
        note = "No Pals in your party."
    elseif not best then
        note = "No Pal in your party is ready to fight."
    else
        note = NOTES[best.verdict]
    end

    return {
        title = with_level(name, target.level),
        icon = target.id and paldex:icon(target.id) or nil,
        elements = table.concat(Elements.labels(target.elements), " / "),
        weak_to = #weak_to > 0 and ("Weak to " .. table.concat(weak_to, ", ")) or "No elemental weakness",
        resists = #resists > 0 and ("Resists " .. table.concat(resists, ", ")) or nil,
        best = best,
        others = rows,
        note = note,
        summary = best and string.format("%s (%s)", best.label, best.verdict_label:lower()) or "None",
    }
end

return Advice
