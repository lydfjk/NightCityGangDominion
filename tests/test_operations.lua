package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local C,F,P=M.career,M.field,require("ngd_persistence")
local B=require("ngd_runtime")
local count=0
local function test(name,fn) fn();count=count+1;print("PASS "..name) end
local function context(node)
 return {identity_verified=true,checkpoint_id="ops",session_id="visit",game_seconds=0,
  free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,scene_verified=true,quest_protected=false,
  safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,
  in_combat=false,lab_spawn_verified=true,spawn_out_of_view=true,spawn_navmesh_verified=true,
  spawn_quest_clear=true,geo_verified=true,lab_geometry=true,node_id=node}
end
local function join(s,fid)
 local t=assert(C.offer_entry(s,fid))
 assert(C.accept(s,t) and C.resolve(s,t,true))
end
local function arrive(s,o)
 repeat M.step(s) until o.elapsed>0 or o.status~="active"
 assert(o.status=="active")
end
local function project(s,o,side,c)
 return assert(F.operation(s,M,o.id,side or "defense",6,c))
end
local function frame(s,o,l,tick)
 local g=M.objective(s,o.id)
 return {synthetic=true,verified=true,operation=o.id,hour=s.hour,node=o.node,wave=l.wave,
  phase=o.phase,goal=g.goal,tick=tick,kind="zone",dt=1,held=true,contested=false}
end
local function hold(s,o,l,c)
 local phase=o.phase
 for _=1,40 do
  local e=frame(s,o,l,(o.objective_tick or 0)+1)
  assert(M.observe_operation(s,l.id,e,c))
  if phase~=o.phase or o.status~="active" then return e end
 end
 error("unreachable objective")
end
local function reload(s)
 return assert(P.decode(M,assert(P.encode(M,s,"op",1)),"op"))
end

test("two field objectives, simultaneous projections, exit, return, stabilization and one payout",function()
 local d=require("test_directory")
 local root=d.create()
 local c=context("ML02")
 local b=B.new(M,{mode="synthetic",read=function()return c end},root)
 local s=assert(b:attach("new",{ai=false}))
 join(s,"VA")
 local o=assert(M.player_escalate(s,"VA",c.node_id,{confirm=true}))
 assert(o.phases==2 and not M.player_escalate(s,"VA",c.node_id,{confirm=true}))
 arrive(s,o)
 local a,dv=project(s,o,"attack",c),project(s,o,"defense",c)
 local e=frame(s,o,a,1)
 for k,v in pairs({operation="other",node="U1",hour=s.hour-6,phase=2,goal="control",kind="victory",dt=1.1,wave=0,verified=false,tick=0}) do
  local prev=e[k];e[k]=v
  assert(not b:operation_frame(a.id,e) and not o.objective_tick)
  e[k]=prev
 end
 assert(b:operation_frame(a.id,e))
 e.wave=dv.wave
 assert(not b:operation_frame(dv.id,e))
 e.kind="task";e.task="secure_access";e.completed=true;e.tick=2
 assert(b:operation_frame(dv.id,e));e.tick=3
 assert(not b:operation_frame(dv.id,e))
 local saved=o.progress
 assert(b:checkpoint());b:detach()
 s=assert(b:attach("load"));o=s.active[o.id]
 assert(o.progress==saved and F.used(s)==0 and not b:operation_frame(a.id,e))
 M.step(s);assert(o.progress==saved)
 M.step(s)
 if o.phase==1 then hold(s,o,project(s,o,"defense",c),c) end
 assert(o.phase==2 and not o.task_done and F.used(s)==0)
 M.step(s)
 local l=project(s,o,"defense",c)
 local before=s.nodes[o.node].income_total
 local final=hold(s,o,l,c)
 local n=s.nodes[o.node]
 assert(not b:operation_frame(l.id,final) and o.status=="won" and F.used(s)==0)
 assert(n.stable_owner=="ML" and n.holder=="VA" and n.state=="stabilizing")
 M.step(s,8)
 assert(n.stable_owner=="VA" and not n.holder and n.income_total==before)
 M.step(s)
 assert(n.income_total>before and s.metrics.capture==1 and s.player.personal_cash==60)
 b:detach();d.remove(root,"ops")
end)

