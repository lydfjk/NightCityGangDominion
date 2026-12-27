package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local U=require("ngd_front_menu")
local Road=require("ngd_convoy_menu")
local P=require("ngd_persistence")
local V,W=M.convoys,M.corporate
local n=0
local function test(name,fn)fn();n=n+1;print("PASS "..name) end
local function reload(s)
 local t=assert(P.decode(M,assert(P.encode(M,s,"road",1)),"road"))
 assert(M.validate(t));return t
end
local function start(owner,mode,level)
 local s=M.new{ai=false,tactical_level=level or 3,corporate=true}
 local id
 if s.factions[owner] then id=assert(M.logistics.dispatch(s,owner,owner.."02",16))
 else id=assert(V.company(s,owner,true)) end
 local row=assert(V.list(s)[1]);local c=Road.context(row)
 assert(M.enter_convoy(s,id,mode,c));assert(M.validate(s))
 return s,c,id
end
local function turn(s,c,k,args)
 local cmd=assert(M.battle_option(s,k,args),k)
 local r=assert(M.battle_turn(s,cmd,c))
 assert(M.validate(s))
 return r
end
local function run(s,c)
 for i=1,18 do
  local b=M.battle(s);local k=b.v.lane~=b.road.lane and "move" or
   b.road.mode=="escort" and "drive" or M.battle_option(s,"stall") and "stall" or
   M.battle_option(s,"seize") and "seize" or M.battle_option(s,"unseal") and "unseal" or "cover"
  local r=turn(s,c,k,{lane=b.road.lane})
  if r.result then assert(M.field.used(s)==0);return r end
 end
 error("road timeout")
end
local function contract(s)
 for id,m in pairs(s.missions.board) do
  if m.kind=="escort" and m.faction=="AL" then
   assert(M.accept_mission(s,id));return m,Road.context(V.list(s)[1])
  end
 end
 error("missing AL contract")
end
local function join(s,fid,rank)
 local C=M.career
 local function done(id)assert(C.accept(s,id) and C.resolve(s,id,true)) end
 done(C.offer_entry(s,fid))
 if rank then for _=1,5 do done(C.offer(s,"service")) end;assert(s.player.rank==4) end
