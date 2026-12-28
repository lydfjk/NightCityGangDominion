package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local function context(node)
 return {identity_verified=true,checkpoint_id="b3",session_id="stage",game_seconds=0,free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,
  player_alive=true,scene_verified=true,quest_protected=false,safe_zone=false,native_encounter=false,
  loading=false,paused=false,fast_travel=false,menu_open=false,in_combat=false,
  lab_spawn_verified=true,spawn_out_of_view=true,spawn_navmesh_verified=true,spawn_quest_clear=true,
  geo_verified=true,lab_geometry=true,node_id=node,implant_value=1,street_risk=.9,night=true}
end
local function join(s,fid)
 local id=assert(M.career.offer_entry(s,fid))
 assert(M.career.accept(s,id) and M.career.resolve(s,id,true))
end
local function arrive(s,o)
 repeat M.step(s) until o.elapsed>0
end
local function run(s,c,k,args)
 local b=s.front;local e=args or {}
 e.id=b.id;e.hour=s.hour;e.node=b.node;e.action=k;e.phase=b.phase;e.tick=b.turn+1;e.synthetic=true
 return M.battle_turn(s,e,c)
end
local function assault(weak,mode,cap)
 local s=M.new({ai=false,npc_cap=cap or 6,tactical_level=3})
 if weak then M.fixture_weaken(s,"ML","TC") end
 join(s,"VA")
 local c=context("ML01")
 local o=assert(M.player_escalate(s,"VA",c.node_id,{scenario="relay9",mode=mode,confirm=true,allow_extinction=weak}))
 arrive(s,o)
 assert(M.enter_battle(s,o.id,c))
 return s,c,o
end
local function decide(s,quiet)
 local b=M.battle(s)
 local goal=b.objective
 local lane=goal.lane or (goal.action=="gate" and (quiet and "left" or "center") or (quiet and "center" or "left"))
 if b.v.hp<=55 and b.v.meds>0 then if not b.v.obscured and b.v.smoke>0 then return "smoke" end;return "heal" end
 if b.v.lane~=lane then return "move",{lane=lane} end
 for _,slot in ipairs({"defense","rearguard"}) do for _,u in ipairs(b[slot] and b[slot].units or {}) do
  if u.hp>0 and not u.left and not u.jammed and (u.lane==lane or goal.action=="transfer" and u.role=="command_guard")
    and not (goal.action=="gate" and not quiet) then
   if b.v.hack==0 then return "hack",{target=u.id} end
   if b.v.ammo==0 then return "reload" end
   return "rush",{target=u.id}
  end
 end end
 local choice=goal.action=="gate" and (quiet and "bypass" or "force") or goal.action=="generator" and (quiet and "cut" or "salvage") or nil
 return "use",{object=goal.action,choice=choice}
end
local count=0
local function test(name,f)f();print("PASS "..name);count=count+1 end
local F,H,P=M.field,M.threats,require("ngd_persistence")
local Menu=require("ngd_front_menu")
local function reload(s)
 return assert(P.decode(M,assert(P.encode(M,s,"b3",1)),"b3"))
end
local function street(kind,seed)
 local s=M.new({ai=false,seed=seed or 99,threat_level=3,npc_cap=6})
 local c=context("TC02")
 s.player.personal_cash=70;s.player.profiles.TC.rep=-80
 for name in pairs(s.threats.by_kind) do if name~=kind then s.threats.by_kind[name]=1e8 end end
 for i=1,10000 do if M.street(s,c,5) then return s,c end end
 error("no dynamic event")
end
local function clash(cap)
 local s=M.new({ai=false,npc_cap=cap or 6})
 local o=assert(M.begin(s,"VA","6S02"));arrive(s,o)
 return s,context(o.node),o
