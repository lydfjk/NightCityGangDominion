-- Behavioral diagnostics for 0.14.0. No writes, no game API. A finding is not an intentional failure of the test runner.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local C,F,H=M.career,M.field,M.threats
local B=require("ngd_runtime")
local function fresh()return M.new{ai=false,seed=71}end
local function entry(s,fid)
  local t=assert(C.offer_entry(s,fid)); assert(C.accept(s,t)); assert(C.resolve(s,t,true))
end
local function ctx(node)
  return {identity_verified=true,checkpoint_id="ngd_review_ephemeral",session_id="review",game_seconds=1,
    scene_verified=true,free_roam=true,prologue_done=true,player_alive=true,quest_protected=false,
    safe_zone=false,native_encounter=false,loading=false,paused=false,fast_travel=false,menu_open=false,in_combat=false,
    geo_verified=true,lab_geometry=true,node_id=node,lab_spawn_verified=true,spawn_out_of_view=true,
    spawn_navmesh_verified=true,spawn_quest_clear=true}
end
local function frame(l,t)
  local o={tick=t,synthetic=true,scene_verified=true,protected=false,target_visible=true,target_lane="A",target_action="engage",units={}}
  for _,r in ipairs(l.tactical.roster) do
    o.units[r.id]={alive=true,hp=1,ammo=1,lane="A",in_cover=false,suppressed=false,can_engage=true,can_move=true,can_cover=true,can_support=true,can_reload=true,can_interfere=false,can_retreat=true}
  end
  return o
end
local function result(s,o)
  for i=1,120 do
    if s.completed[o.id] then return s.completed[o.id] end
    M.step(s)
  end
  error("no resolution within 120 steps")
end
-- Same predicate in field_frame and tick?
for _,kind in ipairs({"mobile","operation"}) do
  local node=kind=="mobile" and "ML02" or "VA02"
  local c=ctx(node)
  local bridge=B.new(M,{mode="synthetic",read=function()return c end},"tests/fixtures")
  local s=assert(bridge:attach("new",{ai=false,seed=71}))
  local l
  if kind=="mobile" then
    local id=assert(M.mobile.dispatch(s,M,"ML",node,"patrol",3))
    M.step(s);l=assert(F.mobile(s,id,3,c))
  else
    entry(s,"TC")
    local op=assert(M.player_escalate(s,"TC",node,{confirm=true}))
    M.step(s,op.arrives/6); l=assert(F.operation(s,M,op.id,"attack",3,c))
  end
  c.in_combat=true;c.owned_field_lease_id=l.id
  assert(bridge:field_frame(l.id,frame(l,1)))
  local before=F.used(s)
  local out=assert(bridge:tick(.1))
  local after=F.used(s)
  local ok,err=bridge:field_frame(l.id,frame(l,2))
  print("OWNED",kind,"before",before,"after",after,"blocked",out.blocked,"next_frame",ok~=nil,err)
  bridge:detach()
end
do
  local s=fresh();entry(s,"TC")
  local op=assert(M.player_escalate(s,"TC","VA02",{confirm=true}))
  M.step(s,op.arrives/6)
  local c=ctx("VA02")
  local a=assert(F.operation(s,M,op.id,"attack",3,c))
  local d=assert(F.operation(s,M,op.id,"defense",3,c))
  print("OBJECTIVE","attack",a.tactical.objective,"defense",d.tactical.objective)
end
do
  local s=fresh();entry(s,"TC")
  local node="SC02"
  local o=assert(M.player_escalate(s,"TC",node,{confirm=true}))
  local done=result(s,o);assert(done.status=="won")
  local n=s.nodes[node];local cashAtStart=n.income_total or 0
  local available=not not M.logistics.dispatch(s,"TC",node,1)
  local change=not not M.territory.adjust(s,"TC",node,1,M.committed(s,"TC"))
  print("HOLD","start",s.hour,n.state,"owner",n.owner,"garrison",n.garrison,"stock",n.stock,"can_send",available,"can_assign",change)
  M.step(s,8)
  print("HOLD","after_48h",s.hour,n.state,"garrison",n.garrison,"stock",n.stock,"income_delta",(n.income_total or 0)-cashAtStart)
  M.step(s,1)
  print("HOLD","after_54h",s.hour,n.state,"income_delta",(n.income_total or 0)-cashAtStart)
end
do
  local s=fresh();entry(s,"TC")
  local cash=s.factions.TC.cash
  local o,err=M.player_escalate(s,"TC","MX01",{confirm=true,allow_extinction="false"})
  print("CONFIRM","allow_extinction string false","started",o~=nil,"cash_spent",cash-s.factions.TC.cash,"relation",M.relation(s,"TC","MX").status,"eventual_flag",o and o.allow_extinction,err)
end
do
  local s=fresh();entry(s,"TC")
  local cash=s.factions.TC.cash
  for i=1,6 do
    local t=assert(C.offer(s,"diplomacy"));assert(C.accept(s,t));assert(C.resolve(s,t,true))
  end
  local id=assert(C.offer_leadership(s,"trust"));assert(C.accept(s,id));assert(C.resolve(s,id,true))
  print("LAB_CAREER","rank",s.player.rank,"hour",s.hour,"personal",s.player.personal_cash,"cash_delta",s.factions.TC.cash-cash)
  local ok,err=M.player_diplomacy(s,"VA","war","diagnostic","false")
  print("DIPLOMACY","confirm string false","accepted",ok,"relation",M.relation(s,"TC","VA").status,err)
