-- Shared logical NPC budget. No game handles. Reservations reflect requested virtual objects,
-- not strategic personnel or actual spawn confirmations. Physical spawning remains disabled.
local F={}
local A=require("ngd_tactics")
local R=require("ngd_registry")
local W=require("ngd_waves")
local P=require("ngd_personnel")
local function integer(n,lo,hi)return type(n)=="number" and n==n and n%1==0 and n>=lo and n<=hi end
function F.init(s)s.field={leases={},wave_receipts={}}end
function F.used(s)local n=0;for _,v in pairs(s.field.leases)do n=n+v.units+((v.carrier or v.truck) and 1 or 0) end;return n end
function F.available(s)return math.max(0,s.npc_cap-F.used(s))end
function F.context(c)
 if type(c)~="table" then return false,"no context" end
 for _,key in ipairs({"dialogue","cutscene","apartment"}) do
  if c[key]~=false and not (c[key]==nil and c.protected_scenes_clear==true) then return false,key end
 end
 for _,k in ipairs({"free_roam","prologue_done","player_alive","scene_verified"}) do
  if c[k]~=true then return false,k end
 end
 for _,k in ipairs({"quest_protected","safe_zone","native_encounter","loading","paused","fast_travel","menu_open","in_combat"})do if c[k]~=false then return false,k end end
 return true
end
local function gate(c)
 return F.context(c) and c.lab_spawn_verified==true and c.spawn_out_of_view==true
  and c.spawn_navmesh_verified==true and c.spawn_quest_clear==true
end
F.gate=gate
local function at(c,node)return c.geo_verified==true and c.lab_geometry==true and c.node_id==node end
F.at=at
local function operation_capacity(o,side)
 -- Skirmishes stay within the bounded commitment. A territorial wave is temporary.
 if o.kind~="skirmish" then return 64 end
 return side=="attack" and o.attack_alloc or o.defense_alloc
end
local function reserve(s,id,kind,source,fid,wanted,min_units,roles,phase,transport,level,c,team)
 if not gate(c) then return nil,"unverified field context" end
 if s.field.leases[id] or not integer(wanted,1,64) or not integer(min_units,1,wanted) then return nil,"duplicate/invalid lease" end
 local n=math.min(wanted,F.available(s));if n<min_units then return nil,"global NPC budget exhausted" end
 local roster=team or A.roster(roles,n,phase)
 local lease={id=id,kind=kind,source=source,faction=fid,units=n,phase=phase,transport=transport or "foot",status="reserved",synthetic=true,live_spawn_allowed=false,
  tactical=A.new(roster,{faction=fid or "ambient",phase=phase,level=level,objective=kind=="operation" and "hold" or kind=="mobile" and "patrol" or "raid"})}
 s.field.leases[id]=lease;return lease
