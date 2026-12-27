package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local S=M.supply
local P=require("ngd_persistence")
local R=require("supply_scene")
local UI=require("ngd_supply_menu")
local U=require("ngd_front_menu")
local function fresh(corp,ai)
 return M.new{ai=ai~=false,corporate=corp,supply_war=true,tactical_level=3,mobile_ai=false,intensity=1}
end
local function row(s,node)
 for _,v in ipairs(S.board(s,M)) do if v.node==node then return v end end
end
local function enter(s,node,mode)
 local v=assert(row(s,node),node)
 assert(M.enter_depot(s,v.id,mode,UI.context(v),true));assert(M.validate(s))
 return s.front
end
local function act(s,k,arg)
 local b=s.front
 local _,buttons=U.draw(M,s)
 local cmd=M.battle_option(s,k,arg)
 assert(cmd,k.." at "..b.turn.." "..b.storage.goal.." "..b.v.lane)
 local found=false
 for _,e in ipairs(buttons) do if e.cmd.action==k then found=true end end
 assert(found,k.." not in menu")
 local r=assert(M.battle_turn(s,cmd,UI.resume(b)));assert(M.validate(s));return r
end
local function move(s,lane)act(s,"move",{lane=lane}) end
local function watch(s,node)
 enter(s,node,"watch")
 while s.front do
  local b=s.front;local r=b.storage
  if b.v.lane~=r.next then move(s,r.next)
  elseif r.patrol==r.next then act(s,"wait")
  else act(s,"scan") end
 end
 assert(s.last_battle.result=="schedule")
 return s.last_battle.storage
end
local function raid(s,node,k)
 watch(s,node)
 enter(s,node,"raid")
 move(s,"right");act(s,"smoke");act(s,k,{confirm=true})
 move(s,"center");act(s,"smoke");return act(s,"extract")
end

local V,L,F=M.convoys,M.logistics,M.field
local count=0
local function test(name,fn)fn();count=count+1;print("PASS depots "..name) end
local function reload(s)
 local data=assert(P.encode(M,s,"yard",1))
 local a=assert(P.decode(M,data,"yard"))
 assert(P.encode(M,a,"yard",1)==data)
 return a
end
local function shipment(s,order)
 for _,row in ipairs(V.list(s)) do
  local sh=V.find(s,row.id)
  if sh.order==order then return sh end
 end
