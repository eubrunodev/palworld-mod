-- Which Pal two parents make, and which Pals a collection of owned Pals can make.
--
-- The rules are the game's, applied to the game's own tables (read at run time, so a game
-- update with new Pals needs no change here):
--   two Pals of the same species make that species;
--   a pair listed in the game's unique table (by tribe, some only with a given gender for
--   each parent) makes the Pal that table names;
--   any other pair makes the Pal whose breeding rank (CombiRank) is nearest to
--   floor((rank A + rank B + 1) / 2). Pals the game marks IgnoreCombi, and Pals that only
--   come from a unique pair, are never that nearest Pal. On a tie the lower
--   CombiDuplicatePriority wins, then the lower rank. The tie rule is this mod's reading of
--   the game data and has not been checked against the game.
-- Parents need opposite genders.
local Breeding = {}
Breeding.__index = Breeding

local ANY, MALE, FEMALE = 0, 1, 2
local NONE = {}
Breeding.ANY, Breeding.MALE, Breeding.FEMALE = ANY, MALE, FEMALE

local PREFIXES = { "boss_", "gym_", "raid_", "predator_", "summon_", "quest_" }
-- Where an owned Pal is decides which one of several equal Pals is picked as a parent: one
-- in the Palbox is free to move, one with you or at work is not.
local PLACE_RANK = { box = 3, base = 2, party = 1 }

