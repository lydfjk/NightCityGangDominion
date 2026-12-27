-- One local battle and one budget for the existing personal and strategic directors.
-- A turn contains a player decision only. Outcomes come from ngd_battle.
local F=require("ngd_field")
local H=require("ngd_threats")
local B=require("ngd_battle")
local R=require("ngd_relay")
local D=require("ngd_transport")
local Fleet=require("ngd_fleet")
local teams={"attack","support","defense","rearguard"}
local key=require("ngd_registry").key
local Convoy=require("ngd_convoy")
local Depot=require("ngd_depot")
local X={}
local Corp=require("ngd_corp_field")
-- Number of ignored warnings before the crew attacks. An ambush gives V
-- one decision to break contact, even if the crew is already in position.
local approach={
 patrol_challenge=4,district_warning=3,patrol_intercept=2,
 scav_tracking=3,scav_intercept=2,scav_ambush=1,
 street_robbery=2,street_intimidation=3,street_ambush=1
}
local function copy(t)
 if type(t)~="table" then return t end
 local z={};for k,v in pairs(t) do z[k]=copy(v) end;return z
end
function X.init(s)s.front_serial=0 end
local function start(s,kind,id,c)
 s.front_serial=s.front_serial+1
 local b={id="local_"..s.front_serial,source=id,kind=kind,turn=0,node=c.node_id,actions={},maneuvers=0,
  losses={attack=0,defense=0},v=B.player(),hour=s.hour,session=c.session_id,affiliation=s.player.affiliation}
 s.front=b
 return b
end
function X.convoy(s,M,id,mode,c)return Convoy.enter(s,M,id,mode,c,start) end
function X.depot(s,M,id,mode,c,confirm)return Depot.enter(s,M,id,mode,c,confirm,start) end
function X.end_scene(s,why)
 local b=s.front
 if not b then return end
 if b.kind=="depot" and (why=="schedule" or why=="looted" or why=="wrecked") and not b.storage.lost
  and not b.storage.depart then why="interrupted" end
 if b.kind=="convoy" and not b.road.verdict and (why=="intercepted" or why=="escorted" or why=="breached") then
  why="interrupted"
 end
 s.front=nil
 local o=s.active[b.source]
 if o and o.raid then
  D.close(s,o,b,why)
  o.raid.player=copy(b.v);o.raid.left_at=s.hour
 end
 if b.kind=="ambush" and s.threats.active and s.threats.active.id==b.source then H.suspend(s,why) end
 for _,side in ipairs(teams) do
  if b[side] then F.release(s,b[side].lease) end
 end
 s.last_battle={id=b.id,source=b.source,kind=b.kind,result=why,turns=b.turn,actions=b.actions,
  hp=b.v.hp,losses=b.losses,maneuvers=b.maneuvers,helped=b.assist,hour=s.hour,evasions=b.evasions or 0}
 if b.kind=="convoy" then s.last_battle.road=Convoy.finish(s,b) end
 if b.kind=="depot" then s.last_battle.storage=copy(b.storage) end
 if b.kind=="corporate" then
  s.last_battle.company=b.company;s.last_battle.team=b.team;s.last_battle.node=b.node
 end
 return copy(s.last_battle)
end
local function phase(s,M,o,b,c)
 local raid=o.raid
 local w=o.last.defense
 local l
 if w and w.phase==o.phase and w.state=="arrived" then
  local slots=F.available(s)
  if o.mode~="solo" and o.attack_alloc>0 and slots>=3 then slots=slots-1 end
  if slots>0 then l=F.operation(s,M,o.id,"defense",math.min(o.phase+1,slots),c) end
 elseif o.defense_alloc>0 then
  l=F.detachment(s,M,o.id,"defense",o.phase+1,c)
 end
 if not l and (o.defense_alloc>0 or w and w.phase==o.phase and w.state=="arrived") then return false end
 b.phase=o.phase;b.defense=l and B.group(l) or nil;b.attack=nil;b.rearguard=nil;b.support=nil
 if o.mode~="solo" and o.attack_alloc>0 and F.available(s)>0 then
  local a=F.detachment(s,M,o.id,"attack",o.mode=="squad" and 3 or 1,c)
  if a then b.attack=B.group(a) end
 end
 local silent=raid.jammer and raid.alarm==0
 raid.next_wave=raid.phase_turn+math.max(2,R.interval(s,o)-D.lead(s,M,o,c))+(silent and 2 or 0)
 return true