end
test("schema 9 migration with active skirmish, both sides, replay prevention",function()
 local f=assert(io.open("tests/fixtures/v09_checkpoint.dat","rb"))
 local data=f:read("*a");f:close()
 local s,meta=P.decode(M,data,"legacy_v9")
 assert(meta.migrated and meta.from_version==9 and s.front_serial==0)
 local id,o=next(s.active)
 local c=context(o.node)
 assert(M.enter_battle(s,id,c) and not M.enter_battle(s,id,c))
 local cmd=M.battle_option(s,"watch")
 assert(M.battle_turn(s,cmd,c) and not M.battle_turn(s,cmd,c))
 local again=reload(s)
 assert(not M.battle_turn(again,cmd,c) and M.validate(again))
end)
test("hostile district scrutiny to autonomous attack, survival, cooldown and cleanup",function()
 local s,c=street("territorial_patrol")
 local before=s.threats.attention
 assert(before>0 and M.battle(s).stage=="warning")
 assert(not run(s,c,"fire") and s.front.turn==0)
 for i=1,4 do assert(run(s,c,"wait")) end
 assert(M.battle(s).stage=="combat" and s.front.v.hp<100 and s.threats.metrics.ambush==1)
 assert(s.front.received==100-s.front.v.hp and s.front.defense.units[1].aimed_at_v)
 assert(not M.battle_option(s,"leave",{confirm=true}) and not M.battle_option(s,"move",{lane=s.front.v.lane}))
 assert(s.player.profiles.TC.rep==-80)
 local cmd=M.battle_option(s,"rush")
 local old=reload(s)
 for i=1,12 do
  local r=assert(run(s,c,s.front.v.ammo>0 and "rush" or "reload"))
  if r.result then break end
 end
 assert(not s.front and s.last_battle.result=="repelled" and F.used(s)==0 and not M.battle_turn(s,cmd,c))
 for i=1,17 do assert(not M.street(s,c,5)) end
 assert(s.nodes.TC02.owner=="TC" and not s.metrics.capture and not s.metrics.diplomacy)
 assert(run(old,c,"flee").stage=="pursuit")
 for i=1,3 do assert(run(old,c,"hide").unseen==i) end
 assert(run(old,c,"hide"))
 assert(old.last_battle.result=="escaped" and F.used(old)==0)
end)
test("Scavengers outside their own territory, pursuit, voluntary escalation only once",function()
 local s,c=street("scavenger_hunt")
 assert(M.battle(s).stage=="tracking" and s.nodes[c.node_id].owner~="SC")
 assert(run(s,c,"fight") and s.player.profiles.SC.rep==-3)
 assert(run(s,c,"flee") and run(s,c,"fight") and s.player.profiles.SC.rep==-3)
 local hp=s.front.v.hp
 assert(run(s,c,"smoke") and s.front.v.hp==hp)
 assert(run(s,c,"cover") and s.front.v.hp==hp)
 c.native_encounter=true;assert(run(s,c,"cover").result=="interrupted")
 assert(F.used(s)==0 and not s.threats.active and M.validate(s))
end)
test("street demand exact amount or refusal, no twelfth faction and no replay",function()
 local s,c=street("street_crime")
 local i=M.battle(s);assert(i.stage=="demand" and not i.defense.faction)
 local clone=reload(s)
 assert(not run(s,c,"pay",{confirm=true,amount=i.quote-1}) and not run(s,c,"pay",{amount=i.quote}))
 local cmd=M.battle_option(s,"pay",{confirm=true,amount=i.quote})
 assert(M.battle_turn(s,cmd,c).result=="paid" and s.player.personal_cash==70-i.quote)
 assert(not M.battle_turn(s,cmd,c) and F.used(s)==0)
 assert(run(clone,c,"refuse").stage=="combat" and clone.player.personal_cash==70)
 assert(#M.registry.ids==11 and not clone.metrics.diplomacy)
end)
test("context loss and changed diplomacy clear both teams without converting a clash",function()
 local s,c,o=clash(1)
 assert(not M.enter_battle(s,o.id,c) and F.used(s)==0)
 for _,reason in ipairs({"session","menu","location","weak","combat"}) do
  s,c,o=clash()
  assert(M.enter_battle(s,o.id,c))
  if reason=="session" then c.session_id="different"
  elseif reason=="menu" then c.menu_open=true
  elseif reason=="location" then c.node_id="VA01"
  elseif reason=="weak" then s.factions["6S"].crisis=true
  else c.in_combat=true end
  assert(run(s,c,"watch").result=="interrupted" and not s.front and F.used(s)==0 and s.active[o.id])
  M.step(s,3)
  assert(not s.active[o.id] and s.nodes[o.node].owner=="6S" and not s.metrics.capture)
 end
end)
test("two AI squads resolve a street battle, optional intervention has no strategic authority",function()
 for _,side in ipairs({"attack","defense","watch"}) do
  local s,c,o=clash()
  local a,d=s.factions.VA.units,s.factions["6S"].units
  local rep=side=="defense" and "VA" or "6S"
  assert(M.enter_battle(s,o.id,c))
  assert(not run(s,c,"assist",{side=side}) and not run(s,c,"fire"))
  local cmd=M.battle_option(s,"watch")
  if side~="watch" then assert(run(s,c,"assist",{side=side,confirm=true}) and s.player.profiles[rep].rep==-3) end
  while s.front do
   if s.front.turn==2 then s=reload(s) end
   assert(run(s,c,side=="watch" and "watch" or s.front.v.ammo>0 and "rush" or "reload"))
  end
  local result=s.completed[o.id].local_result
  assert(result.actions.engage and result.turns<=18 and s.metrics.skirmish_resolved==1 and F.used(s)==0)
  if side~="watch" then assert(result.result==side) end
  assert(not M.battle_turn(s,cmd,c) and s.factions.VA.units==a and s.factions["6S"].units==d)
  assert(s.nodes[o.node].owner=="6S" and M.relation(s,"VA","6S").status=="peace" and not s.metrics.capture)
 end
end)
test("Relay Nine requires the correct faction, headquarters, confirmation and real steps in order",function()
 local s=M.new({ai=false});join(s,"VA")
 local cash=s.factions.VA.cash
 assert(not M.player_escalate(s,"VA","ML02",{scenario="relay9",confirm=true}))
 assert(not M.player_escalate(s,"VA","ML01",{scenario="relay9"}))
 assert(s.factions.VA.cash==cash and not s.metrics.diplomacy)
 local c,o;s,c,o=assault(false,"participate")
 assert(not run(s,c,"use",{object="link"}) and not run(s,c,"use",{object="gate",choice="bypass"}))
 assert(not M.observe_operation(s,s.front.defense.lease,{kind="zone",held=true},c))
 local old=M.battle_option(s,"use",{object="gate",choice="force"})
 assert(M.battle_turn(s,old,c) and o.phase==2 and o.raid.alarm==2 and not M.battle_turn(s,old,c))
 assert(not run(s,c,"use",{object="transfer"}))
 local bad=M.snapshot(s);bad.active[o.id].raid.log[1].choice="bypass"
 assert(not pcall(M.restore,bad))
 bad=M.snapshot(s);bad.front.defense.units[1].role="alien"
 assert(not pcall(M.restore,bad))
 assert(run(s,c,"leave",{confirm=true}).result=="withdrawn" and o.status=="lost" and F.used(s)==0)
end)
test("unattended named assault never wins by timers, stalled relief stops on failure",function()
 local s,c,o=assault(false,"solo")
 M.step(s,13)
 local waves=o.waves.defense
 M.step(s,4)
 assert(not s.front and o.status=="lost" and not s.metrics.capture and o.waves.defense==waves and F.used(s)==0)
end)
test("all eight interactions through playable menu, reinforcements, save and one-time control",function()
 local s,c,o=assault(false,"participate")
 local id=o.id
 local seen,peak={},0
 local cmd
 while s.front do
  local b=s.front
  assert(b.turn<55)
  local _,buttons=Menu.draw(M,s)
  local k,arg=decide(s,false);cmd=M.battle_option(s,k,arg)
  assert(cmd,k)
  local chosen
  for _,button in ipairs(buttons) do
   local q=button.cmd
   if q.action==k and q.target==cmd.target and q.lane==cmd.lane and q.object==cmd.object and q.choice==cmd.choice then chosen=q end
  end
  assert(chosen,"missing menu choice "..k)
  if not seen[b.phase] then
   local required=({"heavy","elite_max_tier","elite_implant_tier","command_guard"})[b.phase]
   for _,u in ipairs(b.defense.units) do if u.role==required then seen[b.phase]=true end end
   assert(seen[b.phase],"missing specialist "..required)
   s=reload(s)
  end
  peak=math.max(peak,F.used(s))
  assert(M.battle_turn(s,chosen,c));assert(M.validate(s))
  if s.front and s.front.rearguard then s=reload(s) end
 end
 o=s.completed[id]
 assert(o.status=="won" and #o.raid.log==8 and o.raid.sorties>=1 and o.raid.visits==1 and o.phase==4)
 assert(s.nodes.ML01.state=="stabilizing" and s.nodes.ML01.stable_owner=="ML" and s.factions.ML.crisis)
 assert(s.metrics.capture==1 and s.metrics.bastion_lost==1 and F.used(s)==0 and peak<=s.npc_cap)
 assert(s.player.personal_cash==60 and not M.battle_turn(s,cmd,c))
 local waves=o.waves.defense
 for _,w in ipairs(o.reinforcements.history) do assert(w.state=="released") end
 print("RELAY9 turns="..s.last_battle.turns.." hp="..s.last_battle.hp.." peak="..peak.." waves="..waves.." reserve="..o.raid.sorties)
 s=reload(s);M.step(s,8)
 assert(s.nodes.ML01.stable_owner=="VA" and s.metrics.capture==1 and s.player.personal_cash==60 and s.completed[id].waves.defense==waves)
end)
test("prepared solo can prevail, same direct approach to intact headquarters fails",function()
 for _,weak in ipairs({false,true}) do
  local s,c,o=assault(weak,"solo")
  while s.front do
   assert(not s.front.attack and s.front.turn<70)
   assert(run(s,c,decide(s,false)))
  end
  assert((o.status=="won")==weak and F.used(s)==0)
  assert((s.factions.ML.state=="dispersed")==weak)
  print("RELAY_SOLO prepared="..tostring(weak).." status="..o.status.." turns="..s.last_battle.turns.." hp="..s.last_battle.hp)
 end
end)
test("silent route, field interruption and return preserve the same objective and wounds",function()
 local s,c,o=assault(false,"participate")
 for i=1,12 do
  if o.phase==2 then break end
  assert(run(s,c,decide(s,true)))
 end
 assert(o.phase==2 and o.raid.alarm==0)
 local hp=s.front.v.hp
 c.paused=true;assert(M.check_scene(s,c).result=="interrupted")
 c.paused=false;assert(not M.enter_battle(s,o.id,c))
 M.step(s)
 assert(M.enter_battle(s,o.id,c) and o.phase==2 and s.front.v.hp==hp)
 assert(o.raid.visits==2 and #o.raid.log==1)
end)
test("waiting allows two additional paid waves and zero free phase progress",function()
 local s,c,o=assault(false,"participate")
 local start=s.factions.ML.supply
 for i=1,18 do
  local b=s.front
  assert(run(s,c,M.battle_option(s,"rush") and "rush" or b.v.ammo<6 and "reload" or "cover"))
  assert(M.validate(s))
 end
 assert(o.raid.relief==2 and o.waves.defense==3 and o.phase==1 and o.progress==0 and o.raid.done==0)
 local cost=0
 for _,w in ipairs(o.reinforcements.history) do if w.seq>1 then cost=cost+w.supply end end
 assert(start-s.factions.ML.supply==cost and cost>0 and o.reinforcements.history[1].state=="released")
 s=reload(s);s.factions.ML.supply=0
 for i=1,10 do assert(run(s,c,M.battle_option(s,"rush") and "rush" or "cover")) end
 assert(s.active[o.id].waves.defense==3)
 assert(run(s,c,"leave",{confirm=true}).result=="withdrawn" and F.used(s)==0)
end)
test("implant evasive burst changes a rush outcome, needs sight and cannot repeat",function()
 local B=require("ngd_battle")
 for _,level in ipairs({2,3}) do
  local ai=M.tactics.new({{id="elite",role="elite_implant_tier"}},{faction="ML",phase=4,level=level})
  local l={id="solo",tactical=ai,status="reserved",faction="ML"}
  local s={field={leases={solo=l}}}
  local b={turn=1,kind="relay9",v=B.player(),defense=B.group(l),actions={},maneuvers=0,losses={attack=0,defense=0}}
  b.v.lane="left"
  B.round(s,b,{action="rush"})
  local elite=b.defense.units[1]
  if level==3 then
   assert(b.evaded=="elite" and b.v.lane=="left" and elite.lane=="center" and elite.hp==100 and ai.cooldowns.elite.special>2)
   b.turn=2;b.v.lane=elite.lane
   B.round(s,b,{action="rush"});assert(elite.hp<100 and b.evasions==1)
  else assert(elite.hp==0 and not b.evaded) end
 end
end)
test("command guard protects the exposed specialist and one remaining elite interrupts healing",function()
 local a=M.tactics.new({{id="guard",role="command_guard"},{id="elite",role="elite_max_tier"},{id="regular",role="standard"}},
  {faction="ML",level=3,phase=4})
 local f={tick=1,verified=true,synthetic=true,scene_verified=true,protected=false,target_visible=true,target_action="heal",target_lane="center",units={}}
 for _,r in ipairs(a.roster) do
  f.units[r.id]={alive=true,ammo=1,hp=1,in_cover=false,lane="left",can_cover=true,can_engage=true,
   can_support=true,can_reload=true,can_move=true,can_retreat=true,can_interfere=false,suppressed=false}
 end
 f.units.regular.hp=.32;f.units.elite.suppressed=true
 local p=assert(M.tactics.plan(a,f));assert(p.actions[1].action=="support" and p.actions[1].target=="elite")
 for _,key in ipairs({"regular","guard"}) do
  local u=f.units[key];u.alive=false;u.hp=0;u.can_engage=false
 end
 f.tick=2;f.units.elite.suppressed=false
 assert(M.tactics.plan(a,f).actions[1].action=="pressure")
 f.tick=3;assert(M.tactics.plan(a,f).actions[1].action~="pressure")
 -- Resolve both effects in the same fight and show who caused them.
 local B=require("ngd_battle")
 local ai=M.tactics.new({{id="net",role="netrunner"},{id="guard",role="command_guard"}},{faction="ML",level=3,phase=4})
 local l={id="pair",tactical=ai,status="reserved",faction="ML"}
 local s={field={leases={pair=l}}}
 local b={turn=1,kind="ambush",stage="combat",variant="street_ambush",v=B.player(),defense=B.group(l),actions={},maneuvers=0,losses={attack=0,defense=0}}
 b.v.hp=65
 B.round(s,b,{action="hack",target="guard"})
 assert(b.v.counter and b.defense.units[2].hp==100 and not b.defense.units[2].jammed)
 local view={battle=function() return b end,battle_option=function() end}
 local lines=Menu.draw(view,s)
 assert(table.concat(lines," "):find("помехи взлому против Ви",1,true))
 b.turn=2;B.round(s,b,{action="heal"})
 assert(b.interrupted and not b.v.counter and b.v.meds==2)
 b.turn=3;B.round(s,b,{action="smoke"})
 b.turn=4;B.round(s,b,{action="heal"})
 assert(not b.interrupted and b.v.meds==1 and b.v.hp==100)
end)
test("runtime director preserves one active battle, aborts on pause and stale session",function()
 local D=require("test_directory");local root=D.create()
 local c=context("TC02")
 local driver=require("ngd_runtime").new(M,{mode="synthetic",local_battles=true,read=function()return c end},root)
 local s=assert(driver:attach("new",{ai=false,threat_level=3}))
 s.player.profiles.TC.rep=-89
 for i=1,1000 do c.game_seconds=i*5;local msg=assert(driver:tick(5));if msg.battle then break end end
 local cmd=assert(M.battle_option(s,"fight"))
 assert(driver:battle_turn(cmd))
 c.in_combat=true;c.owned_encounter_id=s.front.source
 assert(driver:tick(1).owned_combat and s.front.turn==1)
 assert(driver:checkpoint())
 c.paused=true;assert(driver:tick(1).cleanup and not s.front and F.used(s)==0)
 driver:detach();c.paused=false;c.in_combat=false
 s=assert(driver:attach("load"));assert(M.validate(s) and not s.front and F.used(s)==0)
 c.session_id="new";assert(not driver:battle_turn(cmd) and driver.invalid)
 driver:detach();D.remove(root,"b3")
end)
test("all street branches at three difficulties, no territory drift or orphan leases",function()
 local totals={};local count=0
 for level=1,3 do
  for seed=1,12 do
   local s=M.new({ai=false,tactical_level=level,threat_level=3,seed=seed*799})
   local c=context("TC02");s.player.profiles.TC.rep=-80
   for n=1,10 do
    for _=1,1500 do if M.street(s,c,5) then break end end
    assert(s.front)
    local b=s.front
    totals[b.variant]=true
    if b.variant:match("_ambush$") then
     assert(not b.v.cover and b.warning==1 and not M.battle_option(s,"withdraw"))
     for _,u in ipairs(b.defense.units) do assert(u.lane~="center") end
     assert(run(s,c,"wait").stage=="combat" and b.v.hp<100)
    elseif b.variant:match("_intercept$") then
     local first=b.defense.units[1]
     assert(b.warning==2 and first.lane=="center" and first.cover)
    end
    while s.front do
     local b=M.battle(s)
     local k=b.stage=="combat" and (b.v.ammo==0 and "reload" or n%2==0 and "fire" or "rush") or "wait"
     assert(b.turn<40 and run(s,c,k))
    end
    assert(s.nodes.TC02.owner=="TC" and not s.metrics.capture and not s.metrics.diplomacy and F.used(s)==0)
    assert(M.validate(s));count=count+1
   end
  end
 end
 local n=0;for _ in pairs(totals) do n=n+1 end
 print("B3_STREET encounters="..count.." variants="..n)
 assert(n==9)
end)
print("TOTAL B3 "..count.." PASS")
