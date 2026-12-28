-- Gameplay invariants. No live observations or engine access in these tests.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;engine/street/?.lua;engine/pilot/?.lua;"..package.path
local M=require("core")
local D=require("ngd_district")
local C,F=M.career,M.field
local function fresh()
 local s=M.watson()
 assert(not s.lab_only and s.scenario=="watson-1" and not s.player.member)
 assert(not M.begin(s,"TC","VA02"))
 assert(not M.player_escalate(s,"TC","ML02",{confirm=true}))
 return s
end

do
 local s=fresh()
 local id=assert(C.offer_entry(s,"TC"))
 assert(not C.accept(s,id) and not C.resolve(s,id,true))
 assert(not s.player.member)
 local mobile=assert(M.mobile.dispatch(s,M,"ML","ML02","patrol",2,true))
 assert(s.mobile.groups[mobile].synthetic==false)
 M.step(s,s.mobile.groups[mobile].eta/6)
 assert(s.mobile.groups[mobile].state=="on_site")
 M.validate(s)
end

for _,side in ipairs({"attack","defense"}) do
 for _,dead in ipairs({false,true}) do
  local s=fresh()
  local o=assert(M.begin(s,"TC","ML02"))
  assert(o.kind=="skirmish" and o.attack_alloc==1 and o.defense_alloc==1)
  s.district.engaged=o.id;s.district.serial=1
  M.step(s,o.arrives/6)
  local fid=side=="attack" and "TC" or "ML"
  local units=s.factions[fid].units
  local u=o.people[side][1]
  local e={id=o.id,side=side,phase=o.phase,serial=1,unit=u.id,tick=10,contact=true,dead=dead,incapacitated=not dead}
  for k,wrong in pairs({id="op000444",side="outsider",serial=0,unit="other",synthetic=true,phase=99,contact=false}) do
   local old=e[k];e[k]=wrong
   assert(not M.district_report(s,e));e[k]=old
  end
  assert(not M.district_control(s,o.id,o.phase,.25))
  assert(M.district_report(s,e) and not M.district_report(s,e))
  assert(s.factions[fid].units==units-(dead and 1 or 0))
  M.validate(s)
  local result=assert(M.district_control(s,o.id,o.phase,.25))
  assert(result==(side=="attack" and "lost" or "won"))
  assert(not M.district_control(s,o.id,o.phase,.25) and not M.district_report(s,e))
  assert(s.metrics.skirmish_resolved==1 and s.completed[o.id] and not s.district.engaged)
  local r=M.relation(s,"TC","ML")
  assert(s.nodes.ML02.owner=="ML" and r.status=="peace" and r.tension>=26)
  M.validate(s)
 end
end
do
 local c={zone=1,position={x=-2085,y=2900,z=7.2},player={NGDArea=function()return "Northside" end}}
 assert(D.inside(c))
 c.position.z=37;assert(not D.inside(c));c.position.z=7.2
 c.player.NGDArea=function()return "Downtown"end
 assert(not D.inside(c))
