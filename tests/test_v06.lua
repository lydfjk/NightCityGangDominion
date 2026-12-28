package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core");local A,F,G,H,J=M.tactics,M.field,M.mobile,M.threats,M.interactions
local E=require("ngd_encounter_port");local B=require("ngd_runtime");local P=require("ngd_persistence");local Arena=require("arena")
local count=0
local function test(name,fn)io.write("TEST "..name.." ... ");io.flush();fn();count=count+1;print("PASS")end
local function eq(a,b)if type(a)~=type(b)then return false end;if type(a)~="table"then return a==b end;for k,v in pairs(a)do if not eq(v,b[k])then return false end end;for k in pairs(b)do if a[k]==nil then return false end end;return true end
local function clone(a)if type(a)~="table"then return a end;local t={};for k,v in pairs(a)do t[k]=clone(v)end;return t end
local function ctx(o)
 local c={identity_verified=true,checkpoint_id="v06_lab",session_id="session1",game_seconds=0,scene_verified=true,free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,quest_protected=false,safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,in_combat=false,geo_verified=true,lab_geometry=true,node_id="TC02",implant_value=1,street_risk=1,night=true,lab_spawn_verified=true,spawn_out_of_view=true,spawn_navmesh_verified=true,spawn_quest_clear=true,lab_road_verified=true,lab_air_verified=true}
 for k,v in pairs(o or {})do c[k]=v end;return c
end
local function fresh(o)return M.new(o or {seed=71,ai=false})end
local function owner(s)local t={};for k,n in pairs(s.nodes)do t[k]=n.owner or "-"end;return t end
local function faction_count(s)local n=0;for _ in pairs(s.factions)do n=n+1 end;return n end
local function entry(s,f)local id=assert(M.career.offer_entry(s,f));assert(M.career.accept(s,id));assert(M.career.resolve(s,id,true))end
local function commander(s,f)entry(s,f);for _=1,5 do local id=assert(M.career.offer(s,"diplomacy"));assert(M.career.accept(s,id));assert(M.career.resolve(s,id,true))end;assert(M.career.authority(s,4,f))end
local function tension(s,a,b)s.relations[M.registry.key(a,b)].tension=80 end
local function obs(a,t,visible,action)
 local o={tick=t,synthetic=true,scene_verified=true,protected=false,target_visible=visible,units={}}
 if visible then o.target_lane="A";o.target_action=action or "engage"end
 for _,r in ipairs(a.roster)do o.units[r.id]={alive=true,hp=1,ammo=1,lane="A",in_cover=false,suppressed=false,can_engage=visible,can_move=true,can_cover=true,can_support=true,can_reload=true,can_interfere=visible and r.role=="netrunner",can_retreat=true}
  if visible and action=="cover" then o.units[r.id].reposition_lane="B";o.units[r.id].reposition_cover=true end
 end
 return o
end
local function actions(plan)local t={};for _,c in ipairs(plan.actions)do assert(not t[c.unit] and c.synthetic and c.live_allowed==false);t[c.unit]=c end;return t end
local function contains(plan,name)for _,v in ipairs(plan.actions)do if v.action==name then return true end end;return false end
local function get(s,c,kind,variant)
 for n=1,100000 do
  local a=H.tick(s,c,5)
  if a and not a.cleanup then
   if (not kind or a.kind==kind) and (not variant or a.incident.variant==variant) then return a end
   assert(H.ack(s,a.id,true));assert(H.resolve(s,a.id,"escaped"))
  end
 end;error("no eligible intent")
