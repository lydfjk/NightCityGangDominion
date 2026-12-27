-- Read-only observations. Context needed for gameplay is deliberately unverified.
local Diagnostics = {}
Diagnostics.__index = Diagnostics

local MAX_FRAME = 5
local MAX_WALL_TIME = 9007199254740991

local function read(kind, callback)
    local ok, value = pcall(callback)
    if ok and type(value) == kind then
        return value
    end
end

local function integer(value, max)
    return type(value) == "number" and value >= 0 and value <= max and value % 1 == 0
end

function Diagnostics.read(api, loading)
    local game = api.game
    local state = {
        identity_verified = false,
        scene_verified = false,
        loading = loading,
    }
    state.pregame = read("boolean", function()
        return api.singleton("inkMenuScenario"):GetSystemRequestsHandler():IsPreGame()
    end)

    local player
    state.player_present = read("boolean", function()
        player = game.GetPlayer()
        return player ~= nil and api.defined(player)
    end)
    if state.player_present ~= true or state.pregame ~= false or loading == true then
        return state
    end

    state.player_attached = read("boolean", function() return player:IsAttached() end)
    if state.player_attached ~= true then
        return state
    end

    state.player_alive = read("boolean", function()
        local dead = player:IsDeadNoStatPool()
        if type(dead) == "boolean" then return not dead end
    end)
    state.menu_open = read("boolean", function()
        local ui = game.GetAllBlackboardDefs().UI_System
        return game.GetBlackboardSystem():Get(ui):GetBool(ui.IsInMenu)
    end)
    local scene = read("number", function()
        local psm = game.GetAllBlackboardDefs().PlayerStateMachine
        return game.GetBlackboardSystem():GetLocalInstanced(player:GetEntityID(), psm):GetInt(psm.SceneTier)
    end)
    if integer(scene, 255) and scene > 0 then state.scene_tier = scene end

    local dilation = read("number", function() return game.GetTimeSystem():GetActiveTimeDilation() end)
    if state.menu_open == true or dilation == 0 then
        state.paused = true
    elseif state.menu_open == false and dilation and dilation > 0 and dilation < math.huge then
        state.paused = false
    end
    local seconds = read("number", function()
        return api.game_time.GetSeconds(game.GetTimeSystem():GetGameTime())
    end)
    if integer(seconds, 2147483647) then state.game_seconds = seconds end
    return state
end

local function signal(value)
    if value == nil then return "?" end
    return tostring(value)
end

function Diagnostics.new(core, api, log)
    local lab = core.new({ai = false, recovery = false, npc_cap = 1})
    assert(core.validate(lab))
    local self = setmetatable({
        api = api, log = log, gate = core.threats.gate, enabled = true,
        status = "waiting", core_version = core.VERSION,
        factions = #core.registry.ids, lab_hour = lab.hour, samples = 0,
    }, Diagnostics)
    log("core=" .. self.core_version .. " factions=" .. self.factions .. " mode=read-only")
    return self
end

function Diagnostics:loading_progress(progress)
    if type(progress) == "number" and progress >= 0 and progress <= 1 then
        self.loading = progress < 1
    end
end

function Diagnostics:update(delta)
    if not self.enabled or self.stopped then return end
    if type(delta) ~= "number" or delta ~= delta or delta < 0 or delta > MAX_FRAME then
        self.snapshot, self.status = nil, "frame gap"
        return
    end
    -- CET's frame delta is unsuitable as a rate limit during loading. Wall seconds
    -- only throttle sampling and never feed the simulation's clock.
    local now = read("number", self.api.wall_time)
    if not integer(now, MAX_WALL_TIME) then
        self.snapshot, self.status = nil, "sample timer unavailable"
        return
    end
    if self.last_sample == now then return end
    self.last_sample = now
    local state = Diagnostics.read(self.api, self.loading)
    self.samples = self.samples + 1
    self.snapshot = state
    local _, reason = self.gate(state)
    if state.pregame == true then self.status = "main menu"
    elseif state.loading == true then self.status = "loading"
    elseif state.paused == true then self.status = "paused"
    else self.status = reason and "unverified " .. reason or "gameplay disabled" end
    local summary = table.concat({
        "pregame=" .. signal(state.pregame), "player=" .. signal(state.player_present),
        "attached=" .. signal(state.player_attached), "alive=" .. signal(state.player_alive),
        "loading=" .. signal(state.loading), "menu=" .. signal(state.menu_open),
        "pause_signal=" .. signal(state.paused), "tier=" .. signal(state.scene_tier),
        "clock_available=" .. tostring(state.game_seconds ~= nil), "gate=" .. self.status,
    }, " ")
    if self.last_summary ~= summary then
        self.last_summary = summary
        if state.game_seconds ~= nil then summary = summary .. " game_seconds=" .. state.game_seconds end
        self.log(summary)
    end
end

function Diagnostics:set_enabled(enabled)
    if self.stopped then return end
    self.enabled = enabled == true
    self.snapshot, self.last_summary, self.loading = nil, nil, nil
    self.status = self.enabled and "waiting" or "disabled"
    self.last_sample = nil
    self.log(self.enabled and "sampling enabled" or "sampling disabled")
end

function Diagnostics:shutdown()
    if self.stopped then return end
    self.enabled = false
    self.snapshot, self.loading, self.last_summary = nil, nil, nil
    self.stopped = true
    self.log("shutdown samples=" .. self.samples)
end

return Diagnostics
