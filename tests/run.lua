local root = os.getenv("ENCOSTED_ROOT") or "."
package.path = root .. "/src/EncostedMenu/Scripts/?.lua;" .. root .. "/tests/?.lua;" .. package.path
TEST_ROOT = root
-- The tests read the mod's own English text. Portuguese has its own tests (test_locale).
ENCOSTED_DEFAULT_LANGUAGE = "en"

local SUITES = {
    "test_geometry", "test_catalog", "test_settings", "test_autopilot", "test_elements", "test_matchup", "test_targeting",
    "test_paldex", "test_advice", "test_teleports", "test_route", "test_trip_view", "test_terrain", "test_spawns",
    "test_minimap", "test_session", "test_views", "test_mod", "test_stride", "test_handsfree",
    "test_navigator", "test_hunt", "test_capture", "test_hunting", "test_hunt_ground",
    "test_dungeons", "test_alerts", "test_unreal", "test_light", "test_breeding", "test_locale",
}

local passed, failed = 0, 0
for _, suite in ipairs(SUITES) do
    local cases = require(suite)
    local names = {}
    for name in pairs(cases) do
        names[#names + 1] = name
    end
    table.sort(names)
    for _, name in ipairs(names) do
        local ok, problem = xpcall(cases[name], debug.traceback)
        if ok then
            passed = passed + 1
        else
            failed = failed + 1
            io.stdout:write(string.format("FAIL %s.%s\n%s\n", suite, name, tostring(problem)))
        end
    end
end
io.stdout:write(string.format("%d passed, %d failed\n", passed, failed))

if os.getenv("ENCOSTED_NO_EXIT") then
    return failed
end
os.exit(failed == 0 and 0 or 1)