test("withdrawn authority cannot be recycled by rejoining or by saving",function()
 local s=M.new({ai=false})
 join(s,"TC")
 local c=context("VA02")
 local o=assert(M.player_escalate(s,"TC",c.node_id,{confirm=true}))
 arrive(s,o)
 local l=project(s,o,"attack",c)
 local e=frame(s,o,l,1)
 local invalid=M.snapshot(s)
 invalid.active[o.id].authorization.node="VA03"
 assert(not P.decode(M,P.pack_data(invalid,"broken",1),"broken"))
 assert(C.leave(s));join(s,"TC")
 assert(not M.observe_operation(s,l.id,e,c))
 s=reload(s);M.step(s)
 assert(s.completed[o.id].status=="cancelled" and F.used(s)==0 and M.committed(s,"TC")==0)
 assert(s.player.personal_cash==0 and not s.metrics.capture)
end)

test("solo, commander and delegation rights, withdrawal and one attempt",function()
 local s=M.new({ai=false})
 join(s,"VA")
 local c=context("BG01")
 for _,mode in ipairs({"squad","delegate","unknown"}) do
  assert(not M.player_escalate(s,"VA",c.node_id,{confirm=true,mode=mode}))
 end
 local opt={confirm=true,mode="solo",one_attempt=true}
 local o=assert(M.player_escalate(s,"VA",c.node_id,opt))
 assert(o.attack_alloc==0 and M.committed(s,"VA")==0)
 arrive(s,o)
 local l=project(s,o,"defense",c)
 local e=frame(s,o,l,1);e.kind="withdraw";e.side="attack"
 assert(not M.observe_operation(s,l.id,e,c))
 e.confirmed=true
 assert(M.observe_operation(s,l.id,e,c).status=="lost")
 assert(not M.cancel_operation(s,o.id,true) and not M.observe_operation(s,l.id,e,c))
 s=reload(s);M.step(s,12)
 assert(F.used(s)==0 and not M.player_escalate(s,"VA",c.node_id,opt))
 opt.one_attempt=false
 local nextop=assert(M.player_escalate(s,"VA",c.node_id,opt))
 assert(M.cancel_operation(s,nextop.id,true) and not M.cancel_operation(s,nextop.id,true))
 assert(not s.metrics.capture and s.metrics.operation_lost==1 and s.metrics.operation_cancelled==1)
end)

