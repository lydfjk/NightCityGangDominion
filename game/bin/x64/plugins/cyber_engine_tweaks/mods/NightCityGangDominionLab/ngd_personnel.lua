-- Stable identities are issued only to committed troops on arrival.
-- Paid waves use wave-local slots and cannot draw from a garrison or reserve.
local A=require("ngd_tactics")
local P={}
local sides={"attack","defense"}
local function faction(o,side) return side=="attack" and o.attacker or o.defender end
local function integer(n,lo,hi) return type(n)=="number" and n%1==0 and n>=lo and n<=hi end
function P.init(s)
 s.personnel={}
 for id in pairs(s.factions) do s.personnel[id]={serial=0,standby={},lost={}} end
end
-- A watch commander belongs to one node, one deployment or the standby pool.
function P.take(s,fid)
 local pool=s.personnel[fid]
 if #pool.standby>0 then return table.remove(pool.standby) end
 pool.serial=pool.serial+1
 return {id=fid.."_p"..pool.serial,tours=0}
end
function P.release(s,fid,person)
 if person then
  local pool=s.personnel[fid]
  pool.standby[#pool.standby+1]={id=person.id,tours=person.tours}
 end
end
function P.arrive(s,M,o)
 if o.people or o.kind=="skirmish" and not o.parcel then return end
 o.people={attack={},defense={},deployment=0}
 o.casualties={}
 for _,side in ipairs(sides) do
  local n=o[side.."_alloc"]
  -- Legacy checkpoints are decoded before the full campaign validation.
  assert(integer(n,0,4096),"invalid migration allocation")
  if n>0 then
   local fid=faction(o,side)
   assert(n<=s.factions[fid].units,"unfunded deployment")
   local roles=M.roles(s,fid,o.node,o.phase)
   local team=A.roster(roles,math.min(n,A.MAX_UNITS),o.phase)
   for i=1,n do
    local person
    if side=="defense" and i==1 and o.watch then
     person=o.watch;o.watch=nil
    else person=P.take(s,fid) end
    local garrison=side=="defense" and i<=(o.defense_reserved or 0)
    local role=team[i] and team[i].role or "standard"
    if role=="standard" and person.tours>=2 then role="veteran" end
    o.people[side][i]={id=person.id,tours=person.tours,role=role,origin=garrison and "garrison" or "reserve"}
   end
  end
 end
end
function P.close(s,o,status)
 if not o.people then return end
 for _,side in ipairs(sides) do
  for _,person in ipairs(o.people[side]) do
   if not person.dead then
    local survivor={id=person.id,tours=person.tours+(status=="cancelled" and 0 or 1)}
    if person.origin=="garrison" and not o.watch then o.watch=survivor
    else P.release(s,faction(o,side),survivor) end
   end
  end
 end
end
-- Nonlethal casualties stay on the payroll but sit out this operation.
function P.deployable(u)
 return not u.dead and not u.down
end
function P.find(o,side,id)
 for _,u in ipairs(o.people[side]) do if u.id==id then return u end end
end
local function loss(s,o,side,u,cause,wave,tick)
 local fid=faction(o,side)
 local id=wave and (wave..":"..u.id) or u.id
 if o.casualties[id] then return nil,"duplicate loss" end
 local entry={id=id,side=side,faction=fid,role=u.role,phase=o.phase,hour=s.hour,
  cause=cause,origin=wave and "temporary" or u.origin,wave=wave,tick=tick}
 if not wave then
  if not P.deployable(u) or o[side.."_alloc"]<1 then return nil,"not deployed" end
  u.dead=true
  o[side.."_alloc"]=o[side.."_alloc"]-1
  if u.origin=="garrison" then o.defense_reserved=o.defense_reserved-1 end
  s.factions[fid].units=s.factions[fid].units-1
  s.personnel[fid].lost[id]=o.id
 end
 o.casualties[id]=entry
 return entry
end
function P.physical_loss(s,o,side,u,tick)
 if not s.district or not integer(tick,1,1e9) or u.dead or u.down then return end
 local e=loss(s,o,side,u,"client",nil,tick)
 if e then o.people[side.."_observed"]=s.hour end
 return e
end
function P.attrition(s,o,side,previous)
 -- A field loss replaces a strategic roll. Projecting a single actor
 -- cannot grant immunity to the rest of the unobserved force.
 if o.people[side.."_observed"]==previous then return end
 local l=s.field.leases["detachment:"..o.id..":"..side]
 local projected={}
 if l then for _,u in ipairs(l.tactical.roster) do projected[u.id]=true end end
 for _,u in ipairs(o.people[side]) do
  if P.deployable(u) and not projected[u.id] then return loss(s,o,side,u,"simulation") end
 end
end
function P.observe(s,o,l,e)
 if type(e)~="table" or e.synthetic~=true or e.verified~=true or e.confirmed_dead~=true
  or e.operation~=o.id or e.hour~=s.hour or e.node~=o.node or e.phase~=o.phase
  or e.faction~=l.faction or e.side~=l.side or not l.deployment or e.deployment~=l.deployment
  or not integer(e.tick,l.loss_tick or 1,1e9) or e.tick<l.tactical.last_tick then
  return nil,"unverified or stale casualty"
 end
 local slot
 for _,r in ipairs(l.tactical.roster) do if r.id==e.unit then slot=r;break end end
 if not slot then return nil,"unknown fighter" end
 local u=l.wave_id and slot or P.find(o,l.side,slot.id)
 if not u then return nil,"unknown deployment" end
 local entry,err=loss(s,o,l.side,u,"observation",l.wave_id,e.tick)
 if not entry then return nil,err end
 l.loss_tick=e.tick
 if not l.wave_id then o.people[l.side.."_observed"]=s.hour end
 return entry
end
function P.fallen(o,l,id)
 return o.casualties[l.wave_id and (l.wave_id..":"..id) or id]~=nil
end
function P.validate_lease(o,l)
 assert(l.side=="attack" or l.side=="defense","missing side")
 assert(l.faction==faction(o,l.side) and o.people and o.phase==l.phase and o.kind=="territorial","deployment owner")
 assert(l.loss_tick==nil or integer(l.loss_tick,1,1e9),"casualty cursor")
 if l.wave_id then
  assert(l.deployment==l.wave_id and l.side==l.id:match(":([^:]+)$"),"wave binding")
 else
  assert(l.kind=="detachment" and l.id=="detachment:"..o.id..":"..l.side and
   integer(l.deployment,1,o.people.deployment),"detachment binding")
  for _,r in ipairs(l.tactical.roster) do
   local u=P.find(o,l.side,r.id)
   assert(u and u.role==r.role,"unbound permanent fighter")
  end
 end
end
function P.validate(s)
 local used,live={},{}
 local function identity(fid,id)
  local pool=s.personnel[fid]
  local number=tonumber(id:match("^"..fid.."_p([1-9]%d*)$"))
  assert(integer(number,1,pool.serial) and not used[id],"invalid or duplicate fighter")
  used[id]=true;live[fid]=live[fid]+1
 end
 for fid in pairs(s.factions) do
  local pool=s.personnel[fid]
  live[fid]=0
  assert(integer(pool.serial,0,1e9),"invalid serial")
  for _,u in ipairs(pool.standby) do identity(fid,u.id);assert(integer(u.tours,0,1e9),"invalid tours") end
  for id,opid in pairs(pool.lost) do
   local o=s.active[opid] or s.completed[opid]
   local e=o and o.casualties and o.casualties[id]
   if s.district and opid:match("^MG%d+$") then
    e=s.district.receipts[id]
    assert(e and e.patrol==opid and integer(e.serial,1,s.district.serial) and integer(e.hour,0,s.hour),"orphan patrol loss")
   end
   local sh=s.logistics.in_transit[opid] or s.logistics.receipts[opid]
   if sh and sh.road then
    e=sh.road.casualties[id]
    assert(e and e.origin=="mobile" and e.side=="defense" and sh.faction==fid,"orphan convoy loss")
   end
   assert(e and e.id==id and e.faction==fid and not e.wave,"orphan permanent loss")
   identity(fid,id);live[fid]=live[fid]-1
  end
 end
 if s.district then
  for id,e in pairs(s.district.receipts) do
   assert(e.id==id and s.personnel[e.faction].lost[id]==e.patrol,"patrol receipt mismatch")
  end
 end
 for _,g in pairs(s.mobile.groups) do
  if g.detail then
   assert(s.district and g.task=="patrol" and g.target==s.district.node and #g.detail==2
    and integer(g.deployment,1,s.district.serial),"patrol identity")
   local survivors=0
   for _,person in ipairs(g.detail) do
    if person.dead then
     assert(s.personnel[g.faction].lost[person.id]==g.id,"patrol death")
    else
     identity(g.faction,person.id);survivors=survivors+1
    end
   end
   assert(survivors==g.units,"patrol personnel mismatch")
  end
 end
 for _,n in pairs(s.nodes) do
  if n.watch then
   assert(n.garrison>0 and integer(n.watch.tours,0,1e9),"orphan watch")
   identity(n.owner,n.watch.id)
  end
 end
 for _,o in pairs(s.active) do
  if o.watch then
   assert(not o.people and o.defense_reserved>0 and integer(o.watch.tours,0,1e9),"orphan mobilized watch")
   identity(o.defender,o.watch.id)
  end
  if (o.kind~="skirmish" or o.parcel) and o.elapsed>0 then
   assert(integer(o.people.deployment,0,1e9),"deployment serial")
   for _,side in ipairs(sides) do
    local fid=faction(o,side)
    local observed=o.people[side.."_observed"]
    assert(observed==nil or integer(observed,o.arrives,s.hour) and observed%6==0,"invalid observation time")
    local n,g=0,0
    for _,u in ipairs(o.people[side]) do
     assert(integer(u.tours,0,1e9) and A.valid_role(u.role) and
      (u.origin=="reserve" or side=="defense" and u.origin=="garrison"),"invalid fighter")
     if u.dead then
      assert(u.dead==true and s.personnel[fid].lost[u.id]==o.id and o.casualties[u.id].origin==u.origin,"unrecorded loss")
     else
      identity(fid,u.id);n=n+1
      if u.origin=="garrison" then g=g+1 end
     end
    end
    assert(n==o[side.."_alloc"] and (side=="attack" or g==(o.defense_reserved or 0)),"personnel mismatch")
   end
   for id,e in pairs(o.casualties) do
    assert((e.side=="attack" or e.side=="defense") and id==e.id and e.faction==faction(o,e.side) and
     integer(e.hour,o.arrives,s.hour) and integer(e.phase,1,o.phase) and A.valid_role(e.role),"casualty record")
    if e.wave then
     local linked=false
     for _,w in ipairs(o.reinforcements.history) do
      if w.id==e.wave and w.side==e.side and w.phase==e.phase then
       local slot=tonumber(id:match(":u(%d%d)$"))
       linked=integer(slot,1,w.units) and id==e.wave..string.format(":u%02d",slot)
       break
      end
     end
     assert(e.origin=="temporary" and linked,"invalid temporary loss")
    else
     local u=P.find(o,e.side,id)
     assert(u and u.dead and u.role==e.role,"invalid permanent loss")
    end
   end
  else assert(not o.people and not o.casualties,"premature deployment") end
 end
 if s.front and s.front.kind=="convoy" then
  for id,p in pairs(s.front.road.detail) do
   assert(integer(p.tours,0,1e9),"escort tours")
   identity(s.front.defense.faction,id)
  end
 end
 for fid,n in pairs(live) do assert(n<=s.factions[fid].units,"unfunded personnel") end
end
return P
