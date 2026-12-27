package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local C,V,L,F=M.career,M.convoys,M.logistics,M.fleet
local U=require("ngd_front_menu")
local Road=require("ngd_convoy_menu")
local P=require("ngd_persistence")
local trial=require("assault_scene")
local count=0
local function test(name,fn) fn();count=count+1;print("PASS "..name) end
local function reload(s)
 local t=assert(P.decode(M,assert(P.encode(M,s,"fleet",1)),"fleet"))
 assert(M.validate(t));return t
end
local scene=require("supply_scene")
local join,fresh,fight,siege=scene.join,scene.fresh,scene.fight,scene.siege
local function block(s,a,b)
 return M.block_road(s,{synthetic=true,verified=true,hour=s.hour,serial=s.logistics.road_serial+1,from=a,to=b,hours=6})
end
test("schema 12 both transport clocks restored, no duplicate vehicle",function()
 local f=assert(io.open("tests/fixtures/v12_checkpoint.dat","rb"))
 local s,info=P.decode(M,f:read("*a"),"legacy12");f:close()
 assert(info.from_version==12 and s.version==M.VERSION)
 assert(F.status(s,"AL").on_road==1 and F.status(s,"VA").on_road==1)
 M.leave_scene(s);assert(F.status(s,"VA").returning==1)
 s=reload(s);M.step(s);assert(F.status(s,"VA").ground==3 and F.status(s,"AL").returning==1)
 M.step(s);assert(F.status(s,"AL").ground==4)
end)
test("commissioned bypass extends ETA and mobile commitment exactly once",function()
 local s=fresh("AL")
 local id=assert(L.dispatch(s,"AL","AL02",12));local g=assert(M.assign_escort(s,id,3,true))
 local plan=assert(V.preview(s,id));assert(plan.eta==12 and plan.path[2]=="AL03")
 plan.path[2]="BG01"
 assert(not M.reroute_convoy(s,id,false) and M.reroute_convoy(s,id,true))
 assert(not M.reroute_convoy(s,id,true) and s.mobile.groups[g].eta==12 and F.status(s,"AL").on_road==1)
 assert(V.list(s)[1].node=="AL03")
 M.step(s);s=reload(s);assert(V.list(s)[1].from=="AL03" and not s.logistics.receipts[id])
 M.step(s);assert(s.logistics.receipts[id].detour=="ordered" and s.mobile.groups[g].state=="returning")
 assert(s.mobile.groups[g].eta==24 and F.status(s,"AL").returning==1)
 M.step(s,2);assert(M.committed(s,"AL")==0)
end)
test("road event authenticated and consumed once, closes both directions",function()
 local s=fresh();local id=assert(L.dispatch(s,"AL","AL02",12))
 local old=Road.context(V.list(s)[1])
 assert(not M.reroute_convoy(s,id,true))
 assert(not M.block_road(s,{synthetic=true,hour=0,serial=1,from="AL01",to="AL02",hours=6}))
 assert(not block(s,"AL02","bogus") and block(s,"AL02","AL01"))
 assert(V.list(s)[1].blocked and not M.enter_convoy(s,id,"escort",old))
 assert(not M.block_road(s,{synthetic=true,verified=true,hour=0,serial=1,from="AL02",to="AL01",hours=6}))
 M.step(s)
 local sh=V.find(s,id);assert(sh.detour=="blocked" and sh.eta==12)
 assert(not M.enter_convoy(s,id,"escort",old) and not next(s.logistics.closures))
 M.step(s);assert(s.logistics.receipts[id].received==11)
end)
test("blocked second leg never teleports or loops and repairs are funded",function()
 local s=fresh("AL")
 local id=assert(L.dispatch(s,"AL","AL02",12));local g=assert(M.assign_escort(s,id,2,true))
 assert(M.reroute_convoy(s,id,true));M.step(s);assert(block(s,"AL03","AL02"))
 M.step(s);local q=s.logistics;local r=q.receipts[id]
 assert(r.stranded and r.received==0 and q.spoiled==12 and s.mobile.groups[g].aborted)
 local f=s.factions.AL;local supply,cash=f.supply,f.cash
 assert(F.status(s,"AL").next_ready==30 and not F.repair(s,id,false))
 assert(F.repair(s,id,true) and not F.repair(s,id,true) and f.cash==cash-5 and f.supply==supply-2)
 M.step(s);assert(F.status(s,"AL").ground==4)
end)
test("free route cannot be taken through quest areas or back into the headquarters",function()
 local s=fresh("AL")
 local id=assert(L.dispatch(s,"AL","AL02",12))
 s.nodes.AL03.protected=true
 local p=V.preview(s,id)
 if p then
  for i=2,#p.path-1 do assert(p.path[i]~="AL03" and not M.registry.nodes[p.path[i]].bastion) end
 end
 s.nodes.AL03.protected=nil;assert(M.reroute_convoy(s,id,true))
 local sh=V.find(s,id);sh.route.path[2]="BG01";assert(not pcall(M.validate,s))
end)
test("commander's hold blocks freight without charging cash or mission escrow",function()
 local s=fresh("ML")
 assert(not F.reserve(s,1,false) and F.reserve(s,1,true))
 local id=assert(L.dispatch(s,"ML","ML03",8));local f=s.factions.ML;local supply=f.supply
 assert(not L.dispatch(s,"ML","ML02",8) and f.supply==supply)
 for mid,m in pairs(s.missions.board) do
  if m.faction=="ML" and m.kind=="escort" then
   assert(not M.accept_mission(s,mid) and not s.missions.active and s.missions.escrowed==0)
  end
 end
 assert(F.status(s,"ML").ground==1 and F.status(s,"ML").freight==0)
 assert(F.reserve(s,0,true) and L.dispatch(s,"ML","ML02",8))
 assert(F.status(s,"ML").ground==0)
 M.step(s);assert(s.logistics.receipts[id] and F.status(s,"ML").returning==2)
 M.step(s);assert(F.status(s,"ML").ground==2)
end)
test("vehicle order debits the right treasury once and survives reload",function()
 local s=fresh();assert(not F.purchase(s,true));join(s,"AL",true)
 local f=s.factions.AL;local cash,supply,personal=f.cash,f.supply,s.player.personal_cash
 assert(not F.purchase(s,false) and F.purchase(s,true) and not F.purchase(s,true))
 assert(f.cash==cash-45 and f.supply==supply-15 and s.player.personal_cash==personal)
 M.step(s,3);s=reload(s);assert(F.status(s,"AL").capacity.ground==4)
 M.step(s);assert(F.status(s,"AL").capacity.ground==5 and not F.purchase(s,true))
end)
test("an escort can request an alternate path, the contract survives the delay",function()
 local s=fresh()
 for id,m in pairs(s.missions.board) do
  if m.faction=="AL" and m.kind=="escort" then
   assert(M.accept_mission(s,id));assert(M.reroute_convoy(s,m.shipment,true))
   assert(fight(s,m.shipment,"escort").result=="escorted")
   M.step(s);assert(m.state=="accepted" and s.missions.paid==0)
   M.step(s);assert(m.state=="success" and s.missions.paid==25)
   return
  end
 end
 error("missing escort")
end)
test("automatic dispatcher prefers a safe bypass when patrols are unavailable",function()
 local s=M.new{mobile_ai=true};local id=assert(L.dispatch(s,"AL","AL02",16))
 s.mobile.cooldown.AL=24
 V.auto(s,M);local row=V.list(s)[1]
 assert(row.detour=="precaution" and row.risk==1 and row.eta==12 and not V.find(s,id).escort)
 assert(M.validate(s))
end)
test("three shipments can deny a vehicle but cannot prevent a foot reinforcement",function()
 local s,c,o=trial.start("BG01","squad",3)
 for i=2,4 do assert(L.dispatch(s,"VA","VA0"..i,8)) end
 assert(F.status(s,"VA").ground==0)
 trial.step(s,c,"reinforce",{lane="left",confirm=true})
 local trip=o.raid.transports[1]
 assert(trip.mode=="foot" and trip.duration==5 and F.status(s,"VA").on_road==3)
 assert(M.validate(s))
end)
test("paid bypass of a corporate route uses its own pool and only four income ticks",function()
 local s=fresh();local w=s.corporate
 local sh=assert(V.company(s,"park",true));local c=Road.context(V.list(s)[1])
 assert(V.company(s,"waterfront",true) and not V.company(s,"arasaka",true))
 assert(F.status(s,"AR").ground==0 and F.status(s,"MT").ground==2 and F.status(s,"AL").ground==4)
 local stock=w.companies.AR.supply
 assert(M.reroute_convoy(s,sh,true) and w.companies.AR.supply==stock-2)
 assert(not M.enter_convoy(s,sh,"intercept",c) and V.preview(s,sh)==nil)
 M.step(s,4);s=reload(s)
 assert(V.find(s,sh).funded==8 and F.status(s,"AR").on_road==1)
 M.step(s);local r=s.logistics.company_receipts[sh]
 assert(r.amount==8 and r.hour==30 and r.detour=="ordered" and F.status(s,"AR").ground==1)
 M.step(s);assert(F.status(s,"AR").ground==2)
end)
test("operator change consumes the old vehicle turnaround, never the new operator's",function()
 local s=fresh();local id=assert(V.company(s,"sunshine",true))
 assert(M.reroute_convoy(s,id,true));M.step(s)
 local w=s.corporate;w.sites.sunshine.guards=0;M.corporate.finish(w,"sunshine","transfer","AR")
 M.step(s);assert(s.logistics.company_receipts[id].cancelled and F.status(s,"MT").returning==1)
 assert(F.status(s,"AR").ground==2 and V.company(s,"sunshine",true))
end)
test("intercepted cargo alters both bastions before entry, guard still deploys",function()
 for _,id in ipairs({"BG","ML"}) do
  local s,o,c,r=siege(id,"intercept")
  local t,p,d,delivered=siege(id,"escort")
  assert(r.received==7 and r.seized==8 and delivered.received==15)
  assert(M.battle(s).shortage==2 and M.battle(t).shortage==0)
  assert(o.raid.next_wave==p.raid.next_wave+4 and o.last.defense.units<p.last.defense.units and o.last.defense.units>=1)
  assert(s.nodes[id.."01"].owner==id and s.factions[id].state=="active")
  reload(s)
 end
end)
test("critical fuel loss grounds AV and suppresses the secondary elite package",function()
 for _,id in ipairs({"BG","ML"}) do
  local s,o,c=siege(id,"intercept");local reached=false
  for i=1,55 do
   if not s.front then break end
   if o.phase>=3 then
    reached=true
    for _,role in ipairs(o.last.defense.roles) do assert(role~="elite_implant_tier") end
    assert(o.last.defense.arrival~="av_candidate")
   end
   trial.step(s,c,trial.decide(s,false))
  end
  assert(reached)
  for _,t in ipairs(o.raid.transports) do assert(t.original~="av") end
 end
end)
test("resupply removes only delivered shortages, never from local production",function()
 local s=fresh();local id=assert(L.dispatch(s,"BG","BG01",16,true))
 assert(fight(s,id,"intercept").result=="intercepted");M.step(s)
 assert(F.defense(s,"BG","BG01")==2)
 join(s,"BG",true)
 assert(not M.supply_bastion(s,6,false) and M.supply_bastion(s,6,true))
 M.step(s);local grade,missing=F.defense(s,"BG","BG01");assert(grade==1 and missing==3)
 s.nodes.BG01.stock=12
 assert(M.supply_bastion(s,6,true));M.step(s);assert(F.defense(s,"BG","BG01")==0)
end)
test("autonomous actors cannot raid inbound headquarters freight",function()
 local s=M.new{ai=true,seed=3}
 local id=assert(L.dispatch(s,"AL","AL01",16,true))
 M.step(s);assert(s.logistics.receipts[id].seized==0 and not s.fleet.AL.shortage)
end)
test("a single prepared elite reacts only to a verified open interaction",function()
 local A=M.tactics
 local function team()
  return A.new({{id="a",role="elite_max_tier"},{id="b",role="elite_implant_tier"}},{faction="BG",level=3,objective="hold"})
 end
 local function frame(t)
  local o={scene_verified=true,protected=false,synthetic=true,tick=t,units={},target_visible=true,
   target_lane="left",target_action="engage",exposed_objective=true}
  for _,id in ipairs({"a","b"}) do
   o.units[id]={lane="left",alive=true,ammo=1,hp=1,in_cover=true,suppressed=false,can_reload=true,
    can_support=true,can_interfere=false,can_move=true,can_cover=true,can_retreat=false,can_engage=true}
  end
  return o
 end
 local function attempts(a,o)
  local n=0;for _,u in ipairs(assert(A.plan(a,o)).actions) do if u.action=="cutoff" then n=n+1 end end
  return n
 end
 local a=team();assert(attempts(a,frame(1))==1 and attempts(a,frame(2))==0)
 local o=frame(1);o.exposed_objective=nil;assert(attempts(team(),o)==0)
 o=frame(1);o.target_visible=false;o.target_lane=nil;o.target_action=nil
 assert(not A.plan(team(),o))
 o=frame(1);o.units.a.suppressed=true;o.units.b.ammo=0
 assert(attempts(team(),o)==0)
end)
print("TOTAL FLEET "..count.." PASS")
