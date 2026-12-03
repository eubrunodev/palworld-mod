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
local Locale = require("encosted.ui.locale")
local Chores = require("encosted.game.chores")
local Breeder = require("encosted.game.breeder")
local Handsfree = require("encosted.game.handsfree")
local Hunter = require("encosted.game.hunter")
local Journal = require("encosted.game.journal")
local Keys = require("encosted.game.keys")
local Lookout = require("encosted.game.lookout")
local Pad = require("encosted.game.pad")
local Pals = require("encosted.game.pals")
local Player = require("encosted.game.player")
local Portals = require("encosted.game.portals")
local Storage = require("encosted.game.storage")
local Stride = require("encosted.game.stride")
local Travel = require("encosted.game.travel")
local Unreal = require("encosted.game.unreal")
local AlertView = require("encosted.ui.alert_view")
local HuntView = require("encosted.ui.hunt_view")
local LauncherView = require("encosted.ui.launcher_view")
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
    route_cells = 400,
})

local pending = {}
local function queue(action)
    return function()
        pending[#pending + 1] = action
    end
end

local BINDINGS = {
    { { "XBUTTON_ONE" }, "menu" },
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
        log("could not bind key " .. table.concat(binding[1], "/") .. " for " .. binding[2])
    end
end

local last_error = nil
local first_frame = true

-- How long the mod takes each frame, written to UE4SS.log every PERF_WINDOW seconds so a
-- slow part shows up in the log instead of only as lag in the game.
local PERF_WINDOW = 30.0
local perf = { parts = {}, frames = 0, total = 0.0, worst = 0.0 }

local function lap(name, started)
    local now = os.clock()
    local part = perf.parts[name]
    if not part then
        part = { total = 0.0, worst = 0.0 }
        perf.parts[name] = part
    end
    local spent = now - started
    part.total = part.total + spent
    if spent > part.worst then
        part.worst = spent
    end
    return now
end

local function perf_frame(started, finished)
    local spent = finished - started
    perf.frames = perf.frames + 1
    perf.total = perf.total + spent
    perf.worst = math.max(perf.worst, spent)
    perf.since = perf.since or started
    if finished - perf.since < PERF_WINDOW then
        return
    end
    local names = {}
    for name in pairs(perf.parts) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b) return perf.parts[a].total > perf.parts[b].total end)
    local parts = {}
    for index = 1, math.min(5, #names) do
        local part = perf.parts[names[index]]
        parts[#parts + 1] = string.format("%s %.2f (worst %.0f)", names[index], part.total * 1000.0 / perf.frames, part.worst * 1000.0)
    end
    -- Textures are found and loaded between frames, so their time is not in the frame above.
    local loading, loaded, slowest = Canvas.loader_report()
    local textures = ""
    if loaded > 0 then
        textures = string.format("; textures between frames: %d in %.0f ms (worst %.0f)", loaded, loading * 1000.0, slowest * 1000.0)
    end
    log(string.format("perf: %d frames in %.0f s, mod %.2f ms a frame, worst frame %.0f ms; ms a frame by part: %s%s",
        perf.frames, finished - perf.since, perf.total * 1000.0 / perf.frames, perf.worst * 1000.0, table.concat(parts, ", "), textures))
    perf = { parts = {}, frames = 0, total = 0.0, worst = 0.0, since = finished }
end

local function frame(hud, size_x, size_y)
    local now = os.clock()
    local started = now
    Chores.frame()
    local t = lap("chores", started)
    local actions = pending
    pending = {}
    local pressed, device = Pad.sample(now, session:menu_open())
    for _, action in ipairs(pressed) do
        actions[#actions + 1] = action
    end
    session:use_device(device)
    for _, action in ipairs(actions) do
        session:handle(action)
    end
    Pad.hold(session:menu_open())
    -- After the keys, so a language picked in the menu shows on this same frame.
    Locale.use(session.settings:get("ui.language"))
    t = lap("keys", t)
    session:observe_dungeons(portals:sample(now, session:wants_dungeons()))
    t = lap("dungeons", t)
    local sample = Player.sample(now)
    t = lap("player", t)
    local scout = Pals.sample(now, session:scout_source())
    t = lap("battle", t)
    local network = Travel.sample(now, session:wants_teleports(), session:menu_open())
    t = lap("travel", t)
    local field = Hunter.sample(now, session:hunt_request())
    t = lap("hunt", t)
    local stride = Stride.apply(now, session:step_height())
    t = lap("steps", t)
    session:observe_work(Handsfree.apply(now, session:hands_free()))
    t = lap("work", t)
    session:observe_breeding(Breeder.sample(now, session:breeding_request()))
    t = lap("breeding", t)
    local report = Lookout.sample(now, session:lookout_request())
    t = lap("alerts", t)
    local state = session:frame(sample, now, scout, network, field, stride, report)
    t = lap("session", t)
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
    if state.breed then
        Breeder.start(state.breed, now)
    end
    t = lap("actions", t)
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
        LauncherView.draw(canvas, state.launcher)
    end
    if state.menu then
        MenuView.draw(canvas, state.menu)
    end
    if first_frame then
        first_frame = false
        log(string.format("drawing at %dx%d", canvas.width, canvas.height))
    end
    perf_frame(started, lap("draw", t))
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
        Canvas.drawing_started()
        Unreal.attach(hud)
        local ok, problem = pcall(frame, hud, size_x, size_y)
        Unreal.detach()
        Canvas.drawing_finished()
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