test("v7 active operation migrates without reallocating or recreating the war",function()
 local f=assert(io.open("tests/fixtures/v07_checkpoint.dat","rb"))
 local s,m=P.decode(M,f:read("*a"),"legacy_v7");f:close()
 assert(s and m.migrated and m.from_version==7)
 local o=M.conflict(s,"BG01")
 assert(o and M.objective(s,o.id).goal=="entry" and o.elapsed==1 and s.serial==1)
 assert(M.committed(s,"TC")==o.attack_alloc and o.waves.defense==1)
 M.step(s,20)
 assert(s.completed[o.id].status=="lost" and not s.metrics.capture)
end)
test("same remote headquarters, supported and isolated, with paid escalating waves",function()
 local function assault(weak)
  local s=M.new({ai=false,npc_cap=4})
  if weak then M.fixture_weaken(s,"BG","TC") end
  join(s,"VA")
  local c=context("BG01")
  local o=assert(M.player_escalate(s,"VA",c.node_id,{confirm=true,allow_extinction=weak}))
  assert(o.route.distance>1 and o.phases==4)
  arrive(s,o)
  local resistance,seconds,units=0,0,0
  local last=0
  for phase=1,4 do
   assert(o.phase==phase and o.status=="active")
   local goal=M.objective(s,o.id)
   local l=project(s,o,"defense",c)
   local w=o.last.defense
   assert(w.id==l.wave_id and w.cash>0 and w.supply>0 and w.state=="projected")
   if phase==4 and not weak then assert(l.tactical.roster[1].role=="command_guard") end
   resistance=resistance+o.last.defense_power;seconds=seconds+goal.seconds;units=units+w.units
   if not weak then assert(o.last.defense_power>last) end
   last=o.last.defense_power
   hold(s,o,l,c)
   assert(w.state=="released" and F.used(s)==0)
   if phase<4 then M.step(s) end
  end
  local cash,supply=0,0
  for _,w in ipairs(o.reinforcements.history) do
   assert(w.state=="released")
   cash=cash+w.cash;supply=supply+w.supply
  end
  assert(o.status=="won" and s.metrics.capture==1 and s.metrics.bastion_lost==1)
  assert(o.reinforcements.cash==cash and o.reinforcements.supply==supply)
  if weak then assert(s.factions.BG.state=="dispersed")
  else assert(s.factions.BG.state=="active" and s.factions.BG.crisis) end
  return resistance,seconds,units
 end
 local early,es,eu=assault(false)
 local late,ls,lu=assault(true)
 assert(early>late and es>ls and eu>lu)
 print(string.format("BASTION seconds=%d/%d defenders=%d/%d resistance=%.2f/%.2f",es,ls,eu,lu,early,late))
 local s=M.new()
 local before=M.threat(s,"BG01",1)
 for i=2,6 do s.nodes["BG0"..i].owner="TC" end
 assert(M.threat(s,"BG01",1)>before)
end)

test("no money means no wave, solo has no friendly reinforcements, supplied retry survives reload",function()
 local s=M.new({ai=false})
 join(s,"VA")
 local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true,mode="solo"}))
 arrive(s,o)
 assert(o.waves.attack==0 and o.waves.defense==1)
 local c=context(o.node)
 local l=project(s,o,"defense",c)
 assert(M.observe_operation(s,l.id,frame(s,o,l,1),c))
 s=reload(s);o=s.active[o.id]
 assert(F.release(s,l.id) and o.last.defense.state=="released")
 s.factions.BG.supply=0
 for _,n in pairs(s.nodes) do if n.owner=="BG" then n.state="stabilizing";n.holder="BG";n.stable_at=s.hour+60 end end
 M.step(s)
 assert(o.waves.defense==1 and not F.operation(s,M,o.id,"defense",4,c))
 s.factions.BG.supply=50
 M.step(s)
 assert(o.waves.defense==2 and o.waves.attack==0 and project(s,o,"defense",c))
 assert(M.cancel_operation(s,o.id,true))
 assert(F.used(s)==0 and M.validate(s))
end)
test("mobile command raid requires specific consent, disbands without capture and reforms on a vacant site",function()
 local s=M.new({ai=false,mobile_hq={"SC"}})
 local h=s.networks.SC
 join(s,"VA")
 local c=context(h.anchor)
 assert(not M.player_escalate(s,"VA",c.node_id,{confirm=true,allow_extinction=true}))
 assert(not M.player_escalate(s,"VA",c.node_id,{confirm=true,camp="SC"}))
 local o=assert(M.player_escalate(s,"VA",c.node_id,{confirm=true,camp="SC",allow_extinction=true}))
 assert(o.phases==4 and o.defender=="SC")
 arrive(s,o)
 for phase=1,4 do
  local l=project(s,o,"defense",c)
  hold(s,o,l,c)
  if phase<4 then M.step(s) end
 end
 assert(o.status=="won" and not h.anchor and not s.nodes[o.node].owner)
 assert(not s.metrics.capture and s.metrics.dispersed==1)
 s=reload(s);M.step(s,100)
 assert(s.networks.SC.anchor and s.metrics.mobile_revived==1 and M.owned(s,"SC")==0)
 assert(s.factions.SC.state=="active" and not s.metrics.capture)
end)
test("solo empty zone needs no phantom NPC, counterattack blocks stable income",function()
 local s=M.new({ai=false});join(s,"VA")
 local c=context("U1")
 local o=assert(M.player_escalate(s,"VA","U1",{mode="solo",confirm=true}))
 arrive(s,o)
 local site={id="site:"..o.id,wave=0}
 hold(s,o,site,c);M.step(s);hold(s,o,site,c)
 assert(o.status=="won" and o.waves.attack==0 and o.waves.defense==0 and F.used(s)==0)
 local n=s.nodes.U1
 s.relations[M.registry.key("VA","TC")].tension=80
 local counter=assert(M.begin(s,"TC","U1"))
 assert(counter.counterattack)
 M.step(s,8)
 assert(n.state=="stabilizing" and not n.income_total and n.holder=="VA" and not n.stable_owner)
 M.step(s,10)
 assert(n.state=="stable" and n.stable_owner=="VA" and n.income_total>0 and s.metrics.capture==1)
end)

