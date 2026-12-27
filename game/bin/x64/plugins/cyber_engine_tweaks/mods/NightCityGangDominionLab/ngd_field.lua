-- Shared logical NPC budget. No game handles. Reservations reflect requested virtual objects,
-- not strategic personnel or actual spawn confirmations. Physical spawning remains disabled.
local F={}
local A=require("ngd_tactics")
local R=require("ngd_registry")
local function integer(n,lo,hi)return type(n)=="number" and n==n and n%1==0 and n>=lo and n<=hi end
function F.init(s)s.field={leases={},wave_receipts={}}end
function F.used(s)local n=0;for _,v in pairs(s.field.leases)do n=n+v.units end;return n end
function F.available(s)return math.max(0,s.npc_cap-F.used(s))end
local function gate(c)
 if type(c)~="table" then return false end
 for _,k in ipairs({"free_roam","prologue_done","player_alive","scene_verified","lab_spawn_verified","spawn_out_of_view","spawn_navmesh_verified","spawn_quest_clear"})do if c[k]~=true then return false end end
 for _,k in ipairs({"quest_protected","safe_zone","native_encounter","loading","paused","fast_travel","menu_open","in_combat"})do if c[k]~=false then return false end end
 return true
end
F.gate=gate
local function at(c,node)return c.geo_verified==true and c.lab_geometry==true and c.node_id==node end
F.at=at
local function operation_capacity(o,side)
 -- Skirmishes stay within the bounded commitment. A territorial wave is temporary.
 if o.kind~="skirmish" then return 64 end
 return side=="attack" and o.attack_alloc or o.defense_alloc
end
local function reserve(s,id,kind,source,fid,wanted,min_units,roles,phase,transport,level,c)
 if not gate(c) then return nil,"unverified field context" end
 if s.field.leases[id] or not integer(wanted,1,64) or not integer(min_units,1,wanted) then return nil,"duplicate/invalid lease" end
 local n=math.min(wanted,F.available(s));if n<min_units then return nil,"global NPC budget exhausted" end
 local roster=A.roster(roles,n,phase)
 local lease={id=id,kind=kind,source=source,faction=fid,units=n,phase=phase,transport=transport or "foot",status="reserved",synthetic=true,live_spawn_allowed=false,
  tactical=A.new(roster,{faction=fid or "ambient",phase=phase,level=level,objective=kind=="operation" and "hold" or kind=="mobile" and "patrol" or "raid"})}
 s.field.leases[id]=lease;return lease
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
 if o.kind=="skirmish" and M.protection(s,o.attacker,o.defender) then return nil,"protected faction" end
 -- Only an emitted wave may project. A temporary wave never increases permanent forces.
 local last=o.last[side];local wave=o.waves[side];local id="operation:"..opid..":"..side
 if not last or last.phase~=o.phase or not integer(wave,1,1e9) or (s.field.wave_receipts[id] or 0)>=wave then return nil,"no unprojected current-phase wave" end
 local max=math.min(wanted,operation_capacity(o,side),last.units)
 if max<1 then return nil,"no wave" end
 local roles,arrival=M.roles(s,fid,o.node,o.phase)
 if arrival=="av_candidate" and c.lab_air_verified~=true then arrival="foot" end
 if arrival=="ground_candidate" and c.lab_road_verified~=true then arrival="foot" end
 local lease,err=reserve(s,id,"operation",opid,fid,max,1,roles,o.phase,arrival,s.tactical_level,c)
 if lease then lease.wave=wave;s.field.wave_receipts[id]=wave end;return lease,err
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
 return A.plan(l.tactical,obs)
end
function F.release(s,id)
 if not s.field.leases[id] then return false end;s.field.leases[id]=nil;return true
end
function F.close_personal(s,id)
 local l=s.field.leases["personal:"..id];if l then l.status="closing"end
end
function F.release_source(s,kind,source)
 for id,v in pairs(s.field.leases)do if v.kind==kind and v.source==source then s.field.leases[id]=nil end end
 if kind=="operation" then s.field.wave_receipts["operation:"..source..":attack"]=nil;s.field.wave_receipts["operation:"..source..":defense"]=nil end
end
function F.clear(s)s.field.leases={}end
function F.reconcile(s)
 for id,l in pairs(s.field.leases)do
  if l.kind=="operation" then local o=s.active[l.source];local side=id:match(":([^:]+)$");local alloc=o and operation_capacity(o,side)
   if not o or o.phase~=l.phase or alloc<l.units or s.hour<o.arrives then s.field.leases[id]=nil end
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
  A.validate(l.tactical);n=n+l.units
  if l.kind=="personal" then assert(k=="personal:"..l.source and (l.status=="closing" or s.threats.active and s.threats.active.id==l.source and s.threats.active.units==l.units and s.threats.active.faction==l.faction),"orphan personal lease")
  elseif l.kind=="operation" then
   local o=s.active[l.source];local side=k:match(":([^:]+)$")
   assert(o and (side=="attack" or side=="defense") and k=="operation:"..l.source..":"..side,"orphan operation lease")
   local faction=side=="attack" and o.attacker or o.defender
   assert(faction and faction==l.faction and s.field.wave_receipts[k]==l.wave and o.phase==l.phase and l.units<=operation_capacity(o,side),"invalid operation lease")
  elseif l.kind=="mobile" then local m=s.mobile.groups[l.source];assert(k=="mobile:"..l.source and m and m.state=="on_site" and m.faction==l.faction and l.units<=m.units,"orphan mobile lease")
  else error("unknown lease source")end
 end
 assert(n<=s.npc_cap,"global NPC budget exceeded");return true
end
return F
