local Expect = require("expect")

package.loaded.UEHelpers = package.loaded.UEHelpers or { GetPlayerController = function() return nil end }
local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Tests = {}

-- Stand-ins for UE4SS reflection objects: a property knows its class name, offset and,
-- for structs, its struct; a UFunction is a callable userdata-like table.
local addresses = 0x1000

local function property(kind, name, offset, struct)
    return {
        GetFullName = function() return kind .. " /Script/Test.Owner:" .. name end,
        GetOffset_Internal = function() return offset end,
        GetStruct = function() return struct end,
    }
end

local function struct(name, properties, super)
    return {
        IsValid = function() return true end,
        GetFullName = function() return "ScriptStruct /Script/Test." .. name end,
        ForEachProperty = function(_, visit)
            for _, child in ipairs(properties) do
                visit(child)
            end
        end,
        GetSuperStruct = function() return super end,
    }
end

local function ufunction(parameters, body)
    addresses = addresses + 1
    local address = addresses
    local method = {
        measured = 0,
        calls = 0,
        GetAddress = function() return address end,
        GetFullName = function() return "Function /Script/Test.Owner:Fn" .. address end,
    }
    method.ForEachProperty = function(_, visit)
        method.measured = method.measured + 1
        for _, child in ipairs(parameters) do
            visit(child)
        end
    end
    return setmetatable(method, {
        __call = function(_, object, ...)
            method.calls = method.calls + 1
            return body(object, ...)
        end,
    })
end

local function notes()
    return table.concat(Journal.drain() or {}, "\n")
end

local VECTOR = struct("Vector", {
    property("DoubleProperty", "X", 0, nil),
    property("DoubleProperty", "Y", 8, nil),
    property("DoubleProperty", "Z", 16, nil),
})

function Tests.a_small_function_is_called_with_its_arguments()
    local add = ufunction({
        property("IntProperty", "A", 0),
        property("IntProperty", "B", 4),
        property("IntProperty", "ReturnValue", 8),
    }, function(_, a, b) return a + b end)
    local object = { Add = add }
    Expect.equal(Unreal.call(object, "Add", 2, 3), 5)
    local ok, value = Unreal.try(object, "Add", 6, 7)
    Expect.truthy(ok)
    Expect.equal(value, 13)
end

function Tests.a_server_request_is_sent_only_with_the_expected_parameters()
    local sent = 0
    local move = ufunction({
        property("StructProperty", "BaseCampId", 0, struct("Guid", { property("IntProperty", "A", 0) })),
        property("IntProperty", "SlotIndex", 16),
    }, function() sent = sent + 1 end)
    local object = { Move = move }
    Expect.truthy(Unreal.request(object, "Move", { "BaseCampId", "SlotIndex" }, {}, 3))
    Expect.equal(sent, 1)
    local ok, problem = Unreal.request(object, "Move", { "BaseCampId", "SlotId" }, {}, 3)
    Expect.falsy(ok)
    Expect.contains(problem, "other parameters")
    Expect.equal(sent, 1)
    local renamed = ufunction({ property("IntProperty", "Other", 0) }, function() sent = sent + 1 end)
    Expect.falsy(Unreal.request({ Move = renamed }, "Move", { "BaseCampId", "SlotIndex" }))
    Expect.equal(sent, 1)
    Expect.contains(notes(), "Move not sent, its parameters are Other instead of BaseCampId, SlotIndex")
    Expect.falsy(Unreal.request({}, "Move", {}))
end

function Tests.a_base_nobody_named_gets_a_readable_name()
    local placeholder = "新規生成拠点テンプレート名"
    Expect.equal(Unreal.base_name(placeholder .. "0(仮)"), "Base 1")
    Expect.equal(Unreal.base_name(placeholder .. "2(仮)"), "Base 3")
    Expect.equal(Unreal.base_name({ ToString = function() return "Farmhouse" end }), "Farmhouse")
    Expect.equal(Unreal.base_name(""), nil)
end