end
local function available(o,side)
 local w=o.last[side]
 return w and w.state=="arrived" and w.hour~=nil and w.phase==o.phase and w.units>0
end
function X.enter(s,M,id,c)
 if s.front or not F.gate(c) or c.lab_sector_loaded==false or c.lab_geometry~=true or c.geo_verified~=true or not s.nodes[c.node_id]
  or s.nodes[c.node_id].protected or type(id)~="string" then return nil,"unsafe or busy field" end
 local a=s.threats.active
 if a then
  if a.id~=id or not H.pending_allowed(s,id,c) then return nil,"unavailable incident" end
  local l,err=F.personal(s,a,c)
  if not l then return nil,err end
  if not H.ack(s,id,true) then F.release(s,l.id);return nil,"expired incident" end
  local b=start(s,"ambush",id,c)
  b.defense=B.group(l)
  b.variant=a.incident.variant
  b.warning=assert(approach[b.variant])
  if b.warning==1 then
   b.v.cover=false
   for n,u in ipairs(b.defense.units) do
    u.lane=n%2==1 and "left" or "right"
    u.cover=n<=2
   end
  elseif b.variant=="patrol_intercept" or b.variant=="scav_intercept" then
   b.defense.units[1].lane="center"
   b.defense.units[1].cover=true
  end
  return b.id
 end
 local o=s.active[id]
 if not o or not F.at(c,o.node) or o.elapsed<1 or not M.operation_allowed(s,o) then return nil,"not on site" end
 for _,l in pairs(s.field.leases) do if l.source==id then return nil,"operation already projected" end end
 if o.kind=="skirmish" then
  if not available(o,"attack") or not available(o,"defense") or F.available(s)<2 or
    o.last.attack.hour~=s.hour or o.last.defense.hour~=s.hour then return nil,"two current sides required" end
  local n=math.min(4,math.floor(F.available(s)/2))
  local l,err=F.operation(s,M,id,"attack",n,c)
  if not l then return nil,err end
  local d,why=F.operation(s,M,id,"defense",n,c)
  if not d then F.release(s,l.id);return nil,why end
  l.tactical.objective="raid"
  local b=start(s,"clash",id,c)
  b.attack=B.group(l);b.defense=B.group(d)
  return b.id
 end
 if not o.raid or o.raid.left_at==s.hour or F.available(s)<1 then return nil,"no current assault" end
 local b=start(s,o.raid.id,id,c)
 if not phase(s,M,o,b,c) then s.front=nil;return nil,"no defenders available for projection" end
 o.raid.visits=o.raid.visits+1
 b.v=o.raid.player or b.v;o.raid.player=nil
 return b.id
end
-- Feed the existing director with active time, preserving its cooldowns and
-- selection rules. No pending request is acknowledged twice.
function X.street(s,M,c,dt)
 if s.front then return nil,"field occupied" end
 if s.corporate and type(c)=="table" and c.corp_clear==true and type(dt)=="number" and dt>0 and dt<=5 then
  if M.corporate.registry.sites[c.node_id] then return Corp.enter(s,c,start) end
  local id,why=Corp.enter(s,c,start)
  if id or why=="hunt deferred" then return id,why end
 end
 if not F.gate(c) or not F.at(c,c.node_id) or not s.nodes[c.node_id] or s.nodes[c.node_id].protected
  or s.node_ops[c.node_id] then
  if not s.threats.active then H.suspend(s,"street unavailable") end
  return nil,"street unavailable"
 end
 if s.threats.active then return nil,"other encounter active" end
 local e=H.tick(s,c,dt)
 if not e or e.cleanup then return end
 local id,err=X.enter(s,M,e.id,c)
 if not id then H.ack(s,e.id,false) end
 return id,err
