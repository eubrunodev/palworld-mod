local Expect = require("expect")
local Capture = require("encosted.domain.capture")

local Tests = {}

local THRESHOLD = 0.3

local function quarry(extra)
    local entry = { key = 7, hp = 0.2, distance = 800.0, capturing = false }
    for name, value in pairs(extra or {}) do
        entry[name] = value
    end
    return entry
end

local function throw_once(capture, start, target, spheres)
    local press = capture:update(start, target, spheres, THRESHOLD)
    local release = capture:update(start + 0.5, target, spheres, THRESHOLD)
    return press, release
end

function Tests.healthy_targets_are_left_alone()
    local capture = Capture.new()
    Expect.equal(capture:update(1.0, quarry({ hp = 0.31 }), 5, THRESHOLD), nil)
    Expect.equal(capture:update(1.1, nil, 5, THRESHOLD), nil)
    local unreadable = quarry()
    unreadable.hp = nil
    Expect.equal(capture:update(1.2, unreadable, 5, THRESHOLD), nil)
    Expect.equal(capture.phase, "idle")
end

function Tests.a_weakened_target_gets_aim_then_a_throw()
    local capture = Capture.new()
    local press = capture:update(1.0, quarry(), 5, THRESHOLD)
    Expect.equal(press.throw, "press")
    Expect.equal(press.aim, 7)
    local hold = capture:update(1.3, quarry(), 5, THRESHOLD)
    Expect.equal(hold.throw, nil)
    Expect.equal(hold.aim, 7)
    local release = capture:update(1.5, quarry(), 5, THRESHOLD)
    Expect.equal(release.throw, "release")
    Expect.equal(release.aim, 7)
    Expect.equal(capture:update(1.6, quarry(), 4, THRESHOLD), nil)
end

function Tests.waits_between_throws()
    local capture = Capture.new()
    throw_once(capture, 1.0, quarry(), 5)
    Expect.equal(capture:update(3.0, quarry(), 4, THRESHOLD), nil)
    Expect.equal(capture:update(5.4, quarry(), 4, THRESHOLD), nil)
    Expect.equal(capture:update(5.6, quarry(), 4, THRESHOLD).throw, "press")
end

function Tests.no_throw_while_a_sphere_is_working_or_cannot_work()
    local capture = Capture.new()
    Expect.equal(capture:update(1.0, quarry({ capturing = true }), 5, THRESHOLD), nil)
    Expect.equal(capture:update(1.1, quarry({ capturable = false }), 5, THRESHOLD), nil)
    Expect.equal(capture:update(1.2, quarry({ distance = 1600.0 }), 5, THRESHOLD), nil)
    Expect.equal(capture:update(1.3, quarry({ hp = 0.0 }), 5, THRESHOLD), nil)
    Expect.equal(capture:update(1.4, quarry({ capturable = true }), 5, THRESHOLD).throw, "press")
end

function Tests.running_out_of_spheres_is_reported_once()
    local capture = Capture.new()
    Expect.equal(capture:update(1.0, quarry(), 0, THRESHOLD).event, "empty")
    Expect.equal(capture:update(1.1, quarry(), 0, THRESHOLD), nil)
    Expect.equal(capture:update(1.2, quarry({ hp = 0.9 }), 0, THRESHOLD), nil)
    Expect.equal(capture:update(1.3, quarry(), 2, THRESHOLD).throw, "press")
    capture:update(1.8, quarry(), 2, THRESHOLD)
    Expect.equal(capture:update(6.0, quarry(), 0, THRESHOLD).event, "empty")
end

function Tests.throws_that_never_leave_pause_the_capture_for_a_while()
    local capture = Capture.new()
    local events = {}
    local time = 1.0
    for _ = 1, 3 do
        local press, release = throw_once(capture, time, quarry(), 5)
        Expect.equal(press.throw, "press")
        Expect.equal(release.throw, "release")
        local verdict = capture:update(time + 3.1, quarry(), 5, THRESHOLD)
        events[#events + 1] = verdict and verdict.event or "none"
        time = time + 5.0
    end
    Expect.equal(table.concat(events, " "), "none none stalled")
    Expect.equal(capture:update(time, quarry(), 5, THRESHOLD), nil)
    Expect.equal(capture:update(time + 50.0, quarry(), 5, THRESHOLD), nil)
    Expect.equal(capture:update(time + 62.0, quarry(), 5, THRESHOLD).throw, "press")
end

function Tests.a_throw_that_uses_a_sphere_clears_the_strikes()
    local capture = Capture.new()
    local time = 1.0
    for _ = 1, 2 do
        throw_once(capture, time, quarry(), 5)
        capture:update(time + 3.1, quarry(), 5, THRESHOLD)
        time = time + 5.0
    end
    throw_once(capture, time, quarry(), 5)
    Expect.equal(capture:update(time + 1.0, quarry(), 4, THRESHOLD), nil)
    time = time + 5.0
    for _ = 1, 2 do
        throw_once(capture, time, quarry(), 4)
        Expect.equal(capture:update(time + 3.1, quarry(), 4, THRESHOLD), nil)
        time = time + 5.0
    end
    Expect.equal(capture.paused_until, nil)
end

function Tests.an_unknown_sphere_count_never_pauses()
    local capture = Capture.new()
    local time = 1.0
    for _ = 1, 6 do
        local press = throw_once(capture, time, quarry(), nil)
        Expect.equal(press.throw, "press")
        Expect.equal(capture:update(time + 3.1, quarry(), nil, THRESHOLD), nil)
        time = time + 5.0
    end
end

function Tests.a_started_throw_is_always_finished()
    local capture = Capture.new()
    Expect.equal(capture:update(1.0, quarry(), 5, THRESHOLD).throw, "press")
    Expect.equal(capture:update(1.2, nil, 5, THRESHOLD).aim, 7)
    Expect.equal(capture:update(1.5, nil, 5, THRESHOLD).throw, "release")
    Expect.equal(capture.phase, "cooldown")
end

function Tests.reset_forgives_past_failures()
    local capture = Capture.new()
    local time = 1.0
    for _ = 1, 3 do
        throw_once(capture, time, quarry(), 5)
        capture:update(time + 3.1, quarry(), 5, THRESHOLD)
        time = time + 5.0
    end
    Expect.truthy(capture.paused_until)
    capture:reset()
    Expect.equal(capture:update(time, quarry(), 5, THRESHOLD).throw, "press")
end

return Tests