local function species_key(id)
    local key = tostring(id or ""):lower()
    local stripped = true
    while stripped do
        stripped = false
        for _, prefix in ipairs(PREFIXES) do
            if key:sub(1, #prefix) == prefix then
                key = key:sub(#prefix + 1)
                stripped = true
                break
            end
        end
    end
    return key
end

-- A number, not a string: the planner looks this up tens of thousands of times.
local function unique_key(first, second)
    if first > second then
        first, second = second, first
    end
    return first * 65536 + second
end

-- species: one entry per breedable Pal { id, rank, priority, tribe, ignore, zukan }.
-- uniques: { tribe_a, gender_a, tribe_b, gender_b, child } as the game's unique table has them.
function Breeding.new(species, uniques)
    local self = setmetatable({ by_key = {}, by_tribe = {}, unique = {}, only_unique = {}, gendered = {}, nearest_cache = {} }, Breeding)
    self.count = 0
    for _, entry in ipairs(species or {}) do
        local key = species_key(entry.id)
        if key ~= "" and type(entry.rank) == "number" and not self.by_key[key] then
            entry.key = key
            self.by_key[key] = entry
            self.count = self.count + 1
            if entry.tribe ~= nil and not self.by_tribe[entry.tribe] then
                self.by_tribe[entry.tribe] = entry
            end
        end
    end
    for _, row in ipairs(uniques or {}) do
        local child = self.by_key[species_key(row.child)]
        if child and row.tribe_a ~= nil and row.tribe_b ~= nil then
            local key = unique_key(row.tribe_a, row.tribe_b)
            self.unique[key] = self.unique[key] or {}
            table.insert(self.unique[key], {
                tribe_a = row.tribe_a, gender_a = row.gender_a or ANY,
                tribe_b = row.tribe_b, gender_b = row.gender_b or ANY,
                child = child,
            })
            self.only_unique[child.key] = true
            if (row.gender_a or ANY) ~= ANY or (row.gender_b or ANY) ~= ANY then
                self.gendered[key] = true
            end
        end
    end
    local pool = {}
    for key, entry in pairs(self.by_key) do
        if not entry.ignore and not self.only_unique[key] then
            pool[#pool + 1] = entry
        end
    end
    table.sort(pool, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        if (a.priority or 0) ~= (b.priority or 0) then
            return (a.priority or 0) < (b.priority or 0)
        end
        return a.key < b.key
    end)
    self.pool = pool
    return self
end

function Breeding:species(id)
    return self.by_key[species_key(id)]
end

local function better(candidate, best, wanted)
    if not best then
        return true
    end
    local candidate_gap, best_gap = math.abs(candidate.rank - wanted), math.abs(best.rank - wanted)
    if candidate_gap ~= best_gap then
        return candidate_gap < best_gap
    end
    local candidate_priority, best_priority = candidate.priority or 0, best.priority or 0
    if candidate_priority ~= best_priority then
        return candidate_priority < best_priority
    end
    return candidate.rank < best.rank
end

-- The Pal whose rank is nearest to `rank`.
function Breeding:nearest(rank)
    local known = self.nearest_cache[rank]
    if known ~= nil then
        return known or nil
    end
    local pool = self.pool
    local low, high = 1, #pool
    while low <= high do
        local middle = (low + high) // 2
        if pool[middle].rank < rank then
            low = middle + 1
        else
            high = middle - 1
        end
    end
    local best = nil
    -- Every Pal with the nearest rank below and above, so ties are decided by priority.
    for _, start in ipairs({ low - 1, low }) do
        local step = start < low and -1 or 1
        local index, edge = start, nil
        while pool[index] do
            local entry = pool[index]
            if edge and entry.rank ~= edge then
                break
            end
            edge = entry.rank
            if better(entry, best, rank) then
                best = entry
            end
            index = index + step
        end
    end
    self.nearest_cache[rank] = best or false
    return best
end

local function gender_fits(wanted, actual)
    return wanted == nil or wanted == ANY or wanted == actual
end

-- The Pal that a parent of species `a` with gender `gender_a` and one of species `b` with
-- gender `gender_b` make, or nil when one of them is not a breedable Pal.
function Breeding:child(a, gender_a, b, gender_b)
    local first, second = self:species(a), self:species(b)
    if not (first and second) then
        return nil
    end
    return self:child_of(first, gender_a, second, gender_b)
end

-- The same, from two species entries.
function Breeding:child_of(first, gender_a, second, gender_b)
    if first == second then
        return first
    end
    if first.tribe ~= nil and second.tribe ~= nil then
        for _, row in ipairs(self.unique[unique_key(first.tribe, second.tribe)] or NONE) do
            if row.tribe_a == first.tribe and row.tribe_b == second.tribe
                and gender_fits(row.gender_a, gender_a) and gender_fits(row.gender_b, gender_b) then
                return row.child
            end
            if row.tribe_a == second.tribe and row.tribe_b == first.tribe
                and gender_fits(row.gender_a, gender_b) and gender_fits(row.gender_b, gender_a) then
                return row.child
            end
        end
    end
    return self:nearest((first.rank + second.rank + 1) // 2)
end

local function score(pal)
    return (PLACE_RANK[pal.place and pal.place.kind] or 0) * 1000 + (pal.level or 0)
end

local function better_parent(candidate, best)
    if not best then
        return true
    end
    local a, b = score(candidate), score(best)
    if a ~= b then
        return a > b
    end
    return tostring(candidate.key) < tostring(best.key)
end

-- Every Pal in the game and the parents that make it, a little at a time: returns a function
-- that goes through up to `pairs_per_step` pairs of species each call (all of them, about
-- 44 thousand for 295 Pals) and returns the results once done.
-- owned: { key, id, gender, level, place = { kind = "box" | "party" | "base", ... } }.
-- One result per Pal, in Paldex order: { child (species entry), father_species,
-- mother_species (the pair shown for it), ready (true when you own a male of the first and a
-- female of the second), father, mother (those owned Pals, when ready), missing (what you
-- lack: { entry, gender, other_gender } each), ways (how many pairs you could use now),
-- owned (true when a Pal of that species is already yours) }.
-- The pair shown is one you can use now when there is one, else the one you are closest to:
-- you own one of the two parents, and two different species before two of the same.
function Breeding:planner(owned, pairs_per_step)
    pairs_per_step = pairs_per_step or 200
    local have = {}
    for _, pal in ipairs(owned or {}) do
        local entry = self:species(pal.id)
        if entry then
            local slot = have[entry.key]
            if not slot then
                slot = {}
                have[entry.key] = slot
            end
            if pal.gender == MALE and better_parent(pal, slot.male) then
                slot.male = pal
            elseif pal.gender == FEMALE and better_parent(pal, slot.female) then
                slot.female = pal
            end
        end
    end
    local order = {}
    for _, entry in pairs(self.by_key) do
        order[#order + 1] = entry
    end
    table.sort(order, function(a, b) return a.key < b.key end)

    local found = {}
    local function offer(child, father, mother)
        local result = found[child.key]
        if not result then
            result = { child = child, ways = 0, owned = have[child.key] ~= nil }
            found[child.key] = result
        end
        local dad, mom = have[father.key], have[mother.key]
        local ready = dad ~= nil and dad.male ~= nil and mom ~= nil and mom.female ~= nil
        local value
        if ready then
            result.ways = result.ways + 1
            value = 10000000 + score(dad.male) + score(mom.female)
        else
            value = ((dad and 1 or 0) + (mom and 1 or 0)) * 100000 + (father == mother and 0 or 1)
        end
        if not result.value or value > result.value then
            result.value, result.ready = value, ready
            result.father_species, result.mother_species = father, mother
            result.father, result.mother = ready and dad.male or nil, ready and mom.female or nil
        end
    end

    local first, second = 1, 1
    local finished = nil
    return function()
        if finished then
            return finished
        end
        local done = 0
        while first <= #order and done < pairs_per_step do
            local a, b = order[first], order[second]
            local child = self:child_of(a, MALE, b, FEMALE)
            if child then
                offer(child, a, b)
            end
            if a ~= b then
                -- Most pairs make the same Pal either way round; only a special pair with a
                -- gender rule can differ.
                local other = child
                if self.gendered[unique_key(a.tribe or -1, b.tribe or -1)] then
                    other = self:child_of(a, FEMALE, b, MALE)
                end
                if other then
                    offer(other, b, a)
                end
            end
            done = done + 1
            second = second + 1
            if second > #order then
                first = first + 1
                second = first
            end
        end
        if first <= #order then
            return nil
        end
        local list = {}
        for _, result in pairs(found) do
            result.missing = {}
            if not result.ready then
                for _, side in ipairs({ { result.father_species, "male" }, { result.mother_species, "female" } }) do
                    local slot = have[side[1].key]
                    if not (slot and slot[side[2]]) then
                        table.insert(result.missing, { entry = side[1], gender = side[2], other_gender = slot ~= nil })
                    end
                end
            end
            list[#list + 1] = result
        end
        table.sort(list, function(a, b)
            local a_index, b_index = a.child.zukan or math.huge, b.child.zukan or math.huge
            if a_index ~= b_index then
                return a_index < b_index
            end
            return a.child.key < b.child.key
        end)
        finished = list
        return list
    end
end

Breeding.species_key = species_key

return Breeding