end
function F.depot(s,id,fid,team,c)
 local l,why=reserve(s,id..":defense","depot",id,fid,#team,#team,nil,1,"foot",s.tactical_level,c,team)
 if l then l.side="defense";l.tactical.objective="hold" end
 return l,why
end
function F.convoy(s,id,side,fid,team,c)
 local truck=side=="defense"
 if F.available(s)<#team+(truck and 1 or 0) then return nil,"road capacity" end
 local l,why=reserve(s,id..":"..side,"convoy",id,fid,#team,#team,nil,1,"foot",s.tactical_level,c,team)
 if l then
  l.side=side
  if truck then l.truck=true;l.tactical.objective="hold" end
 end
 return l,why
end
function F.corporate(s,b,side,fid,team,c)
 if not s.corporate or not b or s.front~=b or b.kind~="corporate" or not s.corporate.companies[fid]
  or (side~="attack" and side~="defense") or not gate(c) or not at(c,b.node) then return nil,"invalid corporate scene" end
 local id=b.source..":"..side
 local l,why=reserve(s,id,"corporate",b.source,fid,#team,#team,nil,1,"foot",s.tactical_level,c,team)
 if l then
  l.side=side
  if side=="defense" and b.mode~="hunt" then l.tactical.objective="hold" end
 end
 return l,why
end
function F.personal(s,intent,c)
 if type(intent)~='table' or not gate(c) then return nil,'unverified request/context' end
 local a=s.threats.active
 if not a or a.id~=intent.id or a.state~="requested" or intent.synthetic~=true or intent.live_spawn_allowed~=false or a.units~=intent.units then return nil,"not pending personal intent" end
 if a.kind=="territorial_patrol" and (c.geo_verified~=true or c.lab_geometry~=true or not s.nodes[c.node_id] or s.nodes[c.node_id].owner~=a.faction) then return nil,"patrol area changed"end
 local fid=a.faction;local roles={"standard"};local level=s.tactical_level;local transport="foot"
 if fid and R.factions[fid] then local l=R.factions[fid].lab;local f=s.factions[fid]
  if f.state=="active" or f.state=="returning" then
   if l.heavy and f.supply>=20 and level>=2 then roles[#roles+1]="heavy"end
   if l.runner and f.supply>=15 and level>=2 then roles[#roles+1]="netrunner"end
  end
  -- This is a candidate transport, not an actual vehicle; requires explicit synthetic signal.
  if l.road and c.lab_road_verified==true and c.player_in_vehicle==true then transport="ground_candidate" end
 end
 -- personal encounters must fit completely to avoid mismatched request/ack.
 return reserve(s,"personal:"..a.id,"personal",a.id,fid,a.units,a.units,roles,1,transport,level,c)
end
function F.operation(s,M,opid,side,wanted,c)
 if not gate(c) then return nil,'unverified field context' end
 local o=s.active[opid]
 if not o or side~="attack" and side~="defense" or s.hour<o.arrives or not integer(wanted,1,64) then return nil,"operation/side not ready" end
 if not at(c,o.node) then return nil,"operation scene mismatch"end
 local fid=side=="attack" and o.attacker or o.defender
 if not fid or operation_capacity(o,side)<1 then return nil,"no eligible side" end
 if not M.operation_allowed(s,o) then return nil,"operation no longer allowed" end
 -- Only an emitted wave may project. A temporary wave never increases permanent forces.
 local last=o.last[side];local wave=o.waves[side];local id="operation:"..opid..":"..side
 if not last or last.phase~=o.phase or not integer(wave,1,1e9) or (s.field.wave_receipts[id] or 0)>=wave then return nil,"no unprojected current-phase wave" end
 local max=math.min(wanted,operation_capacity(o,side),last.units)
 if max<1 then return nil,"no wave" end
 if last.id and (last.state~="arrived" or last.hour~=s.hour) then return nil,"arrival expired" end
 local roles,arrival=last.roles,last.arrival
 if not roles then roles,arrival=M.roles(s,fid,o.node,o.phase) end
 if arrival=="av_candidate" and c.lab_air_verified~=true then arrival="foot" end
 if arrival=="ground_candidate" and c.lab_road_verified~=true then arrival="foot" end
 local team
 if last.layout then
  team=A.wave_roster(roles,last.units,o.phase,last.layout)
  while #team>math.min(max,F.available(s)) do table.remove(team) end
 end
 local lease,err=reserve(s,id,"operation",opid,fid,max,1,roles,o.phase,arrival,s.tactical_level,c,team)
 if lease then
  lease.tactical.objective=side=="attack" and "raid" or "hold"
  lease.wave=wave;s.field.wave_receipts[id]=wave
  if last.id then lease.wave_id=last.id;last.state="projected" end
  if last.id and o.kind=="territorial" then lease.side=side;lease.deployment=last.id end
 end
 return lease,err
end
function F.detachment(s,M,opid,side,wanted,c)
 local o=s.active[opid]
 if not gate(c) or not o or o.kind~="territorial" or not o.people or not at(c,o.node)
  or not M.operation_allowed(s,o) or (side~="attack" and side~="defense") or not integer(wanted,1,64) then
  return nil,"detachment unavailable"
 end
 local team={}
 local limit=math.min(wanted,F.available(s))
 for _,u in ipairs(o.people[side]) do
  if #team==limit then break end
  if P.deployable(u) then team[#team+1]={id=u.id,role=u.role} end
 end
 if #team==0 then return nil,"no troops or slots" end
 local fid=side=="attack" and o.attacker or o.defender
 local id="detachment:"..opid..":"..side
 local l,err=reserve(s,id,"detachment",opid,fid,#team,#team,nil,o.phase,"foot",s.tactical_level,c,team)
 if l then
  o.people.deployment=o.people.deployment+1
  l.deployment=o.people.deployment;l.side=side
  l.tactical.objective=side=="defense" and "hold" or "raid"
 end
 return l,err
end
function F.mobile(s,id,wanted,c)
 if not gate(c) then return nil,'unverified field context' end
 local m=s.mobile.groups[id]
 if not m or m.state~="on_site" or not integer(wanted,1,64) then return nil,"mobile group not present" end
 if not at(c,m.target) then return nil,"mobile scene mismatch"end
 local l=R.factions[m.faction].lab;local roles={"standard"}
 if l.heavy and s.factions[m.faction].supply>=20 then roles[#roles+1]="heavy"end
 if l.runner and s.factions[m.faction].supply>=15 then roles[#roles+1]="netrunner"end
 local travel=l.road and c.lab_road_verified==true and "ground_candidate" or "foot"
 return reserve(s,"mobile:"..id,"mobile",id,m.faction,math.min(m.units,wanted),1,roles,1,travel,s.tactical_level,c)
end
function F.plan(s,id,obs)
 local l=s.field.leases[id];if not l or l.status~="reserved" then return nil,"no active lease"end
 if l.transit then return nil,"passengers have not disembarked" end
 if l.deployment then
  if type(obs)~="table" or type(obs.units)~="table" or (l.loss_tick and (not integer(obs.tick,l.loss_tick,1e9))) then return nil,"missing or stale roster" end
  local o=s.active[l.source]
  for _,u in ipairs(l.tactical.roster) do
   local frame=obs.units[u.id]
   if P.fallen(o,l,u.id) and (type(frame)~="table" or frame.alive~=false) then return nil,"fallen fighter" end
  end
 end
 return A.plan(l.tactical,obs)
end
function F.release(s,id)
 local lease=s.field.leases[id]
 if not lease then return false end
 if lease.kind=="operation" then W.detach(s.active[lease.source],lease,s.hour) end
 s.field.leases[id]=nil;return true
end
function F.close_personal(s,id)
 local l=s.field.leases["personal:"..id];if l then l.status="closing"end
end
function F.release_source(s,kind,source)
 for id,v in pairs(s.field.leases)do if (v.kind==kind or kind=="operation" and v.kind=="detachment") and v.source==source then F.release(s,id) end end
 if kind=="operation" then s.field.wave_receipts["operation:"..source..":attack"]=nil;s.field.wave_receipts["operation:"..source..":defense"]=nil end
end
function F.clear(s)for id in pairs(s.field.leases)do F.release(s,id)end end
function F.reconcile(s)
 for id,l in pairs(s.field.leases)do
  if l.kind=="operation" then local o=s.active[l.source];local side=id:match(":([^:]+)$");local alloc=o and operation_capacity(o,side)
   if not o or o.phase~=l.phase or alloc<l.units or s.hour<o.arrives then F.release(s,id) end
  elseif l.kind=="detachment" then
   local o=s.active[l.source]
   if not o or o.phase~=l.phase then F.release(s,id) end
  elseif l.kind=="mobile" then local m=s.mobile.groups[l.source];if not m or m.state~="on_site" then s.field.leases[id]=nil end
  elseif l.kind=="personal" and (not s.threats.active or s.threats.active.id~=l.source) then l.status="closing"end
 end
end
function F.validate(s)
 assert(type(s.field)=="table" and type(s.field.leases)=="table" and type(s.field.wave_receipts)=="table","field budget")
 for id,w in pairs(s.field.wave_receipts)do local op,side=id:match("^operation:(op%d+):(%a+)$");local o=op and s.active[op];assert(o and (side=="attack" or side=="defense") and integer(w,1,o.waves[side]),"orphan wave receipt")end
 local n=0;for k,l in pairs(s.field.leases)do
  assert(k==l.id and integer(l.units,1,s.npc_cap) and type(l.source)=="string" and (l.status=="reserved" or l.kind=="personal" and l.status=="closing") and l.synthetic==true and l.live_spawn_allowed==false,"field lease")
  assert(l.transport=="foot" or l.transport=="ground_candidate" or l.transport=="av_candidate","transport")
  assert(integer(l.phase,1,4) and #l.tactical.roster==l.units and l.tactical.phase==l.phase and l.tactical.faction==(l.faction or "ambient"),"lease roster")
  assert(l.goal_tick==nil or l.kind=="operation" and integer(l.goal_tick,1,1e9),"field goal cursor")
  assert(not l.carrier or l.transit,"orphan vehicle")
  if l.transit then
   local b=s.front
   assert(b and b.source==l.source and b.inbound and b.inbound[l.side]==l.transit and l.tactical.last_tick==0,"orphan passengers")
  end
  A.validate(l.tactical);n=n+l.units+((l.carrier or l.truck) and 1 or 0)
  assert(not l.truck or l.kind=="convoy" and l.side=="defense","orphan truck")
  if l.kind=="depot" then
   local b=s.front
   assert(b and b.kind=="depot" and b.source==l.source and k==l.source..":defense" and l.side=="defense"
    and b.defense.lease==k and not l.transit and not l.deployment,"orphan depot team")
  elseif l.kind=="convoy" then
   local b=s.front
   assert(b and b.kind=="convoy" and l.source==b.source and (l.side=="defense" or l.side=="attack")
    and (l.truck==true)==(l.side=="defense") and k==l.source..":"..l.side and b[l.side].lease==k
    and not l.deployment and not l.transit,"orphan convoy lease")
  elseif l.kind=="corporate" then
   local b=s.front
   assert(b and b.kind=="corporate" and s.corporate and l.source==b.source and (l.side=="defense" or l.side=="attack")
    and k==l.source..":"..l.side and b[l.side] and b[l.side].lease==k and not l.deployment and not l.transit,"orphan corporate lease")
  elseif l.kind=="detachment" then P.validate_lease(s.active[l.source],l)
  elseif l.kind=="personal" then assert(k=="personal:"..l.source and (l.status=="closing" or s.threats.active and s.threats.active.id==l.source and s.threats.active.units==l.units and s.threats.active.faction==l.faction),"orphan personal lease")
  elseif l.kind=="operation" then
   local o=s.active[l.source];local side=k:match(":([^:]+)$")
   assert(o and (side=="attack" or side=="defense") and k=="operation:"..l.source..":"..side,"orphan operation lease")
   local faction=side=="attack" and o.attacker or o.defender
   assert(faction and faction==l.faction and s.field.wave_receipts[k]==l.wave and o.phase==l.phase and l.units<=operation_capacity(o,side),"invalid operation lease")
   if l.wave_id then
    local linked=false
    for _,w in ipairs(o.reinforcements.history) do
     if w.id==l.wave_id and w.side==side and w.seq==l.wave and w.phase==l.phase and w.state=="projected" and l.units<=w.units then
      if w.layout then
       local roster=A.wave_roster(w.roles,w.units,w.phase,w.layout)
       for i,u in ipairs(l.tactical.roster) do
        assert(u.id==roster[i].id and u.role==roster[i].role,"unpaid role substitution")
       end
      end
      linked=true;break
     end
    end
    assert(linked,"unfunded wave projection")
    if o.kind=="territorial" then P.validate_lease(o,l) end
   end
  elseif l.kind=="mobile" then local m=s.mobile.groups[l.source];assert(k=="mobile:"..l.source and m and m.state=="on_site" and m.faction==l.faction and l.units<=m.units,"orphan mobile lease")
  else error("unknown lease source")end
 end
 assert(n<=s.npc_cap,"global NPC budget exceeded");return true
end
return F
