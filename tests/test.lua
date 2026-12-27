package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;"..package.path
local M=require("core");local R,C,L=M.registry,M.career,M.logistics
local T,Q,P=M.territory,M.missions,require("ngd_persistence")
local passed=0
local function test(name,fn) io.write("TEST "..name.." ... ");io.flush();fn();passed=passed+1;print("PASS") end
local function eq(a,b)
 if type(a)~=type(b) then return false end;if type(a)~="table" then return a==b end
 for k,v in pairs(a) do if not eq(v,b[k]) then return false end end;for k in pairs(b) do if a[k]==nil then return false end end;return true
end
local function advance(s,n) for _=1,n do M.step(s,1) end end
local function count(t) local c=0;for _ in pairs(t) do c=c+1 end;return c end
local function fresh() return M.new({ai=false}) end
local function tension(s,a,b,v) s.relations[R.key(a,b)].tension=v or 80 end
local function owners(s) local o={};for id,n in pairs(s.nodes) do o[id]=n.owner or "-" end;return o end
local function done(s,id,max)
 for _=1,max or 160 do if not s.active[id] then return s.completed[id] end;M.step(s) end
 error("operation not resolved "..id)
end
local function entry(s,f)
 local id=assert(C.offer_entry(s,f));assert(C.accept(s,id));assert(C.resolve(s,id,true));return id
end
local function job(s,k,success)
 local id=assert(C.offer(s,k));assert(C.accept(s,id));assert(C.resolve(s,id,success~=false));return id
end
local function leader(s,f,mode)
 entry(s,f);for _=1,6 do job(s,"diplomacy") end
 local id=assert(C.offer_leadership(s,mode));assert(C.accept(s,id));assert(C.resolve(s,id,true));assert(s.player.rank==6)
