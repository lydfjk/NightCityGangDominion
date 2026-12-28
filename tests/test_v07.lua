package.path = "game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;" .. package.path

local Core = require("core")
local Runtime = require("ngd_runtime")
local Persistence = require("ngd_persistence")
local Arena = require("arena")
local Field = Core.field
local count = 0

local function test(name, run)
    run()
    count = count + 1
    print("PASS " .. name)
end

local function context(node)
    return {
        identity_verified = true, checkpoint_id = "v07_lab", session_id = "visit1", game_seconds = 0,
        free_roam = true,dialogue=false,cutscene=false,apartment=false, prologue_done = true, player_alive = true, scene_verified = true,
        quest_protected = false, safe_zone = false, native_encounter = false, loading = false,
        paused = false, fast_travel = false, menu_open = false, in_combat = false,
        lab_spawn_verified = true, spawn_out_of_view = true, spawn_navmesh_verified = true,
        spawn_quest_clear = true, geo_verified = true, lab_geometry = true, node_id = node,
    }
end

local function assault(state, faction, target, extinction)
    local id = assert(Core.career.offer_entry(state, faction))
    assert(Core.career.accept(state, id))
    assert(Core.career.resolve(state, id, true))
    return assert(Core.player_escalate(state, faction, target, {confirm = true, allow_extinction = extinction}))
end

test("tactical setting persists independently of strategy, threats and active leases", function()
    local state = Core.new({ai = false, intensity = 1, tactical_level = 3, npc_cap = 2})
    local node = "ML02"
    local id = assert(Core.mobile.dispatch(state, Core, "ML", node, "patrol", 2))
    Core.step(state, 1)
    local first = assert(Field.mobile(state, id, 2, context(node)))
    assert(first.tactical.level == 3 and state.intensity == 1)
    assert(Core.threats.set_level(state, 1))
    assert(Core.set_tactical_level(state, 2) and not Core.set_tactical_level(state, 2.5))
    assert(first.tactical.level == 3 and state.intensity == 1 and state.threats.level == 1)
    assert(Field.release(state, first.id))
    assert(Field.mobile(state, id, 2, context(node)).tactical.level == 2)
    local restored = assert(Persistence.decode(Core, assert(Persistence.encode(Core, state, "tactical", 1)), "tactical"))
    assert(restored.tactical_level == 2 and restored.intensity == 1 and restored.threats.level == 1)
    assert(Core.new({intensity = 3}).tactical_level == 2)
end)

test("scheme 6 checkpoint migrates with the previous tactics level and existing projection", function()
    local file = assert(io.open("tests/fixtures/v06_checkpoint.dat", "rb"))
    local data = file:read("*a")
    file:close()
    local restored, info = Persistence.decode(Core, data, "legacy_v6")
    assert(restored and info.from_version == 6 and info.migrated and restored.version == Core.VERSION)
    assert(restored.tactical_level == 3 and restored.intensity == 3 and restored.npc_cap == 5)
    assert(restored.hour == 6 and Field.used(restored) == 2 and Core.validate(restored))
end)

test("real model reinforcement wave projects with zero permanent force and cannot be replayed", function()
    local state = Core.new({ai = false, npc_cap = 2})
    local o = assault(state, "VA", "BG01")
    o.attack_alloc = 0
    state.factions.VA.units = 0
    while o.elapsed == 0 do Core.step(state, 1) end
    assert(o.waves.attack == 1 and o.last.attack.units > 0)
    -- The daily strategic loop may already have hired a replacement independently.
    state.factions.VA.units = 0
    assert(Core.free(state, "VA") == 0)
    local c = context(o.node)
    local lease = assert(Field.operation(state, Core, o.id, "attack", 8, c))
    assert(lease.units == 2 and Field.used(state) == 2 and Core.validate(state))
    assert(not Field.operation(state, Core, o.id, "defense", 2, c))
    assert(Field.release(state, lease.id))
    assert(not Field.operation(state, Core, o.id, "attack", 2, c))
    Core.step(state, 1)
    assert(not Field.operation(state, Core, o.id, "attack", 2, c))
    Core.step(state, 1)
    local permanent = state.factions.VA.units
    local next_wave = assert(Field.operation(state, Core, o.id, "attack", 8, c))
    assert(next_wave.wave > lease.wave and Field.used(state) <= 2)
    assert(state.factions.VA.units == permanent and Core.committed(state, "VA") == 0)
end)