end
local function observe(visible,departing,response)return {synthetic=true,verified=true,visible=visible,departing=departing,response=response}end
test("11 distinct original tactical styles and elite capability gates by faction/phase",function()
 local s=fresh();local styles={}
 for _,fid in ipairs(M.registry.ids)do
  local r=A.roster(M.roles(s,fid,fid.."01",1),8,1)
  local a=A.new(r,{faction=fid});assert(A.validate(a));local style=assert(A.plan(a,obs(a,1,true,"engage"))).style
  assert(not styles[style]);styles[style]=true
  for _,v in ipairs(r)do assert(v.role~="elite_max_tier" and v.role~="elite_implant_tier")end
 end
 local r=A.roster(M.roles(s,"ML","ML01",4),8,4);local early=A.roster(M.roles(s,"ML","ML01",1),8,1);local seen={}
 for _,v in ipairs(r)do seen[v.role]=true end;assert(seen.heavy and seen.elite_max_tier and seen.elite_implant_tier)
 for _,v in ipairs(early)do assert(v.role~="elite_max_tier" and v.role~="elite_implant_tier")end
 local vb=A.roster(M.roles(s,"VB","VB01",4),8,4);local net=false;for _,v in ipairs(vb)do if v.role=="netrunner" then net=true end end;assert(net)
 local mx=A.roster(M.roles(s,"MX","MX01",4),8,4);for _,v in ipairs(mx)do assert(v.role~="heavy" and v.role~="elite_max_tier")end
end)
test("planner denies hidden target data, stale frames and unknown/protected scene without state mutation",function()
 local a=A.new(A.roster({},5,1),{faction="TC",level=3});local o=obs(a,1,true,"cover");local old=clone(a);o.protected=true;assert(not A.plan(a,o) and eq(a,old))
 o.protected=false;o.units.u01.can_move=nil;assert(not A.plan(a,o) and eq(a,old))
 o=obs(a,1,false);o.target_lane="B";assert(not A.plan(a,o) and eq(a,old))
 o=obs(a,1,true,"engage");local c=clone(o);assert(A.plan(a,o) and eq(c,o));old=clone(a);assert(not A.plan(a,o) and eq(a,old))
end)
test("one order per live unit, verified affordances, reload, cover and no illegal target",function()
 local a=A.new(A.roster({"heavy","netrunner"},6,3),{faction="BG",phase=3,level=3})
 local o=obs(a,1,true,"engage")
 o.units.u01.ammo=.01;o.units.u02.hp=.4;o.units.u02.suppressed=true;o.units.u03.alive=false;o.units.u03.hp=0
 o.units.u03.can_engage=false;o.units.u03.can_interfere=false
 local p=assert(A.plan(a,o));local m=actions(p)
 assert(#p.actions==5 and m.u01.action=="reload" and m.u02.action=="take_cover" and not m.u03)
 o=obs(a,2,true,"engage");o.units.u01.ammo=.01;o.units.u01.can_reload=false;o.units.u01.can_engage=false;o.units.u01.can_cover=false;o.units.u01.can_move=false
 assert(actions(assert(A.plan(a,o))).u01.action=="hold")
end)
test("observed cover adaptation, no duplicate reposition duties, cooldown and unverified lane rejection",function()
 local a=A.new(A.roster({"heavy"},6,3),{faction="TC",level=3,phase=3})
 local o=obs(a,1,true,"cover");local p=assert(A.plan(a,o));local n=0
 for _,v in ipairs(p.actions)do if v.action=="reposition" then n=n+1;assert(v.target=="B")end end
 assert(n>0 and n<=3)
 o=obs(a,2,true,"cover");local q=assert(A.plan(a,o));assert(q.mode=="adapt_reposition")
 local moved=actions(p);for _,v in ipairs(q.actions)do if moved[v.unit].action=="reposition" then assert(v.action~="reposition")end end
 local b=clone(a);o=obs(a,3,true,"cover");o.units.u01.reposition_cover=nil;assert(not A.plan(a,o) and eq(a,b))
end)
test("netrunner interference is bounded, reactive and stronger tactical levels unlock role use",function()
 local roster=A.roster({"netrunner"},4,2)
 local hi=A.new(roster,{faction="VB",level=3,phase=2});local low=A.new(roster,{faction="VB",level=1,phase=2})
 local p=assert(A.plan(hi,obs(hi,1,true,"hack")));assert(contains(p,"interfere"))
 assert(not contains(assert(A.plan(low,obs(low,1,true,"hack"))),"interfere"))
 for t=2,3 do assert(not contains(assert(A.plan(hi,obs(hi,t,true,"hack"))),"interfere"))end
 assert(contains(assert(A.plan(hi,obs(hi,4,true,"hack"))),"interfere"))
 assert(not contains(assert(A.plan(hi,obs(hi,5,true,"engage"))),"interfere"))
end)
test("finite observed memory, no engagement of invisible player, deterministic plan replay",function()
 local a=A.new(A.roster({},5,2),{faction="ML",level=3,phase=2,objective="raid"})
 assert(A.plan(a,obs(a,1,true,"engage")))
 local copy=clone(a);local p=assert(A.plan(a,obs(a,2,false)));assert(eq(p,A.plan(copy,obs(copy,2,false))) and eq(a,copy))
 assert(contains(p,"search") and not contains(p,"engage") and not contains(p,"interfere"))
 p=assert(A.plan(a,obs(a,8,false)));assert(a.last_lane==nil and not contains(p,"search") and p.mode=="regroup")
end)
test("raid retreats on severe attrition but defense maintains objective, never restores unit HP",function()
 local roster=A.roster({"heavy"},4,3)
 local x=A.new(roster,{faction="SC",phase=3,objective="raid"});local y=A.new(roster,{faction="SC",phase=3,objective="hold"})
 local o=obs(x,1,true,"engage");for _,v in pairs(o.units)do v.hp=.15 end
 local p=assert(A.plan(x,o));assert(p.mode=="withdraw" and contains(p,"withdraw"))
 local b=clone(o);local q=assert(A.plan(y,o));assert(q.mode~="withdraw" and not contains(q,"withdraw") and eq(o,b))
end)
test("pressure duty nonduplicated; ally protection targets a verified vulnerable teammate",function()
 local a=A.new({{id="h",role="heavy"},{id="e",role="elite_max_tier"},{id="s",role="support"},{id="u",role="standard"}},{faction="BG",phase=3,level=3})
 local o=obs(a,1,true,"rush");o.units.u.hp=.2;o.units.u.ammo=.01;o.units.u.can_cover=false
 local p=assert(A.plan(a,o));local n=0;for _,v in ipairs(p.actions)do if v.action=="pressure" then n=n+1 end end
 assert(n==1 and actions(p).s.action=="support" and actions(p).s.target=="u")
end)
test("field budget shared by mobile and personal, reserve/cleanup idempotence, no duplicate group",function()
 local s=fresh({seed=71,ai=false,npc_cap=6});local c=ctx()
 local id=assert(G.dispatch(s,M,"ML","ML02","patrol",4));M.step(s,1);assert(s.mobile.groups[id].state=="on_site")
 local l=assert(F.mobile(s,id,4,ctx({node_id="ML02"})));assert(l.units==4 and F.used(s)==4 and not F.mobile(s,id,4,ctx({node_id="ML02"})))
 s.player.profiles.TC.rep=-50;local a=get(s,c,"territorial_patrol")
 local port=E.new();local ok,_,cleanup=port:apply(s,H,a,c);assert(not ok and cleanup and cleanup.cleanup and F.used(s)==4 and not next(port.handles))
 assert(F.release(s,l.id) and not F.release(s,l.id))
 a=get(s,c,"territorial_patrol");assert(port:apply(s,H,a,c) and F.used(s)==a.units)
 local lease=s.field.leases["personal:"..a.id];local p=assert(F.plan(s,lease.id,obs(lease.tactical,1,true,"engage")));assert(#p.actions==a.units)
 local ender=assert(H.resolve(s,a.id,"escaped"));assert(lease.status=="closing" and F.used(s)==a.units and not F.plan(s,lease.id,obs(lease.tactical,2,true,"engage")))
 assert(port:apply(s,H,ender,c) and F.used(s)==0 and M.validate(s))
end)
test("simultaneous three-way field contention: personal, mobile and operation leases",function()
 local s=fresh({seed=71,ai=false,npc_cap=12});tension(s,"TC","VA");local o=assert(M.begin(s,"TC","VA02"))
 while o.elapsed==0 do M.step(s,1)end
 local id=assert(G.dispatch(s,M,"ML","ML02","patrol",3));M.step(s,1);assert(s.active[o.id] and s.mobile.groups[id].state=="on_site")
 local a=assert(F.operation(s,M,o.id,"attack",3,ctx({node_id="VA02"})))
 local m=assert(F.mobile(s,id,3,ctx({node_id="ML02"})));s.player.profiles.TC.rep=-50
 local c=ctx();local intent=get(s,c,"territorial_patrol");local port=E.new();assert(port:apply(s,H,intent,c))
 assert(F.used(s)==a.units+m.units+intent.units and F.used(s)<=12)
 local defense=F.operation(s,M,o.id,"defense",8,ctx({node_id="VA02"}));assert(F.used(s)<=12)
 if defense then assert(F.used(s)==a.units+m.units+intent.units+defense.units)end
 assert(port:apply(s,H,assert(H.resolve(s,intent.id,"escaped")),c));assert(F.release(s,m.id))
 M.step(s,1);assert(not s.active[o.id] and F.used(s)==0 and M.validate(s))
end)
test("pending personal request rechecks territorial hostility and rejects stale scene",function()
 local s=fresh();s.player.profiles.TC.rep=-50;local c=ctx();local a=get(s,c,"territorial_patrol");c.node_id="U1"
 local p=E.new();local ok,_,r=p:apply(s,H,a,c);assert(not ok and r and r.result=="failed" and F.used(s)==0 and not next(p.handles))
end)
test("1200 malformed tactical observation frames fail closed and preserve memory",function()
 local a=A.new(A.roster({"heavy","netrunner"},5,3),{faction="VB",level=3,phase=3})
 assert(A.plan(a,obs(a,1,true,"cover")));local snap=clone(a)
 for n=1,1200 do
  local o=obs(a,2,true,"cover");local k=n%12
  if k==0 then o.target_visible=false
  elseif k==1 then o.protected=true
  elseif k==2 then o.scene_verified=nil
  elseif k==3 then o.units.u01.hp=0/0
  elseif k==4 then o.units.u01.ammo=2
  elseif k==5 then o.units.u01.can_engage=nil
  elseif k==6 then o.tick=1
  elseif k==7 then o.units.u01.lane=""
  elseif k==8 then o.units.u01.reposition_lane="A"
  elseif k==9 then o.units.u01.alive=false
  elseif k==10 then o.units.unknown={}
  else o.units.u01.reposition_cover=nil end
  assert(not A.plan(a,o) and eq(a,snap))
 end
end)
test("operation leases require genuine wave, allocation, gate and one projection per wave",function()
 local s=fresh({seed=71,ai=false,npc_cap=4});tension(s,"TC","VA");local o=assert(M.begin(s,"TC","VA02"))
 local c=ctx({node_id="VA02"});assert(not F.operation(s,M,o.id,"attack",4,c))
 while o.elapsed==0 do M.step(s,1)end
 local l=assert(F.operation(s,M,o.id,"attack",4,c));assert(l.units<=o.attack_alloc and F.used(s)<=s.npc_cap)
 c.spawn_navmesh_verified=false;assert(not F.operation(s,M,o.id,"defense",4,c));c.spawn_navmesh_verified=true
 local m=F.operation(s,M,o.id,"defense",4,c);assert(F.used(s)<=4);if m then assert(m.units>=1)end
 assert(F.release(s,l.id));assert(not F.operation(s,M,o.id,"attack",4,c))
 M.step(s,1);if s.active[o.id] and o.waves.attack>l.wave and o.last.attack.phase==o.phase then assert(F.operation(s,M,o.id,"attack",4,c))end
 while s.active[o.id] do M.step(s,1)end
 assert(F.used(s)==0 and not next(s.field.wave_receipts) and M.validate(s))
end)
test("phase-appropriate bastion elite and air candidate requires explicit field verification",function()
 local s=fresh({seed=71,ai=false,npc_cap=16});entry(s,"VA");local o=assert(M.player_escalate(s,"VA","BG01",{confirm=true}));assert(o.phases==4)
 -- A controlled synthetic fixture for a current phase wave, not a claim about game spawning.
 s.hour=o.arrives;o.phase=3;o.last.defense={units=5,phase=3};o.waves.defense=1
 local c=ctx({lab_air_verified=false,node_id="BG01"});local l=assert(F.operation(s,M,o.id,"defense",5,c));assert(l.transport=="foot" and l.phase==3 and l.tactical.objective=="hold")
 F.release(s,l.id);o.waves.defense=2;c.lab_air_verified=true;l=assert(F.operation(s,M,o.id,"defense",5,c))
 assert(l.transport=="av_candidate" and l.live_spawn_allowed==false)
 local elite=false;for _,r in ipairs(l.tactical.roster)do if r.role=="elite_max_tier" then elite=true end end;assert(elite)
 F.release(s,l.id);assert(M.validate(s))
end)
test("mobile dispatch reserves existing units, no enemy raids, return cleans lease and staff",function()
 local s=fresh();local start=owner(s);local f=s.factions.ML;local free=M.free(s,"ML");local supply=f.supply
 assert(not G.dispatch(s,M,"ML","TC02","patrol",4) and not G.dispatch(s,M,"ML","U1","recon",4))
 local id=assert(G.dispatch(s,M,"ML","ML02","patrol",4));assert(M.free(s,"ML")==free-4 and f.supply==supply-4)
 assert(not G.dispatch(s,M,"ML","ML03","patrol",4))
 M.step(s,1);assert(s.mobile.groups[id].state=="on_site");local l=assert(F.mobile(s,id,4,ctx({node_id="ML02"})))
 M.step(s,2);assert(s.mobile.groups[id].state=="returning" and not s.field.leases[l.id])
 M.step(s,1);assert(not s.mobile.groups[id] and s.mobile.returned==1 and G.reserved(s,"ML")==0 and eq(start,owner(s)))
end)
test("commander authority gates mobile group command and unassigned mobile recon cannot capture",function()
 local s=fresh();assert(not M.player_mobile(s,"AL02","escort",3,true));commander(s,"AL")
 assert(not M.player_mobile(s,"AL02","escort",3,false) and not M.player_mobile(s,"WR02","escort",3,true))
 assert(M.player_mobile(s,"AL02","escort",3,true))
 local q=fresh();M.fixture_disperse(q,"AN","VA")
 M.step(q,48);assert(q.factions.AN.state=="reforming" and q.factions.AN.units>=2)
 local id=assert(G.dispatch(q,M,"AN","U1","recon",1));M.step(q,10)
 assert(q.nodes.U1.owner==nil and M.owned(q,"AN")==0 and q.factions.AN.state=="reforming" and (q.metrics.capture or 0)==0)
end)
test("dispersal cleans mobile groups; no capital, no revival through patrol",function()
 local s=fresh();local id=assert(G.dispatch(s,M,"MX","MX01","patrol",2))
 M.fixture_disperse(s,"MX","TC");assert(not s.mobile.groups[id] and s.mobile.cancelled==1 and s.factions.MX.units==0 and M.owned(s,"MX")==0 and M.validate(s))
end)
test("street robbery demand, refusal/flight, exact personal-only payment, no repeat debit",function()
 local s=fresh();local c=ctx({node_id="U1"});s.player.personal_cash=100
 local a=get(s,c,"street_crime","street_robbery");assert(H.ack(s,a.id,true));local q=s.threats.active.incident
 assert(q.stage=="demand" and q.quote>0)
 local cash=s.player.personal_cash;local funds=s.factions.TC.cash
 assert(not H.pay(s,a.id,c,q.quote,false) and not H.pay(s,a.id,c,q.quote+1,true) and s.player.personal_cash==cash)
 local r=assert(H.pay(s,a.id,c,q.quote,true));assert(r.result=="paid" and s.player.personal_cash==cash-q.quote and s.factions.TC.cash==funds)
 assert(not H.pay(s,a.id,c,q.quote,true))
 a=get(s,c,"street_crime","street_robbery");assert(H.ack(s,a.id,true));assert(H.observe(s,a.id,c,observe(true,false,"refuse")).stage=="combat")
 assert(not H.pay(s,a.id,c,q.quote,true));assert(H.resolve(s,a.id,"escaped"))
end)
test("pursuit follows observation only, expires on lost contact and maximum duration",function()
 local s=fresh();local c=ctx({node_id="U1"});local a=get(s,c,"scavenger_hunt");assert(H.ack(s,a.id,true))
 assert(H.observe(s,a.id,c,observe(true,true,"flee")).stage=="pursuit")
 local r;for _=1,4 do r=H.tick(s,c,5) or r end;assert(r and r.result=="escaped")
 a=get(s,c,"scavenger_hunt");assert(H.ack(s,a.id,true));assert(H.observe(s,a.id,c,observe(true,true,"flee")))
 for i=1,12 do r=H.tick(s,c,5);if i<12 then assert(not r);assert(H.observe(s,a.id,c,observe(true,true,"none")))end end
 assert(r and r.result=="escaped")
end)
test("warning can be disengaged, hostile patrol cannot pursue past territory boundary, protected scene cancels",function()
 local s=fresh();s.player.profiles.TC.rep=-50;local c=ctx();local a=get(s,c,"territorial_patrol");assert(H.ack(s,a.id,true))
 assert(H.observe(s,a.id,c,observe(true,false,"withdraw")).result=="escaped")
 a=get(s,c,"territorial_patrol");assert(H.ack(s,a.id,true));assert(H.observe(s,a.id,c,observe(true,true,"flee")))
 c.node_id="U1";assert(H.tick(s,c,5).result=="cancelled")
 a=get(s,c,"scavenger_hunt");assert(H.ack(s,a.id,true));c.quest_protected=true
 assert(not H.observe(s,a.id,c,observe(true,true,"flee")));assert(H.tick(s,c,5).result=="cancelled")
end)
test("11 unique original dialogue hooks and affiliation/command/recovery branches without automatic career change",function()
 local s=fresh();local seen={}
 for _,id in ipairs(M.registry.ids)do local j=assert(J.offer(s,M,id));assert(j.faction==id and j.synthetic and not j.live_allowed and j.choices[1]=="ask_entry" and not seen[j.entry_hook]);seen[j.entry_hook]=true end
 commander(s,"TC");local j=J.offer(s,M,"TC");local command=false;for _,v in ipairs(j.choices)do if v=="ask_command" then command=true end end;assert(command)
 s.player.profiles.VA.rep=-50;assert(J.offer(s,M,"VA").choices[1]=="withdraw")
 local q=fresh();M.fixture_disperse(q,"AN","VA");assert(J.offer(q,M,"AN").choices[1]=="ask_recovery")
end)
test("schema 5 migration from actual v0.5 active encounter; preserves campaign and unspawnable state",function()
 local f=assert(io.open("tests/fixtures/v05_checkpoint.dat","rb"));local data=f:read("*a");f:close()
 local s,m=P.decode(M,data,"legacy_v5");assert(s and m.from_version==5 and m.migrated and s.version==M.VERSION and s.hour==72 and s.threats.active and s.threats.active.incident.stage~="pending")
 assert(F.used(s)==0 and not next(s.mobile.groups) and M.validate(s));local again=assert(P.decode(M,assert(P.encode(M,s,"legacy_v5",2)),"legacy_v5"));assert(eq(s,again))
end)
test("field and mobile RAM replay serialization, invalid fabricated lease rejected",function()
 local s=fresh({seed=71,ai=false,npc_cap=8});local id=assert(G.dispatch(s,M,"ML","ML02","patrol",3));M.step(s,1)
 local l=assert(F.mobile(s,id,3,ctx({node_id="ML02"})));assert(F.plan(s,l.id,obs(l.tactical,1,true,"cover")))
 local saved=M.snapshot(s);local restored=assert(P.decode(M,assert(P.encode(M,s,"field",1)),"field"));assert(eq(s,restored))
 local x=assert(F.plan(s,l.id,obs(l.tactical,2,true,"cover")));local q=restored.field.leases[l.id];assert(eq(x,F.plan(restored,l.id,obs(q.tactical,2,true,"cover"))) and eq(s,restored))
 saved.field.leases[l.id].units=99;assert(not pcall(M.restore,saved))
 F.clear(s);assert(F.used(s)==0 and G.reserved(s,"ML")==3)
end)
test("runtime tactical frames allow only owned verified context; stale session clears logical budget",function()
 local Directory=require("test_directory");local root=Directory.create()
 local c=ctx({node_id="ML02"});local provider={mode="synthetic",read=function()return c end};local b=B.new(M,provider,root)
 local s=assert(b:attach("new",{ai=false}));local id=assert(G.dispatch(s,M,"ML","ML02","patrol",3));M.step(s,1)
 assert(not F.mobile(s,id,3,ctx({node_id="WR02"})))
 local l=assert(F.mobile(s,id,3,c));local o=obs(l.tactical,1,true,"cover")
 assert(b:field_frame(l.id,o));c.node_id="WR02";assert(not b:field_frame(l.id,obs(l.tactical,2,true,"cover")));c.node_id="ML02"
 c.in_combat=true;c.owned_field_lease_id=l.id;assert(b:field_frame(l.id,obs(l.tactical,2,true,"cover")))
 c.native_encounter=true;assert(not b:field_frame(l.id,obs(l.tactical,3,true,"cover")) and F.used(s)==0)
 c.native_encounter=false;c.in_combat=false;l=assert(F.mobile(s,id,3,c));c.session_id="other";assert(not b:field_frame(l.id,obs(l.tactical,1,true,"cover")) and F.used(s)==0 and b.invalid)
 b:detach();Directory.remove(root,"v06_lab")
end)
test("separate tactical difficulty benchmark; levels alter reaction/coordination not stats",function()
 local sim=fresh();local results={}
 for lv=1,3 do
  local n,w,damage,hp=0,0,0,0
  for _,fid in ipairs(M.registry.ids)do for _,p in ipairs({"cover","rush","hack","relocate","heal","engage"})do for seed=201,230 do
   local ph=1+seed%4;local roster=A.roster(M.roles(sim,fid,fid.."01",ph),3+seed%3,ph)
   local x=Arena.run(roster,{seed=seed*913+1,policy=p,skill=1.2+.55*(seed%4),faction=fid,level=lv,phase=ph,mode="coordinated"})
   n=n+1;w=w+(x.outcome=="squad_win" and 1 or 0);damage=damage+1-x.player_hp;hp=hp+x.squad_hp
  end end end
  results[lv]=w;print(string.format("\nAI_LEVEL level=%d battles=%d wins=%d damage=%.5f squad_hp=%.5f",lv,n,w,damage/n,hp/n))
 end
 assert(results[2]>results[1] and results[3]-results[2]>=30)
end)
test("long held-out paired abstract combat benchmark across all 11 factions and six player behaviors",function()
 local sim=fresh();local policies={"cover","rush","hack","relocate","heal","engage"};local total={n=0,base=0,coord=0,base_hp=0,coord_hp=0,base_damage=0,coord_damage=0,base_timeout=0,coord_timeout=0}
 local counts={}
 -- These seeds were not used for planner tuning. Every pair has same roster, seed, skill,
 -- role-specific stats and arena; neither controller sees future/hidden state.
 for _,policy in ipairs(policies)do
  local r={n=0,base=0,coord=0,base_hp=0,coord_hp=0,base_damage=0,coord_damage=0,base_timeout=0,coord_timeout=0}
  for _,fid in ipairs(M.registry.ids)do for seed=101,160 do
   local phase=1+seed%4;local roster=A.roster(M.roles(sim,fid,fid.."01",phase),3+seed%3,phase)
   local opt={seed=seed*913+1,policy=policy,skill=1.2+.55*(seed%4),faction=fid,level=3,phase=phase,mode="baseline"}
   local x=Arena.run(roster,opt);opt.mode="coordinated";local y=Arena.run(roster,opt)
   r.n=r.n+1;r.base=r.base+(x.outcome=="squad_win" and 1 or 0);r.coord=r.coord+(y.outcome=="squad_win" and 1 or 0)
   r.base_hp=r.base_hp+x.squad_hp;r.coord_hp=r.coord_hp+y.squad_hp;r.base_damage=r.base_damage+1-x.player_hp;r.coord_damage=r.coord_damage+1-y.player_hp
   r.base_timeout=r.base_timeout+(x.outcome=="timeout" and 1 or 0);r.coord_timeout=r.coord_timeout+(y.outcome=="timeout" and 1 or 0)
   for k,v in pairs(y.metrics)do counts[k]=(counts[k] or 0)+v end
  end end
  for k,v in pairs(r)do total[k]=total[k]+v end
  print(string.format("\nAI_PAIR behavior=%s pairs=%d base_wins=%d coord_wins=%d base_damage=%.5f coord_damage=%.5f base_squad_hp=%.5f coord_squad_hp=%.5f base_timeout=%d coord_timeout=%d",policy,r.n,r.base,r.coord,r.base_damage/r.n,r.coord_damage/r.n,r.base_hp/r.n,r.coord_hp/r.n,r.base_timeout,r.coord_timeout))
 end
 print(string.format("AI_TOTAL pairs=%d battles=%d base_wins=%d coord_wins=%d base_damage=%.5f coord_damage=%.5f base_squad_hp=%.5f coord_squad_hp=%.5f base_timeout=%d coord_timeout=%d",total.n,total.n*2,total.base,total.coord,total.base_damage/total.n,total.coord_damage/total.n,total.base_hp/total.n,total.coord_hp/total.n,total.base_timeout,total.coord_timeout))
 local list={};for k,v in pairs(counts)do list[#list+1]=k.."="..v end;table.sort(list);print("AI_ACTIONS "..table.concat(list," "))
 assert(total.n==3960 and total.coord>total.base and total.coord_damage>total.base_damage and total.coord_hp>total.base_hp)
end)
test("365-day mobile-AI campaign for three seeds, all factions protected; shared synthetic field budget",function()
 for idx,seed in ipairs({71,911,2027})do
  local s=fresh({seed=seed,intensity=idx,npc_cap=10,mobile_ai=true});local start=owner(s);local peak=0;local proj=0;local plans=0
  local c=ctx()
  for _=1,365 do
   for _=1,4 do
    M.step(s,1)
    -- Explicit, synthetic foreground projection. Only one lease per on-site group or real strategic wave.
    local ids={};for id,g in pairs(s.mobile.groups)do if g.state=="on_site" then ids[#ids+1]=id end end;table.sort(ids)
    for _,id in ipairs(ids)do c.node_id=s.mobile.groups[id].target;local l=F.mobile(s,id,3,c);if l then proj=proj+1;local x=assert(F.plan(s,l.id,obs(l.tactical,1,true,"rush")));plans=plans+#x.actions end end
    local ops={};for id in pairs(s.active)do ops[#ops+1]=id end;table.sort(ops)
    for _,id in ipairs(ops)do c.node_id=s.active[id].node;for _,side in ipairs({"attack","defense"})do local l=F.operation(s,M,id,side,4,c)
      if l then proj=proj+1;local x=assert(F.plan(s,l.id,obs(l.tactical,1,true,"cover")));plans=plans+#x.actions end
    end end
    peak=math.max(peak,F.used(s));assert(peak<=s.npc_cap and M.validate(s))
    -- Release only logical projections; campaign and wave receipts survive.
    F.clear(s)
   end
   assert(eq(start,owner(s)) and (s.metrics.capture or 0)==0 and (s.metrics.dispersed or 0)==0 and faction_count(s)==11)
   for _,f in pairs(s.factions)do assert(f.state=="active")end
  end
  print(string.format("\nMOBILE_SOAK seed=%d days=365 intensity=%d departures=%d returned=%d cancelled=%d projections=%d tactical_orders=%d peak_npc=%d operations=%d capture=0 dispersed=0 factions=11",seed,idx,s.mobile.departed,s.mobile.returned,s.mobile.cancelled,proj,plans,peak,s.serial))
  assert(s.mobile.departed>100 and proj>100 and plans>100)
 end
end)
test("mixed 180-day personal scenarios and mobile operations with 12 checkpoint reloads",function()
 local s=fresh({seed=3434,intensity=3,npc_cap=12,mobile_ai=true});local original=owner(s);local c=ctx();local port=E.new();s.player.profiles.TC.rep=-50
 s.player.personal_cash=250;local encounters,orders,reload=0,0,0;local variants={};local paid=0
 for day=1,180 do
  M.step(s,4);c.node_id=day%2==0 and "TC02" or "U1"
  -- Up to ten minutes active synthetic time every strategic day.
  for j=1,120 do local a=H.tick(s,c,5)
   if a then
    if a.cleanup then assert(port:apply(s,H,a,c))
    else local ok,_,cleanup=port:apply(s,H,a,c);if ok then
     encounters=encounters+1;variants[a.incident.variant]=(variants[a.incident.variant] or 0)+1
     local l=s.field.leases["personal:"..a.id];for t=1,5 do local p=assert(F.plan(s,l.id,obs(l.tactical,t,true,t<=2 and "cover" or "rush")));orders=orders+#p.actions end
     if s.threats.active.incident.stage=="demand" and day%3==0 and s.player.personal_cash>=s.threats.active.incident.quote then local q=s.threats.active.incident.quote;local r=assert(H.pay(s,a.id,c,q,true));paid=paid+q;assert(port:apply(s,H,r,c))
     else assert(H.observe(s,a.id,c,observe(true,true,"flee")));local r=assert(H.resolve(s,a.id,"escaped"));assert(port:apply(s,H,r,c))end
    elseif cleanup then assert(port:apply(s,H,cleanup,c))end end
   end
  end
  for _,id in ipairs(M.registry.ids)do assert(s.factions[id].state=="active")end
  assert(eq(original,owner(s)) and F.used(s)==0 and M.validate(s))
  if day%15==0 then local data=assert(P.encode(M,s,"mixed_v06",day));local q=assert(P.decode(M,data,"mixed_v06"));assert(eq(s,q));s=q;reload=reload+1 end
 end
 local n=0;for _ in pairs(variants)do n=n+1 end
 print(string.format("\nMIXED days=180 active_hours=30 encounters=%d variants=%d tactical_orders=%d mobile_departures=%d reloads=%d personal_paid=%d capture=0 dispersed=0",encounters,n,orders,s.mobile.departed,reload,paid))
 assert(encounters>30 and n>=7 and reload==12 and s.mobile.departed>100 and orders>100)
end)
print("TOTAL V06 "..count.." PASS")