function Tests.guids_read_from_the_game_become_plain_tables()
    local value = { A = 1, B = -2, C = 3, D = 4 }
    local copy = Unreal.guid({ get = function() return value end })
    Expect.equal(copy.B, -2)
    Expect.equal(Unreal.guid_key(copy), "1:-2:3:4")
    Expect.equal(Unreal.guid({ A = 1 }), nil)
    Expect.equal(Unreal.guid_key(nil), nil)
end

function Tests.a_function_too_large_for_the_ue4ss_buffer_is_never_called()
    notes()
    local settings = struct("PalOptionWorldSettings", {
        property("BoolProperty", "bEnableFastTravel", 191),
        property("StrProperty", "ServerName", 510),
    })
    local oversized = ufunction({
        property("ObjectProperty", "WorldContextObject", 0),
        property("StructProperty", "ReturnValue", 8, settings),
    }, function() error("this call would close the game") end)
    local tool = { GetOptionWorldSettings = oversized }
    Expect.equal(Unreal.parameters_size(oversized), 534)
    Expect.falsy(Unreal.try(tool, "GetOptionWorldSettings", {}))
    Expect.equal(Unreal.call(tool, "GetOptionWorldSettings", {}), nil)
    Expect.equal(oversized.calls, 0)
    Expect.contains(notes(), "GetOptionWorldSettings skipped, its 534 bytes of parameters do not fit")
end

function Tests.each_function_is_measured_once()
    local location = ufunction({ property("StructProperty", "ReturnValue", 0, VECTOR) }, function()
        return { X = 1.0, Y = 2.0, Z = 3.0 }
    end)
    local actor = { K2_GetActorLocation = location }
    for _ = 1, 5 do
        Expect.equal(Unreal.call(actor, "K2_GetActorLocation").Z, 3.0)
    end
    Expect.equal(location.measured, 1)
    Expect.equal(location.calls, 5)
end

function Tests.a_refused_function_stays_refused_without_measuring_again()
    local huge = ufunction({ property("StructProperty", "ReturnValue", 0, struct("Huge", {
        property("ArrayProperty", "Last", 600),
    })) }, function() return true end)
    local object = { Huge = huge }
    Expect.equal(Unreal.call(object, "Huge"), nil)
    Expect.equal(Unreal.call(object, "Huge"), nil)
    Expect.equal(huge.measured, 1)
    Expect.equal(huge.calls, 0)
end

function Tests.a_function_that_cannot_be_measured_is_refused()
    notes()
    local unknown = ufunction({}, function() return true end)
    unknown.ForEachProperty = function() error("reflection not available") end
    Expect.equal(Unreal.call({ Mystery = unknown }, "Mystery"), nil)
    Expect.equal(unknown.calls, 0)
    Expect.contains(notes(), "Mystery skipped, its parameters could not be measured")
end

function Tests.structs_inside_structs_and_parent_structs_are_measured()
    local parent = struct("Parent", {
        property("StructProperty", "Where", 0, VECTOR),
        property("TextProperty", "Label", 24),
    })
    local child = struct("Child", {}, parent)
    local method = ufunction({
        property("NameProperty", "Id", 0),
        property("StructProperty", "ReturnValue", 8, child),
    }, function() return true end)
    Expect.equal(Unreal.parameters_size(method), 8 + 48)
end

function Tests.plain_lua_functions_are_called_directly()
    local object = { Ping = function(self, value) return self.name .. value end, name = "pong" }
    Expect.equal(Unreal.call(object, "Ping", "!"), "pong!")
end

local function fresh_unreal(find)
    local saved_helpers, saved_clock = package.loaded.UEHelpers, os.clock
    local clock = { now = 100.0 }
    package.loaded.UEHelpers = { GetPlayerController = function() clock.searches = (clock.searches or 0) + 1; return find() end }
    package.loaded["encosted.game.unreal"] = nil
    os.clock = function() return clock.now end
    local module = require("encosted.game.unreal")
    package.loaded["encosted.game.unreal"] = nil
    package.loaded.UEHelpers = saved_helpers
    return module, clock, function() os.clock = saved_clock end
end

