package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core");local H=M.threats;local B=require("ngd_runtime");local E=require("ngd_encounter_port");local P=require("ngd_persistence")
local count=0
local function test(name,fn)io.write("TEST "..name.." ... ");io.flush();fn();count=count+1;print("PASS")end
local function eq(a,b)if type(a)~=type(b)then return false end;if type(a)~="table"then return a==b end;for k,v in pairs(a)do if not eq(v,b[k])then return false end end;for k in pairs(b)do if a[k]==nil then return false end end;return true end
local function ctx(o)
 local c={identity_verified=true,checkpoint_id="runtime_a",session_id="visit1",game_seconds=0,scene_verified=true,free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,quest_protected=false,safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,in_combat=false,geo_verified=true,lab_geometry=true,node_id="TC02",implant_value=1,street_risk=.8,night=true,lab_spawn_verified=true,spawn_out_of_view=true,spawn_navmesh_verified=true,spawn_quest_clear=true}
 for k,v in pairs(o or {})do c[k]=v end;return c
end
local function fresh(o)return M.new(o or {seed=71,ai=false})end
local function hostile(s)s.player.profiles.TC.rep=-50 end
local function get(s,c,n)
 for _=1,n or 3000 do local a=H.tick(s,c,5);if a and not a.cleanup then return a end end
 error("no encounter generated")
end
local function pump(s,c,n)
 local totals={territorial_patrol=0,scavenger_hunt=0,street_crime=0};local port=E.new()
 for _=1,n do
  local a=H.tick(s,c,5)
  if a then
   if a.cleanup then assert(port:apply(s,H,a,c))
   else
    totals[a.kind]=totals[a.kind]+1;assert(port:apply(s,H,a,c));assert(H.validate(s))
    local r=assert(H.resolve(s,a.id,"escaped"));assert(port:apply(s,H,r,c));assert(not next(port.handles))
   end
  end
 end
 return totals
end
test("personal hostility, gang rivalry, alliance/pact/truce and membership",function()
 local s=fresh();local c=ctx();assert(H.risk(s,c).territorial_patrol==0);hostile(s);assert(H.risk(s,c).territorial_patrol>0)
 local function member(f)local id=assert(M.career.offer_entry(s,f));assert(M.career.accept(s,id));assert(M.career.resolve(s,id,true))end
 member("MX");local r=s.relations[M.registry.key("MX","TC")]
 for _,p in ipairs({"truce","pact","alliance"})do r.status=p;assert(H.risk(s,c).territorial_patrol==0)end
 r.status="war";assert(H.risk(s,c).territorial_patrol>0)
 c.node_id="MX01";assert(H.risk(s,c).territorial_patrol==0)
end)
test("attention rises only in hostile verified synthetic territory; leaving or unverified resets",function()
 local s=fresh();hostile(s);local c=ctx()
 local initial=H.risk(s,c).territorial_patrol;s.threats.cooldown=99999
 for _=1,30 do H.tick(s,c,5)end
 assert(s.threats.attention==60 and H.risk(s,c).territorial_patrol>initial and s.threats.metrics.scrutiny==1)
 c.node_id="U1";for _=1,6 do H.tick(s,c,5)end;assert(s.threats.attention==0)
 c.node_id="TC02";c.geo_verified=false;assert(H.risk(s,c).territorial_patrol==0)
 c.geo_verified=true;c.lab_geometry=false;assert(H.risk(s,c).territorial_patrol==0)
end)
test("Scav implant-value sensitivity, ordinary crime independent, Scav pact/own immunity",function()
 local s=fresh();local c=ctx({implant_value=0,street_risk=0})
 local p=H.risk(s,c);c.implant_value=1;c.street_risk=1;local q=H.risk(s,c)
 assert(q.scavenger_hunt>p.scavenger_hunt and q.street_crime>p.street_crime and q.territorial_patrol==0)
 local id=assert(M.career.offer_entry(s,"SC"));assert(M.career.accept(s,id));assert(M.career.resolve(s,id,true));assert(H.risk(s,c).scavenger_hunt==0)
 end)
