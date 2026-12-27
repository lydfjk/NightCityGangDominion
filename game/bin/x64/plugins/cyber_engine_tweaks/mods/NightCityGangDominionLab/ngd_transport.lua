-- Local delivery clock. The reservation includes the carrier until disembarkation.
-- No vehicle template, physical NPC or client callback is inferred from these flags.
local F=require("ngd_field")
local L=require("ngd_logistics")
local B=require("ngd_battle")
local C=require("ngd_career")
local Fleet=require("ngd_fleet")
local D={}
local fares={foot={0,0},ground={2,3},av={6,7}}
local slots={support="attack",rearguard="defense",defense="defense"}
local sides={"defense","attack"}
local function clearance(c)
 return c.lab_sector_loaded==true and c.lab_drop_verified==true and c.lab_vehicle_control==true
  and c.lab_cleanup_verified==true and c.lab_route_verified==true
end
local function valid(c,mode)
 return mode=="foot" or clearance(c) and (mode=="av" and c.lab_air_verified==true and c.lab_landing_verified==true
  or mode=="ground" and c.lab_road_verified==true)
end
-- Dispatch ahead of the scheduled reinforcement window. Local garrisons
-- without a route keep their original response time.
function D.lead(s,M,o,c)
 if not clearance(c) or not L.route(s,o.defender,o.node,true).source then return 0 end
 local _,candidate=M.roles(s,o.defender,o.node,o.phase)
 local fleet=Fleet.status(s,o.defender)
 if fleet.av>0 and Fleet.defense(s,o.defender,o.node)<2 and candidate=="av_candidate" and valid(c,"av") and not o.raid.cut then return 3 end
 return fleet.ground>0 and valid(c,"ground") and 2 or 0
end
local function source_ok(s,t)
 local n=s.nodes[t.source]
 local h=s.networks[t.faction]
 return n and not n.protected and not s.node_ops[t.source] and (n.owner==t.faction and n.state=="stable" or h and h.anchor==t.source)
end
local function choose(s,M,o,c,slot)
 local side=slots[slot]
 local fid=side=="attack" and o.attacker or o.defender
 local f=s.factions[fid]
 local route=L.route(s,fid,o.node,true)
 local fleet=Fleet.status(s,fid)
 local shortage=side=="defense" and Fleet.defense(s,fid,o.node) or 0
 local _,candidate=M.roles(s,fid,o.node,o.phase)
 local spare=F.available(s)
 local mode="foot"
 local base=slot=="rearguard" and 1 or 4
 if route.source and spare>=2 and not f.crisis and f.morale>=.5 then
  if fleet.av>0 and shortage<2 and candidate=="av_candidate" and valid(c,"av") and not o.raid.cut and f.cash>=base+6 and f.supply>=16 then
   mode="av"
  elseif fleet.ground>0 and M.registry.factions[fid].lab.road and M.registry.nodes[o.node].road and valid(c,"ground")
   and f.cash>=base+2 and f.supply>=10 then mode="ground" end
 end
 local fare=fares[mode]
 local seats=math.min(spare-(mode~="foot" and 1 or 0),slot=="rearguard" and (mode=="foot" and 1 or 2) or o.phase+1,4)
 if shortage==2 then seats=math.min(seats,slot=="rearguard" and 1 or 2) end
 local duration=mode=="av" and 2 or mode=="ground" and 3+math.min(2,math.floor(route.cost/6)) or side=="attack" and 5 or 0
 return {mode=mode,original=mode,seats=seats,side=side,faction=fid,source=mode~="foot" and route.source or nil,
  distance=route.distance,foreign=route.foreign,slot=slot,cash=fare[1]+(slot=="rearguard" and 1 or 0),
  supply=fare[2]+(slot=="rearguard" and 2 or 0),duration=duration}
end
local function pending(o,b,side)
 local idx=b.inbound and b.inbound[side]
 return idx and o.raid.transports[idx]
