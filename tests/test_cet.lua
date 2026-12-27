package.path = "engine/cet/?.lua;game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;" .. package.path

local Diagnostics = require("ngd_cet_diagnostics")
local Core = require("core")
local state = {pregame = true, present = false, menu = false, dead = false, dilation = 1, clock = 4000}
local calls = {clock = 0}
local wallTime = 10000
local player = {
    IsAttached = function() return true end,
    IsDeadNoStatPool = function() return state.dead end,
    GetEntityID = function() return {} end,
}
local api = {
    wall_time = function() return wallTime end,
    singleton = function(name)
        assert(name == "inkMenuScenario")
        return {GetSystemRequestsHandler = function()
            return {IsPreGame = function() return state.pregame end}
        end}
    end,
    defined = function(object) return object == player end,
    game_time = {GetSeconds = function(time) return time.seconds end},
    game = {
        GetPlayer = function() if state.present then return player end end,
        GetTimeSystem = function()
            return {
                GetActiveTimeDilation = function() return state.dilation end,
                GetGameTime = function()
                    calls.clock = calls.clock + 1
                    return {seconds = state.clock}
                end,
            }
        end,
        GetAllBlackboardDefs = function()
            return {UI_System = {IsInMenu = 1}, PlayerStateMachine = {SceneTier = 2}}
        end,
        GetBlackboardSystem = function()
            return {
                Get = function() return {GetBool = function() return state.menu end} end,
                GetLocalInstanced = function() return {GetInt = function() return 3 end} end,
            }
        end,
    },
}

local main = Diagnostics.read(api)
assert(main.pregame == true and main.player_present == false)
assert(main.loading == nil and main.game_seconds == nil and calls.clock == 0)
assert(main.identity_verified == false and main.scene_verified == false)
print("PASS main menu can be probed without using player state or the clock")

state.pregame, state.present, state.dead = false, true, true
local loading = Diagnostics.read(api, true)
assert(loading.loading == true and loading.game_seconds == nil and calls.clock == 0)
local loaded = Diagnostics.read(api, false)
assert(loaded.player_attached == true and loaded.player_alive == false and loaded.game_seconds == 4000)
assert(loaded.menu_open == false and loaded.paused == false and loaded.scene_tier == 3)
state.menu, state.dead = true, false
assert(Diagnostics.read(api).paused == true)
state.menu, state.dilation = false, 0
assert(Diagnostics.read(api).paused == true)
state.dilation, state.clock = 1, 0/0
assert(Diagnostics.read(api).game_seconds == nil)
print("PASS native readings distinguish false, unavailable and positive observations")

local logs = {}
local runtime = Diagnostics.new(Core, api, function(line) logs[#logs + 1] = line end)
state.clock = 100
runtime:update(0)
for _ = 1, 120 do runtime:update(0.1) end
assert(runtime.samples == 1 and runtime.snapshot.game_seconds == 100)
state.clock = 500000
wallTime = wallTime + 1
runtime:update(0.5)
assert(runtime.samples == 2 and runtime.snapshot.game_seconds == 500000 and runtime.lab_hour == 0)
assert(#logs == 2 and runtime.status ~= "gameplay disabled")
runtime:update(10)
assert(not runtime.snapshot and runtime.status == "frame gap")
runtime:set_enabled(false)
runtime:update(0.5)
assert(runtime.samples == 2 and runtime.snapshot == nil and runtime.status == "disabled")
runtime:set_enabled(true)
runtime:loading_progress(0.3)
runtime:update(0)
assert(runtime.snapshot.loading == true and runtime.snapshot.game_seconds == nil)
runtime:loading_progress(1)
wallTime = wallTime + 1
runtime:update(0)
assert(runtime.snapshot.loading == false and runtime.snapshot.game_seconds == 500000)
runtime:shutdown()
runtime:update(0.5)
assert(runtime.samples == 4 and runtime.snapshot == nil and runtime.stopped)
print("PASS sampling is bounded, stoppable and quarantined from simulation and persistence")

local hooks, observed = {}, false
Game, GameTime, GetSingleton, IsDefined = api.game, api.game_time, api.singleton, api.defined
GetVersion = function() return "1.39.2" end
registerForEvent = function(name, fn) hooks[name] = fn end
Observe = function(class, method, fn)
    assert(class == "LoadingScreenProgressBarController" and method == "SetProgress")
    observed = fn
end
local opened, ended = 0, 0
ImGuiWindowFlags = {AlwaysAutoResize = 64}
ImGui = {
    Begin = function() opened = opened + 1; return true end,
    Text = function() end, Button = function() return false end, End = function() ended = ended + 1 end,
}
assert(loadfile("engine/cet/init.lua"))()
hooks.onInit()
assert(observed)
observed(nil, 0.2)
hooks.onUpdate(0.5)
hooks.onDraw()
assert(opened == 0)
hooks.onOverlayOpen()
hooks.onDraw()
assert(opened == 1 and ended == 1)
hooks.onOverlayClose()
hooks.onDraw()
hooks.onShutdown()
hooks.onUpdate(0.5)
assert(opened == 1 and ended == 1)
print("PASS CET entry point wires init, update, overlay, loading and shutdown")
print("TOTAL CET 4 PASS")