end
local function can_assist(s,b,side)
 local enemy=b[side=="attack" and "defense" or "attack"].faction
 local member=s.player.member
 if not member or member==b[side].faction then return true end
 if member==enemy then return false end
 local r=s.relations[key(member,enemy)]
 return r.status=="peace" or r.status=="war"
end
local function scene(s,M,b,c)
 if b.kind=="corporate" then return Corp.scene(s,b,c) end
 if type(c)~="table" or c.lab_sector_loaded==false or c.session_id~=b.session or s.hour~=b.hour or not F.at(c,b.node)
  or s.nodes[b.node] and s.nodes[b.node].protected then return end
 if b.affiliation~=s.player.affiliation or b.kind=="clash" and b.assist and not can_assist(s,b,b.assist) then return end
 if c.in_combat==true and (b.kind=="ambush" and c.owned_encounter_id==b.source or
  c.owned_field_lease_id and (b.attack and c.owned_field_lease_id==b.attack.lease or b.defense and c.owned_field_lease_id==b.defense.lease
   or b.support and c.owned_field_lease_id==b.support.lease or b.rearguard and c.owned_field_lease_id==b.rearguard.lease)) then
  c=copy(c);c.in_combat=false
 end
 if not F.gate(c) then return end
 if b.kind=="convoy" or b.kind=="depot" then
  if not (b.kind=="depot" and Depot or Convoy).scene(s,M,b,c) then return end
 elseif b.kind=="ambush" then
  if not H.active_allowed(s,b.source,c) then return end
 else
  local o=s.active[b.source]
  if not o or not M.operation_allowed(s,o) or b.phase and b.phase~=o.phase then return end
 end
 for _,idx in pairs(b.inbound or {}) do
  local t=s.active[b.source].raid.transports[idx]
  local l=s.field.leases[t.lease]
  if not l or l.transit~=idx then return end
 end
 for _,side in ipairs(teams) do
  local g=b[side]
  if g and not s.field.leases[g.lease] then return end
 end
 return c
end
function X.check_scene(s,M,c)
 local b=s.front
 if b and not scene(s,M,b,c) then return X.end_scene(s,"interrupted") end
end
function X.view(s)
 local b=s.front
 if not b then return end
 local v=copy(b)
 v.synthetic=true;v.live_allowed=false
 if b.kind=="corporate" or b.kind=="convoy" or b.kind=="depot" then return v end
 if b.kind=="ambush" then
  local i=s.threats.active.incident
  v.stage=i.stage;v.quote=i.quote
  if i.stage=="pursuit" then
   v.unseen=math.floor((s.threats.clock-i.last_signal)/5)
  end
 elseif b.phase then
  local o=s.active[b.source]
  v.objective=R.describe(o)
  v.shortage,v.missing=Fleet.defense(s,o.defender,o.node)
  v.supply_delay=Fleet.delay(s,o)
  v.reserve=Fleet.status(s,o.defender)
  v.vehicles=Fleet.status(s,o.attacker)
  v.arrivals=D.view(o,b)
  v.transport_count=#o.raid.transports
  v.cut=o.raid.cut
 else v.stage=b.assist or "observer" end
 return v