test("180 days: field career, funded command, camp loss and revival, diplomacy, changing map and saves",function()
 local s=M.new({ai=false,mobile_hq={"SC","AL"},mobile_ai=true,seed=7441,npc_cap=10})
 local saves=0
 local function save()
  saves=saves+1
  s=reload(s)
  assert(M.validate(s) and F.used(s)<=s.npc_cap)
 end
 local function assignment(kind)
  local id=assert(M.interactions.request(s,M,"VA",kind))
  assert(C.accept(s,id))
  for i=1,4 do
   if i==4 then M.step(s) end
   local g=assert(C.objective(s,id))
   local e={task=id,tick=g.tick,hour=s.hour,synthetic=true,verified=true,stage=g.stage,faction="VA",
    objective=g.objective,proof=g.proof,secured=true,contested=false,success=true,confirm=true}
   assert(M.observe_assignment(s,e,context(g.node)))
  end
  assert(s.player.tasks[id].state=="success")
 end
 assignment("entry")
 for i=1,6 do assignment("diplomacy") end
 assignment("trust")
 assert(M.player_diplomacy(s,"AL","alliance",nil,true))
 local c=context("SC01")
 assert(not M.player_escalate(s,"VA",c.node_id,{mode="squad",units=99,confirm=true,camp="SC",allow_extinction=true}))
 local o=assert(M.player_escalate(s,"VA",c.node_id,{mode="squad",units=5,confirm=true,camp="SC",allow_extinction=true}))
 assert(o.attack_alloc==5 and M.committed(s,"VA")==5)
 arrive(s,o)
 assert(M.player_command(s,o.id,"assist"))
 local route=assert(M.mobile.dispatch(s,M,"AL","VA02","escort",2))
 local l=project(s,o,"defense",c)
 local e=frame(s,o,l,1)
 assert(M.observe_operation(s,l.id,e,c))
 save();o=s.active[o.id]
 assert(not M.observe_operation(s,l.id,e,c) and s.mobile.groups[route])
 for phase=1,4 do
  if phase>1 then M.step(s);l=project(s,o,"defense",c) end
  assert(o.phase==phase)
  hold(s,o,l,c)
  if phase==2 then save();o=s.active[o.id] end
 end
 assert(s.metrics.dispersed==1 and not s.metrics.capture and not s.networks.SC.anchor)
 local cash=s.player.personal_cash
 M.step(s,12)
 local delegated=assert(M.player_escalate(s,"VA","U1",{mode="delegate",confirm=true}))
 arrive(s,delegated);save()
 s.ai=true
 local H=M.threats
 local street=context("U2");street.street_risk=1;street.implant_value=1
 local encounters=0
 for day=1,180 do
  M.step(s,4)
  for _=1,12 do
   local intent=H.tick(s,street,5)
   if intent and not intent.cleanup then
    assert(H.ack(s,intent.id,true))
    encounters=encounters+1
    if encounters==1 then save() end
    assert(H.resolve(s,intent.id,"escaped") and not H.resolve(s,intent.id,"escaped"))
   end
  end
  if day%30==0 then save() end
  assert(s.metrics.dispersed==1 and (s.metrics.capture or 0)<=1)
 end
 assert(s.completed[delegated.id].status=="won" and s.nodes.U1.stable_owner=="VA")
 assert(s.metrics.mobile_revived==1 and not s.metrics.revived and M.owned(s,"SC")==0)
 assert(s.networks.AL.deliveries>0 and not s.mobile.groups[route] and s.metrics.capture==1 and encounters>0)
 assert(s.player.personal_cash==cash+60 and s.player.rank==6 and M.relation(s,"VA","AL").status=="alliance")
 assert(F.used(s)==0 and s.metrics.skirmish_resolved>0)
 print(string.format("INTERACTIVE days=180 saves=%d incidents=%d launches=%d captures=%d dispersed=%d mobile_revived=%d",
  saves,encounters,s.mobile.departed,s.metrics.capture,s.metrics.dispersed,s.metrics.mobile_revived))
end)
test("arrival stream exceeds the initial roster without exceeding one active slot",function()
 local s=M.new({ai=false,npc_cap=1})
 join(s,"VA")
 local c=context("BG01")
 local o=assert(M.player_escalate(s,"VA",c.node_id,{confirm=true,mode="solo"}))
 arrive(s,o)
 local initial=o.defense_alloc
 for i=1,40 do
  local l=project(s,o,"defense",c)
  assert(l.units==1 and F.used(s)==1 and not F.operation(s,M,o.id,"defense",1,c))
  local e=frame(s,o,l,i)
  e.dt=i==1 and 1 or .1
  assert(M.observe_operation(s,l.id,e,c))
  if i==20 then
   local bad=M.snapshot(s);bad.active[o.id].reinforcements.cash=0
   assert(not P.decode(M,P.pack_data(bad,"tampered",1),"tampered"))
   s=reload(s);o=s.active[o.id]
   assert(not M.observe_operation(s,l.id,e,c))
  end
  assert(F.release(s,l.id) and F.used(s)==0 and not F.operation(s,M,o.id,"defense",1,c))
  M.step(s)
 end
 assert(o.waves.defense>initial and o.defense_alloc==initial and o.status=="active")
 s.nodes[o.node].protected=true
 M.step(s)
 assert(o.status=="cancelled" and F.used(s)==0 and not s.metrics.capture)
end)

