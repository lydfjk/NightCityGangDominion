package.path="engine/pilot/?.lua;game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local D,S,A=M.records,M.sortie,M.tactics
local scene=require("field_scene")
local X=require("ngd_exercise")
local Team=require("ngd_team")
local count=0
local function test(txt,f) f();count=count+1;print("PASS "..txt) end
local function v(x,y,z)return {x=x,y=y,z=z or 0} end
local function setup()
 local _,player,w,ui,d=scene()
 local api=d.api
 local camera={}
 function camera:GetActiveCameraForward()return v(0,1) end
 function camera:GetActiveCameraRight()return v(1,0) end
 function camera:ProjectPoint()return v(-.1,.1,1) end
 api.Game.GetCameraSystem=function()return camera end
 function player:IsInCombat()return self.fighting==true end
 local fields,known={},{}
 for _,row in ipairs(D.rows) do
  known[row.id]=true
  fields[row.id..".affiliation"]=row.group
  fields[row.id..".rarity"]=row.rarity
  fields[row.id..".characterType"]=row.kind
 end
 function api.TweakDB:GetRecord(id)if known[id] then return {} end end
 function api.TweakDB:GetFlat(name)return fields[name] end
 api.WorldPosition={new=function()return {SetVector4=function(self,p)self.pos=p end}end}
 api.AIPositionSpec={new=function()return {SetWorldPosition=function(self,q)self.pos=q.pos end}end}
 api.AIMoveToCommand={new=function()return {}end}
 api.moveMovementType={Run="run"}
 api.gamedataNPCHighLevelState={Combat=2}
 local create=w.CreateEntity
 w.attached=true;w.commands={}
 function w:CreateEntity(spec)
  local k=create(self,spec)
  local npc=self.entities[k];npc.pos=spec.position
  function npc:GetWorldPosition()return self.pos end
  function npc:IsDead()return self.dead==true end
  function npc:IsDeadNoStatPool()return self.flag==true end
  function npc:IsIncapacitated()return self.down==true end
  function npc:GetHighLevelStateFromBlackboard()return player.fighting and not self.passive and 2 or 0 end
  function npc:GetAIControllerComponent()return self end
  function npc:SendCommand(cmd)
   assert(cmd.movementType=="run" and cmd.ignoreNavigation==false and cmd.finishWhenDestinationReached)
   w.commands[#w.commands+1]=k
   self.goal=cmd.movementTarget.pos
   if w.reject then return false end
  end
  return k
 end
 local team=Team.new(d,function()end)
 local x=X.new(team,d,function()end)
 assert(not x:preview(1,1))
 team.session.passed[2]=true
 return x,w,player,fields,ui
end
local function start(x,w,index,n)
 assert(x:preview(index,n) and not x:start(false) and x:start(true))
 assert(not x:start(true) and not x:preview(index,n) and x.team:used()==n)
 x:update(.1)
 assert(x.task.state=="ready")
 for i=1,n do
  assert(x:advance() and not x:advance())
  local p=x.team.slots[i]
  assert(w.commands[#w.commands]==p.id)
  x:update(.5);assert(x.task.arrived==i-1)
  local npc=w.entities[p.id];npc.pos=npc.goal
  x:update(.25);assert(x.task.arrived==i-1)
  x:update(.1);assert(x.task.arrived==i)
 end
 assert(x.task.state=="formed")
end
local function clear(x,w)
 w.entities={};x:update(.1);assert(x.team:used()>0);x:update(.1)
 assert(x.team:used()==0 and x.state=="idle")
 for i=1,5 do x:update(1) end
end
local function solo(x,w)
 assert(not x:preview(1,2))
 start(x,w,1,1)
 assert(not x:contact(true) and x:complete() and not x:preview(1,2))
 clear(x,w);assert(x.verified[D.rows[1].id] and x.run.supply==11)
end
test("27 offline references, exact runtime fields and gated roles across all factions",function()
 local x,w,p,fields=setup()
 local seen={}
 for _,row in ipairs(D.rows) do
  assert(M.archetypes.profile(row.faction,row.role).candidate==row.id)
  assert(not row.auto_spawn and not row.combat_verified and not seen[row.id] and x.driver:audit(row))
  seen[row.id]=true
 end
 assert(#D.rows==27)
 for _,fid in ipairs(M.registry.ids) do assert(D.get(fid,"standard")) end
 fields[D.rows[1].id..".affiliation"]="Factions.Unrelated"
 assert(not x:preview(1,1) and w.calls==0)
 assert(not x:preview(2,1))
end)
test("mixed pairs with exact per-slot records, paid staged reinforcements and no double dispatch",function()
 local x,w=setup();solo(x,w)
 assert(not x:preview(2,1))
 x.run=nil
 start(x,w,2,1);assert(x:complete());clear(x,w)
 for wave=2,3 do
  start(x,w,2,2)
  assert(x.team.slots[1].drill.id~=x.team.slots[2].drill.id and x.run.waves==wave)
  assert(x:complete() and not x:preview(2,2));clear(x,w)
 end
 assert(x.run.supply==1 and not x:preview(2,2) and w.calls==6 and w.removed==6)
end)
test("both confirmed losses require live evidence, not a disappearing or downed actor",function()
 local x,w,p=setup();solo(x,w)
 start(x,w,1,2)
 assert(not x:contact(false) and x:contact(true))
 local a,b=w.entities[92],w.entities[93]
 p.fighting=true;w.attitude="hostile";x:update(.1)
 a.down=true;b.flag=true;x:update(.1);assert(#x.task.losses==0)
 b.dead=true;x:update(.1);b.dead=false;x:update(.1);assert(#x.task.losses==0)
 b.dead=true;a.dead=true;a.flag=true
 x:update(.1);assert(#x.task.losses==0);x:update(.1)
 assert(x.state=="closing" and #x.task.losses==2 and x.team:used()==2)
 w.entities[92]=nil;x:update(.1);x:update(.1)
 assert(x.team:used()==1 and not x:preview(1,2) and #x.reports==1)
 p.fighting=false;w.attitude=nil;clear(x,w)
 local r=x.reports[2]
 assert(r.engaged and r.losses[1].actor=="92" and r.losses[2].actor=="93" and x.run.losses==2)
 start(x,w,1,2);assert(x.task.units[1].actor=="94" and x.run.waves==3)
 x:close("recall");clear(x,w)
 assert(x.run.losses==2 and #x.reports[3].losses==0)
end)
test("member survives first casualty, no death from streaming loss or transient flag",function()
 local x,w,p=setup();solo(x,w);start(x,w,1,2)
 assert(x:contact(true));p.fighting=true;w.attitude="hostile";x:update(.1)
 w.entities[92].dead=true;w.entities[92].flag=true;x:update(.1);x:update(.1)
 assert(x.task.state=="contact" and #x.task.losses==1)
 w.entities[92]=nil;x:update(.1);x:update(.1)
 assert(x.team:used()==1 and not x:preview(1,2))
 w.entities[93]=nil;x:update(.1)
 assert(x.state=="closing" and #x.task.losses==1)
 x:update(.1);assert(x.state=="idle" and x.run.losses==1)
end)
test("movement timeout, blocked navigation, controller refusal and changed owner fail closed",function()
 for _,kind in ipairs({"timeout","blocked","reject","owner","range","session","menu","foreign combat"}) do
  local x,w,p,_,ui=setup()
  assert(x:preview(1,1) and x:start(true));x:update(.1)
  if kind=="blocked" then x.driver.api.Game.GetNavigationSystem().blocked=true end
  if kind=="reject" then w.reject=true end
  if kind=="owner" then w.entities[91].tag="foreign" end
  if kind=="session" then x.driver.epoch=2 end
  if kind=="menu" then ui.menu=true end
  if kind=="foreign combat" then p.fighting=true end
  if kind=="range" then w.entities[91].pos=v(99,99) end
  x:advance()
  for i=1,13 do x:update(1) end
  assert(x.state=="closing" and not x.verified[D.rows[1].id] and #x.task.losses==0,kind)
  if kind=="owner" then assert(w.removed==0 and #w.commands==0 and x.team:used()==1) end
  if kind=="timeout" then assert(x.task.arrived==0 and x.task.orders==1) end
 end
end)
test("bad identity, frame replay, wrong record, stale coordinates and nonfatal defeat",function()
 local x,w=setup();solo(x,w);start(x,w,1,2)
 local t=x.task
 local tick=t.tick
 local f={id=t.id,tick=tick+1,combat=false,dt=.1,actors={}}
 for _,u in ipairs(t.units) do
  f.actors[u.actor]={pos=u.pos,owned=true,attached=true,record=u.record,hostile=false,dead=false,dead_flag=false,incapacitated=true}
 end
 assert(x:contact(true));f.actors.other={}
 assert(not S.observe(t,f));f.actors.other=nil
 f.actors["92"].record="wrong";assert(not S.observe(t,f));f.actors["92"].record=t.units[1].record
 local pos=f.actors["92"].pos;f.actors["92"].pos=v(0/0,0);assert(not S.observe(t,f));f.actors["92"].pos=pos
 f.tick=tick;assert(not S.observe(t,f) and t.tick==tick);f.tick=tick+1
 assert(S.observe(t,f)=="stopped" and t.reason=="incapacitated" and #t.losses==0)
end)
test("contact withdrawal is navigation gated, once per actor and needs displacement",function()
 local x,w,p=setup();solo(x,w);start(x,w,1,2)
 assert(x:contact(true) and not x:withdraw(1))
 p.fighting=true;w.attitude="hostile";w.entities[92].passive=true;x:update(.1)
 assert(not x.task.units[1].engaged and not x:withdraw(1) and x.task.units[2].engaged)
 w.entities[92].passive=false;x:update(.1)
 local nav=x.driver.api.Game.GetNavigationSystem()
 nav.blocked=true;assert(not x:withdraw(1));nav.blocked=false
 assert(x:withdraw(1) and not x:withdraw(1))
 local t=x.task;local a=w.entities[92]
 x:update(.5);assert(t.orders==3 and t.arrived==2)
 a.pos=a.goal;x:update(.25);x:update(.25)
 assert(t.arrived==3 and t.units[1].fallback.result=="arrived")
 assert(x:withdraw(2));local b=w.entities[93];b.dead=true;b.flag=true
 x:update(.1);x:update(.1);assert(t.arrived==3 and #t.losses==1 and not x:withdraw(2))
end)
test("all candidate pairs execute both movements in fixture and reset between sessions",function()
 local x,w=setup()
 for index,row in ipairs(D.rows) do
  x.run=nil
  start(x,w,index,1);assert(x:complete());clear(x,w)
  start(x,w,index,2);assert(x.task.units[1].record==row.id and x.task.units[2].record==D.get(row.faction,"standard").id)
  assert(x:complete());clear(x,w)
 end
 assert(w.calls==81 and w.removed==81 and #w.commands==81)
 x:suspend("load");assert(not x.run and not next(x.verified) and not x:preview(1,2))
end)
test("small paid final teams prioritize elite, retain legacy costs and guard uniqueness",function()
 local roles={"command_guard","standard","heavy","elite_implant_tier","elite_max_tier"}
 local old=A.wave_roster(roles,2,4)
 local team=A.wave_roster(roles,2,4,2)
 assert(old[2].role=="standard" and team[1].role=="command_guard" and team[2].role=="elite_implant_tier")
 local cash,supply=M.archetypes.price(team);assert(cash==6 and supply==4)
 assert(not pcall(A.wave_roster,roles,2,4,3))
end)
test("paired flank and covering shooter execute with no special stat bonuses",function()
 local arena=require("arena")
 local roster={{id="mob",role="elite_implant_tier"},{id="anchor",role="heavy"}}
 local ai=A.new(roster,{level=3,faction="ML",phase=3})
 local s={seed=13,target={lane="A",hp=1},units={},actions=0,policy="cover",metrics={},skill=1}
 for _,u in ipairs(roster) do s.units[u.id]={lane="A",hp=1,ammo=1,in_cover=false,suppressed=false,role=u.role} end
 s.units.anchor.in_cover=true
 local f,act,visible,rng=arena.observation(s,roster,1)
 local plan=assert(A.plan(ai,f))
 assert(plan.maneuver.mover=="mob" and plan.maneuver.cover=="anchor")
 arena.resolve(s,roster,plan,act,visible,rng)
 assert(s.metrics.pressure==1 and s.metrics.burst_move==1 and s.units.mob.lane=="B" and s.units.anchor.ammo<1)
end)
test("one covered shooter takes a visible crossing, no handoff through a blind interval",function()
 local roster={{id="a",role="veteran"},{id="b",role="standard"}}
 local a=A.new(roster,{level=3,faction="VA"})
 local function observe(tick,visible)
  local f={tick=tick,units={},synthetic=true,scene_verified=true,protected=false,target_visible=visible}
  if visible then f.target_lane="A";f.target_action="relocate" end
  for _,r in ipairs(roster) do
   f.units[r.id]={alive=true,hp=1,ammo=1,lane="A",in_cover=true,suppressed=false,can_move=true,
    can_engage=visible,can_reload=true,can_cover=true,can_interfere=false,can_retreat=true,can_support=true}
  end
  return assert(A.plan(a,f)).actions
 end
 assert(observe(1,true)[1].action=="track")
 local actions=observe(2,true)
 assert(actions[1].action=="intercept" and actions[2].action=="track")
 observe(3,false)
 for _,action in ipairs(observe(4,true)) do assert(action.action=="track") end
end)
test("CET panel drives B1 to B2, no auto deployment and clean interruption on travel",function()
 local x,w=setup()
 for k,value in pairs(x.driver.api) do _G[k]=value end
 local handlers,travel,click,found={},nil,nil,false
 registerForEvent=function(k,fn)handlers[k]=fn end
 Observe=function(k,_,fn)if k=="FastTravelSystem" then travel=fn end end
 ImGuiWindowFlags={AlwaysAutoResize=1}
 local depth=0
 ImGui={Begin=function()depth=depth+1;return true end,End=function()depth=depth-1 end,
  Text=function()end,Button=function(label)
   if click==label then click=nil;found=true;return true end
   return false
  end}
 local function button(label)
  found=false;click=label;handlers.onDraw();assert(depth==0)
  return found
 end
 dofile("engine/pilot/init.lua")
 handlers.onInit();handlers.onOverlayOpen()
 assert(not button("Preview solo movement") and w.calls==0)
 for n=1,2 do
  assert(button("Check record and scene (read only)"))
  assert(button(n==1 and "Preview ONE visible scout" or "Preview TWO visible scouts"))
  assert(button("Confirm clear site | request "..n.." visible"))
  for i=1,6 do handlers.onUpdate(1) end
  w.entities={};handlers.onUpdate(.1);handlers.onUpdate(.1)
 end
 assert(button("Preview solo movement") and w.calls==3)
 assert(button("Confirm empty lanes | spawn 1 | cost 1"));handlers.onUpdate(.1)
 assert(button("Advance unit 1"))
 local u=w.entities[94];u.pos=u.goal
 handlers.onUpdate(.2);handlers.onUpdate(.2)
 assert(button("Finish movement drill"))
 w.entities={};handlers.onUpdate(.1);handlers.onUpdate(.1)
 for i=1,5 do handlers.onUpdate(1) end
 assert(button("Preview reinforcement pair") and button("Confirm empty lanes | spawn 2 | cost 2"))
 handlers.onUpdate(.1);travel();assert(w.calls==6 and w.removed==6)
 w.entities={};handlers.onUpdate(.1);handlers.onUpdate(.1)
 assert(not button("Preview solo movement") and not button("Advance unit 1"))
 handlers.onShutdown()
end)
print("TOTAL B2 "..count.." PASS")