end
local function legal(s,b,cmd)
 local k=cmd.action
 if b.kind=="depot" then
  local ok=Depot.legal(b,cmd)
  if ok~=nil then return ok end
 end
 if b.kind=="corporate" then
  local allowed=Corp.legal(s,b,cmd)
  if allowed~=nil then return allowed end
 end
 if b.kind=="convoy" then
  local allowed=Convoy.legal(b,k)
  if allowed~=nil then return allowed end
 end
 if k=="leave" then return b.kind~="ambush" and cmd.confirm==true end
 if b.kind=="ambush" then
  local i=s.threats.active.incident
  if i.stage~="combat" then
   if k=="pay" then return i.stage=="demand" and cmd.amount==i.quote and cmd.confirm==true and s.player.personal_cash>=i.quote end
   if k=="withdraw" then return i.stage=="warning" and b.variant~="street_ambush" end
   if k=="hide" then return i.stage=="pursuit" end
   return k=="wait" or k=="fight" or k=="flee" or k=="refuse" and i.stage=="demand"
  end
  if k=="flee" then return true end
 elseif b.kind=="clash" and not b.assist then
  if k=="assist" and cmd.confirm==true and (cmd.side=="attack" or cmd.side=="defense") then
   return can_assist(s,b,cmd.side)
  end
  return k=="watch"
 elseif b.phase then
  local o=s.active[b.source]
  if k=="use" then return R.ready(o,b,cmd) end
  if k=="reinforce" then return cmd.confirm==true and D.can_call(s,o,b,cmd.lane) end
  if k=="disrupt" then return D.can_disrupt(o,b,cmd.trip) end
 end
 if k=="fire" or k=="rush" then return b.v.ammo>0 and B.target(b,cmd.target)~=nil end
 if k=="hack" then return b.v.hack==0 and B.target(b,cmd.target)~=nil end
 if k=="move" then return cmd.lane~=b.v.lane and (cmd.lane=="left" or cmd.lane=="center" or cmd.lane=="right") end
 if k=="smoke" then return b.v.smoke>0 end
 if k=="heal" then return b.v.meds>0 and b.v.hp<100 end
 return k=="cover" or k=="reload" and b.v.ammo<6
end
function X.option(s,k,args)
 local b=s.front
 if not b then return end
 local e=copy(args or {})
 e.id=b.id;e.synthetic=true;e.node=b.node;e.hour=s.hour;e.phase=b.phase;e.tick=b.turn+1;e.action=k
 if legal(s,b,e) then return e end
end
local function personal(s,b,c,cmd)
 local a=s.threats.active
 local i=a.incident
 local k=cmd.action
 local old=i.stage
 local e=H.tick(s,c,5)
 if e then return X.end_scene(s,e.result) end
 if k=="pay" then
  local paid=assert(H.pay(s,a.id,c,cmd.amount,cmd.confirm))
  return X.end_scene(s,paid.result)
 end
 if old=="combat" then
  if k=="flee" then
   i.stage="pursuit";i.pursuit_started=s.threats.clock;i.last_signal=s.threats.clock;b.warning=2
   return X.view(s)
  end
  return
 end
 local observation={verified=true,synthetic=true,visible=k~="hide",departing=k=="flee",response=k}
 if k=="wait" or k=="hide" then observation.response="none" end
 local result=assert(H.observe(s,a.id,c,observation))
 if result.cleanup then return X.end_scene(s,result.result) end
 if k=="flee" and old~="pursuit" then b.warning=2 end
 if k=="wait" or k=="flee" and old=="pursuit" then b.warning=b.warning-1 end
 if i.stage~="combat" and b.warning<=0 then
  -- The crew initiates. V did not choose to provoke this fight.
  i.stage="combat";s.threats.metrics.ambush=(s.threats.metrics.ambush or 0)+1
 end
 if i.stage~="combat" then return X.view(s) end