test("runtime preserves owned combat, releases on exit and rejects a different session",function()
 local dir=require("test_directory");local root=dir.create()
 local c=context("VA01")
 local b=B.new(M,{mode="synthetic",read=function()return c end},root)
 local s=assert(b:attach("new",{ai=false}))
 local task=assert(M.interactions.request(s,M,"VA","entry"))
 assert(C.accept(s,task))
 local g=C.objective(s,task)
 local event={task=task,tick=1,hour=0,synthetic=true,verified=true,stage=1,faction="VA",objective=g.objective,success=true}
 c.dialogue=true;assert(not b:assignment_frame(event));c.dialogue=false
 assert(b:assignment_frame(event) and not b:assignment_frame(event))
 assert(C.cancel(s,task));join(s,"VA")
 c.node_id="TC02"
 local o=assert(M.player_escalate(s,"VA",c.node_id,{confirm=true}))
 arrive(s,o)
 local l=project(s,o,"defense",c)
 c.in_combat=true;c.owned_field_lease_id=l.id
 assert(b:tick(1).owned_combat and F.used(s)>0)
 assert(b:operation_frame(l.id,frame(s,o,l,1)))
 c.in_combat=false;c.node_id="U2"
 assert(b:tick(1).baseline and F.used(s)==0)
 c.session_id="wrong"
 assert(not b:assignment_frame(event) and b.invalid and not b:checkpoint())
 b:detach();dir.remove(root,"ops")
end)
local function casualty(s,o,l,unit,tick)
 return {synthetic=true,verified=true,confirmed_dead=true,operation=o.id,node=o.node,hour=s.hour,phase=o.phase,
  faction=l.faction,side=l.side,deployment=l.deployment,unit=unit or l.tactical.roster[1].id,tick=tick or 1}