end
print("PASS Northside / attribution, slot boundaries, diplomacy and death vs incapacitation")
do
 local s=fresh()
 local id=assert(C.assignment(s,"TC","entry"))
 local p=s.player;local t=p.tasks[id]
 assert(C.accept(s,id) and not C.resolve(s,id,true))
 local function observe(extra)
  local e={task=id,cursor=t.cursor,area=t.parcel,hour=s.hour,clear=true,affiliation=t.affiliation,owner="ML"}
  for k,v in pairs(extra) do e[k]=v end
  return C.observe(s,e)
 end
 assert(not observe{approach=true,synthetic=true} and not observe{approach=true,clear=false})
 assert(not observe{approach=true,affiliation=-1} and not observe{approach=true,owner="TC"})
 assert(observe{approach=true})
 local patrol=assert(M.mobile.dispatch(s,M,"ML","ML02","patrol",2,true))
 local packet={sighted=true,actor="npc1",serial=1,patrol=patrol}
 assert(not observe(packet))
 M.step(s,s.mobile.groups[patrol].eta/6)
 s.district.serial=1
 assert(observe(packet) and not observe(packet))
 packet.actor="npc2"
 assert(observe(packet) and not p.member and not observe{confirm="true"})
 assert(observe{confirm=true} and p.member=="TC" and p.rank==1)
 assert(not observe{confirm=true} and not C.assignment(s,"ML","entry"))
 assert(not M.player_escalate(s,"TC","ML02",{confirm=true}))
 M.validate(s)
 s.district.surveyed=true
 local node="ML02"
 local o=assert(M.player_escalate(s,"TC",node,{mode="participate",confirm=true}))
 assert(o.kind=="territorial" and o.phases==2 and o.authorization.member==true and o.authorization.attacker=="TC")
 s.district.engaged=o.id
 M.step(s,(o.arrives-s.hour)/6)
 assert(o.elapsed>0 and s.active[o.id])
 -- A nonlethal takedown is neither a permanent loss nor a candidate
 -- for a second deployment or an attrition roll in this operation.
 do
  local saved=M.restore(M.snapshot(s))
  local fight=saved.active[o.id]
  saved.district.serial=2
  local first=fight.people.defense[1].id
  local second=fight.people.defense[2].id
  assert(M.district_report(saved,{id=o.id,side="defense",phase=1,serial=2,unit=first,
   tick=1,contact=true,dead=false,incapacitated=true}))
  saved.district.engaged=nil
  local back=M.restore(M.snapshot(saved))
  local c={scene_verified=true,protected_scenes_clear=true,free_roam=true,prologue_done=true,
   player_alive=true,quest_protected=false,safe_zone=false,native_encounter=false,loading=false,
   paused=false,fast_travel=false,menu_open=false,in_combat=false,lab_spawn_verified=true,
   spawn_out_of_view=true,spawn_navmesh_verified=true,spawn_quest_clear=true,geo_verified=true,
   lab_geometry=true,node_id=node}
  local lease=assert(F.detachment(back,M,o.id,"defense",1,c))
  assert(lease.tactical.roster[1].id==second,"incapacitated defender deployed again")
  F.release(back,lease.id)
  M.step(back,3)
  local resumed=back.active[o.id]
  assert(resumed.people.defense[1].down and not resumed.people.defense[1].dead
   and not back.personnel.ML.lost[first],"attrition killed an incapacitated defender")
  assert(resumed.casualties[second] and resumed.casualties[second].cause=="simulation")
  M.validate(back)
 end
 print("PASS street / nonlethal casualty stays out of a reloaded operation")
 -- After V leaves, only a verified empty street can return combat to strategy.
 do
  local gone=false
  local world={GetTaggedIDs=function()return gone and {} or {1}end}
  local host={d={epoch=1},world=function()return world end,owner=function()return "test" end,
   retire=function()return gone end}
  local c={zone=1,position={x=-2057,y=2900,z=7.2},seconds=100,player_key="sim",
   player={NGDArea=function()return "Northside" end}}
  local unit=D.new(host,function()end)
  local a=M.restore(M.snapshot(s))
  unit.s=a;unit.enabled=true;unit.time=100
  local op=a.active[o.id]
  local person=op.people.defense[1]
  a.district.serial=2
  local ev={id=o.id,side="defense",phase=1,serial=2,unit=person.id,tick=1,contact=true,dead=true,incapacitated=false}
  assert(M.district_report(a,ev))
  assert(M.district_control(a,o.id,1,.5)=="active")
  local at=op.progress
  assert(at>0 and at<100)
  unit.group={{key="p"},{key="q"},serial=2,op=o.id,epoch=1,ready=true}
  unit:update(c,nil,.25,false)
  assert(unit.group.closing and a.district.engaged==o.id,"strategic handoff before cleanup")
  c.seconds=c.seconds+21600
  unit:update(c,nil,.25,false)
  assert(a.hour==18 and op.progress==at and not a.completed[o.id])
  gone=true
  for i=1,3 do unit:update(c,nil,.25,false) end
  assert(not unit.group and not a.district.engaged and a.nodes[node].owner=="ML")
  assert(not M.district_report(a,ev) and person.dead and a.active[o.id]==op)
  do
   -- Save immediately after withdrawal. Replay the same clock in a fresh
   -- controller and in a continuously running one, including the guarded tick.
   local J=require("ngd_checkpoint")
   local Trial=dofile("tools/street_trial.lua")
   local meta={id="cold",branch="A",elapsed=15,played=10,stamp=42,size=100}
   local bytes
   local storage={read=function()return bytes end,create=function(_,v)assert(not bytes);bytes=v;return true end}
   local writer=J.new(unit,function()end,true,storage)
   writer.anchor=meta
   local trial=setmetatable({d=unit,bound=1,anchor=meta,selected=true},Trial)
   local outside={zone=1,position={x=-2057,y=2900,z=7.2},seconds=400,player_key="new",world=world,
    player={NGDElapsed=function()return 15 end,NGDArea=c.player.NGDArea,NGDTestLocked=function()return true end}}
   writer.trial=false
   assert(not trial:archiveDeparture(outside,writer))
   writer.trial=true;gone=false
   assert(not trial:archiveDeparture(outside,writer))
   gone=true;outside.position.x=-2085
   assert(not trial:archiveDeparture(outside,writer) and not bytes)
   outside.position.x=-2057
   assert(trial:archiveDeparture(outside,writer) and bytes and not trial:archiveDeparture(outside,writer))
   local cold=D.new(host,function()end)
   local reader=J.new(cold,function()end,false,storage)
   reader.rows[0]=meta;reader:select(0);reader:reset(false,true);reader:attach(outside,.25)
   assert(cold.background and cold.s.hour==18 and cold.s.active[o.id].progress==at)
   local live=D.new(host,function()end)
   live.s=M.restore(M.snapshot(a));live.enabled=true;live.time=400
   for tick=0,24 do
    outside.seconds=400+21600*tick
    live:update(outside,nil,.25,false)
    cold:update(outside,nil,.25,false)
    local ref=live.s.active[o.id] or live.s.completed[o.id]
    local got=cold.s.active[o.id] or cold.s.completed[o.id]
    assert(cold.s.hour==18+tick*6 and not cold.enabled and not cold.group and not cold.s.district.engaged)
    assert(got.status==ref.status and got.phase==ref.phase and got.elapsed==ref.elapsed and got.progress==ref.progress)
    assert(got.people.defense[1].dead and got.authorization.member and cold.s.district.serial==2)
    if tick<=1 then assert(got.progress==at and cold.s.nodes[node].owner=="ML") end
    if tick==2 then assert(got.progress~=at) end
    local x,y=cold.s.nodes[node],live.s.nodes[node]
    assert(x.owner==y.owner and x.state==y.state and x.garrison==y.garrison and x.income_total==y.income_total)
   end
   assert(cold.s.completed[o.id] and not next(cold.s.active))
   M.validate(cold.s)
   print("PASS street / cold departure and uninterrupted operation agree through resolution")
   -- Re-enter during the second phase after a real journal round trip.
   -- The first field casualty and subsequent strategic casualty stay out.
   local window={d={epoch=2},world=host.world,owner=host.owner,retire=host.retire,
    points=function()return {x=-2101,y=2903,z=7.2},{x=-2101,y=2898,z=7.2} end,
    clear=function()return true end,
    prepare=function(_,_,g)g[1]={record="TC"};g[2]={record="ML"};return true end,
    spawn=function(_,_,slot)slot.key=slot.record.."NPC";return true end}
   outside.seconds=400
   local back=D.new(window,function()end)
   local journal=J.new(back,function()end,false,storage)
   journal.rows[0]=meta;journal:select(0);journal:reset(false,true);journal:attach(outside,.25)
   back.profiles={TC={faction="TC"},ML={faction="ML"}}
   local state=back.s
   local fight=state.active[o.id]
   for n=1,6 do
    outside.seconds=400+n*21600
    back:update(outside,nil,.25,false)
    if fight.phase==2 and fight.progress>0 then break end
   end
   local roster=fight.people.defense
   assert(fight.phase==2 and fight.progress>0 and not fight.disabled,"stale street result in phase two")
   assert(roster[1].dead and roster[2].dead and not roster[3].dead and back.away==o.id)
   local progress,allocation,units=fight.progress,fight.defense_alloc,state.factions.ML.units
   outside.position.x=-2085
   back:update(outside,nil,.25,false)
   assert(not back.away and not back.group and back.background and fight.progress==progress)
   back.enabled=true
   back:update(outside,nil,.25,true)
   assert(not back.group and not state.district.engaged)
   back:update(outside,nil,.25,false)
   local pair=assert(back.group)
   assert(pair.op==o.id and pair.serial==3 and pair.phase==2 and state.district.engaged==o.id)
   assert(pair.units[1]==fight.people.attack[1].id and pair.units[2]==roster[3].id)
   assert(not journal:capture(meta.id) and not M.district_control(state,o.id,2,.25))
   local loss={id=o.id,side="defense",phase=2,serial=2,unit=pair.units[2],tick=7,
    contact=true,dead=true,incapacitated=true}
   assert(not M.district_report(state,loss))
   loss.serial=3
   for _,u in ipairs({roster[1],roster[2]}) do
    loss.unit=u.id;assert(not M.district_report(state,loss))
   end
   loss.unit=pair.units[2]
   assert(M.district_report(state,loss) and not M.district_report(state,loss))
   assert(fight.progress==progress and fight.defense_alloc==allocation-1 and state.factions.ML.units==units-1)
   assert(fight.casualties[roster[1].id].cause=="client" and fight.casualties[roster[2].id].cause=="simulation")
   assert(fight.casualties[roster[3].id].phase==2 and fight.casualties[roster[3].id].cause=="client")
   back:stop("outside");back:drain();back:drain()
   assert(not back.group and not state.district.engaged and not M.district_report(state,loss))
   outside.position.x=-2057
   M.validate(state)
   print("PASS street / phase two re-entry keeps both prior losses and counts the new one once")
   -- Interrupt the same fight and reload into a new world. Numeric IDs,
   -- operation, phase and serial can all recur after rolling the clock back.
   local back=D.new(window,function()end)
   local journal=J.new(back,function()end,false,storage)
   back.profiles={TC={faction="TC"},ML={faction="ML"}}
   local function redeploy()
    outside.position.x=-2057;outside.seconds=400
    journal:attach(outside,.25)
    assert(back.s.hour==18 and back.background and not back.s.district.engaged)
    assert(not M.district_report(back.s,loss))
    local restored=back.s.active[o.id]
    assert(restored.phase==1 and restored.progress==at and restored.people.defense[1].dead)
    assert(not restored.people.defense[2].dead and not restored.people.defense[3].dead)
    for n=1,6 do
     outside.seconds=400+n*21600
     back:update(outside,nil,.25,false)
     if restored.phase==2 and restored.progress>0 then break end
    end
    outside.position.x=-2085
    back.enabled=true;back.wait=0
    back:update(outside,nil,.25,false)
    return assert(back.group),restored
   end
   journal.rows[0]=meta;journal:select(0);journal:reset(false,true)
   local pair=redeploy()
   local function actor(id)return {GetEntityID=function()return id end} end
   local function hit(src,victim,target)
    back:hit(victim,{attackData={GetInstigator=function()return src end},target=target})
   end
   local function bindPair(g)
    g.ready=true
    for i,slot in ipairs(g) do slot.id=i;slot.key=tostring(i);slot.attached=true end
   end
   local x,y=actor(1),actor(2)
   local current={x,y}
   outside.player.NGDSameActor=function(_,lhs,rhs)return lhs==rhs end
   world.GetEntity=function(_,id)return current[id] end
   window.api={IsDefined=function(v)return v~=nil end}
   window.frame=function()return outside end
   window.inspect=function()return {attached=true,record=true,pos=outside.position} end
   bindPair(pair)
   hit(x,y,y);assert(pair[2].hit)
   back:update(nil,"paused",.25,false)
   assert(not pair.closing and back.group==pair)
   journal.rows[0]=meta;journal:select(0,15)
   gone=false
   back:reset(false);journal:reset(false,true)
   assert(pair.closing and back.group==pair and not back.enabled)
   hit(y,x,x);assert(not pair[1].hit)
   back:update(nil,"loading",.25,false)
   assert(back.group==pair and back.s.hour==0 and not back.s.district.engaged)
   gone=true
   back:drain();back:drain()
   assert(back.group==pair)
   gone=false;back:drain()
   gone=true;back:drain();back:drain()
   assert(back.group==pair,"late tag must restart absence checks")
   back:drain()
   assert(not back.group)
   local again,restored=redeploy()
   assert(again.serial==pair.serial and again.epoch~=pair.epoch and again.op==o.id)
   assert(again.phase==2 and restored.progress==progress and again.units[2]==pair.units[2])
   bindPair(again)
   current={actor(1),actor(2)}
   hit(x,y,y)
   assert(not again[2].hit,"old callback marked a new defender with recycled IDs")
   hit(x,current[2],current[2])
   assert(not again[2].hit,"retired shooter accepted")
   hit(current[1],current[2],y)
   assert(not again[2].hit,"retired event target accepted")
   hit(current[1],y,current[2])
   assert(not again[2].hit,"retired hit receiver accepted")
   hit(current[1],current[2],current[2])
   assert(again[2].hit and not restored.casualties[again.units[2]])
   -- An old event must not extend the four-second attribution window.
   -- A later death with no fresh contact must leave both ledgers alone.
   local before=back.s.factions.ML.units
   again.age=5
   hit(x,current[2],current[2])
   assert(again[2].hitAge==0)
   window.inspect=function(_,_,slot)
    local dead=slot==again[2]
    return {attached=true,record=true,pos=outside.position,distance=16,
     dead=dead,dead_flag=dead,incapacitated=dead}
   end
   back:update(outside,nil,.25,false)
   assert(again.closing and again.reason=="unattributed")
   assert(not restored.casualties[again.units[2]] and not restored.people.defense[3].dead)
   assert(back.s.factions.ML.units==before and restored.progress==progress)
   back:drain();back:drain()
   assert(not back.group and not back.s.district.engaged)
   outside.position.x=-2057
   M.validate(back.s)
   print("PASS street / mid-clash load drains the old pair and rejects stale hits on reused IDs")
  end
  unit:update(c,nil,.25,false)
  assert(a.hour==24 and op.progress==at and op.phase==1 and a.active[o.id]==op)
  c.seconds=c.seconds+21600
  unit:update(c,nil,.25,false)
  assert(a.hour==30 and op.elapsed>=3 and op.progress~=at and not a.district.engaged)
  local partial=op.progress
  -- Save outside the perimeter. A verified reload must keep this
  -- authorized operation moving without a new click or physical spawns.
  local J=require("ngd_checkpoint")
  local bytes
  local store={read=function()return bytes end,create=function(_,v)bytes=v;return true end}
  local meta={id="remote",branch="A",elapsed=15,played=10,stamp=42,size=100}
  local journal=J.new(unit,function()end,false,store)
  assert(journal:write(journal:capture("previous"),meta,meta.id))
  local loaded=D.new(host,function()end)
  local reader=J.new(loaded,function()end,false,store)
  local outside={zone=1,position={x=-2057,y=2900,z=7.2},seconds=400,player_key="new",
   player={NGDElapsed=function()return 15 end,NGDArea=c.player.NGDArea}}
  reader.rows[0]=meta;reader:select(0);reader:reset(false,true);reader:attach(outside,.25)
  local resumed=loaded.s.active[o.id]
  assert(resumed and resumed.progress==partial and not loaded.enabled and not loaded.group)
  loaded:update(nil,"paused",.25,false)
  assert(loaded.s.hour==30)
  outside.seconds=400+21600
  loaded:update(outside,nil,.25,false)
  assert(loaded.s.hour==36 and resumed.elapsed==op.elapsed+1,"restored operation requires CET to advance")
  assert(not loaded.enabled and not loaded.group and loaded.away==o.id and resumed.people.defense[1].dead)
  assert(reader:capture(meta.id).hour==36)
  outside.position.x=-2085
  loaded:update(outside,nil,.25,false)
  assert(not loaded.away and not loaded.group and loaded.s.hour==36)
  loaded:reset(false)
  outside.seconds=outside.seconds+21600
  loaded:update(outside,nil,.25,false)
  assert(not loaded.background and loaded.s.hour==0 and not loaded.group)
  print("PASS street / authorized operation resumes after automatic load without spawning")
  c.position.x=-2085
  unit:update(c,nil,.25,true)
  assert(a.active[o.id]==op and op.progress==partial and op.authorization.member and person.dead)
  assert(a.nodes[node].owner=="ML" and M.relation(a,"TC","ML").status=="war")
  M.validate(a)
 end
 print("PASS street / departure, wait for cleanup, one strategic clock and return")
 local defeated=M.restore(M.snapshot(s))
 local attack=defeated.active[o.id].people.attack
 local beforeUnits=defeated.factions.TC.units
 for i,u in ipairs(attack) do
  defeated.district.serial=i+1
  assert(M.district_report(defeated,{id=o.id,side="attack",phase=1,serial=i+1,unit=u.id,tick=i,contact=true,dead=false,incapacitated=true}))
  assert(M.district_control(defeated,o.id,1,.25)==(i==#attack and "lost" or "active"))
 end
 assert(#attack>0 and not defeated.active[o.id] and defeated.nodes[node].owner=="ML")
 assert(beforeUnits==defeated.factions.TC.units and not defeated.district.engaged)
 M.validate(defeated)
 for phase=1,2 do
  s.district.serial=phase+1
  local actor=o.people.defense[phase]
  assert(actor,"need second defense")
  assert(M.district_report(s,{id=o.id,side="defense",phase=phase,serial=phase+1,unit=actor.id,tick=phase+1,contact=true,dead=true,incapacitated=false}))
  for i=1,120 do
   assert(M.district_control(s,o.id,phase,.25))
   if o.phase~=phase or o.status~="active" then break end
  end
  if phase==1 then assert(o.phase==2 and not o.disabled and s.nodes[node].owner=="ML") end
 end
 local n=s.nodes[node]
 assert(o.status=="won" and n.state=="stabilizing")
 M.validate(s)
 local r=M.territory.requirements(s,node)
 assert(r.inbound and r.hours==48 and s.logistics.in_transit[r.inbound].amount==6)
 assert(not M.territory.adjust(s,"TC",node,1,M.committed(s,"TC")))
 assert(n.watch and n.garrison==1)
 local wid,before=n.watch.id,n.income_total or 0
 local copy=M.restore(M.snapshot(s))
 assert(copy.nodes[node].watch.id==wid)
 M.step(copy,8)
 local secure=copy.nodes[node]
 assert(secure.state=="stable" and secure.watch.id==wid and (secure.income_total or 0)==before)
 M.step(copy)
 assert(secure.income_total>before and copy.factions.TC.supply>=0)
 M.validate(copy)
 -- Replay the real two-phase fixture through the street journal, first
 -- without and then with a shift of revenue. No table aliasing on reload.
 local J=require("ngd_checkpoint")
 local files={}
 local store={read=function(k)return files[k]end,create=function(k,v)assert(not files[k]);files[k]=v;return true end}
 local meta={id="test",branch="A",elapsed=15,played=10,stamp=42,size=100}
 local ctx={seconds=400,player_key="test"}
 local function branch()
  local ctrl=D.new({d={epoch=1}},function()end)
  return ctrl,J.new(ctrl,function()end,true,store)
 end
 local ctrl,j=branch()
 ctrl.s=s;ctrl.enabled=true;ctrl.nextHour=96;ctrl.nextClash=true
 local function record(parent,k)
  assert(j:write(j:capture(parent),meta,k))
  assert(not j:write(j:capture(parent),meta,k))
 end
 record("test","qa_1")
 M.step(s,8);record("qa_1","qa_2")
 M.step(s);record("qa_2","qa_3")
 for _,i in ipairs({3,2,1,3}) do
  local x,q=branch()
  local key="qa_"..i
  meta.size=101;assert(q:recover(ctx,meta,key)==false and x.s.nodes[node].owner=="ML")
  meta.size=100;assert(q:recover(ctx,meta,key))
  local v=x.s.nodes[node]
  assert(x.s.hour==({18,66,72})[i] and v.owner=="TC" and v.watch.id==wid and x.s.player.rank==2)
  assert(x.nextHour==96 and x.nextClash and x.s.district.checkpoint.parent==({"test","qa_1","qa_2"})[i])
  assert(not q:recover(ctx,meta,"qa_3") and not x.enabled)
  local paid=i==3 and secure.income_total or before
  assert(v.income_total==paid)
  x:clock(ctx.seconds);assert(v.income_total==paid)
  if i==1 then M.step(x.s,8);assert(v.state=="stable" and v.income_total==before) end
  if i<3 then M.step(x.s);assert(v.income_total==secure.income_total) end
  M.validate(x.s)
 end
 -- Simulate a competing allocation by the faction. All available garrison
 -- reservations go to other posts before the 48 h deadline. No player order.
 local h,short=branch()
 assert(short:recover(ctx,meta,"qa_1"))
 local t,army=M.territory,h.s
 assert(t.adjust(army,"TC",node,0,M.committed(army,"TC")))
 M.step(army,7)
 local units=army.factions.TC.units
 local limit=math.floor(units*.4)
 for i=1,7 do
  local post="TC0"..i
  local remaining=limit-t.reserved(army,"TC")
  if remaining==0 then break end
  assert(t.adjust(army,"TC",post,math.min(math.floor(units*.2),army.nodes[post].garrison+remaining),M.committed(army,"TC")))
 end
 assert(t.reserved(army,"TC")==limit)
 M.step(army)
 local function delayed(a)
  local site=a.nodes[node]
  assert(site.state=="stabilizing" and site.owner=="TC" and not site.watch and site.garrison==0)
  assert(site.stock>=4 and site.income_total==before and t.requirements(a,node).hours==0)
  M.validate(a)
 end
 assert(army.hour==66)
 delayed(army)
 h.enabled=true
 do
  local meta2={id="late",branch="A",elapsed=15,played=10,stamp=44,size=100}
  assert(short:write(short:capture("qa_1"),meta2,meta2.id))
  local off,auto=branch()
  local c={seconds=800,player_key="test",player={NGDElapsed=function()return 15 end},
   zone=1,position={x=-2057,y=2900,z=7.2}}
  auto.rows[0]=meta2;auto:select(0);auto:reset(false,true);auto:attach(c,.25,true)
  assert(off.background and not off.enabled and not auto.current)
  for i=1,3 do
   c.seconds=800+i*21600
   off:update(c,nil,.25,false)
   assert(off.s.hour==66+6*i and not off.group and not off.enabled)
   if i==1 then delayed(off.s)
   else
    local v=off.s.nodes[node]
    assert(v.state=="stable" and v.garrison==1 and v.watch)
    assert(v.income_total==(i==2 and before or secure.income_total))
   end
   M.validate(off.s)
  end
  off:stop("idle")
  c.seconds=c.seconds+21600;off:update(c,nil,.25,false)
  assert(not off.background and off.s.hour==84 and not auto:capture(meta2.id))
 end
 assert(short:write(short:capture("qa_1"),meta,"qa_short"))
 local k,resume=branch()
 assert(resume:recover(ctx,meta,"qa_short"))
 delayed(k.s)
 M.step(k.s);delayed(k.s)
 M.step(k.s)
 local held=k.s.nodes[node]
 assert(k.s.hour==78 and held.state=="stable" and held.watch and held.garrison==1 and held.income_total==before)
 M.step(k.s)
 assert(held.income_total==secure.income_total)
 M.validate(k.s)
 print("PASS street / provisional, stable and paid journal, rollback, no duplicate income, delayed garrison")
end
print("PASS TC entry / two control windows, paid garrison, restore and delayed income")

do
 local d=D.new({api={Game={GetCameraSystem=function()
  return {GetActiveCameraForward=function()return {x=0,y=1} end,
          GetActiveCameraRight=function()return {x=1,y=0} end}
 end}}},function()end)
 local c={zone=1,position={x=-2085,y=2900,z=7.2},player={NGDArea=function()return "Northside" end}}
 assert(not d:guidance(c))
 d.enabled=true
 assert(not d:guidance(nil) and d:guidance(c).owner=="ML")
 local o=assert(M.begin(d.s,"TC","ML02"))
 -- Rendering test only. A local skirmish must not advertise a capture.
 d.group={ready=true,op=o.id,b={x=-2101,y=2900,z=7.2}}
 assert(not d:guidance(c).bearing)
 o.kind="territorial";o.progress=32;o.phase=2
 local h=d:guidance(c)
 assert(h.phase==2 and h.meters==16 and h.bearing=="Слева" and h.progress==32)
 for _,v in pairs(h)do assert(type(v)~="table" and type(v)~="userdata")end
 d.group.b.y=2884;assert(d:guidance(c).bearing=="Позади")
 d.group.b=c.position;assert(d:guidance(c).bearing=="Вы на позиции")
 d.group.closing=true;assert(not d:guidance(c).bearing)
 c.zone=2;assert(not d:guidance(c))
end
do
 local d=D.new({},function()end)
 d:clock(560)
 d.group={};d:clock(580)
 assert(d.s.hour==0 and d.deferred==20)
 d.group=nil;d:clock(580+21580)
 assert(d.s.hour==6 and d.s.runtime_remainder==0)
 d:clock(580+21580);assert(d.s.hour==6)
end
print("PASS street / limited HUD, no engine references, deferred clock once")

-- Disabling first leaves managed unspawned entries in Codeware 1.23.
-- Recovery must wait for asynchronous disappearance. Wrong tags veto deletion.
do
 package.path=package.path..";engine/corp_live/?.lua;engine/corporate/?.lua"
 local W=require("ngd_live_world")
 local id,present,managed,matches,calls,reclaims=41,true,true,true,0,0
 local w=W.new({CName={new=function(s)return s end},IsDefined=function(obj)return obj~=nil end})
 w.street=1
 local env={
  GetTaggedIDs=function()return present and {id} or {} end,
  IsTagged=function(_,k,tag)return k==id and tag=="NGD_Gang" and matches end,
  GetEntity=function()return {NGDTemporaryActor=function()return managed end,
   NGDReclaimDrops=function(_,tag) assert(tag=="unique");reclaims=reclaims+1;return 2 end} end,
  DisableEntity=function()error("must not disable")end
 }
 w.d.inspect=function()return {owned=present,record=true,attached=present,absent=not present,incapacitated=present}end
 w.d.remove=function(_,_,k,tag)
  assert(k==id and tag=="unique");calls=calls+1;return true
 end
 local slot={id=41,key="41",requested=true,tag="unique",down=true}
 matches=false;assert(not w:retire(env,slot) and calls==0)
 matches=true;managed=false;assert(not w:retire(env,slot) and calls==0)
 managed=true;id=42;assert(not w:retire(env,slot) and calls==0)
 assert(reclaims==0)
 id=41;assert(not w:retire(env,slot) and calls==0 and reclaims==1)
 assert(not w:retire(env,slot) and calls==1 and reclaims==1)
 assert(not w:retire(env,slot) and calls==1 and reclaims==1)
 present=false;assert(w:retire(env,slot) and calls==1)
end
print("PASS street / asynchronous tagged retirement, no intermediate disable")

-- Exercise the same CET callback ordering with data-only save metadata.
do
 local Journal=require("ngd_checkpoint")
 local files,events,now={}, {},100
 local function slot(seconds,branch)
  return {isValid=true,saveIndex=0,NGDLocalManual=function()return true end,playthroughID=branch or "0000000000000001",
   playTime=seconds-10,playthroughTime=seconds,timestamp=tostring(seconds+1000).."ULL",fileSize="1050ULL"}
 end
 local store={read=function(id)return files[id]end,
  create=function(id,data)assert(not files[id]);files[id]=data;return true end}
 local c={player={NGDElapsed=function()return now end},seconds=400,player_key="test"}
 local world={d={epoch=1}}
 local d=D.new(world,function()end)
 local count=1
 local controller={NGDNewSave=function()return true end,NGDListedSaves=function()return count end}
 local j=Journal.new(d,function()end,false,store)
 local function listen(class,method,fn)events[class..method]=fn end
 j:connect(listen,function()return c.player end)
 local function load(name,x)events["LoadGameMenuGameController"..name](controller,x) end
 local function save(name,x)events["SaveGameMenuGameController"..name](controller,x) end
 local function open(info,elapsed)
  load("OnSavesForLoadReady")
  load("OnSaveMetadataReady",info)
  load("LoadSaveInGame",info.saveIndex)
  d:reset(false);j:reset(false,true)
  now=elapsed or info.playthroughTime
  j:attach(c,.25)
 end
 local a,b,c2=slot(100),slot(130),slot(160)
 local function listing(...)
  count=select("#",...)
  save("OnSavesForSaveReady")
  for index,info in ipairs({...}) do
   info.saveIndex=index-1;save("OnSaveMetadataReady",info)
  end
 end
 local function finish(info,ok)
  save("OnSavingComplete",ok);listing(a,info)
 end
 local bkey=assert(Journal.metadata(b)).id
 a.saveIndex=2
 open(a)
 assert(j.current and not d.enabled)
 d.enabled=true;M.step(d.s,2)
 now=130
 listing(a)
 save("OnSaveFile");finish(b,false);assert(not next(files))
 listing(a)
 save("OnSaveFile");finish(slot(130,"0000000000000002"),true);assert(not next(files))
 listing(a)
 d.group={};save("OnSaveFile");finish(b,true);d.group=nil;assert(not next(files))
 listing(a)
 save("OnSaveFile");save("OnSavingComplete",true);listing(b,slot(120))
 assert(not next(files),"missing parent must veto write")
 listing(a)
 save("OnSaveFile");save("OnSavingComplete",true);listing(a,b,slot(131))
 assert(not next(files),"two additions are ambiguous")
 listing(a)
 save("OnSaveFile");save("OnSavingComplete",true);count=2;save("OnSavesForSaveReady")
 b.saveIndex=1;save("OnSaveMetadataReady",b);save("OnSaveMetadataReady",b)
 assert(not next(files) and not j.pending)
 listing(a)
 save("OnSaveFile");finish(b,true)
 local previous=assert(files[bkey],"new manual save may follow a different row")
 M.step(d.s,3);now=160
 save("OnSaveFile");save("OnSavingComplete",true);listing(c2,b,a)
 open(c2);assert(d.s.hour==30 and d.s.district.checkpoint.parent==bkey)
 b.saveIndex=7;open(b)
 assert(d.s.hour==12 and d.s.district.checkpoint.parent==Journal.metadata(a).id)
 assert(not d.enabled and j.current.id==bkey)
 -- Playthrough time can continue across a pause-menu reload. Never
 -- accept that clock alone as proof of which checkpoint was loaded.
 c.position={x=10,y=20,z=30}
 open(b)
 M.step(d.s,3)
 now=375
 b.saveIndex=3
 open(b,375.5)
 assert(j.current and j.current.id==bkey and d.s.hour==12 and files[bkey]==previous,
  "same verified manual slot rejected after time spent in the session")
 local function mismatch(change,info,clock)
  c.position={x=10,y=20,z=30};c.seconds=400;open(b)
  now=375
  change()
  open(info or b,clock or 376)
  assert(not j.current and d.s.hour==0 and not d.background and not j.pending)
  assert(files[bkey]==previous)
 end
 mismatch(function()c.position.x=14 end)
 mismatch(function()c.seconds=600 end)
 mismatch(function()end,c2)
 mismatch(function()end,b,500)
 mismatch(function()end,b,310)
 mismatch(function()end,slot(130,"0000000000000002"))
 mismatch(function()c.position=nil end)
 open(b,376)
 assert(not j.current and d.s.hour==0,"a refused load must not leave reusable evidence")
 print("PASS street / same slot reload with cumulative clock, reject other rows and landing mismatches")
 -- A user can wait at "press Space" long after the load begins. Only
 -- a confirmed, still-loading transition may suspend the selection timer.
 local function choose()
  load("OnSavesForLoadReady");load("OnSaveMetadataReady",b)
  load("LoadSaveInGame",b.saveIndex);d:reset(false);now=b.playthroughTime
 end
 choose();j:reset(false,true)
 for i=1,210 do j:attach(nil,1,nil,"loading") end
 j:attach(c,.25)
 assert(j.current and d.s.hour==12,"lost confirmed manual load while waiting for the world")
 choose();j:attach(nil,121,nil,"loading");j:reset(false,true);j:attach(c,.25)
 assert(not j.current and d.s.hour==0,"unconfirmed selection must expire")
 choose();j:reset(false,true);j:attach(nil,121,nil,"paused");j:attach(c,.25)
 assert(not j.current and d.s.hour==0,"a pause must not extend a stale load")
 choose();j:reset(false,true);load("OnLoadSaveInGameCanceled");j:attach(c,.25)
 assert(not j.current and d.s.hour==0)
 choose();j:reset(false,true);j:reset(true,false);j:attach(c,.25)
 assert(not j.current and d.s.hour==0,"travel cannot consume an old manual selection")
 print("PASS street / long loading screen, expiry, cancel and travel")
 open(a);assert(d.s.hour==0 and j.current and not d.s.district.checkpoint)
 -- A different branch loaded in the same menu position gets no future history.
 open(slot(130,"0000000000000002"));assert(d.s.hour==0)
 b.fileSize="1051ULL";open(b);assert(not j.current and d.s.hour==0)
 b.fileSize="1050ULL";files[bkey]=previous:sub(1,-15);open(b)
 assert(not j.current and d.s.hour==0)
 files[bkey]=previous
 open(a);d.enabled=true;now=130
 save("OnSaveFile");b.saveIndex=0;finish(b,true);assert(files[bkey]==previous and j.current.id~=bkey)
 j:stage(150);j:reset(false,true);j:complete(true);assert(not j.pending and not j.current)
 a.NGDLocalManual=function()return false end;open(a);assert(not j.current)
 local q=Journal.new(d,function()end,true,store)
 q.rows[0]=Journal.metadata(b);q:select(0);q:reset(false,true);now=130;q:attach(c,.25)
 assert(not q.current and d.s.hour==0 and not q.pending)
 -- Read an already associated local record on an explicitly isolated load.
 q.rows[0]=Journal.metadata(b);q:select(0);q:reset(false,true);q:attach(c,.25,true)
 assert(not q.current and not d.enabled and not d.background and d.s.hour==12 and q.anchor.id==bkey)
 q:stage(150);assert(not q.pending and files[bkey]==previous)
end
print("PASS street / manual save lineage, immutable rollback, interrupted write and read-only trial")

do
 local db={flats={},owned={}}
 function db:GetFlat(k)return self.flats[k] end
 function db:CloneRecord(id,source)
  if self.owned[id] then return false end
  self.owned[id]=source
  self.flats[id..".dropsWeaponOnDeath"]=self.flats[source..".dropsWeaponOnDeath"]
  return true
 end
 function db:SetFlat(k,v)
  assert(self.owned[k:match("^(Character%.NGD015_%w+_Sentry)%.")])
  self.flats[k]=v
  return true
 end
 db.flats["Character.scrappers_grunt1_ranged1_nova_ma.dropsWeaponOnDeath"]=true
 for _,fid in ipairs({"TC","ML","SC"}) do
  local source=M.records.get(fid,"standard").id
  db.flats[source..".dropsWeaponOnDeath"]=true
  db.flats[source..".dropsAmmoOnDeathChance"]=.9
 end
 local used=D.profiles(db)
 for fid,row in pairs(used) do
  local source=fid=="Street" and {id="Character.scrappers_grunt1_ranged1_nova_ma",group="Factions.Unaffiliated"} or M.records.get(fid,"standard")
  assert(db.owned[row.id]==source.id and row.group==source.group and source~=row)
  assert(db.flats[row.id..".dropsWeaponOnDeath"]==false)
  if fid~="Street" then assert(db.flats[row.id..".dropsAmmoOnDeathChance"]==0) end
  assert(db.flats[source.id..".dropsWeaponOnDeath"])
  if fid~="Street" then assert(db.flats[source.id..".dropsAmmoOnDeathChance"]==.9) end
 end
 db.SetFlat=function()error("attempted to edit existing record")end
 local ok,msg=pcall(D.profiles,db)
 assert(not ok and msg:find("cannot create",1,true))
end
print("PASS street / isolated runtime profiles, collision refused, original flags unchanged")

-- A long-open CET panel must neither freeze the safety checks nor count as
-- surveillance. A late intervention starts its own contact interval.
do
 local function actor(id)return {GetEntityID=function()return id end} end
 local player=actor(9)
 player.NGDSameActor=function(_,lhs,rhs)return lhs==rhs end
 player.NGDArea=function()return "Northside"end
 player.NGDSeen=function()return true end
 local orders=0
 player.NGDFight=function(_,a,target) assert(target==player);orders=orders+1;return true end
 player.NGDTarget=function()return false end
 local a,b=actor(1),actor(2)
 local c={position={x=-2085,y=2900,z=7.2},zone=1,seconds=100,player=player,player_key="9",
  world={GetEntity=function(_,id)return id==1 and a or b end}}
 local function yes()return true end
 local world={d={epoch=1},api={IsDefined=yes},clear=yes,jobsClear=yes,frame=function()return c end,
  inspect=function(_,_,x)return {attached=true,record=true,in_frame=true,distance=16,pos=c.position,
   dead=x.killed==true,dead_flag=x.killed==true,incapacitated=x.stunned==true} end}
 local d=D.new(world,function()end)
 local s=d.s
 assert(d:offer(c))
 local t=s.player.tasks[s.player.active_task]
 local patrol=s.mobile.groups[d.patrol]
 M.step(s,patrol.eta/6)
 local g={age=0,epoch=1,serial=1,patrol=d.patrol,
  {id=1,key="1",attached=true,fid="ML"},{id=2,key="2",attached=true,fid="ML"}}
 s.district.serial=1;d.group=g
 d:clock(100)
 for i=1,120 do c.seconds=c.seconds+2;d:update(c,nil,.25,true) end
 assert(d.group==g and g.ready and not g.closing and g.age==30 and d.deferred==240 and t.stage==1)
 d:update(c,nil,.25,false)
 assert(t.stage==2 and not g.closing and g.units[1]~=g.units[2])
 for i=1,12 do c.seconds=c.seconds+2;d:update(c,nil,.25,true) end
 assert(t.samples==0 and d.deferred==264 and not g.closing)
 local function hit(src,victim,target)
  d:hit(victim,{attackData={GetInstigator=function()return src end},target=target})
 end
 hit(player,a,b);hit(actor(7),a,a)
 hit(actor(9),a,a) -- Previous player object with the same numeric ID.
 assert(not g.incident and not g[1].hit and s.player.profiles.ML.rep==0)
 hit(player,a,a);hit(player,a,a);hit(player,b,b)
 assert(g.incident=="ML" and s.player.profiles.ML.rep==-4)
 c.combat=true
 d:update(c,nil,.25,false)
 assert(orders==2 and not g.closing)
 local before=s.factions.ML.units
 local dead,alive=g.units[1],g.units[2]
 assert(not M.mobile.patrol_loss(s,d.patrol,0,dead,true,false))
 g[1].killed=true;d:update(c,nil,.25,true)
 assert(g[1].down and patrol.units==1 and s.factions.ML.units==before-1)
 assert(not M.mobile.patrol_loss(s,d.patrol,g.serial,dead,true,false))
 local copy=M.restore(M.snapshot(s))
 assert(M.mobile.patrol_loss(copy,d.patrol,g.serial,alive,true,false))
 assert(not copy.mobile.groups[d.patrol] and copy.factions.ML.units==before-2)
 M.validate(copy)
 g[2].stunned=true;d:update(c,nil,.25,false)
 assert(g.closing and d.state=="both down" and patrol.units==1)
 M.step(s,4)
 assert(not s.mobile.groups[d.patrol] and s.personnel.ML.lost[dead]==d.patrol and not s.personnel.ML.lost[alive])
 local found=false
 for _,u in ipairs(s.personnel.ML.standby) do assert(u.id~=dead);found=found or u.id==alive end
 -- Both branches recruit during the trip home. Compare at the same hour.
 M.step(copy,4)
 assert(found and s.factions.ML.units==copy.factions.ML.units+1)
 assert(copy.personnel.ML.lost[alive] and copy.personnel.ML.lost[dead])
 M.validate(s)
end
print("PASS street / CET timing, late intervention, single penalty and named patrol losses")

-- Personal threats use the existing threat clock and are independent of territory.
do
 local H=M.threats
 local function start(kind)
  local spot=true
  local player={NGDArea=function()return "Northside" end,NGDGangClear=function()return true end,
   NGDSpotted=function()return spot end}
  local c={position={x=-2085,y=2900,z=7.2},seconds=34000,zone=1,combat=false,player=player,
   player_key="9",world={GetEntity=function()return {GetWorldPosition=function()return {x=-2101,y=2900,z=7.3}end}end}}
  local clear=false
  local d=D.new({d={epoch=1},jobsClear=function()return clear end,clear=function()return clear end},function()end)
  local s=d.s
  d.enabled=true;d.profiles={}
  function d:begin(cc,o,patrol,a)
   assert(not o and not patrol and a.synthetic==false and not a.live_spawn_allowed and a.units==2)
   self.group={age=0,ready=true,personal=a.id,epoch=1,serial=1,{key="22",id=22},{key="33",id=33}}
   s.district.serial=1
  end
  assert(not d:danger(c,.25,kind) and not s.threats.active)
  clear=true;c.combat=true;assert(not d:danger(c,.25,kind));c.combat=false
  assert(not d:danger(c,.25,"territorial_patrol"))
  H.set_level(s,0);assert(not d:danger(c,.25,kind));H.set_level(s,2)
  assert(d:danger(c,.25,kind) and not d:danger(c,.25,kind))
  local a=s.threats.active
  assert(d:encounter(c,d.group,.25) and a.state=="active")
  assert(not H.observe(s,a.id,d:personalContext(c,d.group),{synthetic=true,encounter=a.id,serial=1,
   verified=true,visible=true,departing=false,response="fight"}))
  assert(not d:offer(c) and not s.district.engaged)
  M.validate(s)
  return d,c,d.group,a,function(v)spot=v end
 end
 local d,c,g,a,seen=start("scavenger_hunt")
 assert(d.state=="tracking" and a.faction=="SC")
 for i=1,38 do assert(d:encounter(c,g,.25) and not g.attacking) end
 seen(false);d:encounter(c,g,.25);seen(true)
 for i=1,40 do assert(d:encounter(c,g,.25) and not g.attacking) end
 d:encounter(c,g,.25)
 assert(g.attacking and g[1].alert and g[2].alert and not d.s.player.member and d.state=="scav fight")
 c.combat=true;assert(d:encounter(c,g,.25))
 c.slow=true
 assert(not d:personalContext(c,g) and not d:personalContext(c))
 g[1].contact="stranger";assert(not d:personalContext(c,g))
 g[1].contact=c.player_key;g[1].down=true;assert(not d:personalContext(c,g))
 g[1].down=false;g.age=g.lastContact+3;assert(not d:personalContext(c,g))
 g.lastContact=g.age;g.serial=2;assert(not d:personalContext(c,g))
 g.serial=1
 assert(d:encounter(c,g,.25) and not g.closing and g.slow and d.s.threats.active==a)
 local clear=d.io.clear
 d.io.clear=function()return false,"bystander" end
 assert(not d:personalContext(c,g))
 d.io.clear=clear;c.slow=false
 assert(d:encounter(c,g,.25) and not g.closing and not g.slow)
 d:stop("outside");assert(not d.s.threats.active and d.s.threats.metrics.escaped==1)
 M.validate(d.s)
 d,c,g,a,seen=start("scavenger_hunt")
 seen(false)
 for i=1,80 do d:encounter(c,g,.25) end
 assert(g.closing and d.state=="escaped" and not g.attacking)
 d,c,g,a,seen=start("street_crime")
 assert(d.state=="demand" and not a.faction and a.incident.quote==20)
 local p=d.s.player
 p.personal_cash=60
 d:answer(c,"old",20);d:answer(c,a.id,10)
 seen(false);d:answer(c,a.id,20)
 assert(p.personal_cash==60 and not g.closing)
 seen(true);d:answer(c,a.id,20);d:answer(c,a.id,20)
 assert(p.personal_cash==40 and d.state=="paid" and not d.s.threats.active)
 assert(not H.street_request(d.s,d:personalContext(c),"scavenger_hunt"))
 M.validate(d.s)
 d,c,g,a=start("street_crime")
 d:answer(c,a.id,false);d:encounter(c,g,.25)
 assert(g.attacking and d.state=="street fight" and d.s.player.personal_cash==0 and d.s.nodes.ML02.owner=="ML")
 assert(not next(d.s.active) and M.relation(d.s,"TC","ML").status=="peace")
 M.validate(d.s)
end
print("PASS street / gated street threats, independent sightings, escape, refusal and exact payment")

-- A fall over the quay edge must not count as an attributed combat loss,
-- even with a recent hit on the same NPC. A veto must keep its first cause.
do
 local W=require("ngd_live_world")
 local player={NGDArea=function()return "Northside" end}
 local c={player=player,player_key="V",position={x=-2085,y=2900,z=7.2},zone=1,combat=false,seconds=240}
 local flags={jobs=true,block=0,scans=0}
 function player:NGDGangBlock()
  flags.scans=flags.scans+1
  return flags.block
 end
 local world=W.new({})
 world.d.epoch=1
 function world:jobsClear()return flags.jobs end
 function world:world()return nil end
 function world:inspect(_,x)
  return {attached=true,record=true,pos={x=-2096.36,y=2911.85,z=-6.60},distance=21,
   dead=true,dead_flag=true,incapacitated=true}
 end
 local log={}
 local function group()
  local d=D.new(world,function(line)log[#log+1]=line end)
  d.enabled=true
  d.group={epoch=1,serial=5,ready=true,age=5,post={},personal="PE1",
   {key="TC1",attached=true,hit=true,hitAge=4},{key="ML1",attached=true}}
  return d
 end
 local d=group()
 d:update(c,nil,.25,false)
 assert(d.group.closing and d.state=="off deck" and not d.group[1].down)
 assert(log[1]:match("^off deck TC1 z=%-6%.6") and d.s.nodes.ML02.owner=="ML")
 flags.jobs=false
 d=group();log={}
 d:update(c,nil,.25,false)
 assert(d.state=="protected" and log[1]=="guard 5 jobs or mappins" and flags.scans==1)
 flags.jobs=true
 for _,reason in ipairs({"systems","safe area","prevention area","target component","foreign managed NPC",
  "quest or companion","dialogue or scene","bystander","noncivilian","unknown area status"}) do
  flags.block=flags.block+1
  d=group();log={}
  d:update(c,nil,.25,false)
  assert(d.state=="protected" and log[1]=="guard 5 "..reason and flags.scans==flags.block+1)
 end
 flags.block=0;c.slow=true
 d=group();log={}
 d:encounter(c,d.group,.25)
 assert(d.state=="protected" and log[1]=="guard 5 time dilation")
end
print("PASS street / deck height, no loss for a fall, first safety veto")