end
function X.turn(s,M,cmd,c,ops)
 local b=s.front
 if not b or type(cmd)~="table" or cmd.synthetic~=true or cmd.id~=b.id or cmd.tick~=b.turn+1
  or cmd.hour~=s.hour or cmd.node~=b.node or cmd.phase~=b.phase then return nil,"stale decision" end
 c=scene(s,M,b,c)
 if not c then return X.end_scene(s,"interrupted") end
 local ok,reason=legal(s,b,cmd)
 if not ok then return nil,reason or "action unavailable" end
 local o=s.active[b.source]
 if cmd.action=="reinforce" then
  local trip,err=D.dispatch(s,M,o,b,c,"support",cmd.lane,ops)
  if not trip then return nil,err end
 end
 b.turn=b.turn+1
 if cmd.action=="leave" then
  local report=X.end_scene(s,"withdrawn")
  if o and o.raid then ops.fail(s,o,"withdrawn") end
  return report
 end
 if b.kind=="corporate" or b.kind=="convoy" or b.kind=="depot" then
  local outcome=(b.kind=="corporate" and Corp or b.kind=="depot" and Depot or Convoy).turn(s,b,c,cmd)
  if b.kind=="convoy" then b.road.verdict=outcome end
  if b.kind=="corporate" and outcome=="sabotage" then M.supply.sabotage(s,b) end
  if outcome then return X.end_scene(s,outcome) end
  return X.view(s)
 elseif b.kind=="ambush" then
  local result=personal(s,b,c,cmd)
  if result then return result end
 elseif b.kind=="clash" and cmd.action=="assist" then
  b.assist=cmd.side
  local enemy=b[cmd.side=="attack" and "defense" or "attack"].faction
  local profile=s.player.profiles[enemy]
  profile.rep=math.max(-100,profile.rep-3)
 end
 b.interrupted=nil;b.evaded=nil
 local fallen=B.round(s,b,cmd)
 if b.kind=="ambush" then
  if b.v.hp<=0 or B.live(b.defense)==0 then
   local outcome=b.v.hp<=0 and "v_down" or "repelled"
   H.finish_battle(s,b.source,outcome)
   return X.end_scene(s,outcome)
  end
 elseif b.kind=="clash" then
  local a,d=B.live(b.attack),B.live(b.defense)
  if a==0 or d==0 or b.turn>=18 or b.v.hp<=0 then
   local function strength(g)
    local n=0;for _,u in ipairs(g.units) do if not u.left then n=n+u.hp end end;return n
   end
   local winner=strength(b.attack)>strength(b.defense) and "attack" or "defense"
   local report=X.end_scene(s,winner)
   ops.clash(s,o,winner,report)
   return report
  end
 else
  local r=o.raid
  r.phase_turn=r.phase_turn+1;o.observed_at=s.hour
  for _,loss in ipairs(fallen) do
   local l=s.field.leases[loss.lease]
   assert(ops.casualty(s,l.id,{synthetic=true,verified=true,confirmed_dead=true,operation=o.id,
    hour=s.hour,node=o.node,phase=o.phase,faction=l.faction,side=l.side,deployment=l.deployment,
    unit=loss.id,tick=l.tactical.last_tick},c))
  end
  if b.v.hp<=0 then
   local report=X.end_scene(s,"v_down");ops.fail(s,o,"v_down");return report
  end
  if cmd.action=="use" and not b.cutoff and R.use(o,b,cmd) then
   D.close(s,o,b,"phase completed")
   r.call_after=nil
   if o.phase==4 then
    local report=X.end_scene(s,"secured")
    ops.advance(s,o)
    report.result=o.status=="won" and "secured" or "cancelled";s.last_battle.result=report.result
    return report
   end
   ops.advance(s,o)
   ops.wave(s,o)
   assert(phase(s,M,o,b,c))
   b.v.cover=true
   -- A bypass masks the approach to the relay. A jammed relay masks the
   -- next entrances. Firing immediately still reveals V to the new squad.
   b.v.obscured=r.alarm==0 or r.jammer or nil
  else
   D.tick(s,o,b,c,cmd)
   if b.support and B.live(b.support)==0 then F.release(s,b.support.lease);b.support=nil end
   if r.phase_turn>=r.next_wave and not (b.inbound and b.inbound.defense) then
    local lane=o.phase%2==0 and "right" or "left"
    if B.live(b.defense)==0 then
     if b.defense then F.release(s,b.defense.lease);b.defense=nil end
     D.dispatch(s,M,o,b,c,"defense",lane,ops)
    elseif b.defense.wave and not b.rearguard and o.defense_alloc>0 and not r.cut then
     D.dispatch(s,M,o,b,c,"rearguard",lane,ops)
    end
    r.next_wave=r.phase_turn+R.interval(s,o)
   end
  end
 end
 return X.view(s)
