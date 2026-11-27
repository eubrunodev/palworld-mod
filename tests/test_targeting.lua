local Expect = require("expect")
local Targeting = require("encosted.domain.targeting")

local Tests = {}

local ORIGIN = { x = 0.0, y = 0.0, z = 0.0 }
local METER = 100.0

local function at(name, ahead, side, up)
    return { name = name, x = ahead * METER, y = (side or 0.0) * METER, z = (up or 0.0) * METER }
end

local function names(ranked)
    local list = {}
    for _, entry in ipairs(ranked) do
        list[#list + 1] = entry.candidate.name
    end
    return table.concat(list, ",")
end

function Tests.direction_follows_yaw_and_pitch()
    local forward = Targeting.direction(0.0, 0.0)
    Expect.near(forward.x, 1.0)
    Expect.near(forward.y, 0.0)
    Expect.near(forward.z, 0.0)
    local right = Targeting.direction(90.0)
    Expect.near(right.x, 0.0)
    Expect.near(right.y, 1.0)
    local up = Targeting.direction(0.0, 90.0)
    Expect.near(up.x, 0.0)
    Expect.near(up.z, 1.0)
end

function Tests.offset_is_the_angle_from_the_view_and_the_distance()
    local forward = Targeting.direction(0.0, 0.0)
    local angle, distance = Targeting.offset(ORIGIN, forward, at("ahead", 10))
    Expect.near(angle, 0.0, 1e-4)
    Expect.near(distance, 1000.0)
    angle = Targeting.offset(ORIGIN, forward, at("diagonal", 10, 10))
    Expect.near(angle, 45.0, 1e-4)
    angle = Targeting.offset(ORIGIN, forward, at("behind", -10))
    Expect.near(angle, 180.0, 1e-4)
    angle, distance = Targeting.offset(ORIGIN, forward, at("here", 0))
    Expect.near(angle, 0.0)
    Expect.near(distance, 0.0)
end

function Tests.only_pals_near_the_center_and_in_range_are_ranked()
    local forward = Targeting.direction(0.0, 0.0)
    local ranked = Targeting.rank(ORIGIN, forward, {
        at("centered", 20),
        at("behind", -5),
        at("sideways", 5, 5),
        at("too far", 90),
        at("above", 10, 0, 8),
    })
    Expect.equal(names(ranked), "centered")
end

function Tests.a_close_pal_beats_a_far_one_that_is_slightly_better_centered()
    local forward = Targeting.direction(0.0, 0.0)
    local ranked = Targeting.rank(ORIGIN, forward, {
        at("far", 55, 2),
        at("near", 8, 0.6),
    })
    Expect.equal(names(ranked), "near,far")
    Expect.truthy(ranked[1].angle > ranked[2].angle)
end

function Tests.the_view_direction_matters()
    local ranked = Targeting.rank(ORIGIN, Targeting.direction(90.0, 0.0), { at("ahead", 10), at("right", 0, 10) })
    Expect.equal(names(ranked), "right")
    Expect.equal(#Targeting.rank(ORIGIN, Targeting.direction(0.0, 0.0), nil), 0)
end

return Tests
