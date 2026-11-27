local VERSION = "0.1.0"
local TAG = "[EncostedMenu] "
local HUD_CLASS = "/Game/Pal/Blueprint/UI/BP_PalHUD_InGame.BP_PalHUD_InGame_C"
local HOOK_RETRY_MS = 2000

local function log(message)
    print(TAG .. tostring(message) .. "\n")
end

local function parent(path)
    return path and path:match("^(.*)[/\\][^/\\]+$") or nil
end

local source = debug and debug.getinfo and debug.getinfo(1, "S").source or ""
local scripts_dir = parent(source:gsub("^@", ""))
local mod_dir = parent(scripts_dir)
if scripts_dir then
    package.path = scripts_dir .. "/?.lua;" .. package.path
end

local Settings = require("encosted.application.settings")
local Session = require("encosted.application.session")
local Catalog = require("encosted.domain.catalog")
local Autopilot = require("encosted.domain.autopilot")
local Dungeons = require("encosted.domain.dungeons")
local Elements = require("encosted.domain.elements")
local Paldex = require("encosted.domain.paldex")
local Spawns = require("encosted.domain.spawns")
local Teleports = require("encosted.domain.teleports")
local Terrain = require("encosted.domain.terrain")
local Canvas = require("encosted.game.canvas")
local Hunter = require("encosted.game.hunter")
local Journal = require("encosted.game.journal")
local Keys = require("encosted.game.keys")
local Lookout = require("encosted.game.lookout")
local Pals = require("encosted.game.pals")
local Player = require("encosted.game.player")
local Portals = require("encosted.game.portals")
local Storage = require("encosted.game.storage")
local Stride = require("encosted.game.stride")
local Travel = require("encosted.game.travel")
local AlertView = require("encosted.ui.alert_view")
local HuntView = require("encosted.ui.hunt_view")
local MatchupView = require("encosted.ui.matchup_view")
local MenuView = require("encosted.ui.menu_view")
local MinimapView = require("encosted.ui.minimap_view")
local TravelView = require("encosted.ui.travel_view")
local TripView = require("encosted.ui.trip_view")

local storage = Storage.new(mod_dir and (mod_dir .. "/settings.txt") or nil)
local paldex = Paldex.new(require("encosted.data.pal_names"))
local portals = Portals.new(Storage.new(mod_dir and (mod_dir .. "/pins.txt") or nil))
local session = Session.new({
    settings = Settings.new(Settings.parse(storage:read())),
    catalog = Catalog.new(require("encosted.data.destinations")),
    autopilot = Autopilot.new(),
    chart = Elements.new(Pals.multiplier),
    paldex = paldex,
    teleports = Teleports.new(require("encosted.data.fast_travel")),
    terrain = Terrain.new(require("encosted.data.terrain")),
    spawns = Spawns.new(require("encosted.data.pal_spawns"), paldex),
    dungeons = Dungeons.new(require("encosted.data.dungeons"), paldex),
    version = "Encosted Menu v" .. VERSION,
    save = function(text) storage:write(text) end,
})

local pending = {}
local function queue(action)
    return function()
        pending[#pending + 1] = action
    end
end

local BINDINGS = {
    { { "INS", "INSERT" }, "menu" },
    { { "F8" }, "autopilot" },
    { { "F9" }, "hunt" },
    { { "F10" }, "stop" },
    { { "UP_ARROW" }, "up" },
    { { "DOWN_ARROW" }, "down" },
    { { "LEFT_ARROW" }, "left" },
    { { "RIGHT_ARROW" }, "right" },
    { { "PAGE_UP" }, "page_previous" },
    { { "PAGE_DOWN" }, "page_next" },
}
for _, binding in ipairs(BINDINGS) do
    if not Keys.bind(binding[1], queue(binding[2])) then
        log("could not bind key for " .. binding[2])
    end
end

local last_error = nil
local first_frame = true

local function frame(hud, size_x, size_y)
    local now = os.clock()
    local actions = pending
    pending = {}
    for _, action in ipairs(actions) do
        session:handle(action)
    end
    session:observe_dungeons(portals:sample(now, session:wants_dungeons()))
    local state = session:frame(
        Player.sample(now), now,
        Pals.sample(now, session:scout_source()),
        Travel.sample(now, session:wants_teleports()),
        Hunter.sample(now, session:hunt_request()),
        Stride.apply(now, session:step_height()),
        Lookout.sample(now, session:lookout_request())
    )
    local notes = Journal.drain()
    if notes then
        for _, message in ipairs(notes) do
            log(message)
        end
    end
    if state.command then
        Player.apply(state.command)
    end
    portals:pin(now, session:dungeon_pins())
    if state.actions then
        Hunter.apply(state.actions, now)
    end
    local canvas = Canvas.begin(hud, size_x, size_y)
    TravelView.draw(canvas, state)
    HuntView.draw(canvas, state.hunt)
    if not state.menu then
        TripView.draw(canvas, state.trip)
    end
    MatchupView.draw(canvas, state.matchup, state.menu and MenuView.left_edge(canvas) or nil)
    local mapped = MinimapView.draw(canvas, state.minimap)
    if mapped ~= nil then
        Journal.note("minimap", "map", mapped and "game map texture drawn" or "game map texture not available, drawing a grid")
    end
    if not state.menu then
        AlertView.draw(canvas, state.alerts, state.minimap)
    end
    if state.menu then
        MenuView.draw(canvas, state.menu)
    end
    if first_frame then
        first_frame = false
        log(string.format("drawing at %dx%d", canvas.width, canvas.height))
    end
end

local hooked = false
local function hook()
    if hooked then
        return
    end
    hooked = (pcall(RegisterHook, HUD_CLASS .. ":ReceiveDrawHUD", function(self, size_x, size_y)
        local hud = self:get()
        if not hud or not hud:IsValid() then
            return
        end
        local ok, problem = pcall(frame, hud, size_x, size_y)
        if not ok and problem ~= last_error then
            last_error = problem
            log("frame error: " .. tostring(problem))
        end
    end))
    if hooked then
        log("HUD hook registered")
    end
end

local function retry()
    if hooked then
        return
    end
    hook()
    ExecuteWithDelay(HOOK_RETRY_MS, retry)
end

hook()
pcall(NotifyOnNewObject, HUD_CLASS, function() hook() end)
ExecuteWithDelay(HOOK_RETRY_MS, retry)
log("loaded v" .. VERSION)