end
function X.validate(s)
 assert(type(s.front_serial)=="number" and s.front_serial>=0 and s.front_serial%1==0,"battle serial")
 for _,o in pairs(s.active) do if o.raid then D.validate(s,o,s.front) end end
 local b=s.front;if not b then return end
 local o=s.active[b.source]
 assert(b.hour==s.hour and b.id=="local_"..s.front_serial and b.turn>=0 and b.turn%1==0 and (s.nodes[b.node] or b.kind=="corporate" or b.kind=="convoy" or b.kind=="depot")
  and (not b.assist or (b.kind=="clash" or b.kind=="convoy") and (b.assist=="attack" or b.assist=="defense"))
  and (not (b.rearguard or b.support or b.inbound) or b.phase)
  and (not b.phase or o and o.raid and b.kind==o.raid.id),"local entry")
 if b.kind=="depot" then Depot.validate(s,b)
 elseif b.kind=="convoy" then Convoy.validate(s,b)
 elseif b.kind=="corporate" then Corp.validate(s,b)
 elseif b.kind=="ambush" then
  assert(s.threats.active and s.threats.active.id==b.source and s.threats.active.state=="active" and b.defense
   and not b.attack and b.variant==s.threats.active.incident.variant and b.warning>=0 and b.warning<=4,"personal entry")
 elseif b.kind=="clash" then
  assert(o and o.node==b.node and o.kind=="skirmish" and b.attack and b.defense and b.turn<18
   and (not b.assist or b.assist=="attack" or b.assist=="defense"),"clash entry")
 else assert(o and o.raid and b.kind==o.raid.id and b.phase==o.phase and b.node==o.node,"relay entry") end
 for _,side in ipairs(teams) do
  local g=b[side]
  if g then
   B.validate(s,g)
   local l=s.field.leases[g.lease]
   local assault=side=="attack" or side=="support"
   assert(not l.transit and l.source==b.source and ((b.kind=="corporate" or b.kind=="convoy" or b.kind=="depot") and l.kind==b.kind and l.side==side or b.kind=="ambush" and l.kind=="personal" or o and
    g.faction==(assault and o.attacker or o.defender)),"wrong battle side")
   if o and o.raid then
    assert(l.side==(assault and "attack" or "defense") and (side~="rearguard" or l.kind=="detachment")
     and (side~="support" or l.wave_id and o.mode~="solo") and (side~="attack" or l.kind=="detachment")
     and (not b.rearguard or side~="defense" or g.lease~=b.rearguard.lease),"invalid defender slot")
    for _,u in ipairs(g.units) do
     local id=l.wave_id and (l.wave_id..":"..u.id) or u.id
     assert((o.casualties[id]~=nil)==(u.hp==0),"battle loss mismatch")
    end
   end
  end
 end
 local v=b.v
 assert(not v.blackout or o and o.raid and o.raid.cut and o.raid.alarm==0 and o.phase==4
  and v.obscured and (v.blackout==1 or v.blackout==2 or v.blackout==3),"invalid blackout")
 assert(v.hp>0 and v.hp<=100 and v.hp%1==0 and v.ammo>=0 and v.ammo<=6 and v.ammo%1==0
  and v.meds>=0 and v.meds<=3 and v.meds%1==0 and v.smoke>=0 and v.smoke<=3 and v.smoke%1==0
  and v.hack>=0 and v.hack<=3 and v.hack%1==0 and type(v.cover)=="boolean"
  and (v.lane=="left" or v.lane=="right" or v.lane=="center"),"invalid player state")
end
return X
