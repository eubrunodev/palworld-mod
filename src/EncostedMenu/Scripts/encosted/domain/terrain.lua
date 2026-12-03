local Terrain = {}
Terrain.__index = Terrain

local WATER_BYTE, LOWEST_BYTE = 46, 48
local WATER_COST = 5.0
local FREE_SLOPE = 0.25
local SLOPE_COST = 6.0
local STEEPEST_FACTOR = 8.0
local DIAGONAL = math.sqrt(2.0)
local SHORTCUT_TOLERANCE = 1.02
local SHORTCUT_WINDOW = 24
local NEIGHBORS = {
    { -1, 0, 1.0 }, { 1, 0, 1.0 }, { 0, -1, 1.0 }, { 0, 1, 1.0 },
    { -1, -1, DIAGONAL }, { -1, 1, DIAGONAL }, { 1, -1, DIAGONAL }, { 1, 1, DIAGONAL },
}

local function distance(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    return math.sqrt(dx * dx + dy * dy)
end

function Terrain.new(data)
    local self = setmetatable({ size = 0, heights = {} }, Terrain)
    if not (data and data.rows and data.size) then
        return self
    end
    self.size = data.size
    self.min_x, self.max_x, self.min_y, self.max_y = data.min_x, data.max_x, data.min_y, data.max_y
    self.cell = (data.max_x - data.min_x) / data.size
    for row = 1, data.size do
        local line = data.rows[row]
        for column = 1, data.size do
            local byte = line:byte(column)
            self.heights[(row - 1) * data.size + column] = byte ~= WATER_BYTE and (byte - LOWEST_BYTE) * data.height_step
        end
    end
    return self
end

function Terrain:index_of(x, y)
    if self.size == 0 then
        return nil
    end
    local row = math.floor((self.max_x - x) / self.cell)
    local column = math.floor((y - self.min_y) / self.cell)
    if row < 0 or row >= self.size or column < 0 or column >= self.size then
        return nil
    end
    return row * self.size + column + 1
end

function Terrain:center(index)
    local row, column = (index - 1) // self.size, (index - 1) % self.size
    return { x = self.max_x - (row + 0.5) * self.cell, y = self.min_y + (column + 0.5) * self.cell }
end

function Terrain:kind(x, y)
    local index = self:index_of(x, y)
    if not index then
        return nil
    end
    return self.heights[index] and "land" or "water"
end

function Terrain:height(x, y)
    local index = self:index_of(x, y)
    return index and self.heights[index] or nil
end

function Terrain:factor(from, to, run)
    local arriving = self.heights[to]
    if not arriving then
        return WATER_COST
    end
    local leaving = self.heights[from]
    if not leaving then
        return 1.0
    end
    local slope = math.abs(arriving - leaving) / run
    if slope <= FREE_SLOPE then
        return 1.0
    end
    return math.min(STEEPEST_FACTOR, 1.0 + (slope - FREE_SLOPE) * SLOPE_COST)
end

-- A search is kept in a table so it can be carried on later: one across the map takes tens of
-- milliseconds, too long for one frame.
local function push(search, priority, item)
    local priorities, items = search.priorities, search.items
    local position = search.count + 1
    search.count = position
    while position > 1 do
        local parent = position // 2
        if priorities[parent] <= priority then
            break
        end
        priorities[position], items[position] = priorities[parent], items[parent]
        position = parent
    end
    priorities[position], items[position] = priority, item
end

local function pop(search)
    local priorities, items, count = search.priorities, search.items, search.count
    local top = items[1]
    local priority, item = priorities[count], items[count]
    priorities[count], items[count] = nil, nil
    count = count - 1
    search.count = count
    local position = 1
    while count > 0 do
        local child = position * 2
        if child > count then
            break
        end
        if child < count and priorities[child + 1] < priorities[child] then
            child = child + 1
        end
        if priorities[child] >= priority then
            break
        end
        priorities[position], items[position] = priorities[child], items[child]
        position = child
    end
    if count > 0 then
        priorities[position], items[position] = priority, item
    end
    return top
end

local function remaining(search, row, column)
    local rows, columns = math.abs(row - search.goal_row), math.abs(column - search.goal_column)
    local short, long = math.min(rows, columns), math.max(rows, columns)
    return search.cell * (long + (DIAGONAL - 1.0) * short)
end

function Terrain:begin_search(start, goal)
    local size = self.size
    local search = {
        goal = goal,
        goal_row = (goal - 1) // size,
        goal_column = (goal - 1) % size,
        cell = self.cell,
        cost = { [start] = 0.0 },
        came = {},
        done = {},
        priorities = {},
        items = {},
        count = 0,
        finished = false,
    }
    push(search, remaining(search, (start - 1) // size, (start - 1) % size), start)
    return search
end

-- Opens up to `cells` more cells. Returns true once the search is over.
function Terrain:advance(search, cells)
    if search.finished then
        return true
    end
    local size, cell = self.size, self.cell
    local cost, came, done, goal = search.cost, search.came, search.done, search.goal
    local opened = 0
    while search.count > 0 do
        local current = pop(search)
        if current == goal then
            search.finished = true
            return true
        end
        if not done[current] then
            done[current] = true
            local row, column = (current - 1) // size, (current - 1) % size
            local so_far = cost[current]
            for _, step in ipairs(NEIGHBORS) do
                local next_row, next_column = row + step[1], column + step[2]
                if next_row >= 0 and next_row < size and next_column >= 0 and next_column < size then
                    local neighbor = next_row * size + next_column + 1
                    if not done[neighbor] then
                        local run = cell * step[3]
                        local candidate = so_far + run * self:factor(current, neighbor, run)
                        if candidate < (cost[neighbor] or math.huge) then
                            cost[neighbor] = candidate
                            came[neighbor] = current
                            push(search, candidate + remaining(search, next_row, next_column), neighbor)
                        end
                    end
                end
            end
            opened = opened + 1
            if cells and opened >= cells then
                return false
            end
        end
    end
    search.finished = true
    return true
end

local function found_cells(search)
    local cells, current = {}, search.goal
    while current do
        cells[#cells + 1] = current
        current = search.came[current]
    end
    for left = 1, #cells // 2 do
        local right = #cells - left + 1
        cells[left], cells[right] = cells[right], cells[left]
    end
    return cells, search.cost[search.goal] or 0.0
end

function Terrain:search(start, goal)
    local search = self:begin_search(start, goal)
    self:advance(search)
    return found_cells(search)
end

function Terrain:line_effort(from, to)
    local length = distance(from, to)
    if length <= 0.0 then
        return 0.0
    end
    local steps = math.max(1, math.ceil(length / (self.cell * 0.5)))
    local piece = length / steps
    local effort, previous = 0.0, self:index_of(from.x, from.y)
    for step = 1, steps do
        local share = step / steps
        local index = self:index_of(from.x + (to.x - from.x) * share, from.y + (to.y - from.y) * share)
        if not (index and previous) then
            effort = effort + piece * WATER_COST
        elseif index == previous then
            effort = effort + piece * (self.heights[index] and 1.0 or WATER_COST)
        else
            effort = effort + piece * self:factor(previous, index, self.cell)
        end
        previous = index
    end
    return effort
end

function Terrain:shorten(points)
    local result, anchor = { points[1] }, 1
    while anchor < #points do
        local best, along = anchor + 1, 0.0
        for candidate = anchor + 1, math.min(#points, anchor + SHORTCUT_WINDOW) do
            along = along + self:line_effort(points[candidate - 1], points[candidate])
            if candidate > anchor + 1 and self:line_effort(points[anchor], points[candidate]) <= along * SHORTCUT_TOLERANCE then
                best = candidate
            end
        end
        result[#result + 1] = points[best]
        anchor = best
    end
    return result
end

local function rough_path(self, cells, effort)
    local length, previous = 0.0, self:center(cells[1])
    for position = 2, #cells do
        local center = self:center(cells[position])
        length = length + distance(previous, center)
        previous = center
    end
    return { effort = effort, length = length, points = {} }
end

function Terrain:path(from, to, detailed)
    local start, goal = self:index_of(from.x, from.y), self:index_of(to.x, to.y)
    if not (start and goal) then
        return nil
    end
    if start == goal then
        local length = distance(from, to)
        return { effort = self:line_effort(from, to), length = length, points = {} }
    end
    local cells, effort = self:search(start, goal)
    if not detailed then
        return rough_path(self, cells, effort)
    end
    local points = { from }
    for position = 2, #cells - 1 do
        points[#points + 1] = self:center(cells[position])
    end
    points[#points + 1] = to
    points = self:shorten(points)
    effort = 0.0
    for position = 2, #points do
        effort = effort + self:line_effort(points[position - 1], points[position])
    end
    local length, between = 0.0, {}
    for position = 2, #points do
        length = length + distance(points[position - 1], points[position])
        if position < #points then
            between[#between + 1] = points[position]
        end
    end
    return { effort = effort, length = length, points = between }
end

-- The same answer as path(from, to, false), worked out a little at a time. Returns a function
-- to call until it returns true and the path, which is nil off the map. Each call opens at
-- most `cells` cells.
function Terrain:path_in_steps(from, to, cells)
    local start, goal = self:index_of(from.x, from.y), self:index_of(to.x, to.y)
    if not (start and goal) or start == goal then
        local path = self:path(from, to, false)
        return function() return true, path end
    end
    local search = self:begin_search(start, goal)
    return function()
        if not self:advance(search, cells) then
            return false
        end
        return true, rough_path(self, found_cells(search))
    end
end

return Terrain