end
test("permanent garrison casualties survive reload, reject duplicates and return only survivors",function()
 local s=M.new({ai=false,npc_cap=5});join(s,"VA")
 local c=context("ML01")
 local n=s.nodes.ML01
 assert(M.territory.adjust(s,"ML","ML01",3,M.committed(s,"ML")) or n.garrison==3)
 local o=assert(M.player_escalate(s,"VA","ML01",{confirm=true}));arrive(s,o)
 local l=assert(F.detachment(s,M,o.id,"defense",4,c))
 local e=casualty(s,o,l)
 local units,alloc=s.factions.ML.units,o.defense_alloc
 assert(o.defense_reserved==3 and not F.detachment(s,M,o.id,"defense",1,c))
 for k,v in pairs({confirmed_dead=false,verified=false,tick=0,node="ML03",operation="op123",side="attack",unit="u01",deployment=0,phase=4,hour=-6,faction="VA"}) do
  local prev=e[k];e[k]=v;assert(not M.observe_casualty(s,l.id,e,c));e[k]=prev
 end
 assert(not M.observe_casualty(s,l.id,e,context("ML02")))
 local record=assert(M.observe_casualty(s,l.id,e,c))
 assert(record.origin=="garrison" and record.id==e.unit and F.used(s)==4)
 assert(o.defense_reserved==2 and o.defense_alloc==alloc-1 and s.factions.ML.units==units-1)
 s=reload(s);o=s.active[o.id];l=s.field.leases[l.id]
 e.tick=2;assert(not M.observe_casualty(s,l.id,e,c))
 local obs={tick=3,synthetic=true,scene_verified=true,protected=false,target_visible=false,units={}}
 for _,r in ipairs(l.tactical.roster) do
  obs.units[r.id]={alive=true,hp=1,ammo=1,lane="A",in_cover=false,suppressed=false,can_move=true,can_cover=true,
   can_engage=false,can_reload=true,can_support=true,can_interfere=false,can_retreat=true}
 end
 assert(not F.plan(s,l.id,obs))
 obs.units[e.unit].alive=false;obs.units[e.unit].hp=0
 assert(#assert(F.plan(s,l.id,obs)).actions==3)
 assert(F.release(s,l.id))
 local nextLease=assert(F.detachment(s,M,o.id,"defense",5,c))
 assert(nextLease.deployment~=e.deployment and nextLease.tactical.roster[1].id~=e.unit)
 e.unit=nextLease.tactical.roster[1].id
 assert(not M.observe_casualty(s,nextLease.id,e,c))
 local damaged=M.snapshot(s)
 damaged.active[o.id].defense_reserved=3;assert(not pcall(M.restore,damaged))
 assert(M.cancel_operation(s,o.id,true) and F.used(s)==0 and s.nodes.ML01.garrison==2)
 s=reload(s)
 -- The named watch is now reserved outside the standby list.
 local watch=assert(s.nodes.ML01.watch)
 assert(watch.id~=record.id and #s.personnel.ML.standby+1==alloc-1 and s.personnel.ML.lost[record.id]==o.id)
 for _,u in ipairs(s.personnel.ML.standby) do assert(u.id~=watch.id and u.id~=record.id) end
 assert(s.factions.ML.units==units-1 and M.committed(s,"ML")==0)
end)
test("observed wave loss has a unique ID and never consumes permanent personnel",function()
 local s=M.new({ai=false,npc_cap=4});join(s,"VA")
 local c=context("ML01");local o=assert(M.player_escalate(s,"VA","ML01",{confirm=true}));arrive(s,o)
 local l=project(s,o,"defense",c);local e=casualty(s,o,l)
 local units,alloc=s.factions.ML.units,o.defense_alloc
 local rec=assert(M.observe_casualty(s,l.id,e,c))
 assert(rec.origin=="temporary" and rec.id==l.wave_id..":u01" and o.defense_alloc==alloc and s.factions.ML.units==units)
 local group=assert(F.detachment(s,M,o.id,"attack",4,c))
 assert(F.used(s)==4 and not M.observe_casualty(s,group.id,e,c))
 s=reload(s);o=s.active[o.id]
 assert(not M.observe_casualty(s,l.id,e,c));F.clear(s)
 M.step(s);local other=project(s,o,"defense",c)
 e.hour=s.hour;assert(not M.observe_casualty(s,other.id,e,c))
 e.deployment=other.deployment
 assert(M.observe_casualty(s,other.id,e,c).id~=rec.id and not next(s.personnel.ML.lost))
 assert(M.cancel_operation(s,o.id,true) and M.validate(s))
end)
test("owned combat report stops concurrent abstract attrition and rejects changed session",function()
 local dir=require("test_directory");local root=dir.create()
 local c=context("BG01")
 local b=B.new(M,{mode="synthetic",read=function()return c end},root)
 local s=assert(b:attach("new",{ai=false}));join(s,"VA")
 local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true}));arrive(s,o)
 M.step(s,2);assert(o.elapsed==3)
 local l=assert(F.detachment(s,M,o.id,"attack",3,c))
 local e=casualty(s,o,l);local count=o.attack_alloc
 c.in_combat=true;c.owned_field_lease_id=l.id
 assert(b:tick(1).owned_combat and b:casualty_frame(l.id,e))
 c.in_combat=false;F.release(s,l.id);M.step(s)
 assert(o.attack_alloc==count-1)
 l=assert(F.detachment(s,M,o.id,"attack",3,c))
 c.session_id="replaced";assert(not b:casualty_frame(l.id,casualty(s,o,l)) and F.used(s)==0)
 b:detach();dir.remove(root,"ops")