end
test("v13 active freight migrated without adding orders or a second truck",function()
 local f=assert(io.open("tests/fixtures/v13_checkpoint.dat","rb"))
 local s,i=P.decode(M,f:read("*a"),"legacy13");f:close()
 assert(i.migrated and i.from_version==13 and s.version==M.VERSION and not s.supply_ops.enabled)
 assert(s.logistics.in_transit.ship1.target=="BG01" and s.logistics.freight.park)
 assert(not S.enable(s,false) and S.enable(s,true) and not S.enable(s,true))
 assert(not row(s,"park"))
 s=reload(s);M.step(s,4)
 assert(s.logistics.receipts.ship1 and s.logistics.company_receipts.corp_ship1)
end)
test("calendar exists before observation, intel detached and scoped to one order",function()
 local s=fresh(true);local a=row(s,"BG02")
 assert(#S.board(s,M)==20 and not a.depart and not a.target and not a.amount)
 local p=S.find(s,a.id);local depart=p.depart
 a.depart=1;a.owner="AL";assert(not row(s,"BG02").depart)
 local report=watch(s,"BG02");local b=row(s,"BG02")
 assert(report.depart==depart and b.target=="BG01" and b.amount==8 and b.id==a.id and not b.watch and b.raid)
 assert(not row(s,"ML02").depart and F.used(s)==0 and s.supply_ops.scouted==1)
 assert(not M.enter_depot(s,a.id,"watch",UI.context(a),true))
 M.step(s,depart/6)
 local sh=assert(shipment(s,a.id));assert(sh.tagged and sh.depot=="BG02" and sh.amount==8)
 assert(s.nodes.BG02.stock==12+depart/6-8 and not S.find(s,a.id))
 assert(not M.enter_depot(s,a.id,"raid",UI.context(a),true))
 local road=require("ngd_convoy_menu")
 assert(M.enter_convoy(s,sh.id,"intercept",road.context(V.describe(s,sh))))
 local r=s.front.road;assert(r.locks==r.initial_locks-1 and r.tagged)
 M.leave_scene(s);M.step(s);assert(s.logistics.receipts[sh.id].order==a.id)
end)
test("unobserved loads dispatch independently, failed scans give no unlock",function()
 local s=fresh();local a=row(s,"BG02")
 enter(s,a.node,"watch");assert(not M.battle_option(s,"fire") and not M.battle_option(s,"scan"))
 move(s,"left");act(s,"wait");act(s,"wait");act(s,"scan")
 s=reload(s);assert(s.front.storage.alarm==1)
 act(s,"wait");act(s,"wait");assert(act(s,"scan").result=="spotted")
 assert(not row(s,a.node).watch and not row(s,a.node).depart and s.supply_ops.scouted==0)
 M.step(s,2);local sh=assert(shipment(s,a.id));assert(not sh.tagged)
end)
test("three distinct watch paths and both patrol directions are completable for every operator",function()
 local s=fresh(true)
 for _,p in ipairs(S.board(s,M)) do assert(watch(s,p.node).amount==8) end
 assert(s.supply_ops.scouted==20 and s.corporate.companies.AR.heat==0 and F.used(s)==0)
end)
test("quest, mismatched identity, cap and stale commands fail before charging",function()
 local s=fresh();local a=row(s,"BG02");local f=s.factions.BG;local cash=f.cash
 local c=UI.context(a);c.quest_protected=true
 assert(not M.enter_depot(s,a.id,"watch",c,true));c.quest_protected=false;c.order="load98"
 assert(not M.enter_depot(s,a.id,"watch",c,true));c.order=a.id;s.npc_cap=2
 assert(not M.enter_depot(s,a.id,"raid",c,true) and not M.enter_depot(s,a.id,"raid",c,false))
 assert(f.cash==cash and F.used(s)==0 and row(s,a.node).raid)
 local b=enter(s,a.node,"watch");local cmd=M.battle_option(s,"wait")
 act(s,"wait");assert(not M.battle_turn(s,cmd,c) and b.turn==1)
 c.session_id="changed";assert(M.battle_turn(s,M.battle_option(s,"wait"),c).result=="interrupted")
 assert(not row(s,a.node).watch and not row(s,a.node).depart)
end)
test("diplomacy bars own depot and protected enemy raids",function()
 local s=fresh();R.join(s,"AL",true)
 assert(not row(s,"AL02").raid)
 local p=row(s,"BG02");M.relation(s,"AL","BG").status="war"
 s.factions.BG.crisis=true
 assert(not row(s,p.node).raid and not M.enter_depot(s,p.id,"raid",UI.context(p),true))
end)
test("withdrawal and forged outcomes never grant cargo or destroy stock",function()
 local s=fresh();watch(s,"BG02");local b=enter(s,"BG02","raid")
 assert(#b.defense.units==3 and b.storage.goal=="cargo")
 move(s,"right");assert(not M.battle_option(s,"loot",{confirm=true}))
 act(s,"smoke");assert(not M.battle_option(s,"loot"))
 act(s,"loot",{confirm=true});s=reload(s);local p=S.find(s,b.source)
 assert(not pcall(S.raid,s,p,"loot"))
 assert(M.leave_scene(s,"looted").result=="interrupted")
 assert(not row(s,p.node).raid and s.logistics.cache==0 and s.nodes.BG02.stock==12 and not L.offline(s,p.node))
 assert(F.used(s)==0 and not s.supply_ops.responses.BG)
end)
test("direct assault, one personal casualty, alarm, staged exit and single settlement",function()
 local s=fresh();local b=enter(s,"BG02","raid");local p=S.find(s,b.source)
 assert(#b.defense.units==4 and b.storage.goal=="gate" and p.paid_supply>0 and p.paid_cash>0)
 act(s,"rush",{target="sentry4"});assert(p.losses.sentry4.role=="support")
 act(s,"hack",{target="sentry1"});act(s,"unlock")
 assert(b.actions.secure_cargo==1 and b.storage.goal=="cargo" and b.storage.locked=="sentry3")
 move(s,"right");assert(b.storage.locked and not M.battle_option(s,"loot",{confirm=true}))
 local ammo=b.v.ammo;act(s,"break_lock");assert(b.v.ammo==ammo-1 and not b.storage.locked)
 act(s,"smoke");act(s,"loot",{confirm=true})
 move(s,"center");act(s,"smoke");s=reload(s)
 local cmd=M.battle_option(s,"extract");local c=UI.resume(s.front)
 assert(act(s,"extract").result=="looted" and not M.battle_turn(s,cmd,c))
 assert(s.supply_ops.history[1].losses.sentry4.tick==1 and s.last_battle.losses.defense==1)
 assert(s.logistics.cache==4 and s.logistics.claimed==4 and s.nodes.BG02.stock==8 and not row(s,"BG02"))
 assert(M.fleet.defense(s,"BG","BG01")==1 and F.used(s)==0)
end)
test("emergency lock uses an elite turn, cannot see through smoke, override consumes hack",function()
 local s=fresh();local b=enter(s,"BG02","raid")
 act(s,"smoke");move(s,"left")
 assert(not b.storage.locked)
 assert(M.leave_scene(s))
 s=fresh();b=enter(s,"BG02","raid")
 move(s,"left");assert(b.storage.locked=="sentry3" and b.defense.units[3].ammo==6)
 act(s,"smoke");act(s,"unlock");move(s,"right")
 s=reload(s);assert(s.front.storage.locked=="sentry3")
 act(s,"override");assert(not s.front.storage.locked and s.front.v.hack>0 and not M.battle_option(s,"override"))
 s=fresh();s.tactical_level=2;b=enter(s,"BG02","raid")
 act(s,"rush",{target="sentry4"});act(s,"hack",{target="sentry1"});act(s,"unlock")
 assert(b.actions.guard_lane==1 and b.storage.goal=="cargo" and not b.storage.locked)
end)
test("wreck stops income and routes, repair is funded, guarded and credited only on delivery",function()
 local s=fresh();local report=raid(s,"BG02","wreck")
 assert(report.result=="wrecked" and report.storage.lost==8 and s.logistics.cache==0)
 assert(M.fleet.defense(s,"BG","BG01")==2 and s.nodes.BG02.stock==4 and L.offline(s,"BG02"))
 assert(not L.dispatch(s,"BG","BG02",6))
 M.step(s);local r=s.supply_ops.responses.BG
 assert(r.paid and r.stage=="repair" and s.nodes.BG02.stock==4)
 s=reload(s);M.step(s);r=s.supply_ops.responses.BG
 local sh=assert(V.find(s,r.shipment))
 assert(r.stage=="in_transit" and sh.recovery==r.id and r.escort and V.guard(s,sh))
 assert(not L.offline(s,r.node) and M.fleet.defense(s,"BG","BG01")==2)
 s=reload(s);M.step(s);r=s.supply_ops.responses.BG
 assert(r.stage=="restored" and r.received>=8 and not s.fleet.BG.shortage and s.supply_ops.restored==1)
 M.step(s,4);assert(not s.supply_ops.responses.BG and s.supply_ops.restored==1)
end)
test("the relief convoy can be intercepted, no automatic chain of free replacements",function()
 local s=fresh();raid(s,"ML02","wreck");M.step(s,2);local r=s.supply_ops.responses.ML
 assert(R.fight(s,r.shipment,"intercept").result=="intercepted")
 assert(r.stage=="in_transit" and s.logistics.cache==0)
 M.step(s);assert(r.stage=="disrupted" and s.fleet.ML.shortage.missing>8 and s.logistics.cache>0)
 local id=r.id;M.step(s,2);assert(s.supply_ops.responses.ML.id==id and s.supply_ops.restored==0)
end)
test("intercepted timetable and district convoys both produce a real replacement",function()
 for _,regular in ipairs({true,false}) do
  local s=fresh();local id
  if regular then id=assert(L.dispatch(s,"AL","AL02",12))
  else
   local a=row(s,"BG02");watch(s,a.node);M.step(s,2);id=shipment(s,a.id).id
  end
  assert(R.fight(s,id,"intercept").result=="intercepted");M.step(s)
  local r=assert(s.supply_ops.responses[regular and "AL" or "BG"])
  assert(r.target==(regular and "AL02" or "BG01") and r.cause==id)
  M.step(s,2);assert(r.shipment and r.shipment~=id and V.find(s,r.shipment).target==r.target)
  M.step(s);assert(r.stage=="restored" and r.received>0)
 end
end)
test("command authorization, busy fleet retry and no repeated mobilization",function()
 local s=fresh();raid(s,"ML02","wreck");R.join(s,"ML",true)
 assert(M.fleet.reserve(s,1,true));M.step(s)
 local r=s.supply_ops.responses.ML
 assert(not r.paid and not S.authorize(s,r.id,false) and S.authorize(s,r.id,true) and not S.authorize(s,r.id,true))
 M.step(s);assert(r.paid and L.dispatch(s,"ML","ML03",6))
 M.step(s);assert(r.stage=="waiting" and r.attempts==1 and not r.shipment)
 assert(M.fleet.reserve(s,0,true));M.step(s);assert(r.stage=="in_transit" and not r.escort and r.attempts==2)
 local paid=0
 for _,e in ipairs(s.supply_ops.history) do if e.id==r.id and e.event=="repair" then paid=paid+1 end end
 assert(paid==1)
end)
test("disabled AI cannot order its own relief, outage and response expire",function()
 local s=fresh(false,false);raid(s,"ML02","wreck");M.step(s,5)
 assert(L.offline(s,"ML02"));M.step(s);assert(not L.offline(s,"ML02"))
 M.step(s,4);local r=s.supply_ops.responses.ML;assert(r.stage=="expired" and not r.paid)
end)
test("losing the fight leaves the scheduled cargo intact and guard costs paid",function()
 local s=fresh();local a=row(s,"BG02");local cash=s.factions.BG.cash
 enter(s,a.node,"raid")
 while s.front do act(s,"cover") end
 assert(s.last_battle.result=="v_down" and cash>s.factions.BG.cash and F.used(s)==0)
 assert(not row(s,a.node).raid and not s.supply_ops.responses.BG and s.nodes.BG02.stock==12)
 M.step(s,2);assert(shipment(s,a.id).amount==8 and s.logistics.cache==0)
end)
test("a corporate story transition aborts a raid even if the new phase is also playable",function()
 local s=fresh(true);local a=row(s,"park");local c=UI.context(a);c.corp_story="after"
 assert(M.enter_depot(s,a.id,"raid",c,true))
 s=reload(s);assert(UI.resume(s.front).corp_story=="after")
 local r=assert(M.battle_turn(s,M.battle_option(s,"cover"),UI.context(a)))
 assert(r.result=="interrupted" and F.used(s)==0 and s.corporate.sites.park.offline==0 and s.logistics.cache==0)
 assert(s.corporate.companies.AR.attacks==1 and not s.supply_ops.responses.park)
end)
test("company alarm and real post income, no gang treasury or territorial change",function()
 local s=fresh(true);local f=s.corporate.companies.AR
 local a=row(s,"park");local c=UI.context(a);c.existing_guards=1
 assert(not M.enter_depot(s,a.id,"raid",c,true) and f.heat==0)
 local result=raid(s,"park","loot")
 assert(result.storage.lost==4 and f.heat==1 and f.attacks==1 and s.logistics.cache==4)
 assert(s.corporate.sites.park.offline==24 and not V.company(s,"park",true))
 M.step(s,2);local r=s.supply_ops.responses.park;local sh=s.logistics.freight.park
 assert(r.shipment==sh.id and sh.funded==0 and s.corporate.sites.park.offline==0)
 M.step(s,3);assert(sh.funded==6);f.supply=0;M.step(s)
 assert(r.stage=="restored" and r.received==8 and s.corporate.sites.park.operator=="AR" and not s.metrics.capture)
end)
test("company cargo is never duplicated when reserves are full",function()
 local s=fresh(true);raid(s,"park","loot");M.step(s,6)
 local r=s.supply_ops.responses.park
 assert(r.stage=="saturated" and r.received==0 and s.supply_ops.restored==0)
 local rec=s.logistics.company_receipts[r.shipment];assert(rec.spoiled==8 and rec.amount==8)
end)
test("tagged company delivery captured, replacement cancelled on operator change",function()
 local s=fresh(true);watch(s,"park");M.step(s,2)
 local sh=assert(s.logistics.freight.park)
 assert(sh.tagged and R.fight(s,sh.id,"intercept").result=="intercepted")
 M.step(s,4);local r=s.supply_ops.responses.park
 assert(s.logistics.cache==4 and r.stage=="mobilize" and r.owner=="AR")
 M.step(s,2);assert(r.shipment)
 local site=s.corporate.sites.park;site.guards=0
 M.corporate.finish(s.corporate,"park","transfer",M.corporate.registry.companies.AR.rival)
 M.step(s);assert(r.stage=="cancelled" and s.logistics.company_receipts[r.shipment].cancelled and s.logistics.cache==4)
end)
test("existing corporate terminal sabotage also triggers repair and a replacement",function()
 local s=M.new{npc_cap=1,corporate=true,supply_war=true,ai=true}
 local c=require("ngd_corp_menu").context(U.context("campus"))
 assert(M.street(s,c,1))
 local function turn(k,lane)
  local cmd=assert(M.battle_option(s,k,{lane=lane,company=s.front.company,site="campus",confirm=true}))
  return assert(M.battle_turn(s,cmd,c))
 end
 turn("strike");turn("rush")
 if s.front.v.lane~="right" then turn("move","right") end
 turn("link");turn("move","center");assert(turn("sabotage").result=="sabotage")
 local r=assert(s.supply_ops.responses.campus)
 assert(not row(s,"campus") and r.owner=="KI")
 M.step(s,2);assert(r.stage=="in_transit" and r.paid and s.corporate.sites.campus.offline==0)
end)
test("elite reserve rotates to an exposed exit after a casualty even in smoke",function()
 local s=fresh();watch(s,"BG02");local b=enter(s,"BG02","raid")
 move(s,"right");act(s,"smoke");act(s,"loot",{confirm=true})
 for _=1,3 do act(s,"rush",{target="sentry2"}) end
 local u=b.defense.units[3];local ammo=u.ammo
 assert(u.role=="elite_max_tier" and b.losses.defense==1 and u.lane=="right")
 act(s,"smoke")
 assert(u.last_action=="guard_lane" and u.lane=="center" and u.cover and u.ammo==ammo and not u.aimed_at_v)
 assert(act(s,"extract").result=="looted")
end)
test("one covering volley plus one implant rotation, cooldown, suppression and hidden-target checks",function()
 local A=require("ngd_tactics")
 local function team()
  return A.new({{id="h",role="heavy"},{id="e",role="elite_implant_tier"}},{level=3,faction="ML"})
 end
 local function unit(lane)
  return {alive=true,lane=lane,in_cover=true,ammo=1,hp=1,suppressed=false,can_move=true,can_engage=true,
   can_support=true,can_reload=true,can_cover=true,can_retreat=true,can_interfere=false}
 end
 local a=team()
 local obs={tick=1,scene_verified=true,synthetic=true,protected=false,target_visible=true,target_action="engage",
  target_lane="left",depot_lane="center",units={h=unit("left"),e=unit("right")}}
 local p=assert(A.plan(a,obs))
 assert(#p.actions==2 and p.actions[1].action=="pressure" and p.actions[2].action=="guard_lane" and p.actions[2].target=="center")
 obs.tick=2;assert(A.plan(a,obs).actions[2].action~="guard_lane")
 obs.units.e.suppressed=true;assert(A.plan(team(),obs).actions[2].action~="guard_lane")
 obs.target_visible=false;assert(not A.plan(team(),obs))
 obs.units.e.can_engage=false;obs.units.h.can_engage=false;obs.target_lane=nil;obs.target_action=nil
 obs.depot_lane="secret";assert(not A.plan(team(),obs))
end)
test("invalid calendar and forged recovery bindings cannot be loaded",function()
 local s=fresh();s.supply_ops.plans.BG.depart=3;assert(not pcall(M.validate,s))
 s=fresh();raid(s,"ML02","wreck");M.step(s,2)
 local r=s.supply_ops.responses.ML;r.shipment="ship98765";assert(not pcall(M.validate,s))
end)
test("long automatic campaign, finite history, stable save and continued departures",function()
 local s=M.new{corporate=true,supply_war=true,mobile_ai=true,tactical_level=3}
 local gang,corp,op=0,0,0
 for day=1,90 do
  M.step(s,4)
  for _,e in ipairs(s.supply_ops.history) do
   if e.hour>s.hour-24 then
    if e.event=="departed" then
     if s.factions[e.owner] then gang=gang+1 else corp=corp+1 end
    elseif e.event=="replacement" then op=op+1 end
   end
  end
  if day%30==0 then s=reload(s) end
 end
 assert(#s.supply_ops.history==64 and gang>50 and corp>50 and op>0 and s.supply_ops.restored<=op)
 for _,f in pairs(s.factions) do assert(f.state~="dispersed") end
 print("DEPOT_SOAK",90,gang,corp,op,s.supply_ops.restored)
end)
test("race between the relief truck and V's attack on the Aerie",function()
 for _,intercept in ipairs({true,false}) do
  local s=M.new{corporate=true,supply_war=true,tactical_level=3,mobile_ai=true}
  local function click(prefix)
   local run
   UI.board(M,s,function()end,function(label,fn)if label:find(prefix,1,true)==1 then run=fn end end)
   assert(run,prefix);assert(run())
  end
  raid(s,"BG02","wreck")
  click("Учебное вступление")
  assert(not M.conflict(s,"BG01"))
  click("Подтвердить войну")
  local o=assert(M.conflict(s,"BG01"))
  M.step(s,2)
  local r=s.supply_ops.responses.BG
  if intercept then assert(R.fight(s,r.shipment,"intercept").result=="intercepted") end
  repeat M.step(s) until o.elapsed>0 or o.status~="active"
  click("Войти в бой")
  local b=M.battle(s)
  assert(b.kind=="aerie" and b.shortage==(intercept and 2 or 0))
  assert(r.stage==(intercept and "disrupted" or "restored"))
  assert(M.validate(s))
 end
end)
local function matrix(level,plan)
 local wins,hp,turns,moves,cuts=0,0,0,0,0
 for _,a in ipairs(S.board(fresh(true),M)) do
  local s=fresh(true);s.tactical_level=level
  if plan then watch(s,a.node) end
  local b=enter(s,a.node,"raid")
  local function run(k,arg)
   if s.front and M.battle_option(s,k,arg) then act(s,k,arg);if b.cutoff then cuts=cuts+1 end;return true end
  end
  if not plan then
   run("rush",{target="sentry4"})
   run("hack",{target="sentry1"})
   if not run("unlock") then run("smoke");run("unlock") end
  end
  for _,stage in ipairs({{"right","wreck"},{"center","extract"}}) do
   run("move",{lane=stage[1]});run("break_lock");run("smoke")
   for i=1,5 do
    if not s.front or run(stage[2],{confirm=true}) then break end
    local target
    for _,u in ipairs(b.defense.units) do if u.hp>0 and u.lane==stage[1] then target=u.id;break end end
    if not target or not run("rush",{target=target}) then break end
   end
  end
  if s.front then M.leave_scene(s) end
  if s.last_battle.result=="wrecked" then wins=wins+1 end
  hp=hp+b.v.hp;turns=turns+b.turn;moves=moves+(b.actions.guard_lane or 0)
 end
 print("DEPOT_MATRIX",level,plan,wins,hp,turns,moves,cuts)
 return {wins=wins,hp=hp,turns=turns,moves=moves,cuts=cuts}
end
test("120 paired warehouse scenes with the same inputs, ammunition and health",function()
 local direct={}
 for i=1,3 do
  direct[i]=matrix(i,false)
  local prepared=matrix(i,true)
  assert(prepared.wins==20 and prepared.hp>direct[i].hp and prepared.turns<direct[i].turns)
 end
 assert(direct[1].moves==0 and direct[2].moves>0 and direct[3].moves>0)
 assert(direct[3].turns>direct[2].turns and direct[3].hp<direct[2].hp)
end)
print("TOTAL DEPOTS "..count.." PASS")
