-- Temporary teams never become permanent personnel. Only the newest arrival can be
-- projected. Historical waves retain their cost and release reason for this operation.
local W={}
local A=require("ngd_tactics")
local K=require("ngd_archetypes")
local R=require("ngd_registry")
local function integer(x,min,max)
 return type(x)=="number" and x%1==0 and x>=min and x<=max
end
function W.init(o)
 o.reinforcements={history={},next_at={attack=o.arrives,defense=o.arrives},cash=0,supply=0}
end
local function release(w,now,reason)
 if w and w.id and not w.released then w.state="released";w.released=now;w.reason=reason end
end
function W.close(o,now,reason)
 for _,w in ipairs(o.reinforcements.history) do release(w,now,reason) end
end
function W.detach(o,lease,now)
 if not o or not o.reinforcements or not lease.wave_id then return end
 for _,w in ipairs(o.reinforcements.history) do
  if w.id==lease.wave_id then release(w,now,"projection closed");break end
 end
 -- The checkpoint codec stores values, not table aliases.
 for _,side in ipairs({"attack","defense"}) do
  local last=o.last[side]
  if last and last.id==lease.wave_id then release(last,now,"projection closed") end
 end
end
function W.restore(o)
 -- Restore references to the paid records after decoding. Refuse inconsistent
 -- copies instead of letting an alternate roster enter a projection.
 for _,w in ipairs(o.reinforcements.history) do
  local last=o.last[w.side]
  if last and last.id==w.id then
   assert(w.state==last.state and w.units==last.units and w.phase==last.phase and w.faction==last.faction
    and w.seq==last.seq and w.hour==last.hour and w.arrival==last.arrival,"invalid arrival copy")
   o.last[w.side]=w
  end
 end
end
function W.emit(s,M,o,side,health,requested,trip)
 local attack=side=="attack"
 local fid=attack and o.attacker or o.defender
 if not fid or attack and o.mode=="solo" then return 0 end
 local f,l=s.factions[fid],R.factions[fid].lab
 local h=health(f)*(attack and o.route.efficiency or 1)
 local ledger=o.reinforcements
 local last=o.last[side]
 if not requested and s.hour<ledger.next_at[side] and last and last.phase==o.phase then return 0 end
 local count=math.max(1,math.floor(1+2*h*l.quality+.4*(o.phase-1)))
 local shortage=not attack and o.kind=="territorial" and M.fleet.defense(s,fid,o.node) or 0
 -- The initial headquarters detail has its own rations. Only later
 -- arrivals at the command post draw on the disrupted convoy.
 local inner=o.phase>=3 and (not last or last.phase~=o.phase)
 if not inner and (shortage==2 or shortage==1 and o.phase>=2) then count=math.max(1,count-1) end
 if trip then count=math.min(count,trip.seats) end
 local roles,arrival=M.roles(s,fid,o.node,o.phase)
 if shortage==2 then
  -- Preserve the command guard. Under a blockade the second elite kit
  -- and AV are unavailable, even when the treasury can still afford them.
  for i=#roles,1,-1 do if roles[i]=="elite_implant_tier" then table.remove(roles,i) end end
  if arrival=="av_candidate" then arrival="ground_candidate" end
 end
 local cash,supply=0,0
 local gear_cash,gear_supply=0,0
 local source="commitment"
 if o.kind=="skirmish" then
  count=math.min(count,o[side.."_alloc"])
  if count==0 then return 0 end
 else
  source="treasury"
  local guard=not attack and o.phases==4 and o.phase==4 and h>=.65 and f.supply>=28
  if guard then roles[#roles+1]="command_guard" end
  -- Charge for the actual composition, never every eligible role. If the
  -- specialist package is unaffordable, dispatch an ordinary team if possible.
  gear_cash,gear_supply=K.price(A.wave_roster(roles,count,o.phase,2))
  cash=1+math.floor(count/3)
  supply=math.ceil(count/2)+(attack and math.floor(o.route.cost/8) or 0)
  if requested then cash=cash+2;supply=supply+3 end
  local funds=f.cash-(trip and trip.cash or 0)
  local stock=f.supply-(trip and trip.supply or 0)
  if funds<cash or stock<supply then return 0 end
  if funds<cash+gear_cash or stock<supply+gear_supply then
   roles={"standard"};gear_cash=0;gear_supply=0
  end
  cash=cash+gear_cash;supply=supply+gear_supply
  f.cash=f.cash-cash;f.supply=f.supply-supply
  ledger.cash=ledger.cash+cash;ledger.supply=ledger.supply+supply
 end
 if last and last.state=="arrived" then release(last,s.hour,"superseded") end
 local seq=o.waves[side]+1
 local wave={id=o.id..":"..side..":"..seq,side=side,seq=seq,units=count,roles=roles,arrival=arrival,
  faction=fid,phase=o.phase,cash=cash,supply=supply,gear_cash=gear_cash,gear_supply=gear_supply,source=source,hour=s.hour,state="arrived",
  requested=requested==true,intensity=h,layout=source=="treasury" and 2 or nil,shortage=shortage}
 ledger.history[#ledger.history+1]=wave
 ledger.next_at[side]=s.hour+(h<.56 and 12 or 6)
 o.waves[side]=seq;o.waves[side.."_units"]=o.waves[side.."_units"]+count
 o.last[side]=wave
 local specialists=0
 for _,u in ipairs(A.wave_roster(roles,count,o.phase,wave.layout)) do if u.role~="standard" then specialists=specialists+1 end end
 return count*l.quality*(1+.16*specialists)
end
function W.validate(s,o)
 local l=o.reinforcements
 local cash,supply=0,0
 local seq={attack=0,defense=0}
 for _,w in ipairs(l.history) do
  assert(seq[w.side] and integer(w.seq,seq[w.side]+1,o.waves[w.side]) and
   w.id==o.id..":"..w.side..":"..w.seq and w.faction==(w.side=="attack" and o.attacker or o.defender)
   and integer(w.units,1,64) and integer(w.phase,1,o.phase) and integer(w.hour,o.started,s.hour),"wave identity")
  assert(integer(w.cash,0,100) and integer(w.supply,0,100) and
   (w.state=="released" and integer(w.released,w.hour,s.hour) or w.state=="arrived" or w.state=="projected"),"wave state")
  if w.gear_cash and w.source=="treasury" then
   local team=A.wave_roster(w.roles,w.units,w.phase,w.layout)
   local cost,stock=K.price(team)
   assert(w.gear_cash==cost and w.gear_supply==stock and w.cash>cost and w.supply>stock,"wave equipment cost")
   for _,u in ipairs(team) do assert(K.profile(w.faction,u.role),"ineligible wave role") end
  end
  if w.state=="projected" then
   local lease=s.field.leases["operation:"..o.id..":"..w.side]
   assert(lease and lease.wave_id==w.id,"orphan wave projection")
  end
  seq[w.side]=w.seq;cash=cash+w.cash;supply=supply+w.supply
 end
 assert(cash==l.cash and supply==l.supply,"wave expense mismatch")
 for side,n in pairs(seq) do
  assert(integer(l.next_at[side],0,1e9) and integer(o.waves[side],n,1e9),"wave schedule")
  if n>0 then assert(n==o.waves[side] and o.last[side].seq==n and o.last[side].id==o.id..":"..side..":"..n,"wave index") end
 end
end
return W