end)
test("schema 8 mid-battle migration gives real allocations identities once",function()
 local f=assert(io.open("tests/fixtures/v08_checkpoint.dat","rb"));local data=f:read("*a");f:close()
 local s,m=P.decode(M,data,"legacy_v8");assert(s,m)
 local id,o=next(s.active)
 assert(m.migrated and m.from_version==8 and #o.people.attack==o.attack_alloc and not next(o.casualties))
 local first=o.people.attack[1].id
 s=reload(s);o=s.active[id]
 assert(o.people.attack[1].id==first and s.personnel.VA.serial==o.attack_alloc)
 M.step(s,3)
 assert(next(o.casualties) and s.personnel.VA.lost[first]==id)
end)
test("two confirmed deaths in one frame, no replay or immunity for unprojected troops",function()
 local s=M.new({ai=false});join(s,"VA")
 local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true}));arrive(s,o)
 local c=context(o.node)
 local l=assert(F.detachment(s,M,o.id,"attack",3,c))
 local n=s.factions.VA.units
 for i=1,2 do
  local e=casualty(s,o,l,l.tactical.roster[i].id,12)
  assert(M.observe_casualty(s,l.id,e,c) and not M.observe_casualty(s,l.id,e,c))
 end
 assert(not M.observe_casualty(s,l.id,casualty(s,o,l,l.tactical.roster[3].id,11),c))
 M.step(s,3)
 assert(not o.people.attack[3].dead and o.people.attack[4].dead)
 local recruits=0
 for _,e in ipairs(s.events) do if e.hour>o.arrives and e.kind=="recruit" and e.faction=="VA" then recruits=recruits+e.units end end
 assert(s.personnel.VA.lost[o.people.attack[4].id]==o.id and s.factions.VA.units==n-3+recruits)
 assert(s.metrics.personnel_casualty>=3 and M.validate(reload(s)))
