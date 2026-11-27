local Elements = require("encosted.domain.elements")

local Matchup = {}

local EDGE = 1.05
local TOLERANCE = 0.001

local function has_element(pal, element)
    for _, own in ipairs(pal.elements or {}) do
        if own == element then
            return true
        end
    end
    return false
end

function Matchup.known(pal)
    return pal ~= nil and pal.elements ~= nil and Elements.is_element(pal.elements[1])
end

function Matchup.attack_elements(pal)
    local list, seen = {}, {}
    for _, skill in ipairs(pal.skills or {}) do
        if Elements.is_element(skill.element) and (skill.power or 0) > 0 and not seen[skill.element] then
            seen[skill.element] = true
            list[#list + 1] = skill.element
        end
    end
    if #list > 0 then
        return list, true
    end
    for _, element in ipairs(pal.elements or {}) do
        if Elements.is_element(element) and not seen[element] then
            seen[element] = true
            list[#list + 1] = element
        end
    end
    return list, false
end

function Matchup.best_attack(chart, attacker, defender)
    local best
    local elements, from_skills = Matchup.attack_elements(attacker)
    for _, element in ipairs(elements) do
        local multiplier = chart:against(element, defender.elements)
        local same = has_element(attacker, element)
        local better = best == nil
            or multiplier > best.multiplier + TOLERANCE
            or (math.abs(multiplier - best.multiplier) <= TOLERANCE and same and not best.same_element)
        if better then
            best = { element = element, multiplier = multiplier, same_element = same, from_skills = from_skills }
        end
    end
    return best
end

local function verdict_for(ratio)
    if ratio >= EDGE then
        return "strong"
    end
    if ratio <= 1.0 / EDGE then
        return "weak"
    end
    return "even"
end

function Matchup.evaluate(chart, pal, enemy)
    local entry = { pal = pal }
    if pal.fainted then
        entry.verdict = "fainted"
        return entry
    end
    if not Matchup.known(pal) then
        entry.verdict = "unknown"
        return entry
    end
    local dealt = Matchup.best_attack(chart, pal, enemy)
    local taken = Matchup.best_attack(chart, enemy, pal)
    if not (dealt and taken) then
        entry.verdict = "unknown"
        return entry
    end
    entry.dealt = dealt.multiplier
    entry.dealt_element = dealt.element
    entry.same_element = dealt.same_element
    entry.from_skills = dealt.from_skills
    entry.taken = taken.multiplier
    entry.taken_element = taken.element
    entry.ratio = dealt.multiplier / taken.multiplier
    entry.verdict = verdict_for(entry.ratio)
    return entry
end

local function ahead(a, b)
    local a_usable, b_usable = a.ratio ~= nil, b.ratio ~= nil
    if a_usable ~= b_usable then
        return a_usable
    end
    if a_usable then
        if math.abs(a.ratio - b.ratio) > TOLERANCE then
            return a.ratio > b.ratio
        end
        if math.abs(a.dealt - b.dealt) > TOLERANCE then
            return a.dealt > b.dealt
        end
        if a.same_element ~= b.same_element then
            return a.same_element
        end
        local a_level, b_level = a.pal.level or 0, b.pal.level or 0
        if a_level ~= b_level then
            return a_level > b_level
        end
    end
    return (a.pal.slot or 0) < (b.pal.slot or 0)
end

function Matchup.rank(chart, party, enemy)
    if not Matchup.known(enemy) then
        return nil
    end
    local entries = {}
    for _, pal in ipairs(party or {}) do
        entries[#entries + 1] = Matchup.evaluate(chart, pal, enemy)
    end
    table.sort(entries, ahead)
    local best = entries[1]
    return { entries = entries, best = best and best.ratio and best or nil }
end

return Matchup