end
local function mission(s,f,kind)
 local ks={};for id,m in pairs(s.missions.board)do if m.faction==f and m.kind==kind and m.state=="offered" then ks[#ks+1]=id end end
 table.sort(ks);assert(ks[1],"missing mission "..kind.." for "..f);return ks[1],s.missions.board[ks[1]]
end
local function contract(s,f,n)
 local id=assert(C.offer_contract(s,f,n));assert(C.accept(s,id));return id
end
test("fixed 11 factions / 50 synthetic areas / 55 relations, not canon",function()
 local s=fresh();assert(count(s.factions)==11 and count(s.nodes)==50 and count(s.relations)==55)
 local occupied=0;for id,n in pairs(s.nodes) do if n.owner then occupied=occupied+1 end;assert(R.nodes[id].lore_owner_status~="confirmed") end
 assert(occupied==47 and s.lab_only and R.factions.BG.lore.count_min==nil and R.factions.AN.lab.cell)
 assert(s.factions.VA.units>s.factions.TC.units and s.factions.TC.units>s.factions.MX.units)
 for _,r in pairs(s.relations) do assert(r.status=="peace") end
 assert(M.relation(s,"MX","TC").score<0 and eq(M.relation(s,"MX","TC"),M.relation(s,"TC","MX")))
 local q=M.new({seed=77,intensity=3,npc_cap=32});assert(eq(s.nodes,q.nodes) and eq(s.factions,q.factions) and eq(s.relations,q.relations))
end)
test("AI protection: weak factions, last holdings and bastions",function()
 local s=fresh();tension(s,"TC","MX");tension(s,"VA","VB");tension(s,"TC","VA")
 assert(M.protection(s,"TC","MX"));assert(M.protection(s,"VA","VB"));assert(not M.protection(s,"TC","VA"))
 assert(not M.begin(s,"TC","MX01") and not M.begin(s,"VA","VB02") and not M.begin(s,"TC","VA01"))
 assert(not M.begin(s,"TC","U1") and not M.diplomacy(s,"TC","VA","war"))
end)
test("bounded clash, ownership and permanent force preserved",function()
 local s=fresh();tension(s,"TC","VA");local start=owners(s);local a=s.factions.TC.units;local b=s.factions.VA.units
 local o=assert(M.begin(s,"TC","VA02"));assert(o.kind=="skirmish" and not o.player and o.attack_alloc<=6 and o.defense_alloc<=6)
 assert(not M.begin(s,"TC","VA03"));local r=done(s,o.id);assert(r.elapsed==3 and eq(start,owners(s)) and not next(s.active))
 -- Natural recruitment may increase the permanent forces, but skirmishes never deduct them.
 assert(s.factions.TC.units>=a and s.factions.VA.units>=b and s.metrics.skirmish_resolved==1)
 assert((s.metrics.capture or 0)==0 and M.relation(s,"TC","VA").status=="peace")
end)
test("protect defender becoming weak during clash",function()
 local s=fresh();tension(s,"TC","VA");local o=assert(M.begin(s,"TC","VA02"))
 s.factions.VA.units=math.max(6,o.defense_alloc)
 assert(done(s,o.id).status=="cancelled" and o.reason=="protection triggered")
end)
test("explicit membership and V confirmation, escalation of existing clash",function()
 local s=fresh();tension(s,"TC","VA");local o=assert(M.begin(s,"TC","VA02"))
 assert(not M.player_escalate(s,"TC","VA02",{confirm=true}))
 entry(s,"TC");assert(not M.player_escalate(s,"TC","VA02",{}))
 local q=assert(M.player_escalate(s,"TC","VA02",{confirm=true}));assert(q.id==o.id and q.kind=="territorial" and q.player and s.serial==1)
 assert(M.relation(s,"TC","VA").status=="war" and M.committed(s,"TC")<=s.factions.TC.units)
 assert(not M.begin(s,"TC","VA03") and not M.player_escalate(s,"VA","TC02",{confirm=true}))
end)
test("formal diplomatic agreements and cancellation",function()
 local s=fresh();entry(s,"TC");assert(M.diplomacy(s,"TC","VA","pact"));assert(not M.player_escalate(s,"TC","VA02",{confirm=true}))
 assert(M.diplomacy(s,"TC","VA","peace"));local o=assert(M.player_escalate(s,"TC","VA02",{confirm=true}))
 assert(M.diplomacy(s,"TC","VA","truce"));assert(o.status=="cancelled" and not M.conflict(s,"VA02"))
 assert(not M.player_escalate(s,"TC","VA03",{confirm=true}) and not M.diplomacy(s,"TC","VA","peace"))
end)
test("contract exact target and last holding explicit second confirmation",function()
 local s=fresh();local id=contract(s,"VA","MX01")
 assert(not M.player_escalate(s,"VA","TC02",{confirm=true,allow_extinction=true}))
 assert(not M.player_escalate(s,"VA","MX01",{confirm=true}))
 s.factions.VA.units=300
 local o=assert(M.player_escalate(s,"VA","MX01",{confirm=true,allow_extinction=true}))
 assert(o.phases==4 and o.player.task==id and o.allow_extinction)
 local r=done(s,o.id,240);assert(r.status=="won",r.reason)
 assert(s.factions.MX.state=="dispersed" and s.factions.MX.units==0 and s.nodes.MX01.owner=="VA")
 assert(s.player.personal_cash==70 and s.player.tasks[id].state=="success")
 assert(not M.player_escalate(s,"VA","TC02",{confirm=true}))
end)
test("new unassigned foothold, stabilization income and no replay payout",function()
 local s=fresh();local id=contract(s,"VA","U1")
 local o=assert(M.player_escalate(s,"VA","U1",{confirm=true}));assert(done(s,o.id).status=="won")
 assert(s.nodes.U1.owner=="VA" and s.nodes.U1.state=="stabilizing" and (s.nodes.U1.income_total or 0)==0)
 advance(s,7);assert(s.nodes.U1.state=="stabilizing" and (s.nodes.U1.income_total or 0)==0)
 advance(s,1);assert(s.nodes.U1.state=="stable" and (s.nodes.U1.income_total or 0)==0)
 advance(s,1);assert(s.nodes.U1.income_total>0 and s.player.personal_cash==70 and not C.resolve(s,id,true))
end)
test("recovery after synthetic collapse uses unassigned land only",function()
 local s=M.fixture_disperse(fresh(),"MX","TC")
 assert(s.factions.MX.state=="dispersed" and not M.begin(s,"MX","U1"))
 advance(s,19);assert(s.factions.MX.state=="dispersed");advance(s,1);assert(s.factions.MX.state=="reforming")
 advance(s,60);assert(s.factions.MX.units>=16);assert(not M.begin(s,"MX","MX01"))
 local o=assert(M.begin(s,"MX","U2"));assert(o.kind=="recovery" and not o.player)
 assert(done(s,o.id).status=="won" and s.factions.MX.state=="returning")
 advance(s,8);assert(s.factions.MX.state=="active" and s.factions.MX.recoveries==1 and s.nodes.MX01.owner=="TC")
end)
test("recovery must wait if all unassigned areas occupied",function()
 local s=M.fixture_disperse(fresh(),"MX","TC")
 for _,n in ipairs({"U1","U2","U3"}) do s.nodes[n].owner="VA";s.nodes[n].state="stable" end
 advance(s,80);s.ai=true;advance(s,80);assert(s.factions.MX.state=="reforming" and M.owned(s,"MX",false)==0)
 assert(not M.begin(s,"MX","MX01"));assert((s.metrics.capture or 0)==0)
end)
test("central depot / delayed delivery / conservation / invalid freight",function()
 local s=fresh();local f=s.factions.VA;local stock=s.nodes.VA02.stock;local supply=f.supply
 local id=assert(L.dispatch(s,"VA","VA02",10));local sh=s.logistics.in_transit[id]
 assert(f.supply==supply-10 and s.nodes.VA02.stock==stock and sh.eta>s.hour and sh.route.source=="VA01")
 assert(not L.dispatch(s,"VA","VA02",10) and not L.dispatch(s,"VA","TC02",10) and not L.dispatch(s,"VA","VA03",99999))
 advance(s,sh.eta/6);assert(not s.logistics.in_transit[id] and s.logistics.delivered>0 and s.logistics.dispatched==s.logistics.delivered+s.logistics.spoiled)
 assert(L.route(s,"VA","VA01").cost==0 and L.route(s,"VA","BG01").cost>0 and M.validate(s))
end)
test("freight loss when target changes owner while en route",function()
 local s=fresh();local id=assert(L.dispatch(s,"VA","VA02",10));local eta=s.logistics.in_transit[id].eta
 s.nodes.VA02.owner="TC" -- explicit laboratory fixture
 advance(s,eta/6);assert(s.logistics.spoiled==10 and s.logistics.delivered==0 and M.validate(s))
end)
test("trade cannot bypass treaties and conserves stock and treasury",function()
 local s=fresh();local a,b=s.factions.MX,s.factions.AL
 assert(not M.trade(s,"MX","AL",8,6));assert(M.diplomacy(s,"MX","AL","pact"))
 local money=a.cash+b.cash;local supply=a.supply+b.supply;assert(M.trade(s,"MX","AL",8,6))
 assert(a.cash+b.cash==money and a.supply+b.supply==supply and not M.trade(s,"MX","AL",99999,6))
end)
test("11 unique entry themes, tasks cannot be replayed or join twice",function()
 local themes={};for _,id in ipairs(R.ids) do local s=fresh();local t=entry(s,id)
  assert(s.player.member==id and s.player.rank==1 and not C.resolve(s,t,true) and s.player.tasks[t].state=="success")
  assert(not themes[s.player.tasks[t].theme]);themes[s.player.tasks[t].theme]=true
  assert(not C.offer_entry(s,id) and not C.offer(s,"command"))
 end;assert(count(themes)==11)
end)
test("six ranks, failed leadership and trust progression, separate funds",function()
 local s=fresh();entry(s,"VA");assert(not C.offer_leadership(s,"trust"))
 for i=1,6 do local t=job(s,"diplomacy");assert(not C.resolve(s,t,true))
  if i==1 then assert(s.player.rank==2) elseif i==3 then assert(s.player.rank==3) elseif i==4 then assert(s.player.rank==4) end
 end
 assert(s.player.rank==5 and s.player.personal_cash==180);local f=s.factions.VA;local cash=f.cash
 assert(not C.spend(s,26,"supply"));assert(C.spend(s,20,"supply") and f.cash==cash-20 and s.player.personal_cash==180)
 local t=assert(C.offer_leadership(s,"trust"));assert(C.accept(s,t));assert(C.resolve(s,t,false));assert(s.player.rank==5)
 job(s,"diplomacy");t=assert(C.offer_leadership(s,"trust"));assert(C.accept(s,t));assert(C.resolve(s,t,true));assert(s.player.rank==6)
 assert(C.spend(s,30,"defense") and s.player.personal_cash==210)
end)
test("challenge path, leaving records old rank and lowers reputation",function()
 local s=fresh();leader(s,"TC","challenge");local rep=s.player.profiles.TC.rep
 assert(C.leave(s));assert(s.player.rank==0 and s.player.profiles.TC.archived_rank==6 and s.player.profiles.TC.rep==rep-12)
 entry(s,"MX");assert(s.player.rank==1 and s.player.member=="MX")
end)
test("leader owns key diplomacy, AI cannot choose offensive stance",function()
 local s=fresh();leader(s,"TC","trust");tension(s,"TC","VA")
 assert(not M.begin(s,"TC","VA02") and not M.diplomacy(s,"TC","VA","pact"))
 assert(not M.player_diplomacy(s,"VA","pact",nil,false))
 assert(M.player_diplomacy(s,"VA","pact",nil,true));assert(M.relation(s,"VA","TC").status=="pact")
end)
test("commander commands linked operation only; three serious defeats remove leader",function()
 local s=fresh();leader(s,"TC","challenge");local personal=s.player.personal_cash
 for i=1,3 do
  local o=assert(M.player_escalate(s,"TC","VA02",{confirm=true}))
  assert(not M.player_command(s,"not_an_op","hold"))
  assert(M.player_command(s,o.id,"hold"));assert(M.player_command(s,o.id,"assist"));assert(not M.player_command(s,o.id,"hold"))
  assert(M.player_command(s,o.id,"retreat"));assert(o.status=="lost")
  if i==2 then assert(s.player.warning and s.player.rank==6) end
  advance(s,12)
 end
 assert(s.player.rank==5 and not s.player.warning and s.player.personal_cash==personal)
end)
test("elite logical records, phase difficulty, no NPC/AV spawn",function()
 local s=fresh();local w=M.fixture_weaken(fresh(),"BG","VA")
 local a,b,c=M.threat(s,"BG01",1),M.threat(w,"BG01",1),M.threat(s,"BG01",4)
 assert(a>b and c>a);local p=M.unit_plan(s,"BG","BG01",4)
 assert(not p.physical_spawn_allowed and p.arrival_candidate=="av_candidate")
 for _,v in ipairs(p.units) do assert(v.display_faction=="BARGHEST" and not v.physical_spawn_allowed and not v.recordID) end
 entry(s,"VA");local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true}));assert(o.phases==4)
 print(string.format("\nTHREAT early=%.2f weakened=%.2f phase4=%.2f",a,b,c))