end
function D.can_call(s,o,b,lane)
 return o.mode~="solo" and C.authority(s,4,o.attacker) and (lane=="left" or lane=="right")
  and not b.support and not pending(o,b,"attack") and not s.field.leases["operation:"..o.id..":attack"]
  and F.available(s)>0 and s.factions[o.attacker].cash>=4 and s.factions[o.attacker].supply>=4
  and o.raid.phase_turn>=(o.raid.call_after or 0)
end
function D.can_disrupt(o,b,id)
 local t=pending(o,b,"defense")
 return t and t.id==id and t.mode~="foot" and b.v.hack==0 and not t.delayed
end
local function land(s,o,b,t,l)
 Fleet.release(s,t.faction,t.id,t.mode)
 l.transit=nil;l.carrier=nil
 t.state="landed";t.finished=b.turn
 b.inbound[t.side]=nil
 local g=B.group(l)
 g.arrival=t.id
 if t.duration>0 then
  for i,u in ipairs(g.units) do
   u.lane=(i%2==1 and t.lane or "center")
   u.cover=i==1 and t.mode=="ground"
  end
 end
 b[t.slot]=g
 if t.slot=="rearguard" then o.raid.sorties=(o.raid.sorties or 0)+1 end
 if t.slot=="defense" then o.raid.relief=o.raid.relief+1 end
end
function D.dispatch(s,M,o,b,c,slot,lane,ops)
 local side=slots[slot]
 if pending(o,b,side) or b[slot] or F.available(s)==0 or not F.gate(c) or not F.at(c,o.node)
  or c.lab_sector_loaded==false or c.lab_drop_verified==false
  or not M.operation_allowed(s,o) then return nil,"transport unavailable" end
 local t=choose(s,M,o,c,slot)
 local f=s.factions[t.faction]
 if t.seats<1 or f.supply<t.supply or f.cash<t.cash then return nil,"insufficient transport resources" end
 local l
 if slot=="rearguard" then
  l=F.detachment(s,M,o.id,side,t.seats,c)
  if not l then return nil,"no reserve" end
 else
  if s.field.leases["operation:"..o.id..":"..side] or ops.wave(s,o,side,t)==0 then return nil,"cannot fund wave" end
  l=assert(F.operation(s,M,o.id,side,t.seats,c))
 end
 f.supply=f.supply-t.supply;f.cash=f.cash-t.cash
 local log=o.raid.transports
 local idx=#log+1
 t.id=o.id..":trip:"..idx;t.phase=o.phase;t.scene=b.id;t.start=b.turn;t.due=b.turn+t.duration
 t.lease=l.id;t.deployment=l.deployment;t.state="enroute";t.units=l.units;t.lane=lane
 t.synthetic=true;t.live_allowed=false
 log[idx]=t
 b.inbound=b.inbound or {}
 b.inbound[side]=idx
 l.transit=idx;l.carrier=t.mode~="foot" or nil
 l.transport=t.mode=="foot" and "foot" or t.mode=="av" and "av_candidate" or "ground_candidate"
 if side=="attack" then o.raid.call_after=o.raid.phase_turn+6 end
 if t.duration==0 then land(s,o,b,t,l) end
 return t
end
local function cancel(s,b,t,why)
 Fleet.release(s,t.faction,t.id,t.mode)
 F.release(s,t.lease)
 b.inbound[t.side]=nil
 t.finished=b.turn;t.state="cancelled";t.reason=why
end
function D.close(s,o,b,why)
 for _,side in ipairs(sides) do
  local t=pending(o,b,side)
  if t then cancel(s,b,t,why) end
 end
