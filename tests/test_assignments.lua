package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local C,J,H,P=M.career,M.interactions,M.threats,require("ngd_persistence")
local function context(node)
 return {identity_verified=true,checkpoint_id="paths",session_id="lab",game_seconds=0,
  free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,scene_verified=true,quest_protected=false,
  safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,
  in_combat=false,geo_verified=true,lab_geometry=true,node_id=node,implant_value=1}
end
local function evidence(s,id)
 local g=assert(C.objective(s,id))
 return {task=id,tick=g.tick,hour=s.hour,synthetic=true,verified=true,stage=g.stage,faction=g.faction,
  objective=g.objective,proof=g.proof,secured=true,contested=false,success=true,confirm=true},context(g.node)
end
local function reload(s) return assert(P.decode(M,assert(P.encode(M,s,"paths",1)),"paths")) end
local seen={}
local function complete(s,fid,kind)
 local id=assert(J.request(s,M,fid,kind))
 for i=1,30 do
  if s.factions[fid].cash>=(C.field_pay(kind) or 0) then break end
  assert(not C.accept(s,id))
  M.step(s)
 end
 local accepted,reason=C.accept(s,id)
 assert(accepted,fid.." "..kind.." "..tostring(reason).." funds="..s.factions[fid].cash)
 assert(not C.resolve(s,id,true))
 local event,c=evidence(s,id)
 if kind=="entry" then assert(not seen[event.objective]);seen[event.objective]=true end
 c.safe_zone=true
 assert(not M.observe_assignment(s,event,c));c.safe_zone=false
 assert(M.observe_assignment(s,event,c) and not M.observe_assignment(s,event,c))
 event,c=evidence(s,id);event.contested=true
 assert(not M.observe_assignment(s,event,c));event.contested=false
 assert(M.observe_assignment(s,event,c))
 if kind=="entry" then s=reload(s) end
 assert(not M.observe_assignment(s,event,c))
 event.tick=event.tick+1
 assert(not M.observe_assignment(s,event,c))
 assert(M.observe_assignment(s,evidence(s,id)))
 assert(not M.observe_assignment(s,evidence(s,id)))
 M.step(s,2)
 event,c=evidence(s,id)
 assert(M.observe_assignment(s,event,c).state=="success")
 assert(not M.observe_assignment(s,event,c) and not C.resolve(s,id,true))
 return s
end
for i,fid in ipairs(M.registry.ids) do
 local s=complete(M.new({ai=false}),fid,"entry")
 local ranks={[1]=true}
 assert(s.player.rank==1 and s.player.member==fid and not C.offer_entry(s,"VA"))
 for _,kind in ipairs({"service","logistics","defense","diplomacy","service","command","defense"}) do
  s=complete(s,fid,kind)
  ranks[s.player.rank]=true
 end
 assert(s.player.rank==5)
 s=complete(s,fid,i%2==0 and "trust" or "challenge")
 assert(C.authority(s,6,fid) and s.player.personal_cash==205)
 for rank=1,5 do assert(ranks[rank]) end
 assert(M.player_diplomacy(s,fid=="TC" and "VA" or "TC","pact",nil,true))
 assert(M.validate(s))
end
print("PASS all 11 entries, repeatable duties, six ranks and both leadership paths")

local s=M.new({ai=false})
local id=assert(J.request(s,M,"MX","entry"))
assert(C.decline(s,id) and not C.accept(s,id) and s.player.profiles.MX.rep==0)
id=J.request(s,M,"MX","entry");assert(C.accept(s,id))
local e,c=evidence(s,id);e.success=false
assert(M.observe_assignment(s,e,c).state=="failed" and s.player.profiles.MX.rep==-3)
assert(not M.observe_assignment(s,e,c) and not s.player.member)
local t=C.offer_entry(s,"VA");assert(C.accept(s,t) and C.resolve(s,t,true))
local cash=s.factions.VA.cash
id=J.request(s,M,"VA","defense");assert(C.accept(s,id) and s.factions.VA.cash==cash-30)
assert(C.cancel(s,id) and not C.cancel(s,id) and s.factions.VA.cash==cash)
assert(s.player.profiles.VA.rep==4)
id=J.request(s,M,"VA","service");assert(C.accept(s,id))
M.step(s,12)
assert(s.player.tasks[id].state=="failed" and not s.player.active_task and s.player.personal_cash==0)
print("PASS decline, failure, refund, deadline and one-time reputation")

local h=M.new({ai=false,seed=124})
c=context("U1")
for _=1,10000 do
 local a=H.tick(h,c,5)
 if a and a.kind=="scavenger_hunt" then
  assert(H.ack(h,a.id,true))
  local response={synthetic=true,verified=true,visible=true,departing=false,response="fight"}
  assert(H.observe(h,a.id,c,response).stage=="combat")
  h=reload(h)
  assert(H.observe(h,a.id,c,response).stage=="combat")
  assert(H.resolve(h,a.id,"escaped") and not H.resolve(h,a.id,"escaped"))
  break
 elseif a then H.ack(h,a.id,false) end
end
assert(h.player.profiles.SC.rep==-3 and not h.metrics.capture and not h.metrics.diplomacy)
print("PASS voluntary escalation changes reputation only once across reload")
local Play=require("ngd_lab_play")
s=M.new({ai=false})
local ui=Play.new(M)
local function click(label)
 local hit=false
 ImGui={Separator=function()end,Text=function()end,Button=function(text)
  if text==label then hit=true;return true end
  return false
 end}
 Play.draw(ui,M,s)
 ImGui=nil
 assert(hit,"unavailable lab action "..label)
end
click("Request entry");click("Accept contact task")
for i=1,4 do
 if i==4 then M.step(s) end
 local g=C.objective(s,s.player.active_task)
 click("Simulate "..(g.proof or g.objective))
end
assert(s.player.rank==1 and s.player.member=="6S")
for i,node in ipairs(ui.nodes) do if node=="U1" then ui.node=i end end
click("Review operation");click("Confirm 6S -> U1 | vacant | participate")
local o=M.conflict(s,"U1")
repeat M.step(s) until o.elapsed>0
click("Deploy attack detachment")
local soldier=o.people.attack[1]
local before=s.factions["6S"].units
click("Simulate loss "..soldier.id.." / "..soldier.role)
assert(soldier.dead and s.factions["6S"].units==before-1)
click("Recall attack")
click("Project current wave");click("Simulate secure_access")
assert(o.task_done);click("Exit field and continue in strategy")
M.step(s,20)
assert(o.status=="won" and M.field.used(s)==0)
print("PASS mock overlay contact, review, projection, task and handoff")
print("TOTAL ASSIGNMENTS 4 PASS")
