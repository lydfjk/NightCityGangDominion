package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local F,W=M.field,M.corporate
local R=W.registry
local UI=require("ngd_front_menu")
local Menu=require("ngd_corp_menu")
local P=require("ngd_persistence")
local Runtime=require("ngd_runtime")
local Directory=require("test_directory")
local function new(cap)
 return M.new{ai=false,seed=99,npc_cap=cap or 8,corporate=true}
end
local function ctx(key,state)
 local c=Menu.context(UI.context(key),state)
 c.session_id="corporate";c.identity_verified=true;c.game_seconds=0;c.checkpoint_id="war"
 return c
end
local function resume(s)
 local data=assert(P.encode(M,s,"war",1))
 local t=assert(P.decode(M,data,"war"))
 assert(P.encode(M,t,"war",1)==data)
 return t
end
local function cmd(s,k,args)
 local b=s.front
 local e=args or {}
 e.company=b.company;e.site=b.node;e.confirm=true
 return M.battle_option(s,k,e)
end
local function run(s,k,args)
 local b=s.front
 local e=assert(cmd(s,k,args),k)
 local r=assert(M.battle_turn(s,e,ctx(b.node,b.story)))
 assert(M.validate(s) and F.used(s)<=s.npc_cap)
 return r
end
local function enter(s,key,state)
 assert(M.street(s,ctx(key,state),1))
 assert(M.validate(s))
 local lines,actions=UI.draw(M,s)
 assert(#actions>0 and #lines>0)
 return s.front
end
local function hit(s,id)
 local c=ctx("TC02")
 local e={synthetic=true,verified=true,quest_npc=false,player_hit=true,session=c.session_id,
  node=c.node_id,hour=s.hour,company=id,serial=s.corporate.receipt+1}
 return M.observe_corporate_attack(s,c,e)
end
local tests=0
local function test(name,fn)
 fn();tests=tests+1;print("PASS corporate "..name)
end
test("optional module, 10 companies, 15 guarded anchors outside gang claims",function()
 local s=M.new()
 assert(not s.corporate and not M.street(s,ctx("park"),1) and not resume(s).corporate)
 assert(W.enable(s) and not W.enable(s))
 assert(#R.ids==10 and #R.order==15)
 for _,id in ipairs(R.ids) do assert(not s.factions[id] and R.companies[R.companies[id].rival]) end
 for _,key in ipairs(R.order) do
  assert(not s.nodes[key] and R.sites[key].spawn_verified==false)
  for _,story in ipairs({"before","after","clear"}) do
   local b=enter(s,key,story)
   assert(b.company==R.sites[key].home and b.mode=="post" and F.used(s)>0)
   assert(not M.street(s,ctx(key,story),1) and not cmd(s,"fire"))
   assert(not M.battle_option(s,"strike",{confirm=true,company=b.company,site="wrong"}))
   assert(not cmd(s,"strike",{sponsor=b.company}))
   assert(run(s,"leave").result=="withdrawn" and F.used(s)==0)
   assert(s.corporate.companies[b.company].heat==0)
  end
 end
end)
test("mission takeover, unknown state, existing guards and loading interrupt cleanly",function()
 local s=new()
 for k,v in pairs({corp_story="during",existing_guards=2,player_in_vehicle=true,quest_protected=true,dialogue=true,
  cutscene=true,apartment=true,native_encounter=true,prologue_done=false,loading=true,paused=true,fast_travel=true,
  menu_open=true,spawn_out_of_view=false,spawn_navmesh_verified=false,corp_clear=false,safe_zone=true}) do
  local c=ctx("park");c[k]=v
  assert(not M.street(s,c,1),k)
  enter(s,"park")
  assert(M.check_scene(s,c) and not s.front and F.used(s)==0,k)
 end
 local c=ctx("park");c.existing_guards=nil
 assert(not M.street(s,c,1))
 enter(s,"park","after")
 assert(M.check_scene(s,ctx("park","before")) and F.used(s)==0)
 assert(s.corporate.companies.AR.attacks==0)
end)
test("one attack, two paid waves, safe area deferral, evasion, recovery",function()
 local s=new()
 enter(s,"sunshine")
 local e=cmd(s,"strike")
 assert(M.battle_turn(s,e,ctx("sunshine")) and not M.battle_turn(s,e,ctx("sunshine")))
 s=resume(s)
 run(s,"leave")
 local f=s.corporate.companies.MT
 assert(f.attacks==1 and f.heat==1 and s.corporate.companies.AR.heat==0)
 M.step(s);assert(not W.due(s.corporate))
 M.step(s);assert(W.due(s.corporate)=="MT")
 local c=ctx("TC02");c.paused=true
 assert(not M.street(s,c,5) and f.waves==0 and F.used(s)==0)
 local budget=f.supply
 local b=enter(s,"TC02")
 assert(b.team=="agents" and b.wave==1 and f.supply==budget-4 and not cmd(s,"leave") and not cmd(s,"escape"))
 s=resume(s)
 run(s,"smoke");assert(run(s,"escape").result=="escaped")
 assert(not s.front and F.used(s)==0)
 for _=1,17 do assert(not M.street(s,ctx("TC02"),5)) end
 M.step(s,3)
 assert(W.due(s.corporate)=="MT")
 for _=1,2 do if not s.front then M.street(s,ctx("TC02"),5) end end
 assert(s.front.team=="mercs" and s.front.wave==2)
 for _=1,16 do
  if not s.front then break end
  run(s,s.front.v.ammo>0 and "rush" or "reload")
 end
 assert(s.last_battle.result=="repelled" and F.used(s)==0)
 M.step(s,3)
 assert(s.corporate.companies.MT.heat==0 and not W.due(s.corporate))
end)
test("sponsored raid, shared cap, objective, new guard, contract expiry",function()
 local s=new(5)
 enter(s,"park")
 run(s,"strike",{sponsor="MT"})
 assert(F.available(s)==0 and not cmd(s,"transfer",{sponsor="MT"}))
 run(s,"move",{lane="left"})
 run(s,"cut")
 assert(not cmd(s,"cut"))
 s=resume(s)
 for _=1,25 do
  if not cmd(s,"rush") and s.front.v.ammo>0 then break end
  run(s,s.front.v.ammo==0 and "reload" or "rush")
 end
 if s.front.v.lane~="right" then run(s,"move",{lane="right"}) end
 assert(s.corporate.sites.park.guards==0 and not s.front.backup)
 run(s,"link");run(s,"move",{lane="center"})
 s=resume(s)
 assert(not cmd(s,"transfer",{sponsor="NC"}))
 assert(run(s,"transfer",{sponsor="MT"}).result=="transfer")
 assert(enter(s,"park","after").company=="MT")
 run(s,"leave")
 M.step(s,12)
 assert(s.corporate.sites.park.operator=="AR" and s.corporate.sites.park.guards>0)
 assert(not s.metrics.capture and not s.metrics.diplomacy and F.used(s)==0)
end)
test("independent sabotage and erasure, irreversible casualties until a new shift",function()
 for _,k in ipairs({"erase","sabotage"}) do
  local s=new(1)
  enter(s,"campus")
  assert(not cmd(s,"strike",{sponsor="ZT"}))
  run(s,"strike");run(s,"rush")
  local a=s.corporate.sites.campus
  assert(a.guards==2 and F.used(s)==1)
  if s.front.v.lane~="right" then run(s,"move",{lane="right"}) end
  run(s,"link");run(s,"move",{lane="center"})
  assert(run(s,k).result==k and F.used(s)==0)
  local f=s.corporate.companies.KI
  assert((f.heat==0)==(k=="erase") and (a.offline==24)==(k=="sabotage"))
  assert(enter(s,"campus").remaining==1)
  run(s,"leave");M.step(s,4);assert(a.guards==3 and a.offline==0)
 end
end)
test("attributed patrol hits, escalation, fair ordering and no duplicated requests",function()
 local s=new()
 local c=ctx("TC02")
 local e={synthetic=true,verified=true,quest_npc=false,player_hit=true,node=c.node_id,session=c.session_id,
  hour=s.hour,company="AR",serial=1}
 for _,k in ipairs({"verified","company","player_hit","quest_npc","hour","serial","session","node"}) do
  local was=e[k];e[k]=nil
  assert(not M.observe_corporate_attack(s,c,e),k);e[k]=was
 end
 assert(M.observe_corporate_attack(s,c,e)==1 and not M.observe_corporate_attack(s,c,e))
 assert(not hit(s,"NCPD") and hit(s,"MT")==1)
 for _=1,10 do hit(s,"AR") end
 assert(s.corporate.companies.AR.heat==5)
 M.step(s,2)
 assert(enter(s,"TC02").company=="AR" and F.used(s)==4)
 c.in_combat=true;c.owned_field_lease_id=s.front.defense.lease
 assert(not M.check_scene(s,c))
 c.owned_field_lease_id="unrelated";assert(M.check_scene(s,c))
 assert(not W.due(s.corporate));M.step(s);assert(W.due(s.corporate)=="MT")
end)
test("runtime restores orders, drops old actors, and keeps strategic time at a post",function()
 local root=Directory.create()
 local c=ctx("park")
 local r=Runtime.new(M,{mode="synthetic",local_battles=true,read=function()return c end},root)
 local s=assert(r:attach("new",{corporate=true}))
 assert(r:tick(1).baseline and r:tick(1).battle.mode=="post")
 c.game_seconds=21600
 assert(r:tick(1).steps==1 and s.hour==6 and s.corporate.hour==6)
 assert(r:battle_turn(cmd(s,"strike")))
 assert(r:checkpoint())
 c.session_id="other"
 assert(r:tick(1).reattach and F.used(s)==0)
 r:detach();s=assert(r:attach("load"))
 assert(not s.front and s.corporate.companies.AR.heat==1 and F.used(s)==0)
 r:detach();Directory.remove(root,"war")
end)
test("reject corrupt snapshot and stale target",function()
 local s=new()
 enter(s,"park")
 local e=cmd(s,"strike")
 local t=M.snapshot(s);t.corporate.sites.park.guards=0
 assert(not pcall(M.restore,t))
 t=M.snapshot(s);t.corporate.companies.AR.heat=99
 assert(not pcall(M.restore,t))
 t=M.snapshot(s);t.front.defense.faction="MT"
 assert(not pcall(M.restore,t))
 t=M.snapshot(s);t.front=nil
 assert(not pcall(M.restore,t))
 run(s,"leave");enter(s,"park")
 assert(not M.battle_turn(s,e,ctx("park")) and s.corporate.companies.AR.heat==0)
end)
test("single slot pursuit, disabled encounters and runtime incident receipt",function()
 local root=Directory.create()
 local c=ctx("TC02")
 local driver=Runtime.new(M,{mode="synthetic",local_battles=true,read=function()return c end},root)
 local s=assert(driver:attach("new",{corporate=true,threat_level=0,npc_cap=1,ai=false}))
 local e={synthetic=true,verified=true,quest_npc=false,player_hit=true,session=c.session_id,
  node=c.node_id,hour=0,company="KT",serial=1}
 assert(driver:corporate_attack(e)==1 and not driver:corporate_attack(e))
 assert(driver:tick(1).baseline)
 for i=1,2 do c.game_seconds=i*21600;assert(driver:tick(1).steps==1) end
 assert(not s.front and W.due(s.corporate)=="KT")
 M.threats.set_level(s,2)
 assert(driver:tick(1).battle.company=="KT" and F.used(s)==1)
 M.threats.set_level(s,0)
 assert(driver:tick(1).cleanup and F.used(s)==0)
 c.session_id="other"
 assert(not driver:corporate_attack(e) and driver.invalid)
 driver:detach();Directory.remove(root,"war")
end)
test("paid reserves, loss, independent per-site cooldown and squads across the catalog",function()
 local count=0
 for _,key in ipairs(R.order) do
  for level=1,3 do
   local s=new()
   M.set_tactical_level(s,level)
   local b=enter(s,key)
   local id=b.company
   run(s,"strike",{sponsor=R.companies[id].rival})
   for _=1,35 do
    if not s.front or s.front.backup then break end
    run(s,s.front.v.ammo==0 and "reload" or "rush")
   end
   if s.front then
    assert(s.front.backup and s.corporate.sites[key].guards==0)
    assert(s.corporate.companies[id].supply==R.companies[id].budget-4)
    assert(not cmd(s,"cut"))
    run(s,"leave")
    assert(not M.street(s,ctx(key),1))
    M.step(s)
    assert(enter(s,key,"after").company==id)
    run(s,"leave");count=count+1
   else assert(s.last_battle.result=="v_down") end
   assert(F.used(s)==0)
  end
 end
 assert(count>=30)
 print("CORPORATE_RAIDS total=45 paid_reserves="..count)
 local s=new()
 assert(hit(s,"AR"));M.step(s,2);enter(s,"TC02")
 for _=1,100 do if s.front then run(s,"cover") end end
 assert(s.last_battle.result=="v_down" and F.used(s)==0)
end)
test("365 autonomous days, no unwanted captures, player contracts or gang drift",function()
 local s=M.new{corporate=true}
 local control=M.new{}
 for day=1,365 do
  M.step(s,4);M.step(control,4)
  for k,a in pairs(s.corporate.sites) do assert(a.operator==R.sites[k].home and a.guards>0) end
  for _,f in pairs(s.corporate.companies) do assert(f.heat==0 and f.attacks==0) end
 end
 assert(#s.corporate.history>0 and not s.metrics.capture)
 s.corporate=nil
 assert(assert(P.encode(M,s,"war",1))==assert(P.encode(M,control,"war",1)))
end)
print("TOTAL CORPORATE "..tests.." PASS")