end)
test("survivors carry service into later battles and a cancellation never grants a veteran tour",function()
 local s=M.new({ai=false});join(s,"VA")
 local function attack()
  local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true}));arrive(s,o)
  return o
 end
 local o=attack()
 local known={}
 for _,u in ipairs(o.people.attack) do known[u.id]=true end
 assert(M.cancel_operation(s,o.id,true));assert(s.personnel.VA.standby[1].tours==0)
 for i=1,2 do
  M.step(s,12);o=attack()
  local l=project(s,o,"defense",context(o.node))
  local e=frame(s,o,l,1);e.kind="withdraw";e.confirmed=true;e.side="attack"
  assert(M.observe_operation(s,l.id,e,context(o.node)))
  assert(o.status=="lost");s=reload(s)
 end
 M.step(s,12);o=attack()
 local veteran=false
 for _,u in ipairs(o.people.attack) do
  if known[u.id] and u.tours==2 and u.role=="veteran" then veteran=true end
 end
 assert(veteran and M.validate(s))
end)
test("B2 observed formation to combat, correct identities on permanent and paid losses across save",function()
 local dir=require("test_directory");local root=dir.create()
 local c=context("ML01")
 local b=B.new(M,{mode="synthetic",read=function()return c end},root)
 local s=assert(b:attach("new",{ai=false,npc_cap=4}));join(s,"VA")
 local o=assert(M.player_escalate(s,"VA","ML01",{confirm=true}));arrive(s,o)
 local units=s.factions.ML.units
 local permanent=assert(F.detachment(s,M,o.id,"defense",2,c))
 local wave=assert(F.operation(s,M,o.id,"defense",2,c))
 local function exercise(l,names)
  assert(not b:bind_detail(l.id,{"a","a"}))
  local id=assert(b:bind_detail(l.id,names))
  assert(not b:bind_detail(l.id,names))
  if l==permanent then assert(not b:bind_detail(wave.id,names)) end
  local f={id=id,synthetic=true,kind="observe",actors={},combat=false,tick=0,dt=.25}
  for i,u in ipairs(l.tactical.roster) do
   f.actors[names[i]]={record=M.records.get(l.faction,u.role).id,owned=true,attached=true,
    hostile=false,dead=false,dead_flag=false,incapacitated=false,pos={x=i*3,y=2,z=0}}
  end
  local function observe()
   f.tick=f.tick+1;return b:detail_frame(l.id,f)
  end
  assert(observe()=="ready" and not b:detail_frame(l.id,f))
  for i=1,2 do
   local goal={x=i*3,y=6,z=0}
   local cmd={id=id,synthetic=true,kind="move",tick=f.tick,index=i,goal=goal,accepted=true,combat=false}
   assert(b:detail_frame(l.id,cmd) and not b:detail_frame(l.id,cmd))
   f.actors[names[i]].pos=goal
   assert(observe()=="moving" and observe()==(i==2 and "formed" or "ready"))
  end
  assert(b:detail_frame(l.id,{id=id,synthetic=true,tick=f.tick,confirmed=true,kind="arm",combat=false}))
  f.combat=true;c.in_combat=true;c.owned_field_lease_id=l.id
  for _,a in pairs(f.actors) do a.hostile=true;a.fighting=true end
  assert(observe()=="contact")
  for _,a in pairs(f.actors) do a.dead=true;a.dead_flag=true end
  assert(observe()=="contact")
  local state,entries=observe()
  assert(state=="stopped" and #entries==2 and not b:detail_frame(l.id,f))
  for i,e in ipairs(entries) do
   local uid=l.tactical.roster[i].id
   assert(e.id==(l.wave_id and l.wave_id..":"..uid or uid) and e.wave==l.wave_id)
  end
  c.in_combat=false;c.owned_field_lease_id=nil
  assert(F.release(s,l.id) and not b:detail_frame(l.id,f))
 end
 exercise(permanent,{"a","b"});assert(s.factions.ML.units==units-2)
 exercise(wave,{"c","d"});assert(s.factions.ML.units==units-2)
 local saved=reload(s)
 assert(saved.factions.ML.units==units-2 and saved.metrics.wave_casualty==2 and saved.metrics.personnel_casualty==2)
 b:detach();dir.remove(root,"ops")
end)
print("TOTAL OPERATIONS "..count.." PASS")
