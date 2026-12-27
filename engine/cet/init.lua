local Diagnostics = require("ngd_cet_diagnostics")
local Core = require("core")

local release = "0.14.0"
local probe
local overlayOpen = false

local function log(message)
    local line = "[NGD " .. release .. "] " .. message
    print(line)
    if spdlog and type(spdlog.info) == "function" then spdlog.info(line) end
end

registerForEvent("onInit", function()
    local ok, runtime = pcall(Diagnostics.new, Core, {
        game = Game, game_time = GameTime, singleton = GetSingleton, defined = IsDefined, wall_time = os.time,
    }, log)
    if not ok then
        log("core initialization failed")
        return
    end
    probe = runtime
    log("CET=" .. tostring(GetVersion()) .. " Lua=" .. _VERSION .. " init")
    local registered = pcall(function()
        Observe("LoadingScreenProgressBarController", "SetProgress", function(_, progress)
            if probe and probe.enabled then probe:loading_progress(progress) end
        end)
    end)
    if not registered then log("loading observer unavailable") end
end)

registerForEvent("onUpdate", function(delta)
    if probe then probe:update(delta) end
end)

registerForEvent("onOverlayOpen", function()
    overlayOpen = true
    log("overlay open")
end)

registerForEvent("onOverlayClose", function() overlayOpen = false end)

registerForEvent("onDraw", function()
    if not overlayOpen then return end
    if ImGui.Begin("Night City: Gang Dominion " .. release, true, ImGuiWindowFlags.AlwaysAutoResize) then
        ImGui.Text("CET diagnostics / read-only")
        if probe then
            ImGui.Text("Core schema " .. probe.core_version .. " | Factions " .. probe.factions)
            ImGui.Text("Samples: " .. probe.samples .. " | Lab hour: " .. probe.lab_hour)
            ImGui.Text("Gate: " .. probe.status)
            if probe.snapshot and probe.snapshot.game_seconds ~= nil then
                ImGui.Text("GameTime seconds: " .. probe.snapshot.game_seconds)
            end
            if ImGui.Button(probe.enabled and "Stop diagnostics" or "Start diagnostics") then
                probe:set_enabled(not probe.enabled)
            end
        else
            ImGui.Text("Core is unavailable")
        end
    end
    ImGui.End()
end)

registerForEvent("onShutdown", function()
    overlayOpen = false
    if probe then probe:shutdown() end
    probe = nil
end)