end
do
  local s=fresh();entry(s,"TC")
  local t=assert(C.offer(s,"service"))
  assert(C.leave(s));entry(s,"TC")
  local ok=C.accept(s,t);print("OLD_OFFER","accepted_after_rejoining",not not ok)
end
do
  local s=fresh()
  local count=0
  for _,fid in ipairs(M.registry.ids) do
    for node,t in pairs(s.nodes) do if t.owner==fid then
      local route=M.logistics.route(s,fid,node)
      if route.source==node and route.distance==0 then count=count+1 end
    end end
  end
  print("MOBILE_ORIGIN","stable_self_routes",count)
end
do
  local s=fresh();local c=ctx("TC02")
  local e
  for i=1,80000 do
    local candidate=H.tick(s,c,5)
    if candidate and not candidate.cleanup then
      if candidate.kind=="scavenger_hunt" then e=candidate;break end
      assert(H.ack(s,candidate.id,true));assert(H.resolve(s,candidate.id,"escaped"))
    end
  end
  assert(e);assert(H.ack(s,e.id,true))
  local transitions=0
  for i=1,36 do
    local state=s.threats.active
    assert(H.observe(s,e.id,c,{synthetic=true,verified=true,visible=true,departing=false,response="none"}))
    if state.incident.stage~="tracking" then transitions=transitions+1 end
    local outcome=H.tick(s,c,5)
    if outcome then print("SCAV_VISIBLE","variant",state.incident.variant,"elapsed",i*5,"transitions",transitions,"result",outcome.result);break end
  end
end
do
  local s=fresh()
  -- Controlled fixture to distinguish a generic wave from the current permanent allocation.
  entry(s,"TC")
  local o=assert(M.player_escalate(s,"TC","VA02",{confirm=true}))
  s.factions.TC.units=s.factions.TC.units-o.attack_alloc
  o.attack_alloc=0; M.validate(s)
  M.step(s,o.arrives/6)
  local l,err=F.operation(s,M,o.id,"attack",3,ctx("VA02"))
  print("RESERVE_ZERO","strategy_wave",o.waves.attack,"wave_units",o.last.attack.units,"field_projection",l~=nil,err)
end
-- Two field reservations for the same bilateral operation. No M.front session.
do
 local c=ctx("VA02")
 local b=B.new(M,{mode="synthetic",read=function()return c end},"tests/fixtures")
 local s=assert(b:attach("new",{ai=false,seed=71}))
 entry(s,"TC");local o=assert(M.player_escalate(s,"TC","VA02",{confirm=true}))
 M.step(s,o.arrives/6)
 local a=assert(F.operation(s,M,o.id,"attack",3,c))
 local d=assert(F.operation(s,M,o.id,"defense",3,c))
 c.owned_field_lease_id=a.id;c.in_combat=true
 assert(b:field_frame(a.id,frame(a,1)))
 local before=F.used(s)
 assert(b:tick(.1).owned_combat)
 local other,err=b:field_frame(d.id,frame(d,1))
 print("BOTH_SIDES",a.source,d.source,"before",before,"other_accepted",other~=nil,"why",err,"after",F.used(s))
 b:detach()
end
-- Construct a valid simultaneous pending pair for a force with only one free member.
do
 local s=fresh()
 local f=s.factions.TC; f.units=1
 for _,id in ipairs({"U1","U2"}) do
  local n=s.nodes[id];n.holder="TC";n.owner="TC";n.state="stabilizing";n.stock=0;n.stable_at=54
  s.ownership_history[id].TC=true
 end
 M.validate(s)
 M.step(s,8); f.units=1; M.validate(s)
 print("DOUBLE_HOLD","before",s.hour,s.nodes.U1.state,s.nodes.U2.state,"units",f.units,"free",M.free(s,"TC"))
 M.step(s,1); M.validate(s)
 print("DOUBLE_HOLD","after",s.hour,s.nodes.U1.state,s.nodes.U2.state,"units",f.units,"free",M.free(s,"TC"),"garrisons",s.nodes.U1.garrison,s.nodes.U2.garrison)
 M.step(s,1)
 print("DOUBLE_HOLD","income",s.nodes.U1.income_total,s.nodes.U2.income_total)
end
-- Optional vs mandatory scene signals: do not assume these tests run on a real client.
do
 local c=ctx("TC02")
 print("SCENE","no dialogue/cutscene/apartment facts",H.gate(c))
 for _,k in ipairs({"dialogue","cutscene","apartment","quest_protected","native_encounter"}) do
  local x=ctx("TC02");x[k]=true;local positive=H.gate(x);x[k]=nil;local missing=H.gate(x)
  print("SCENE",k,"true",positive,"nil",missing)
 end
end
do
 local s=fresh(); entry(s,"TC")
 local id=assert(C.assignment(s,"TC","service"));assert(C.leave(s));entry(s,"TC")
 local ok,why=C.accept(s,id)
 print("CHAIN_OFFER","accepted_after_rejoining",not not ok,why)
end
do
 local s=fresh();entry(s,"TC")
 for i=1,6 do
  local t=assert(C.offer(s,"diplomacy"));assert(C.accept(s,t));assert(C.resolve(s,t,true))
 end
 local id=assert(C.offer_leadership(s,"trust"));assert(C.accept(s,id));assert(C.resolve(s,id,true))
 for _,flag in ipairs({false,0,"false",{},true}) do
  local q=M.restore(M.snapshot(s))
  local ok=M.player_diplomacy(q,"VA","war","diagnostic",flag)
  print("DIP_CASE",type(flag),type(flag)=="table" and "{}" or tostring(flag),ok==true,M.relation(q,"TC","VA").status)
 end
end