local function controller_with(pawn)
    local state = { valid = true }
    state.object = { IsValid = function() return state.valid end, Pawn = pawn }
    return state
end

function Tests.the_controller_is_found_once_and_kept()
    local pawn = { IsValid = function() return true end }
    local first = controller_with(pawn)
    local module, clock, restore = fresh_unreal(function() return first.object end)
    for _ = 1, 50 do
        Expect.equal(module.controller(), first.object)
        clock.now = clock.now + 0.1
    end
    restore()
    Expect.equal(clock.searches, 1)
end

function Tests.a_controller_that_goes_away_is_searched_for_again_every_five_seconds()
    local pawn = { IsValid = function() return true end }
    local first, second = controller_with(pawn), controller_with(pawn)
    local current = first
    local module, clock, restore = fresh_unreal(function() return current.object end)
    Expect.equal(module.controller(), first.object)
    first.valid, current = false, second
    clock.now = clock.now + 4.0
    Expect.equal(module.controller(), nil)
    Expect.equal(clock.searches, 1)
    clock.now = clock.now + 1.1
    Expect.equal(module.controller(), second.object)
    restore()
    Expect.equal(clock.searches, 2)
end

function Tests.the_hud_names_the_controller_so_nothing_is_searched()
    local pawn = { IsValid = function() return true end }
    local owner = controller_with(pawn)
    local module, clock, restore = fresh_unreal(function() error("searched for the controller") end)
    local hud = { IsValid = function() return true end, PlayerOwner = owner.object }
    for _ = 1, 20 do
        module.attach(hud)
        Expect.equal(module.controller(), owner.object)
        Expect.equal(module.pawn_of(module.controller()), pawn)
        module.detach()
        clock.now = clock.now + 0.1
    end
    restore()
    Expect.equal(clock.searches, nil)
end

function Tests.a_controller_waiting_for_its_character_costs_no_search_with_a_hud()
    local owner = controller_with(nil)
    local module, clock, restore = fresh_unreal(function() error("searched for the controller") end)
    local hud = { IsValid = function() return true end, PlayerOwner = owner.object }
    for _ = 1, 100 do
        module.attach(hud)
        Expect.equal(module.controller(), owner.object)
        Expect.equal(module.pawn_of(module.controller()), nil)
        module.detach()
        clock.now = clock.now + 0.1
    end
    restore()
    Expect.equal(clock.searches, nil)
end

function Tests.a_class_with_one_object_is_searched_once_and_a_missing_one_rarely()
    local saved = FindFirstOf
    local searches = {}
    local subsystem = { IsValid = function() return true end }
    FindFirstOf = function(class)
        searches[class] = (searches[class] or 0) + 1
        return class == "There" and subsystem or nil
    end
    local module, clock, restore = fresh_unreal(function() return nil end)
    for _ = 1, 100 do
        Expect.equal(module.first_of("There", clock.now), subsystem)
        Expect.equal(module.first_of("Missing", clock.now), nil)
        clock.now = clock.now + 1.0
    end
    restore()
    FindFirstOf = saved
    Expect.equal(searches.There, 1)
    Expect.equal(searches.Missing, 2)
end

function Tests.a_controller_without_a_character_is_kept_while_searching_slowly()
    local lonely = controller_with(nil)
    local module, clock, restore = fresh_unreal(function() return lonely.object end)
    for _ = 1, 30 do
        Expect.equal(module.controller(), lonely.object)
        clock.now = clock.now + 0.1
    end
    restore()
    Expect.truthy(clock.searches <= 4, "searched " .. tostring(clock.searches) .. " times in 3 seconds")
end

function Tests.missing_objects_methods_and_errors_give_nothing()
    Expect.equal(Unreal.call(nil, "Anything"), nil)
    Expect.falsy(Unreal.try(nil, "Anything"))
    Expect.equal(Unreal.call({}, "Missing"), nil)
    Expect.falsy(Unreal.try({ Broken = function() error("boom") end }, "Broken"))
    Expect.equal(Unreal.call(42, "NotAnObject"), nil)
end

return Tests