end
function D.tick(s,o,b,c,cmd)
 for _,side in ipairs(sides) do
  local t=pending(o,b,side)
  if t then
   local l=s.field.leases[t.lease]
   if c.lab_sector_loaded==false or c.lab_drop_verified==false then
    cancel(s,b,t,"drop site unavailable")
   elseif (t.source and not source_ok(s,t)) or (side=="attack" and not C.authority(s,4,t.faction)) then
    cancel(s,b,t,"source or command lost")
   elseif t.mode~="foot" and (not valid(c,t.mode) or t.mode=="av" and o.raid.cut) then
    -- Divert the same paid passengers to a safe walk-in. No second wave or refund.
    Fleet.release(s,t.faction,t.id,t.mode,true)
    t.mode="foot";l.carrier=nil;l.transport="foot";t.diverted=true;t.state="enroute"
    t.due=math.max(b.turn+3,t.due+2);t.diverted_at=b.turn
   elseif cmd.action=="disrupt" and cmd.trip==t.id then
    t.delayed=true;t.due=t.due+2;t.state="enroute"
   elseif b.turn>=t.due then
    land(s,o,b,t,l)
   elseif t.due==b.turn+1 then t.state="unloading" end
  end
 end
end
function D.view(o,b)
 local view={}
 for _,side in ipairs(sides) do
  local t=pending(o,b,side)
  if t then view[side]={id=t.id,mode=t.mode,lane=t.lane,units=t.units,eta=t.due-b.turn,
   state=t.state,diverted=t.diverted,delayed=t.delayed} end
 end
 return view
end
local function natural(n)return type(n)=="number" and n>=0 and n%1==0 end
function D.validate(s,o,b)
 local log=o.raid.transports
 assert(type(log)=="table","missing transport log")
 local active={}
 for i,t in ipairs(log) do
  local fare=fares[t.original]
  local reserve=t.slot=="rearguard"
  local duration=t.original=="av" and 2 or t.original=="ground" and 3+math.min(2,math.floor((t.distance+2*t.foreign)/6)) or t.side=="attack" and 5 or 0
  local due=t.start+duration+(t.delayed and 2 or 0)
  if t.diverted then
   assert(t.original~="foot" and t.mode=="foot" and natural(t.diverted_at) and t.diverted_at>=t.start and t.diverted_at<=due,"invalid diversion")
   due=math.max(t.diverted_at+3,due+2)
  end
  assert(t.duration==duration and t.due==due and (t.original=="foot" and not t.source or t.original~="foot" and s.nodes[t.source] and t.source~=o.node)
   and t.id==o.id..":trip:"..i and fare and t.synthetic==true and t.live_allowed==false
   and slots[t.slot]==t.side and t.faction==(t.side=="attack" and o.attacker or o.defender)
   and t.cash==fare[1]+(reserve and 1 or 0) and t.supply==fare[2]+(reserve and 2 or 0)
   and natural(t.phase) and t.phase>=1 and t.phase<=o.phase and natural(t.start) and natural(t.due)
   and natural(t.units) and t.units>=1 and t.units<=t.seats and t.seats<=4
   and (t.lane=="left" or t.lane=="right") and (t.mode==t.original or t.diverted and t.mode=="foot")
   and (t.original~="av" or t.faction=="BG" and o.node=="BG01" and t.phase>=3),"invalid transport")
  if t.state=="enroute" or t.state=="unloading" then
   local l=s.field.leases[t.lease]
   assert(b and b.source==o.id and b.id==t.scene and t.phase==b.phase and b.inbound[t.side]==i
    and not b[t.slot] and not active[t.side] and b.turn>=t.start and b.turn<t.due
    and l and l.transit==i and l.side==t.side and l.deployment==t.deployment and l.units==t.units
    and (l.carrier==true)==(t.mode~="foot") and l.source==o.id and l.faction==t.faction
    and l.transport==(t.mode=="foot" and "foot" or t.mode.."_candidate")
    and (t.state=="unloading")== (t.due==b.turn+1)
    and (l.kind=="detachment")==reserve and t.finished==nil,"invalid delivery binding")
   active[t.side]=i
  else
   assert(natural(t.finished) and (t.state=="landed" and t.finished==t.due or t.state=="cancelled" and t.reason),"delivery receipt")
  end
 end
 if b and b.source==o.id then
  for side,i in pairs(b.inbound or {}) do assert(active[side]==i,"unbound delivery") end
 end
end
return D
