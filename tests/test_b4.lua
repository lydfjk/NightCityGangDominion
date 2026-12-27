package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local U=require("ngd_front_menu")
local P=require("ngd_persistence")
local F=M.field
local trial=require("assault_scene")
local start,step,decide=trial.start,trial.step,trial.decide
local function reload(s)
 local copy=assert(P.decode(M,assert(P.encode(M,s,"b4",1)),"b4"))
 return copy,copy.active[s.front.source]
end
local total=0
local function test(name,f)f();total=total+1;print("PASS "..name) end
local function command(s,o,quiet)
 if o.mode=="squad" and o.phase>1 and o.raid.phase_turn==0 then return "reinforce",{confirm=true,lane="left"} end
 return decide(s,quiet)
end
local function flight()
 local s,c,o=start("BG01","squad")
 for i=1,30 do
  step(s,c,command(s,o,false))
  local b=M.battle(s)
  local d=b and b.arrivals.defense
  if d and d.mode=="av" then
   assert(b.arrivals.attack and b.arrivals.attack.mode=="ground")
   return s,c,o,o.raid.transports[b.inbound.defense],o.raid.transports[b.inbound.attack]
  end
 end
 error("no air response")
end
test("schema 10 mid-raid migration keeps the alarm, actions and phase",function()
 local f=assert(io.open("tests/fixtures/v10_checkpoint.dat","rb"))
 local s,m=P.decode(M,f:read("*a"),"legacy10");f:close()
 assert(m.migrated and m.from_version==10 and s.version==M.VERSION)
 local o=s.active[s.front.source]
 assert(o.raid.alarm==2 and #o.raid.transports==0 and o.phase==2 and #o.raid.log==1)
 step(s,U.context("ML01"),"cover");assert(M.validate(s))
end)
test("separate sites, confirmations, and rank requirement on a field request",function()
 -- The CLI's street and skirmish have no landing sites but still load normally.
 local world=M.new({ai=false,threat_level=3,seed=101})
 local street=U.context("TC02")
 world.player.profiles.TC.rep=-80
 for i=1,720 do if M.street(world,street,5) then break end end
 assert(world.front and world.front.kind=="ambush")
 M.leave_scene(world)
 local clash=assert(M.begin(world,"VA","6S02"))
 repeat M.step(world) until clash.elapsed>0
 local area=U.context(clash.node)
 assert(M.enter_battle(world,clash.id,area))
 area.lab_sector_loaded=false
 assert(M.check_scene(world,area).result=="interrupted" and F.used(world)==0)
 local s=M.new()
 local j=assert(M.career.offer_entry(s,"VA"));assert(M.career.accept(s,j) and M.career.resolve(s,j,true))
 for _,site in ipairs({"ML01","BG02","U1"}) do
  assert(not M.player_escalate(s,"VA",site,{confirm=true,scenario="aerie"}))
 end
 assert(not M.player_escalate(s,"VA","BG01",{scenario="aerie"}) and not next(s.active))
 for _,mode in ipairs({"participate","solo"}) do
  s=start("BG01",mode)
  assert(not M.battle_option(s,"reinforce",{confirm=true,lane="left"}))
 end
 s=start("BG01","squad")
 assert(not M.battle_option(s,"reinforce",{lane="left"}) and not M.battle_option(s,"reinforce",{confirm=true,lane="center"}))
end)
test("order pays for one transport and the exact wave, never duplicates the reservation",function()
 local s,c,o=start("ML01","squad")
 local f=s.factions.VA
 local cash,stock,slots=f.cash,f.supply,F.used(s)
 local cmd=M.battle_option(s,"reinforce",{confirm=true,lane="right"})
 assert(M.battle_turn(s,cmd,c))
 local t=o.raid.transports[1];local w=o.last.attack
 assert(t.original=="ground" and t.source~=o.node and w.id==t.deployment and w.units==t.units)
 assert(F.used(s)==slots+t.units+1 and not s.front.support and t.state=="enroute")
 assert(cash-f.cash==t.cash+w.cash and stock-f.supply==t.supply+w.supply)
 assert(not M.battle_turn(s,cmd,c) and not M.battle_option(s,"reinforce",{confirm=true,lane="left"}))
 assert(not F.plan(s,t.lease,{}) and not M.observe_casualty(s,t.lease,{},c))
 assert(not F.operation(s,M,o.id,"attack",1,c) and M.validate(s))
 step(s,c,"use",{object="gate",choice="force"})
 assert(t.state=="cancelled" and w.state=="released" and not s.field.leases[t.lease] and o.phase==2)
 assert(f.cash==cash-t.cash-w.cash and M.validate(s))
end)
test("concurrent air and road delivery survive reload and fight only after disembarking",function()
 local s,c,o,d,a=flight()
 local initial=F.used(s)
 assert(initial==12 and d.phase==3 and d.faction=="BG" and d.source~=o.node and d.duration==2)
 assert(d.due==a.due and not s.front.rearguard and not s.front.support)
 assert(not M.battle_option(s,"disrupt",{trip=a.id}))
 local old=M.battle_option(s,command(s,o,false))
 s,o=reload(s)
 assert(M.battle_turn(s,old,c) and not M.battle_turn(s,old,c))
 local v=M.battle(s)
 assert(v.arrivals.attack.state=="unloading" and v.arrivals.defense.eta==1 and F.used(s)==initial)
 s,o=reload(s)
 step(s,c,command(s,o,false))
 assert(s.front.support.arrival==a.id and s.front.rearguard.arrival==d.id)
 assert(F.used(s)==initial-2 and s.field.leases[d.lease].tactical.last_tick==0)
 local rear=s.front.rearguard.units[1];local ally=s.front.support.units[1]
 assert(rear.lane==d.lane and ally.lane==a.lane and ally.cover)
 step(s,c,command(s,o,false))
 assert(rear.last_action and ally.last_action and M.validate(s))
end)
test("a landed reservist has one permanent casualty even across a checkpoint",function()
 local s,c,o,d=flight()
 for i=1,2 do step(s,c,command(s,o,false)) end
 local soldier=s.front.rearguard.units[1]
 local roster=s.factions.BG.units
 for i=1,4 do
  if soldier.hp==0 then break end
  step(s,c,"rush",{target=soldier.id})
 end
 assert(soldier.hp==0 and o.casualties[soldier.id].origin~="temporary" and s.factions.BG.units==roster-1)
 s,o=reload(s)
 assert(s.personnel.BG.lost[soldier.id]==o.id and not M.battle_option(s,"rush",{target=soldier.id}))
 step(s,c,"leave",{confirm=true})
 assert(s.factions.BG.units==roster-1 and F.used(s)==0 and M.validate(s))
end)
test("air interference delays a specific flight once and consumes the hack cooldown",function()
 local s,c,o,d,a=flight()
 local due=d.due
 local cmd=assert(M.battle_option(s,"disrupt",{trip=d.id}))
 assert(M.battle_turn(s,cmd,c) and not M.battle_turn(s,cmd,c))
 assert(d.delayed and d.due==due+2 and a.due==due and s.front.v.hack==3)
 assert(not M.battle_option(s,"disrupt",{trip=d.id}))
 for i=1,3 do step(s,c,"cover");assert(M.validate(s)) end
 assert(d.state=="landed" and a.state=="landed" and s.front.v.hack==0)
end)
test("diversion keeps the passengers and price, no double charge or arrival",function()
 local s,c,o,d=flight()
 local f=s.factions.BG;local cash,supply=f.cash,f.supply
 c.lab_landing_verified=false
 step(s,c,"cover")
 assert(d.diverted and d.mode=="foot" and d.original=="av" and not s.field.leases[d.lease].carrier)
 assert(not s.front.rearguard and F.used(s)==11)
 s,o=reload(s)
 local t=o.raid.transports[s.front.inbound.defense]
 while t.state~="landed" do step(s,c,"cover");assert(s.front and s.front.turn<=t.due) end
 assert(t.id==d.id and t.deployment==d.deployment and s.front.rearguard.arrival==d.id)
 assert(s.factions.BG.cash==cash and s.factions.BG.supply==supply and M.validate(s))
end)
test("stale source, unsafe landing, interruption and voluntary retreat release all pending seats",function()
 for _,reason in ipairs({"source","site","pause","exit","cancel"}) do
  local s,c,o,d,a=flight()
  if reason=="source" then
   s.nodes[d.source].protected=true
   step(s,c,"cover");assert(d.state=="cancelled" and a.state~="cancelled")
  elseif reason=="site" then
   c.lab_drop_verified=false;step(s,c,"cover")
  elseif reason=="pause" then
   c.paused=true;assert(M.check_scene(s,c).result=="interrupted")
  elseif reason=="exit" then
   step(s,c,"leave",{confirm=true})
  else assert(M.cancel_operation(s,o.id,true)) end
  if s.front then M.leave_scene(s) end
  assert(d.state=="cancelled" and a.state=="cancelled" and not s.front and F.used(s)==0)
  assert(M.validate(s))
 end
end)
test("the same mission uses a road or walks in when flight checks are missing",function()
 for _,road in ipairs({true,false}) do
  local s,c,o=start("BG01","squad")
  c.lab_air_verified=nil;c.lab_road_verified=road
  local t
  for i=1,35 do
   step(s,c,command(s,o,false))
   for _,e in ipairs(o.raid.transports) do if e.side=="defense" and e.phase>=3 then t=e;break end end
   if t or not s.front then break end
  end
  assert(t and t.original==(road and "ground" or "foot") and t.live_allowed==false and M.validate(s))
 end
end)
test("insufficient funds, exhausted slots and a revoked command do not advance the turn",function()
 local s,c,o=start("BG01","squad",3,5)
 assert(F.used(s)==5 and not M.battle_option(s,"reinforce",{confirm=true,lane="left"}))
 s,c,o=start("BG01","squad")
 local cmd=assert(M.battle_option(s,"reinforce",{confirm=true,lane="left"}))
 s.factions.VA.supply=0
 assert(not M.battle_turn(s,cmd,c) and s.front.turn==0 and not next(o.raid.transports))
 s.factions.VA.supply=50
 c.lab_drop_verified=false
 assert(not M.battle_turn(s,cmd,c) and s.front.turn==0 and o.waves.attack==0)
 c.lab_drop_verified=true;s.player.rank=3
 local report=M.battle_turn(s,cmd,c)
 assert(report.result=="interrupted" and report.turns==0 and F.used(s)==0 and o.waves.attack==0)
end)
test("tampered timing, vehicle, cost, seats and binding rejected on restore",function()
 local s,c,o,d=flight()
 for _,field in ipairs({"due","mode","seats","supply","deployment","id","live_allowed"}) do
  local snap=M.snapshot(s)
  local t=snap.active[o.id].raid.transports[s.front.inbound.defense]
  t[field]=field=="due" and d.due+1 or field=="live_allowed" and true or 0
  assert(not pcall(M.restore,snap),field)
 end
 local snap=M.snapshot(s);snap.field.leases[d.lease].carrier=nil
 assert(not pcall(M.restore,snap))
end)

test("high level guard absorbs one shot for a wounded elite, then must recover",function()
 local B=require("ngd_battle")
 for _,level in ipairs({2,3}) do
  local ai=M.tactics.new({{id="guard",role="command_guard"},{id="elite",role="elite_max_tier"}},{faction="BG",phase=4,level=level})
  local l={id="g",tactical=ai,status="reserved",faction="BG"}
  local s={field={leases={g=l}}}
  local b={kind="aerie",turn=1,actions={},v=B.player(),losses={attack=0,defense=0},maneuvers=0,defense=B.group(l)}
  local guard,elite=b.defense.units[1],b.defense.units[2]
  elite.hp=35;elite.pinned=true
  B.round(s,b,{action="fire",target="elite"})
  if level==3 then
   assert(b.screened=="guard" and guard.hp==23 and elite.hp==35 and guard.ammo==6)
   b.turn=2;B.round(s,b,{action="fire",target="elite"})
   assert(not b.screened and elite.hp==0 and guard.hp==23)
  else assert(not b.screened and guard.hp==100 and elite.hp==0) end
 end
end)
test("matched assaults test all phases, paid transport, player choices and weak garrisons",function()
 local n,won,weakwon,intact,by_level=0,0,0,0,{0,0,0}
 local drops={av=0,ground=0,foot=0}
 local function play(node,mode,level,quiet,weak)
  local s,c,o=start(node,mode,level,mode=="squad" and 12 or node=="ML01" and 6 or 9,weak)
  local low=false
  while s.front do
   local b=s.front
   assert(b.turn<75 and F.used(s)<=s.npc_cap)
   if b.v.blackout then low=true end
   local cmd=assert(M.battle_option(s,command(s,o,quiet)))
   local lines,btn=U.draw(M,s);local chosen
   for _,item in ipairs(btn) do
    local e=item.cmd
    if e.action==cmd.action and e.target==cmd.target and e.choice==cmd.choice and e.lane==cmd.lane then chosen=e end
   end
   assert(chosen and #lines>0,cmd.action)
   assert(M.battle_turn(s,chosen,c))
   assert(M.validate(s))
  end
  for _,t in ipairs(o.raid.transports) do
   assert(t.state=="cancelled" or t.state=="landed")
   if t.state=="landed" then drops[t.mode]=drops[t.mode]+1 end
   if t.original=="av" then assert(not weak and node=="BG01" and t.phase>=3 and not (quiet and t.phase==4)) end
  end
  local success=o.status=="won"
  assert(F.used(s)==0 and (not success or #o.raid.log==8 and s.metrics.capture==1))
  if not success then assert(not s.metrics.capture) end
  if success and quiet then assert(low) end
  if level==3 and not weak and node=="BG01" and mode~="solo" then
   print("B4_HQ mode="..mode.." quiet="..tostring(quiet).." status="..o.status.." turns="..s.last_battle.turns.." hp="..s.last_battle.hp)
  end
  if mode=="solo" then
   if success then if weak then weakwon=weakwon+1 else intact=intact+1 end end
  else
   by_level[level]=by_level[level]+(success and 1 or 0)
  end
  n=n+1;if success then won=won+1 end
 end
 for _,node in ipairs({"ML01","BG01"}) do
  for level=1,3 do for _,quiet in ipairs({false,true}) do
   for _,mode in ipairs({"participate","solo","squad"}) do play(node,mode,level,quiet,false) end
   play(node,"solo",level,quiet,true)
  end end
 end
 print(string.format("B4_BALANCE runs=%d won=%d solo_intact=%d solo_weak=%d allied=%d/%d/%d ground=%d air=%d foot=%d",
  n,won,intact,weakwon,by_level[1],by_level[2],by_level[3],drops.ground,drops.av,drops.foot))
 assert(n==48 and weakwon>intact and drops.ground>0 and drops.av>0 and drops.foot>0)
 assert(by_level[3]>0 and by_level[3]<by_level[1])
end)
print("TOTAL B4 "..total.." PASS")