test("treasury alone cannot unlock heavy, elite, implanted or air units", function()
    local state = Core.new()
    for _, faction in ipairs(Core.registry.ids) do
        state.factions[faction].cash = 800
        state.factions[faction].supply = 0
        local roles, travel = Core.roles(state, faction, faction .. "01", 4)
        assert(#roles == 1 and roles[1] == "standard" and travel ~= "av_candidate")
    end
    state.factions.ML.supply = 38
    local roster = Core.tactics.roster(Core.roles(state, "ML", "ML01", 4), 6, 4)
    local seen = {}
    for _, unit in ipairs(roster) do seen[unit.role] = true end
    assert(seen.heavy and seen.elite_max_tier and seen.elite_implant_tier)
end)

test("covered teammate gets one observable pressure order at high difficulty", function()
    local planner = Core.tactics
    local roster = planner.roster({}, 4, 1)
    local high, normal = planner.new(roster, {level = 3}), planner.new(roster, {level = 2})
    local frame = {tick=1, synthetic=true, scene_verified=true, protected=false, target_visible=true,
        target_lane="A", target_action="engage", units={}}
    for _, member in ipairs(roster) do
        frame.units[member.id] = {hp=1, ammo=1, lane="B", in_cover=false, suppressed=false, alive=true,
            can_engage=true, can_move=true, can_cover=true, can_reload=true, can_support=true,
            can_interfere=false, can_retreat=true}
    end
    frame.units.u01.ammo = 0
    frame.units.u01.can_engage = false
    local order = assert(planner.plan(high, frame)).actions
    local pressure = 0
    for _, action in ipairs(order) do if action.action == "pressure" then pressure = pressure + 1 end end
    assert(order[1].action == "reload" and pressure == 1)
    for _, action in ipairs(assert(planner.plan(normal, frame)).actions) do assert(action.action ~= "pressure") end
    frame.tick, frame.target_visible, frame.target_lane, frame.target_action = 2, false, nil, nil
    for _, unit in pairs(frame.units) do unit.can_engage = false end
    for _, action in ipairs(assert(planner.plan(high, frame)).actions) do assert(action.action ~= "pressure") end
end)

test("bastion objectives advance once, require a verified scene and stop waves on capture", function()
    local directory = require("test_directory")
    local root = directory.create()
    local c = context("MX01")
    local runtime = Runtime.new(Core, {mode = "synthetic", read = function() return c end}, root)
    local state = assert(runtime:attach("new", {ai = false, recovery = false, npc_cap = 4}))
    local o = assault(state, "TC", c.node_id, true)
    while o.elapsed == 0 do Core.step(state, 1) end
    local goals = {"entry", "perimeter", "strongpoint", "command_post"}
    for phase, goal in ipairs(goals) do
        assert(o.phase == phase and o.status == "active")
        local lease = assert(Field.operation(state, Core, o.id, "defense", 4, c))
        local frame = {tick=1, phase=phase, goal=goal, dt=1, held=true, contested=true,
            wave=lease.wave, synthetic=true, verified=true}
        local progress = o.progress
        if phase == 1 then
            c.node_id = "TC02"
            assert(not runtime:bastion_frame(lease.id, frame) and o.progress == progress)
            c.node_id = o.node
        end
        assert(runtime:bastion_frame(lease.id, frame) and o.progress == progress)
        assert(not runtime:bastion_frame(lease.id, frame) and o.progress == progress)
        frame.contested = false
        c.in_combat, c.owned_field_lease_id = true, lease.id
        frame.tick = 2
        assert(runtime:bastion_frame(lease.id, frame))
        if phase == 1 then
            local held = o.progress
            local wave = o.waves.defense
            Core.step(state, 1)
            assert(o.progress == held and o.waves.defense > wave)
            c.paused = true
            assert(runtime:tick(1).blocked and Field.used(state) == 0)
            c.paused, c.in_combat, c.owned_field_lease_id = false, false, nil
            Core.step(state, 1)
            assert(o.progress > held and o.phase == phase)
            lease = assert(Field.operation(state, Core, o.id, "defense", 4, c))
            frame.wave = lease.wave
        end
        for tick = 3, 25 do
            if o.phase ~= phase or o.status ~= "active" then break end
            frame.tick = tick
            assert(runtime:bastion_frame(lease.id, frame))
        end
        c.in_combat, c.owned_field_lease_id = false, nil
        assert(not runtime:bastion_frame(lease.id, frame))
        if phase < #goals then Core.step(state, 1) end
    end
    assert(o.status == "won" and state.nodes.MX01.state == "stabilizing")
    assert(state.metrics.capture == 1 and state.metrics.dispersed == 1 and Field.used(state) == 0)
    local wave = o.waves.defense
    Core.step(state, 8)
    assert(o.waves.defense == wave and state.metrics.capture == 1 and Core.validate(state))
    runtime:detach()
    directory.remove(root, "v07_lab")
end)

test("new paired open-ground trials use unchanged combat stats", function()
    local state = Core.new()
    local middle, high, total = 0, 0, 0
    for _, faction in ipairs(Core.registry.ids) do
        for seed = 301, 340 do
            local phase = 1 + seed % 4
            local roster = Core.tactics.roster(Core.roles(state, faction, faction .. "01", phase), 3 + seed % 3, phase)
            local input = {seed=seed*913+1, policy="open", skill=1.6+.45*(seed%4),
                faction=faction, level=2, phase=phase}
            if Arena.run(roster, input).outcome == "squad_win" then middle = middle + 1 end
            input.level = 3
            if Arena.run(roster, input).outcome == "squad_win" then high = high + 1 end
            total = total + 1
        end
    end
    print(string.format("OPEN_GROUND pairs=%d middle_wins=%d high_wins=%d", total, middle, high))
    assert(high > middle and middle > 0 and high < total)
end)

test("personal projection rechecks the new pact before issuing an order", function()
    local directory = require("test_directory")
    local root = directory.create()
    local c = context("VA02")
    c.implant_value = 1
    local runtime = Runtime.new(Core, {mode = "synthetic", read = function() return c end}, root)
    local state = assert(runtime:attach("new", {ai = false, npc_cap = 4}))
    local id = assert(Core.career.offer_entry(state, "VA"))
    assert(Core.career.accept(state, id) and Core.career.resolve(state, id, true))
    local port = require("ngd_encounter_port").new()
    local threat = Core.threats
    local request
    for _ = 1, 10000 do
        local intent = threat.tick(state, c, 5)
        if intent then
            if intent.kind == "scavenger_hunt" then request = intent; break end
            assert(threat.ack(state, intent.id, false))
        end
    end
    assert(request and port:apply(state, threat, request, c))
    local lease = "personal:" .. request.id
    assert(not port:apply(state, threat, {id = request.id, cleanup = true}, c))
    assert(Core.diplomacy(state, "VA", "SC", "pact"))
    local plan, _, cleanup = runtime:field_frame(lease, {})
    assert(plan == nil and cleanup and cleanup.id == request.id and not state.threats.active)
    assert(Field.used(state) == request.units and state.field.leases[lease].status == "closing")
    assert(port:apply(state, threat, cleanup, c) and Field.used(state) == 0)
    assert(port:apply(state, threat, cleanup, c) and Core.validate(state))
    runtime:detach()
    directory.remove(root, "v07_lab")
end)

test("outside ownership never qualifies as a free recovery node", function()
    local Audit = require("ngd_map_audit")
    local rows = Audit.template()
    local row = rows[1]
    row.status, row.owner_status = "verified", "outside_11"
    row.region, row.subdistrict, row.anchor_id, row.geometry_ref = "lab", "lab", "lab", "lab"
    row.game_build, row.epoch, row.quest_condition = "lab", "lab", "lab"
    row.evidence_kind, row.evidence_ref, row.evidence_note, row.audit_date = "in_game", "lab", "lab", "lab"
    row.free_for_recovery, row.recovery_evidence = true, "lab"
    assert(Audit.check(rows, Core.registry).confirmed == 0)
    row.owner_status = "confirmed_unassigned"
    local result = Audit.check(rows, Core.registry)
    assert(result.confirmed == 1 and not result.ready and not result.physical_spawn_allowed)
    row.audit_id = 0/0
    assert(Audit.check(rows, Core.registry).confirmed == 0)
end)

print("TOTAL V07 " .. count .. " PASS")
