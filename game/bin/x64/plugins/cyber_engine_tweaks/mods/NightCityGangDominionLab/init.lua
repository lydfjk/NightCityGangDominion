-- CET debug-only lab. No Game calls, no map, no NPC spawn, no writes to saves.
local core=require("core")
local Play=require("ngd_lab_play")
local sim,checkpoint,visible,message,controls
local function reset(mobile)
 sim=core.new({seed=71,mobile_hq=mobile,mobile_ai=mobile~=nil});controls=Play.new(core)
 checkpoint=nil;message="New 11-faction / 50-node synthetic lab"
end
registerForEvent("onInit",function() reset();print("[NGD LAB schema 10] ready - no game modifications") end)
registerForEvent("onOverlayOpen",function() visible=true end)
registerForEvent("onOverlayClose",function() visible=false end)
registerForEvent("onDraw",function()
 if not visible or not sim then return end
 ImGui.Begin("NGD | Prototype LAB - schema 10")
 ImGui.Text("SYNTHETIC LORE-INFORMED DATA - not live world")
 ImGui.Text("Simulation hours: "..sim.hour)
 if ImGui.Button("Next 6 hours") then core.step(sim,1) end
 if ImGui.Button("Next synthetic day") then core.step(sim,4) end
 if ImGui.Button("Next synthetic week") then core.step(sim,28) end
 if ImGui.Button("Fresh lab") then reset() end
 if ImGui.Button("Fresh lab with six mobile HQs") then reset({"AN","SC","WR","AL","MX","VB"}) end
 if ImGui.Button("Toggle autonomous strategy AI") then sim.ai=not sim.ai end
 ImGui.Text("AI: "..tostring(sim.ai).." | Autonomous skirmishes only")
 ImGui.Text("Tactical level: "..sim.tactical_level)
 if ImGui.Button("Cycle tactical level") then core.set_tactical_level(sim,sim.tactical_level%3+1) end
 ImGui.Text("Career: "..sim.player.rank_name.." | "..(sim.player.member or "Independent").." | Personal funds "..sim.player.personal_cash)
 ImGui.Text("Field budget: "..core.field.used(sim).."/"..sim.npc_cap.." | Mobile groups: "..sim.mobile.departed.." dispatched")
 if ImGui.Button("Toggle synthetic mobile patrols") then core.set_mobile_ai(sim,not sim.mobile.enabled);message="Mobile AI "..tostring(sim.mobile.enabled) end
 ImGui.Text("Shipments: "..sim.logistics.serial.." | Delivered "..sim.logistics.delivered.." | Losses "..sim.logistics.spoiled)
 if ImGui.Button("New forced recovery fixture (Mox)") then reset();core.fixture_disperse(sim,"MX","TC");message="Synthetic recovery test; no real map changes" end
 if ImGui.Button("Snapshot in RAM") then checkpoint=core.snapshot(sim);message="RAM checkpoint captured" end
 if ImGui.Button("Restore RAM checkpoint") then if checkpoint then sim=core.restore(checkpoint);controls=Play.new(core);message="RAM checkpoint restored" else message="No checkpoint" end end
 message=Play.draw(controls,core,sim) or message
 ImGui.Text(message or "")
 if sim.front then ImGui.End();return end
 ImGui.Separator()
 local h=sim.threats
 ImGui.Text(string.format("Personal threats (LAB only) | level %d | requests %d | scrutiny %.0f",h.level,h.serial,h.attention))
 if ImGui.Button("Cycle personal threat level") then core.threats.set_level(sim,(h.level+1)%4) end
 if ImGui.Button("Simulate 5 min on hostile LAB street") then
  -- Explicit debug fixture, never infer hostility from real locations.
  sim.player.profiles.TC.rep=-50
  local c={free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,scene_verified=true,quest_protected=false,safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,in_combat=false,geo_verified=true,lab_geometry=true,node_id="TC02",implant_value=1,street_risk=.8,night=true}
  c.lab_spawn_verified=true;c.spawn_out_of_view=true;c.spawn_navmesh_verified=true;c.spawn_quest_clear=true
  for i=1,60 do
   local id,err=core.street(sim,c,5)
   if id or err then message=id or err;break end
  end
 end
 ImGui.Separator()
 local active=sim.missions.active and sim.missions.board[sim.missions.active]
 if active then
  ImGui.Text("Field assignment (LAB): "..active.kind.." / "..active.faction.." / "..(active.node or active.other or "recovery"))
  if ImGui.Button("Report synthetic objective##"..active.id) then local ok,err=core.observe_mission(sim,active.id,active.kind);message=ok and "Lab observation recorded" or tostring(err) end
  if ImGui.Button("Withdraw assignment##"..active.id) then core.withdraw_mission(sim,active.id) end
 else
  local offers={};for id,m in pairs(sim.missions.board)do if m.state=="offered" and (not sim.player.member or m.faction==sim.player.member) then offers[#offers+1]=id end end
  table.sort(offers)
  for i=1,math.min(5,#offers)do local m=sim.missions.board[offers[i]]
   ImGui.Text(m.kind.." / "..m.faction.." / "..(m.node or m.other or "recovery"))
   if ImGui.Button("Accept laboratory assignment##"..m.id) then local ok,err=core.accept_mission(sim,m.id);message=ok and "Lab assignment accepted" or tostring(err) end
  end
 end
 ImGui.Text("Construction orders: "..sim.development.serial.." | incidents: "..sim.missions.event_serial)
 ImGui.Separator()
 for _,fid in ipairs(core.registry.ids) do
  local f=sim.factions[fid];ImGui.Text(string.format("%s | %s | %d territory | %d units | $%.0f | %d returns",f.name,f.state,core.owned(sim,fid,false),f.units,f.cash,f.recoveries))
 end
 local stats=core.summary(sim);local d=stats.statuses
 ImGui.Text(string.format("Wars %d / truces %d / pacts %d / alliances %d / coalitions %d",d.war or 0,d.truce or 0,d.pact or 0,d.alliance or 0,stats.coalitions))
 ImGui.Text(string.format("Operations %d / losses %d / revivals %d",sim.serial,stats.metrics.operation_lost or 0,stats.metrics.revived or 0))
 for id,o in pairs(sim.active) do ImGui.Text(string.format("%s %s | %s -> %s | phase %d/%d, %.1f | waves %d/%d",id,o.kind,o.attacker,o.node,o.phase,o.phases,o.progress,o.waves.attack,o.waves.defense)) end
 ImGui.End()
end)
