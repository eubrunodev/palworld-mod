local Journal = require("encosted.game.journal")

-- Long reads of the game (every map location, every Pal around) used to run whole inside one
-- frame, and each one froze the game for 50 ms or more, every few seconds. A chore is such a
-- read cut into small steps: a function that does one piece of the work each time it is
-- called and returns true when there is nothing left. Chores get a small time budget each
-- frame, shared between them, and carry on in the next frame.
--
-- Plain function calls on purpose, no coroutines: the game is only ever called the way the
-- rest of the mod already calls it.
--
-- A chore keeps game objects from one frame to the next, so each step must check that an
-- object is still usable before calling anything on it.
local Chores = {}

local BUDGET = 0.0008
-- No chore here needs anywhere near this many steps. One that reaches it is stuck, and is
-- dropped instead of taking a share of every frame forever.
local STEP_LIMIT = 200000

local clock = nil
local jobs, queue = {}, {}
local spent = 0.0
local runs = 0

local function time()
    return (clock or os.clock)()
end

-- Runs steps of the job until it finishes or this frame's budget is used. True when finished.
local function advance(job)
    local started = time()
    local limit = started + (BUDGET - spent)
    local finished = false
    repeat
        local ok, done = pcall(job.step)
        job.steps = job.steps + 1
        if not ok then
            Journal.note("chores", job.name, job.name .. " failed: " .. tostring(done))
            finished = true
        elseif done then
            finished = true
        elseif job.steps >= STEP_LIMIT then
            Journal.note("chores", job.name, job.name .. " failed: it never finished")
            finished = true
        end
    until finished or time() >= limit
    local took = time() - started
    if took > 0.0 then
        spent = spent + took
    end
    if finished then
        jobs[job.name] = nil
    end
    return finished
end

-- Called once at the start of every frame: gives the chores still running their share.
function Chores.frame()
    spent = 0.0
    while queue[1] and spent < BUDGET do
        if not advance(queue[1]) then
            break
        end
        table.remove(queue, 1)
    end
end

function Chores.busy(name)
    return jobs[name] ~= nil
end

-- Starts the chore `name`, unless it is still running. `step` is called again and again
-- until it returns true. It gets time at once when this frame has some left, so a short
-- chore finishes right here.
function Chores.start(name, step)
    if jobs[name] then
        return false
    end
    local job = { name = name, step = step, steps = 0 }
    jobs[name] = job
    runs = runs + 1
    if queue[1] or spent >= BUDGET then
        queue[#queue + 1] = job
        return true
    end
    if not advance(job) then
        queue[#queue + 1] = job
    end
    return true
end

-- Drops every chore, finished or not.
function Chores.reset()
    jobs, queue, spent = {}, {}, 0.0
end

function Chores.pending()
    return #queue
end

-- For tests: a clock other than os.clock, and how many chores were started.
function Chores.use_clock(source)
    clock = source
end

function Chores.started()
    return runs
end

Chores.BUDGET = BUDGET

return Chores