test("protected, menu, native encounter, unknown, prologue, dead and no global setting exceptions",function()
 local s=fresh();hostile(s)
 for _,k in ipairs({"free_roam","prologue_done","player_alive","scene_verified","quest_protected","safe_zone","native_encounter","loading","paused","fast_travel","menu_open","in_combat"})do
  for _,value in ipairs({"unknown", "flipped"})do
   local c=ctx();if value=="unknown"then c[k]=nil else c[k]=not c[k]end
   assert(not H.gate(c));for _=1,24 do assert(not H.tick(s,c,5))end
   assert(s.threats.clock==0 and s.threats.serial==0)
  end
 end
 assert(H.set_level(s,0));assert(not H.tick(s,ctx(),5));assert(not H.set_level(s,4))
end)
test("one encounter, budget cap and idempotent resolution with mock cleanup",function()
 local s=fresh({seed=71,npc_cap=2,threat_level=3});hostile(s);local c=ctx();local a=get(s,c);assert(a.units<=2 and a.live_spawn_allowed==false)
 local e=E.new();assert(e:apply(s,H,a,c));assert(#e.handles[a.id]==a.units)
 assert(not H.ack(s,a.id,true));for _=1,10 do assert(not H.tick(s,c,5))end
 local old=s.threats.serial;local r=assert(H.resolve(s,a.id,"defeated"));assert(e:apply(s,H,r,c));assert(not next(e.handles));assert(not H.resolve(s,a.id,"defeated"))
 for _=1,17 do assert(not H.tick(s,c,5))end;assert(s.threats.serial==old)
end)
test("request timeout, explicit reject, spawn gate, owned combat and context cancellation",function()
 local s=fresh();hostile(s);local c=ctx();local a=get(s,c);local q
 for _=1,3 do q=H.tick(s,c,5)end
 assert(q and q.id==a.id and q.result=="expired")
 a=get(s,c);local e=E.new();c.spawn_out_of_view=false
 local ok,_,cleanup=e:apply(s,H,a,c);assert(not ok and cleanup.cleanup and not next(e.handles));c.spawn_out_of_view=true
 a=get(s,c);assert(e:apply(s,H,a,c));c.in_combat=true;c.owned_encounter_id=a.id
 assert(not H.tick(s,c,5) and s.threats.active)
 c.native_encounter=true;local r=assert(H.tick(s,c,5));assert(r.result=="cancelled" and e:apply(s,H,r,c) and not next(e.handles))
end)
test("active timeout and setting off returns cleanup token",function()
 local s=fresh();local c=ctx();local a=get(s,c);assert(H.ack(s,a.id,true))
 local out;for _=1,36 do out=H.tick(s,c,5) or out end;assert(out.cleanup and out.result=="expired")
 a=get(s,c);assert(H.ack(s,a.id,true));local ok,r=H.set_level(s,0);assert(ok and r.cleanup and not s.threats.active)
end)
test("personal threat RNG separate, replay stable; no resource/control/diplomacy side effects",function()
 local a,b=fresh(),fresh();hostile(a);hostile(b);local c=ctx()
 local baseline=M.snapshot(a);baseline.threats=nil
 local x=pump(a,c,14400);local y=pump(b,c,14400);assert(eq(x,y) and eq(a.threats,b.threats))
 local after=M.snapshot(a);after.threats=nil;assert(eq(baseline,after))
 local restored=assert(P.decode(M,assert(P.encode(M,a,"director",1)),"director"));assert(eq(a,restored));assert(eq(pump(a,c,7200),pump(restored,c,7200)) and eq(a,restored))
 assert(x.territorial_patrol>0 and x.scavenger_hunt>0 and x.street_crime>0)
end)
test("ambient criminals never become a strategic faction; dispersed Scav remnants not revived by attacks",function()
 local s=fresh();M.fixture_disperse(s,"SC","TC");local c=ctx({node_id="U1"});local saw=false;local original=M.snapshot(s)
 for _=1,50 do local a=get(s,c);if a.kind=="scavenger_hunt"then assert(a.remnants and a.faction=="SC");saw=true elseif a.kind=="street_crime"then assert(not a.faction)end;assert(H.ack(s,a.id,true));assert(H.resolve(s,a.id,"escaped"))end
 assert(saw and s.factions.SC.state=="dispersed" and M.owned(s,"SC")==0)
 original.threats=nil;local after=M.snapshot(s);after.threats=nil;assert(eq(original,after))
end)
test("long stress: 30 seeds x 24 active hours; hostility vs independent; intensity; bounded logs and cooldown",function()
 local total={territorial_patrol=0,scavenger_hunt=0,street_crime=0};local independent={territorial_patrol=0,scavenger_hunt=0,street_crime=0};local level={0,0,0}
 for i=1,30 do
  local lv=(i-1)%3+1;local s=fresh({seed=i*911,threat_level=lv,ai=false});local c=ctx();hostile(s)
  local r=pump(s,c,17280);M.validate(s);assert(#s.threats.log<=H.MAX_LOG)
  for k,v in pairs(r)do total[k]=total[k]+v;level[lv]=level[lv]+v end
  local b=fresh({seed=i*911,threat_level=lv,ai=false});local q=pump(b,c,17280)
  for k,v in pairs(q)do independent[k]=independent[k]+v end
 end
 assert(total.territorial_patrol>0 and independent.territorial_patrol==0 and level[1]<level[2] and level[2]<level[3])
 print(string.format("\nTHREAT_STRESS seeds=30 active_hours=1440 hostile_patrol=%d scav=%d crime=%d independent_patrol=%d scav=%d crime=%d level_totals=%d/%d/%d",total.territorial_patrol,total.scavenger_hunt,total.street_crime,independent.territorial_patrol,independent.scavenger_hunt,independent.street_crime,level[1],level[2],level[3]))
end)
local function provider(c)return {mode="synthetic",read=function()return c end}end
local Directory=require("test_directory")
test("runtime explicit verified identity, no prologue advancement, bounded gameplay clock",function()
 local root=Directory.create();local c=ctx({prologue_done=false});local b=B.new(M,provider(c),root)
 assert(b:attach("new"));for i=1,10 do c.game_seconds=i*2000;assert(b:tick(5).blocked)end;assert(b.state.hour==0)
 c.prologue_done=true;c.game_seconds=20000;assert(b:tick(1).baseline);c.game_seconds=41600;assert(b:tick(1).steps==1 and b.state.hour==6)
 c.game_seconds=41700;assert(b:tick(1).steps==0 and b.state.runtime_remainder==100)
 c.paused=true;c.game_seconds=50000;assert(b:tick(2).blocked);c.paused=false;c.game_seconds=90000;assert(b:tick(2).baseline)
 c.game_seconds=200000;assert(b:tick(2).blocked);c.game_seconds=199999;assert(b:tick(2).blocked);assert(b.state.hour==6 and b.state.runtime_remainder==100)
 assert(b:checkpoint());b:detach();assert(b:attach("load"));assert(b.state.hour==6 and b.state.runtime_remainder==100);b:detach();assert(not b:attach("new"));Directory.remove(root,"runtime_a")
end)
test("runtime identity changes and no mixing saves, provider errors fail closed",function()
 local root=Directory.create();local c=ctx();local p=provider(c);local b=B.new(M,p,root)
 c.identity_verified=false;assert(not b:attach("new"));c.identity_verified=true;assert(b:attach("new"));assert(b:checkpoint());assert(b:tick(1).baseline)
 c.session_id="visit2";assert(b:tick(1).reattach and not b:checkpoint());b:detach();assert(b:attach("load"));b:detach()
 c.checkpoint_id="runtime_b";assert(not b:attach("load"));assert(b:attach("new"));assert(b.state.hour==0)
 p.read=function()error("unavailable")end;assert(b:tick(1).reattach);assert(not b:checkpoint());b:detach();Directory.remove(root,"runtime_a","runtime_b")
end)
test("runtime protected state cancels transient and rejects live provider; read-only probe unknown",function()
 local root=Directory.create();local c=ctx();local p=provider(c);local b=B.new(M,p,root)
 p.mode="live";assert(not b:attach("new"));p.mode="synthetic";assert(b:attach("new"));local a=get(b.state,c);assert(H.ack(b.state,a.id,true))
 c.in_combat=true;c.owned_encounter_id=a.id;assert(b:tick(5).owned_combat and b.state.threats.active)
 c.quest_protected=true;local r=b:tick(1);assert(r.blocked and r.cleanup and r.cleanup.id==a.id)
 local Probe=require("ngd_cet_probe");local x=Probe.read({GetPlayer=function()return {}end,GetTimeSystem=function()return {GetGameTime=function()return 123 end}end})
 assert(x.player_present and x.clock_present and not x.identity_verified and not x.scene_verified and x.game_seconds==nil)
 b:detach();Directory.remove(root,"runtime_a")
end)
test("old real v0.4 checkpoint migration and continued simulation",function()
 local f=assert(io.open("tests/fixtures/v04_checkpoint.dat","rb"));local data=f:read("*a");f:close()
 local s,m=P.decode(M,data,"legacy_v4");assert(s and m.from_version==4 and m.migrated and s.version==M.VERSION and s.hour==72 and s.threats.clock==0 and s.runtime_remainder==0)
 local re=assert(P.decode(M,assert(P.encode(M,s,"legacy_v4",2)),"legacy_v4"));assert(eq(s,re));M.step(s,12);M.step(re,12);assert(eq(s,re))
end)
test("90 synthetic days with interleaved personal encounters and identical strategic baseline",function()
 local a,b=fresh({seed=347,intensity=3}),fresh({seed=347,intensity=3});hostile(a);hostile(b)
 local c=ctx();local totals={territorial_patrol=0,scavenger_hunt=0,street_crime=0};local original={}
 for k,v in pairs(a.nodes)do original[k]=v.owner or "-"end
 local reloads=0
 for day=1,90 do
  c.node_id=day%2==0 and "TC02" or "U1";local stats=pump(a,c,720)
  for k,v in pairs(stats)do totals[k]=totals[k]+v end
  M.step(a,4);M.step(b,4)
  for k,v in pairs(a.nodes)do assert((v.owner or "-")==original[k])end
  if day%15==0 then
   a=assert(P.decode(M,assert(P.encode(M,a,"joint_campaign",day)),"joint_campaign"));reloads=reloads+1
  end
 end
 local x,y=M.snapshot(a),M.snapshot(b);x.threats=nil;y.threats=nil;assert(eq(x,y))
 assert(totals.territorial_patrol>0 and totals.scavenger_hunt>0 and totals.street_crime>0 and reloads==6)
 print(string.format("\nINTEGRATED days=90 active_hours=90 patrol=%d scav=%d crime=%d reloads=%d capture=0 dispersed=0 strategic_equal=true",totals.territorial_patrol,totals.scavenger_hunt,totals.street_crime,reloads))
end)
test("runtime loading saved pending intent cancels it rather than treating it as spawned",function()
 local root=Directory.create();local c=ctx();local b=B.new(M,provider(c),root)
 assert(b:attach("new"));get(b.state,c);assert(b.state.threats.active and b:checkpoint())
 b:detach();assert(b:attach("load"));assert(not b.state.threats.active and b.state.threats.metrics.cancelled==1)
 b:detach();Directory.remove(root,"runtime_a")
end)
print("TOTAL V05 "..count.." PASS")