end
test("schema 11 with accepted contract and optional companies survives migration",function()
 local f=assert(io.open("tests/fixtures/v11_checkpoint.dat","rb"))
 local s,info=P.decode(M,f:read("*a"),"legacy11");f:close()
 assert(info.migrated and info.from_version==11 and s.version==M.VERSION and s.corporate)
 local row=assert(V.list(s)[1]);local c=Road.context(row)
 assert(row.amount==12 and row.from=="AL01" and row.target=="AL02" and row.faction=="AL")
 assert(M.enter_convoy(s,row.id,"escort",c))
 assert(run(s,c).result=="escorted");M.step(s);assert(s.player.personal_cash==25)
end)
test("escrow requires the third checkpoint and actual delivery, once",function()
 local s=M.new{ai=false};local m,c=contract(s)
 assert(not M.enter_convoy(s,m.shipment,"intercept",c))
 assert(M.enter_convoy(s,m.shipment,"escort",c))
 assert(not M.observe_mission(s,m.id,"escort") and not M.battle_option(s,"stall"))
 local cmd=assert(M.battle_option(s,"drive"))
 turn(s,c,"drive");assert(not M.battle_turn(s,cmd,c) and not M.battle_option(s,"drive"))
 s=reload(s);m=s.missions.board[m.id]
 local r=run(s,c)
 assert(r.result=="escorted" and r.actions.screen_truck and r.actions.block_route and r.turns==5)
 assert(not M.enter_convoy(s,m.shipment,"escort",c) and s.player.personal_cash==0 and m.observed==0)
 M.step(s);assert(m.state=="success" and s.logistics.receipts[m.shipment].received==11)
 M.step(s);assert(s.player.personal_cash==25 and s.missions.paid==25)
end)
test("a full warehouse voids payment even after a clean escort",function()
 local s=M.new{ai=false};local m,c=contract(s)
 assert(M.enter_convoy(s,m.shipment,"escort",c));assert(run(s,c).result=="escorted")
 s.nodes[m.node].stock=M.territory.capacity(s.nodes[m.node])
 M.step(s);assert(m.state=="failed" and s.player.personal_cash==0 and s.missions.refunded==25)
end)
test("no fake result, no second entry, no synthetic proof after withdrawal",function()
 for _,mode in ipairs({"escort","intercept"}) do
  local s,c,id=start("VA",mode)
  M.leave_scene(s,mode=="escort" and "escorted" or "intercepted")
  assert(not M.enter_convoy(s,id,mode,c));M.step(s)
  assert(s.logistics.cache==0 and s.logistics.receipts[id].road.result=="closed")
 end
 local s=M.new{ai=false};local m,c=contract(s)
 assert(M.enter_convoy(s,m.shipment,"escort",c))
 turn(s,c,"leave",{confirm=true});assert(not M.observe_mission(s,m.id,"escort"))
 M.step(s);assert(m.state=="failed")
end)
test("guard rails, cap and two crews plus one truck, streaming cleanup",function()
 local s=M.new{ai=false,npc_cap=5};local m,c=contract(s)
 assert(not M.enter_convoy(s,m.shipment,"escort",c) and M.field.used(s)==0 and not V.find(s,m.shipment).road)
 s.npc_cap=6
 for _,key in ipairs({"shipment","from","lab_vehicle_control","lab_route_verified","lab_drop_verified","lab_road_verified","lab_cleanup_verified","session_id","player_in_vehicle"}) do
  local old=c[key];c[key]=nil;assert(not M.enter_convoy(s,m.shipment,"escort",c));c[key]=old
 end
 c.quest_protected=true;assert(not M.enter_convoy(s,m.shipment,"escort",c));c.quest_protected=false
 assert(M.enter_convoy(s,m.shipment,"escort",c));assert(M.field.used(s)==6)
 c.in_combat=true;c.owned_field_lease_id=s.front.attack.lease
 turn(s,c,"cover");c.session_id="foreign"
 assert(M.check_scene(s,c).result=="interrupted" and M.field.used(s)==0)
 M.step(s);assert(s.missions.paid==0)
end)
test("unloading requires membership and conserves actual seized supply",function()
 local s,c,id=start("VA","intercept")
 assert(not M.battle_option(s,"drive") and not M.battle_option(s,"seize"))
 turn(s,c,"stall");turn(s,c,"unseal")
 s=reload(s);assert(run(s,c).result=="intercepted")
 assert(s.logistics.cache==0 and not M.enter_convoy(s,id,"intercept",c))
 s=reload(s);M.step(s);local q=s.logistics
 assert(q.cache==8 and q.intercepted==8 and q.receipts[id].received==7 and q.spoiled==1)
 assert(not V.unload(s,8,true));join(s,"AL")
 local stock=s.factions.AL.supply
 assert(not V.unload(s,8,false) and not V.unload(s,9,true) and V.unload(s,8,true))
 assert(not V.unload(s,1,true) and s.factions.AL.supply==stock+8)
 M.step(s);assert(q.cache==0 and q.intercepted==8)
end)
test("the truck can escape with no guards, killing is not seizure",function()
 local s,c,id=start("VA","intercept")
 for _,u in ipairs(s.front.defense.units) do u.hp=1 end
 turn(s,c,"rush",{target="guard1"});turn(s,c,"rush",{target="guard2"})
 while s.front do turn(s,c,"cover") end
 assert(s.last_battle.result=="convoy_escaped" and s.last_battle.losses.defense==2)
 M.step(s);assert(s.logistics.cache==0 and s.logistics.receipts[id].road.casualties.guard1.origin=="temporary")
end)
test("disabled truck, repairs, smoke and a breached escort change delivery",function()
 local s,c,id=start("AL","escort",1)
 turn(s,c,"cover");turn(s,c,"cover");assert(s.front.road.hp==4)
 turn(s,c,"repair");assert(s.front.road.hp==5 and not M.battle_option(s,"repair"))
 turn(s,c,"smoke");assert(s.front.road.hp==5)
 while s.front do turn(s,c,"cover") end
 assert(s.last_battle.result=="breached")
 M.step(s);assert(s.logistics.receipts[id].seized==5 and s.logistics.cache==0)
end)
test("mobile escort spends supply, returns and loses one real fighter exactly once",function()
 local s=M.new{ai=false};join(s,"AL",true)
 local sh=assert(M.logistics.dispatch(s,"AL","AL02",12))
 local f=s.factions.AL;local stock,units=f.supply,f.units
 assert(not M.assign_escort(s,sh,3,false))
 local group=assert(M.assign_escort(s,sh,3,true))
 assert(not M.assign_escort(s,sh,3,true) and M.committed(s,"AL")==3 and f.supply==stock-3)
 local c=Road.context(V.list(s)[1]);assert(M.enter_convoy(s,sh,"escort",c))
 assert(not M.player_recall(s,group,true))
 local id=s.front.defense.units[3].id
 -- Wounded before contact. Smoke diverts fire to the visible detail.
 s.front.defense.units[3].hp=1
 turn(s,c,"smoke")
 assert(s.personnel.AL.lost[id]==sh and f.units==units-1 and M.committed(s,"AL")==2)
 s=reload(s);assert(run(s,c).result=="escorted")
 M.step(s);assert(s.logistics.receipts[sh].road.casualties[id].origin=="mobile" and s.logistics.receipts[sh].received==12)
 assert(s.mobile.groups[group].state=="returning")
 M.step(s);assert(M.committed(s,"AL")==0 and s.factions.AL.units==units-1 and #s.personnel.AL.standby==2)
 reload(s)
end)
test("recall removes protection and uses travel time, no free reassignment",function()
 local s=M.new{ai=false};join(s,"AL",true)
 local id=assert(M.logistics.dispatch(s,"AL","AL02",12))
 local group=assert(M.assign_escort(s,id,3,true));assert(M.player_recall(s,group,true))
 assert(V.list(s)[1].guard==0 and not M.assign_escort(s,id,3,true))
 M.step(s);assert(s.logistics.receipts[id].received==11 and M.committed(s,"AL")==0)
end)
test("no road for a local depot or a bastion, no attacking a pact partner",function()
 local s=M.new{ai=false};join(s,"6S")
 assert(M.logistics.dispatch(s,"AL","AL01",12));assert(#V.list(s)==0)
 local id=assert(M.logistics.dispatch(s,"VA","VA02",12));local c=Road.context(V.list(s)[1])
 s.relations[M.registry.key("6S","VA")].status="pact"
 assert(not M.enter_convoy(s,id,"intercept",c) and not M.assign_escort(s,id,3,true))
 s.nodes.VA02.protected=true;assert(#V.list(s)==0)
end)
test("elite guard sacrifices fire to protect the latch, more turns than an ordinary van",function()
 local s,c=start("BG","intercept")
 local r=run(s,c);assert(r.result=="intercepted" and r.actions.guard_lock and r.turns>5)
 local low,d=start("BG","intercept",1);local cmp=run(low,d)
 assert(cmp.result=="intercepted" and not cmp.actions.guard_lock and cmp.turns<r.turns)
end)
test("corporate income held for four ticks, heat against operator only, no double credit",function()
 local s,c,id=start("park","intercept")
 local r=run(s,c);assert(r.result=="intercepted" and r.actions.interfere and r.actions.restart)
 local w=s.corporate;assert(w.companies.AR.attacks==1 and w.companies.MT.heat==0)
 M.step(s,2);assert(s.logistics.freight.park.funded==4 and s.logistics.cache==0)
 s=reload(s);assert(W.due(s.corporate)=="AR")
 M.step(s);s.corporate.companies.AR.supply=0;M.step(s)
 local q=s.logistics;local receipt=q.company_receipts[id]
 assert(q.cache==4 and receipt.received==4 and receipt.amount==8 and q.intercepted==0)
 assert(s.corporate.companies.AR.supply==9)
 M.step(s);assert(q.cache==4 and not q.freight.park)
end)
test("company protection pays a single crate, independent post has no gang ownership",function()
 local s,c,id=start("sunshine","escort")
 assert(run(s,c).result=="escorted" and s.corporate.companies.MT.heat==0)
 M.step(s,4);assert(s.logistics.cache==1 and s.logistics.company_receipts[id].diverted==1)
 assert(not s.factions.MT and not s.nodes.sunshine)
end)
test("sabotage and changing a contract cancel an open consignment",function()
 for _,action in ipairs({"sabotage","transfer"}) do
  local s,c,id=start("sunshine","intercept")
  assert(run(s,c).result=="intercepted");M.step(s)
  local w=s.corporate
  w.sites.sunshine.guards=0;W.finish(w,"sunshine",action,"AR")
  assert(not V.company(s,"sunshine",true))
  M.step(s);local r=s.logistics.company_receipts[id]
  assert(r.cancelled and r.amount==2 and r.spoiled==2 and s.logistics.cache==0)
  if action=="transfer" then
   local other=assert(V.company(s,"sunshine",true));local row=V.list(s)[1]
   assert(row.faction=="AR" and M.enter_convoy(s,other,"intercept",Road.context(row)))
   turn(s,Road.context(row),"stall");assert(w.companies.AR.attacks==1 and w.companies.MT.attacks==1)
  end
 end
end)
test("corporate post evidence and route capabilities are independent",function()
 assert(not V.company(M.new{},"park",true))
 local s=M.new{corporate=true}
 local id=assert(V.company(s,"park",true));local c=Road.context(V.list(s)[1])
 c.existing_guards=1;assert(not M.enter_convoy(s,id,"intercept",c));c.existing_guards=0
 c.corp_story="unknown";assert(not M.enter_convoy(s,id,"intercept",c));c.corp_story="clear"
 assert(M.enter_convoy(s,id,"intercept",c));turn(s,c,"leave",{confirm=true})
 assert(s.corporate.companies.AR.heat==0 and not V.company(s,"park",true))
end)
test("board choices are detached and a terminal decision remains legal",function()
 local s=M.new{ai=false};local m=contract(s)
 local actions={}
 Road.board(M,s,function()end,function(label,act)actions[#actions+1]=act end)
 assert(#actions==1 and actions[1]())
 local b=M.battle(s);b.road.step=3;assert(s.front.road.step==1)
 local lines,buttons=U.draw(M,s);assert(#lines>0 and buttons[1].cmd.action=="drive")
 assert(M.battle_turn(s,buttons[1].cmd,Road.resume(b)));M.step(s)
 assert(m.state=="failed" and M.field.used(s)==0)
end)
test("same raid roll, paid AI escort vs unguarded, weak and truce protection",function()
 for _,mode in ipairs({"plain","guarded","weak","truce"}) do
  local s=M.new{seed=3,mobile_ai=mode=="guarded"}
  local id=assert(M.logistics.dispatch(s,"AL","AL02",16))
  local sh=V.find(s,id)
  if mode=="weak" then s.factions.AL.units=6 end
  if mode=="truce" then s.relations[M.registry.key("AL","WR")].status="truce" end
  local before=s.nodes.AL02.stock
  V.auto(s,M)
  if mode=="guarded" then assert(V.guard(s,sh).units==4 and s.nodes.AL02.stock==before-1)
  else assert(not V.guard(s,sh)) end
  M.step(s)
  local r=s.logistics.receipts[id]
  if mode=="guarded" then assert(r.seized==0 and r.received==16 and r.road.result=="repelled")
  elseif mode=="plain" then assert(r.seized==4 and r.received==11 and r.road.raider=="WR")
  else assert(r.seized==0 and not r.road) end
  assert(s.logistics.cache==0 and s.nodes.AL02.owner=="AL" and s.nodes.WR01.owner=="WR")
 end
end)
test("road losses and handoffs remain stable across interrupted saves",function()
 local s,c,id=start("park","intercept")
 turn(s,c,"stall");turn(s,c,"cover")
 local copy=reload(s)
 local first=run(s,c);local second=run(copy,Road.resume(copy.front))
 assert(first.result==second.result and first.turns==second.turns)
 M.step(s,4);M.step(copy,4)
 assert(P.encode(M,s,"road",2)==P.encode(M,copy,"road",2))
end)
test("observed rush pair splits pressure and burst, with one order per elite",function()
 local A=M.tactics
 local a=A.new({{id="surge",role="elite_implant_tier"},{id="shield",role="elite_max_tier"}},{level=3,faction="BG"})
 local function frame(t,lane)
  local o={tick=t,scene_verified=true,synthetic=true,protected=false,target_visible=true,target_action="rush",target_lane=lane,units={}}
  for _,u in ipairs(a.roster) do
   o.units[u.id]={alive=true,hp=1,ammo=1,lane="left",in_cover=false,suppressed=false,can_engage=true,
    can_move=true,can_cover=true,can_support=true,can_reload=true,can_retreat=false,can_interfere=false}
  end
  if lane=="left" then o.units.surge.reposition_lane="right";o.units.surge.reposition_cover=true end
  return o
 end
 assert(A.plan(a,frame(1,"right")))
 local actions=assert(A.plan(a,frame(2,"left"))).actions
 assert(#actions==2 and actions[1].action=="burst_move" and actions[2].action=="pressure")
 assert(a.cooldowns.shield.special>2 and a.cooldowns.surge.special>2)
 local o=frame(3,"left");o.target_visible=false;o.target_action=nil;o.target_lane=nil
 for _,u in pairs(o.units) do u.can_engage=false;u.reposition_lane=nil;u.reposition_cover=nil end
 for _,act in ipairs(assert(A.plan(a,o)).actions) do assert(act.action~="pressure" and act.action~="burst_move") end
end)
test("multi-leg supply follows the graph and rejects the previous road",function()
 local s=M.new{ai=false};M.fixture_weaken(s,"TC","VA")
 local id=assert(M.logistics.dispatch(s,"VA","TC02",12))
 local old=assert(V.list(s)[1]);assert(old.eta==12 and old.node=="TC03")
 M.step(s);s=reload(s)
 local row=V.list(s)[1];assert(row.from==old.node and row.node=="TC02")
 assert(not M.enter_convoy(s,id,"intercept",Road.context(old)))
 local c=Road.context(row)
 assert(M.enter_convoy(s,id,"intercept",c));assert(run(s,c).result=="intercepted")
 local sh=V.find(s,id)
 assert(not V.resolve(s,M,sh) and s.logistics.cache==0)
 M.step(s);assert(not V.resolve(s,M,sh) and s.logistics.cache==6)
end)
test("equal empty depots rotate, active operations keep priority",function()
 local s=M.new{ai=false}
 for _,node in pairs(s.nodes) do if node.owner=="VA" then node.stock=0 end end
 M.logistics.auto(s,{"VA"});M.step(s)
 local first=s.logistics.receipts.ship1.target
 -- Economy produces one local unit per tick. Equalize every depot again.
 for _,node in pairs(s.nodes) do if node.owner=="VA" then node.stock=0 end end
 M.logistics.auto(s,{"VA"})
 assert(s.logistics.in_transit.ship2.target~=first)
 s.node_ops[first]="priority"
 M.logistics.auto(s,{"VA"});assert(s.logistics.in_transit.ship3.target==first)
 s.node_ops[first]=nil;assert(M.validate(s))
end)
test("corporate squads never deploy for free or on partial reservation",function()
 local s=M.new{corporate=true,npc_cap=6}
 local id=assert(V.company(s,"park",true));local c=Road.context(V.list(s)[1])
 local a,b=s.corporate.companies.AR,s.corporate.companies.MT
 a.supply=4;b.supply=3
 assert(not M.enter_convoy(s,id,"escort",c) and M.field.used(s)==0 and a.supply==4 and b.supply==3)
 s.npc_cap=7;b.supply=2
 assert(not M.enter_convoy(s,id,"escort",c) and M.field.used(s)==0 and a.supply==4)
 b.supply=3
 assert(M.enter_convoy(s,id,"escort",c) and a.supply==1 and b.supply==0 and M.field.used(s)==7)
 turn(s,c,"leave",{confirm=true});assert(M.field.used(s)==0)
end)
test("invalid locker and changing a resolved haul are rejected",function()
 local s,c,id=start("VA","intercept")
 assert(run(s,c).result=="intercepted")
 local q=s.logistics;q.cache=8;assert(not pcall(M.validate,s));q.cache=0
 V.find(s,id).road.seized=16;assert(not pcall(M.validate,s))
end)
test("full year of optional corporate and gang routes, real accounting and no claims",function()
 local s=M.new{seed=911,mobile_ai=true,corporate=true,intensity=3}
 local initial={}
 for id,node in pairs(s.nodes) do initial[id]=node.owner end
 local protected,seen=0,0
 for day=1,365 do
  if day%7==1 then assert(V.company(s,"park",true)) end
  M.step(s,4)
  for _,row in ipairs(V.list(s)) do
   assert(not row.site and not M.registry.nodes[row.node].bastion)
   seen=seen+1
   if row.guard>0 then protected=protected+1 end
  end
 end
 local q=s.logistics
 local sum,raids,defended=0,0,0
 for _,r in pairs(q.receipts) do
  sum=sum+r.seized
  if r.road then
   if r.road.result=="repelled" then defended=defended+1 else raids=raids+1 end
  end
 end
 for id,node in pairs(s.nodes) do assert(initial[id]==node.owner) end
 for _,f in pairs(s.factions) do assert(f.state=="active") end
 assert(seen>365 and protected>100 and defended>0 and raids>0 and sum==q.intercepted and q.cache==0 and q.company_serial==53)
 print(string.format("ROAD_SOAK days=365 eligible=%d guarded=%d repelled=%d raided=%d seized=%d dispatched=%d corporate=%d",
  seen,protected,defended,raids,sum,q.dispatched,q.company_serial))
end)
print("TOTAL CONVOYS "..n.." PASS")