end)
test("coalition against shared pressure, no automatic formal war",function()
 local s=fresh()
 for _,id in ipairs({"6S01","6S02","6S03","6S04","6S05"}) do s.nodes[id].owner="BG" end
 tension(s,"VA","BG",100);tension(s,"TC","BG",100);s.ai=true;advance(s,4)
 local found=false;for _,c in pairs(s.coalitions) do if c.target=="BG" and c.members.VA and c.members.TC then found=true end end
 assert(found and M.relation(s,"VA","BG").status=="peace" and M.validate(s))
end)
test("RAM deterministic restore: active operation, freight, rank, RNG",function()
 local s=fresh();entry(s,"TC");tension(s,"TC","VA")
 assert(M.begin(s,"TC","VA02"));assert(L.dispatch(s,"TC","TC02",10));s.ai=true
 local snap=M.snapshot(s);local q=M.restore(snap);advance(s,100);advance(q,100);assert(eq(s,q) and snap.hour==0)
 local bad=M.snapshot(s);bad.factions.VA.cash=-1;assert(not pcall(M.restore,bad))
end)
test("365-day autonomy on three seeds and three intensities (30/90/365 checkpoints)",function()
 for i,seed in ipairs({71,911,2027}) do
  local s=M.new({seed=seed,intensity=i});local start=owners(s)
  for day=1,365 do
   M.step(s,4);assert(eq(start,owners(s)) and (s.metrics.dispersed or 0)==0 and (s.metrics.capture or 0)==0)
   for _,r in pairs(s.relations) do assert(r.status~="war") end
   for _,f in pairs(s.factions) do assert(f.state=="active") end
   for _,o in pairs(s.active) do assert(o.kind=="skirmish" and not o.player and M.owned(s,o.defender,false)>1) end
   if day==30 or day==90 or day==365 then
    print(string.format("\nSOAK seed=%d intensity=%d day=%d ops=%d clashes=%d cancelled=%d diplomacy=%d coalitions=%d shipments=%d dispatched=%d delivered=%d spoiled=%d capture=%d dispersed=%d active=11 missions=%d upgrades=%d incidents=%d garrison_orders=%d",seed,i,day,s.serial,s.metrics.skirmish_resolved or 0,s.metrics.operation_cancelled or 0,s.metrics.diplomacy or 0,s.metrics.coalition_formed or 0,s.logistics.serial,s.logistics.dispatched,s.logistics.delivered,s.logistics.spoiled,s.metrics.capture or 0,s.metrics.dispersed or 0,s.metrics.mission_offered or 0,s.metrics.development_completed or 0,s.missions.event_serial,s.development.garrison_changes));io.flush()
   end
  end
  assert(s.serial>0 and s.logistics.serial>0 and (s.metrics.skirmish_resolved or 0)>0 and s.missions.serial>0 and (s.metrics.development_completed or 0)>0 and not s.missions.active)
 end
end)
test("same-seed paired intensity at 90 days",function()
 local totals={}
 for i=1,3 do local s=M.new({seed=71,intensity=i});local start=owners(s)
  for _=1,90 do M.step(s,4);assert(eq(start,owners(s)) and (s.metrics.dispersed or 0)==0) end
  totals[i]=s.serial
  print(string.format("\nPAIRED seed=71 intensity=%d days=90 ops=%d",i,s.serial))
 end
 assert(totals[1]<totals[2] and totals[2]<totals[3])
end)
test("member can supply own reforming faction and resume after revival",function()
 local s=fresh();entry(s,"MX");M.fixture_disperse(s,"MX","TC");assert(s.player.suspended and not C.offer(s,"logistics"))
 advance(s,20);local f=s.factions.MX;local cash,supply=f.cash,f.supply;local id=job(s,"logistics")
 assert(s.player.tasks[id].recovery_aid and f.cash==cash+10 and f.supply==supply+8 and s.player.suspended)
 advance(s,60);local o=assert(M.begin(s,"MX","U1"));assert(done(s,o.id).status=="won");advance(s,8)
 assert(not s.player.suspended and s.player.member=="MX" and f.state=="active")
end)
test("independent contract can be withdrawn, rival switch has reputation consequences",function()
 local s=fresh();local id=contract(s,"VA","TC02");assert(C.cancel(s,id) and not C.cancel(s,id))
 leader(s,"TC","challenge");assert(C.leave(s));local rep=s.player.profiles.TC.rep;tension(s,"TC","VA",80)
 entry(s,"VA");assert(s.player.profiles.TC.rep==rep-8 and M.relation(s,"TC","VA").status=="peace")
end)
test("player-caused collapse with continuing AI recovery over 180 days",function()
 local s=fresh();contract(s,"VA","MX01");s.factions.VA.units=300
 local o=assert(M.player_escalate(s,"VA","MX01",{confirm=true,allow_extinction=true}))
 assert(done(s,o.id,240).status=="won");s.ai=true
 for _=1,180 do M.step(s,4);assert((s.metrics.dispersed or 0)==1) end
 assert(s.factions.MX.state=="active" and s.factions.MX.recoveries==1 and (s.metrics.capture or 0)==2 and s.nodes.MX01.owner=="VA")
 print(string.format("\nINTERVENTION days=180 capture=%d dispersed=%d revived=%d ops=%d",s.metrics.capture,s.metrics.dispersed,s.metrics.revived,s.serial))
end)
test("rank gated development, paid before construction, completion and capacity",function()
 local s=fresh();entry(s,"VA");assert(not M.player_build(s,"VA02","fort",true))
 for _=1,6 do job(s,"diplomacy")end
 assert(s.player.rank==5 and not M.player_build(s,"VA02","economy",true) and not M.player_build(s,"TC02","fort",true) and not M.player_build(s,"VA02","fort",false))
 local f=s.factions.VA;local cash,supply=f.cash,f.supply
 local id=assert(M.player_build(s,"VA02","fort",true));assert(f.cash==cash-25 and f.supply==supply-12 and s.nodes.VA02.levels.fort==0)
 assert(not M.player_build(s,"VA02","depot",true));advance(s,3);assert(s.development.orders[id].state=="building")
 advance(s,1);assert(s.development.orders[id].state=="complete" and T.fort(s.nodes.VA02)>1)
 local depot=assert(M.player_build(s,"VA02","depot",true));advance(s,4);assert(s.development.orders[depot].state=="complete" and T.capacity(s.nodes.VA02)==50)
 s.nodes.VA02.stock=44;local sh=assert(L.dispatch(s,"VA","VA02",10));advance(s,s.logistics.in_transit[sh].eta/6-s.hour/6)
 assert(s.logistics.receipts[sh].received>0 and s.nodes.VA02.stock<=50 and M.validate(s))
end)
test("garrison consumes mobile capacity, moves into combat and returns exactly once",function()
 local s=fresh();leader(s,"VA","trust");local n=s.nodes.VA02;local before=M.free(s,"VA")
 assert(M.player_garrison(s,"VA02",6,true));assert(n.garrison==6 and M.free(s,"VA")==before-6)
 assert(not M.player_garrison(s,"VA03",999,true) and not M.player_garrison(s,"TC02",2,true))
 tension(s,"TC","VA");local op=assert(M.begin(s,"TC","VA02"));assert(op.defense_reserved==6 and n.garrison==0 and M.committed(s,"VA")>=6)
 assert(not M.player_garrison(s,"VA02",2,true));assert(done(s,op.id));assert(n.garrison==6 and M.validate(s))
end)
test("construction pauses under conflict, cancels on ownership change",function()
 local s=fresh();leader(s,"TC","trust");local id=assert(M.player_build(s,"TC02","fort",true))
 assert(C.leave(s));entry(s,"VA");s.factions.VA.units=300
 local o=assert(M.player_escalate(s,"VA","TC02",{confirm=true}));local due=s.development.orders[id].due
 advance(s,1);assert(s.development.orders[id].due==due+6)
 assert(done(s,o.id,240).status=="won" and s.nodes.TC02.owner=="VA" and s.development.orders[id].state=="cancelled" and not s.nodes.TC02.building)
end)
test("dynamic escort links actual shipment and one-time funded payout",function()
 local s=fresh();local id,m=mission(s,"VA","escort");local cash=s.factions.VA.cash
 assert(M.accept_mission(s,id));assert(m.shipment and s.logistics.in_transit[m.shipment] and s.factions.VA.cash==cash-m.reward)
 assert(not C.resolve(s,m.task,true) and not M.accept_mission(s,id) and not M.player_escalate(s,"VA","TC02",{confirm=true}))
 assert(M.observe_mission(s,id,"escort") and not M.observe_mission(s,id,"escort"))
 local sh=s.logistics.in_transit[m.shipment];advance(s,(sh.eta-s.hour)/6)
 assert(m.state=="success" and s.player.personal_cash==m.reward and s.missions.paid==m.reward and s.logistics.receipts[m.shipment].received>=6)
 assert(not M.observe_mission(s,id,"escort") and not M.withdraw_mission(s,id) and M.validate(s))
end)
test("escort absent or target lost yields no reward",function()
 local s=fresh();local id,m=mission(s,"VA","escort");assert(M.accept_mission(s,id))
 local sh=s.logistics.in_transit[m.shipment];advance(s,(sh.eta-s.hour)/6)
 assert(m.state=="failed" and s.player.personal_cash==0 and s.missions.refunded==m.reward)
end)
test("defense mission linked to concrete clash, no territorial change",function()
 local s=fresh();tension(s,"TC","VA");local o=assert(M.begin(s,"TC","VA02"));o.route.efficiency=.35;o.attack_alloc=1
 Q.scan(s,M);local id,m=mission(s,"VA","defense");assert(m.op==o.id and M.accept_mission(s,id) and M.observe_mission(s,id,"defense"))
 assert(done(s,o.id).status=="lost")
 assert(m.state=="success" and s.nodes.VA02.owner=="VA" and s.player.personal_cash==m.reward and not s.missions.active)
end)
test("mission cancellation releases escrow, wrong affiliation denied",function()
 local s=fresh();entry(s,"VA");local wrong=mission(s,"TC","service");assert(not M.accept_mission(s,wrong))
 local id,m=mission(s,"VA","service");local cash=s.factions.VA.cash;assert(M.accept_mission(s,id))
 assert(not C.leave(s) and not C.cancel(s,m.task) and not M.observe_mission(s,id,"service"))
 assert(M.withdraw_mission(s,id) and s.factions.VA.cash==cash and s.missions.refunded==m.reward and not s.player.active_task and C.leave(s))
end)
test("context diplomacy and reconnaissance never grant capture or formal war",function()
 local s=fresh();local before=owners(s);local id,m=mission(s,"TC","mediation")
 local r=s.relations[R.key(m.faction,m.other)];local score=r.score
 assert(M.accept_mission(s,id));advance(s,1);assert(M.observe_mission(s,id,"mediation"))
 assert(r.score==math.min(100,score+4) and r.status=="peace" and eq(before,owners(s)))
 local rid=mission(s,"TC","recon");assert(M.accept_mission(s,rid));advance(s,1);assert(M.observe_mission(s,rid,"recon") and eq(before,owners(s)) and not M.player_escalate(s,"TC","MX01",{confirm=true,allow_extinction=true}))
end)
test("command assignment requires new paid-free garrison assignment and real rank",function()
 local s=fresh();leader(s,"VA","trust");Q.scan(s,M)
 -- Board cap may be occupied by background offers: advance past their expiry then rescan.
 local id,m=mission(s,"VA","command")
 assert(M.accept_mission(s,id));advance(s,1);assert(not M.observe_mission(s,id,"command"))
 assert(M.player_garrison(s,m.node,4,true));assert(M.observe_mission(s,id,"command") and m.state=="success")
end)
test("incidents from world conditions, suspected betrayal cannot create war",function()
 local s=fresh();assert(M.diplomacy(s,"TC","VA","pact"));s.factions.TC.supply=10
 s.relations[R.key("TC","VA")].score=5;s.factions.TC.morale=.60
 Q.scan(s,M);assert((s.metrics.incident_suspected_betrayal or 0)>0 and (s.metrics.incident_internal_dispute or 0)>0)
 assert(M.relation(s,"TC","VA").status=="pact" and (s.metrics.capture or 0)==0)
 local n=s.missions.event_serial;Q.scan(s,M);assert(s.missions.event_serial==n)
end)
test("offer expiry terminal, unobserved assignment no reward",function()
 local s=fresh();local id,m=mission(s,"VA","service");assert(M.accept_mission(s,id));advance(s,12)
 assert(m.state=="failed" and not s.player.active_task and s.player.personal_cash==0)
end)
test("data-only persistence deterministic, campaign and tamper rejected",function()
 local s=fresh();leader(s,"VA","trust");assert(M.player_garrison(s,"VA01",4,true));assert(M.player_build(s,"VA03","depot",true))
 local id,m=mission(s,"VA","escort");assert(M.accept_mission(s,id));assert(M.observe_mission(s,id,"escort"))
 local data=assert(P.encode(M,s,"playthrough1",7));local q,meta=P.decode(M,data,"playthrough1");assert(q and eq(s,q) and meta.generation==7)
 assert(not P.decode(M,data,"other_playthrough"))
 assert(not P.decode(M,data:sub(1,-2).."!", "playthrough1"))
 assert(not P.decode(M,"return os.execute('invalid')","playthrough1"))
 assert(not P.encode(M,s,"../escape",1))
 advance(s,20);advance(q,20);assert(eq(s,q) and s.missions.board[id].state=="success")
end)
test("migration of actual v0.3 snapshot retains operation, career, shipment and new schema",function()
 local f=assert(io.open("tests/fixtures/v03_checkpoint.dat","rb"));local data=f:read("*a");f:close()
 local s,m=P.decode(M,data,"legacy_demo");assert(s and m.migrated and m.from_version==3 and s.version==M.VERSION)
 assert(s.player.member=="TC" and s.player.rank==1 and s.active["op000001"] and s.logistics.in_transit.ship1 and s.nodes.TC01.levels.fort==0)
 advance(s,8);assert(M.validate(s) and s.logistics.receipts.ship1 and s.completed["op000001"])
end)
test("two-slot save, recovery after corrupt newest, no silent overwrite if both damaged",function()
 local root="tests";local id="ngd04_test_"..os.time().."_"..math.random(100000,999999)
 local function file(slot)return root.."/ngd_lab_"..id.."."..slot..".dat"end
 local function corrupt(slot)local f=assert(io.open(file(slot),"wb"));f:write("invalid");f:close()end
 local s=fresh();local a=assert(P.save(M,root,id,s));assert(a.generation==1 and a.slot=="a")
 advance(s,4);local b=assert(P.save(M,root,id,s));assert(b.generation==2 and b.slot=="b")
 local copy,meta=P.load(M,root,id);assert(eq(s,copy) and meta.generation==2)
 corrupt("b");local older,om=P.load(M,root,id);assert(older.hour==0 and om.generation==1 and om.fallback)
 local c=assert(P.save(M,root,id,s));assert(c.generation==2 and c.slot=="b");assert(eq(s,P.load(M,root,id)))
 corrupt("a");corrupt("b");assert(not P.load(M,root,id) and not P.save(M,root,id,s))
 os.remove(file("a"));os.remove(file("b"))
end)
test("neutral 50-slot canonical audit fails closed; unknown does not mean free",function()
 local A=require("ngd_map_audit");local rows=A.template()
 local result=A.check(rows,R);assert(not result.ready and result.confirmed==0 and result.pending==50 and not result.physical_spawn_allowed)
 rows[1].free_for_recovery=true;rows[1].audit_id=rows[2].audit_id
 result=A.check(rows,R);assert(not result.ready and result.confirmed==0 and #result.errors>0)
end)
test("90-day contract campaign with repeated serialized reloads and balanced escrow",function()
 local s=M.new({seed=404,intensity=3});local original=owners(s);local successes,reloads=0,0
 for day=1,90 do
  local choices={};for id,m in pairs(s.missions.board)do
   if m.state=="offered" and (m.kind=="service" or m.kind=="recon" or m.kind=="mediation") then choices[#choices+1]=id end
  end
  table.sort(choices)
  for _,id in ipairs(choices)do
   local m=s.missions.board[id]
   if M.accept_mission(s,id) then advance(s,1)
    if M.observe_mission(s,id,m.kind) then successes=successes+1
    elseif s.missions.active then assert(M.withdraw_mission(s,id))end
    break
   end
  end
  while s.hour<day*24 do advance(s,1)end
  assert(eq(original,owners(s)) and (s.metrics.dispersed or 0)==0 and (s.metrics.capture or 0)==0 and not s.missions.active)
  assert(s.player.personal_cash==s.missions.paid)
  if day%7==0 then local data=assert(P.encode(M,s,"campaign_stress",day));local restored=assert(P.decode(M,data,"campaign_stress"));assert(eq(s,restored));s=restored;reloads=reloads+1 end
 end
 assert(successes>=60 and reloads==12 and M.validate(s))
 print(string.format("\nCONTRACT_STRESS days=90 success=%d paid=%d reloads=%d offered=%d capture=0 dispersed=0",successes,s.missions.paid,reloads,s.missions.serial))
end)
test("mock CET initialization and overlay (no game API calls)",function()
 local events={};registerForEvent=function(k,f) events[k]=f end
 ImGui=setmetatable({}, {__index=function(_,k) if k=="Button" then return function() return false end end;return function() end end})
 dofile("game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/init.lua")
 events.onInit();events.onOverlayOpen();events.onDraw();events.onOverlayClose();events.onDraw();registerForEvent=nil;ImGui=nil
end)
print("TOTAL "..passed.." PASS")
