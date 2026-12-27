-- Scheduled loads, local depot outages and funded replacement operations.
-- All mutations stay on the campaign clock, independent of the CET pilot.
local R=require("ngd_registry")
local W=require("ngd_corporate")
local Fleet=require("ngd_fleet")
local L=require("ngd_logistics")
local V=require("ngd_freight")
local C=require("ngd_career")
local T=require("ngd_territory")
local S={}
local function keys(t)
 local r={};for id in pairs(t) do r[#r+1]=id end;table.sort(r);return r
end
local function log(s,p,event)
 local h=s.supply_ops.history
 h[#h+1]={hour=s.hour,event=event,id=p.id,owner=p.owner,node=p.node,shipment=p.shipment,
  amount=p.received or p.lost or p.amount,escort=p.escort,losses=p.losses}
 if #h>64 then table.remove(h,1) end
end
local function valid(s,p)
 if p.site then
  local a=s.corporate and s.corporate.sites[p.node]
  return a and a.operator==p.owner and (a.revision or 0)==p.revision
 end
 local f=s.factions[p.owner];local n=s.nodes[p.node]
 if p.regular then
  local dst=s.nodes[p.target]
  return f and f.state=="active" and f.headquarters==p.node and not s.networks[p.owner]
   and n and n.owner==p.owner and n.state=="stable" and not n.protected
   and dst and dst.owner==p.owner and dst.state=="stable" and not dst.protected
 end
 return f and f.state=="active" and not s.networks[p.owner] and f.headquarters==p.target and n and n.owner==p.owner
  and n.state=="stable" and not n.protected and not s.nodes[p.target].protected and s.nodes[p.target].owner==p.owner
  and s.nodes[p.target].state=="stable"
end
local function put(s,key,owner,node,target,site,slot)
 local q=s.supply_ops
 if q.plans[key] or q.responses[key] then return end
 q.serial=q.serial+1
 q.plans[key]={id="load"..q.serial,key=key,owner=owner,node=node,target=target,site=site,
  revision=site and (s.corporate.sites[node].revision or 0) or nil,
  depart=s.hour+12+6*((slot+q.round-2)%3),amount=8,created=s.hour,losses={}}
end
local function plan(s)
 local q=s.supply_ops;q.round=q.round+1
 local nodes=keys(s.nodes)
 for i,id in ipairs(R.ids) do
  local f=s.factions[id];local dst=f.headquarters;local depot
  if f.state=="active" and not s.networks[id] and dst and not s.nodes[dst].protected
   and s.nodes[dst].stock<T.capacity(s.nodes[dst])-3 then
   for _,key in ipairs(nodes) do
    local n=s.nodes[key]
    if key~=dst and n.owner==id and n.state=="stable" and n.stock>=8 and not n.protected
     and not R.nodes[key].bastion and not L.offline(s,key) and not s.node_ops[key]
     and (not depot or n.stock>s.nodes[depot].stock) then depot=key end
   end
   if depot then put(s,id,id,depot,dst,nil,i) end
  end
 end
 -- One posted departure per operator in a rotation. No separate corporate economy.
 if s.corporate then
  local used={}
  for i=1,#W.registry.order do
   local key=W.registry.order[(i+q.round-2)%#W.registry.order+1];local a=s.corporate.sites[key]
   if not used[a.operator] and a.guards>0 and a.offline==0 and not s.logistics.freight[key]
    and (a.contract==0 or a.contract>s.hour+48) then
    put(s,key,a.operator,key,a.operator,true,i);used[a.operator]=true
   end
  end
 end
 q.next=s.hour+48
end
function S.init(s,enabled)
 s.supply_ops={enabled=enabled==true,plans={},responses={},damage={},history={},serial=0,round=0,
  raided=0,scouted=0,looted=0,destroyed=0,restored=0}
 if enabled then plan(s) end
end
function S.enable(s,confirm)
 local q=s.supply_ops
 if confirm~=true or q.enabled or s.front then return nil,"supply campaign unavailable" end
 q.enabled=true;plan(s);return true
end
function S.find(s,id)
 for _,p in pairs(s.supply_ops.plans) do if p.id==id then return p end end
end
function S.available(s,p)
 if not p or p.depart<=s.hour or not valid(s,p) then return false end
 if p.site then
  local a=s.corporate.sites[p.node]
  return a.offline==0 and a.guards>0 and not s.logistics.freight[p.node] and (a.contract==0 or a.contract>p.depart+24)
 end
 return not s.node_ops[p.node] and not L.offline(s,p.node) and s.nodes[p.node].stock>=p.amount
end
function S.can_raid(s,M,p,engaged)
 if not S.available(s,p) or p.attempted and not engaged then return false end
 if p.site then return true end
 local id=s.player.member
 if not id then return true end
 if id==p.owner or s.player.suspended or M.protection(s,id,p.owner) then return false end
 local rel=M.relation(s,id,p.owner)
 return rel.status=="war" or rel.status=="peace" and rel.tension>=26
end
-- Unobserved orders expose a place to watch, never the time, cargo, or destination.
function S.board(s,M)
 local q=s.supply_ops;local rows={}
 for _,key in ipairs(keys(q.plans)) do
  local p=q.plans[key]
  if S.available(s,p) then
   local row={id=p.id,node=p.node,owner=p.owner,site=p.site,watch=not p.watched and not p.attempted,raid=S.can_raid(s,M,p)}
   if p.intel then row.depart=p.depart;row.amount=p.amount;row.target=p.target end
   rows[#rows+1]=row
  end
 end
 return rows
end
local function schedule(s,p,damage)
 local q=s.supply_ops
 local planned=q.plans[p.key]
 if planned then q.plans[p.key]=nil;log(s,planned,"cancelled") end
 local prev=q.responses[p.key]
 if prev and not prev.finished then return end
 q.serial=q.serial+1
 local r={id="restore"..q.serial,key=p.key,owner=p.owner,node=p.node,site=p.site,target=p.target,
  revision=p.revision,cause=p.id,regular=p.regular,damage=damage or nil,stage="mobilize",due=s.hour+6,deadline=s.hour+60,attempts=0}
 q.responses[p.key]=r;log(s,r,"mobilize")
end
-- Field outcome is committed only on extraction. A compromised manifest
-- does not by itself add cargo to V's locker.
function S.raid(s,p,kind)
 local q=s.supply_ops
 local b=s.front
 assert(b and b.kind=="depot" and b.source==p.id and b.storage.extracting and b.storage.goal=="exit"
  and b.v.hp>0 and b.v.lane=="center" and b.storage.choice==kind and q.plans[p.key]==p and p.attempted and S.available(s,p) and (kind=="loot" or kind=="wreck"),"unbound raid")
 local lost=kind=="loot" and 4 or 8
 local outage=kind=="loot" and 24 or 36
 if p.site then
  local a=s.corporate.sites[p.node];local f=s.corporate.companies[p.owner]
  lost=math.min(lost,f.supply);f.supply=f.supply-lost
  a.offline=s.hour+math.min(24,outage);a.revision=(a.revision or 0)+1;p.revision=a.revision
 else
  local n=s.nodes[p.node];n.stock=n.stock-lost
  q.damage[p.node]={owner=p.owner,until_hour=s.hour+outage}
  Fleet.disrupt(s,p.owner,p.target,lost)
 end
 if kind=="loot" then
  local l=s.logistics;l.cache=l.cache+lost;l.claimed=l.claimed+lost;q.looted=q.looted+lost
 else q.destroyed=q.destroyed+lost end
 p.lost=lost;q.raided=q.raided+1;log(s,p,kind)
 q.plans[p.key]=nil;schedule(s,p,true)
 return lost
end
-- A terminal raid can also interrupt the current operator.
function S.sabotage(s,b)
 if not s.supply_ops.enabled or b~=s.front or b.kind~="corporate" then return end
 local a=s.corporate.sites[b.node]
 if a and a.operator==b.company and a.offline>s.hour then
  schedule(s,{key=b.node,node=b.node,id=b.source,site=true,owner=b.company,target=b.company,revision=a.revision},true)
 end
end
function S.loss(s,sh)
 local q=s.supply_ops
 local rec=(sh.site and s.logistics.company_receipts or s.logistics.receipts)[sh.id]
 if not q.enabled or sh.recovery or not rec or rec.hour~=s.hour or rec.faction~=sh.faction
  or not rec.stranded and (rec.seized or rec.diverted or 0)==0 then return end
 if sh.site then
  local a=s.corporate.sites[sh.site]
  if a.operator==sh.faction then
   schedule(s,{id=sh.id,key=sh.site,node=sh.site,owner=sh.faction,target=sh.faction,site=true,revision=sh.revision})
  end
 elseif sh.relief and s.factions[sh.faction].headquarters==sh.target then
  schedule(s,{id=sh.id,key=sh.faction,node=sh.route.source,owner=sh.faction,target=sh.target})
 elseif not sh.relief and sh.route.source~=sh.target and sh.route.source==s.factions[sh.faction].headquarters
  and s.nodes[sh.target].stock<26 then
  schedule(s,{id=sh.id,key=sh.faction,node=sh.route.source,owner=sh.faction,target=sh.target,regular=true})
 end
end
local function depart(s,M,p)
 local q=s.supply_ops
 local id
 if p.depart==s.hour and valid(s,p) and not s.node_ops[p.node] then
  if p.site then id=V.company(s,p.node,true)
  elseif s.nodes[p.target].stock<T.capacity(s.nodes[p.target]) then id=L.dispatch(s,p.owner,p.target,p.amount,true,p.node) end
 end
 if id then
  local sh=V.find(s,id);sh.order=p.id;sh.tagged=p.intel and true or nil;p.shipment=id
  log(s,p,"departed")
 else log(s,p,"cancelled") end
 q.plans[p.key]=nil
end
local function finish(s,r,result)
 r.stage=result;r.finished=s.hour
 if result=="restored" then s.supply_ops.restored=s.supply_ops.restored+1 end
 log(s,r,result)
end
function S.authorize(s,id,confirm)
 if confirm~=true or s.front then return nil,"confirmation required" end
 for _,r in pairs(s.supply_ops.responses) do
  if r.id==id and not r.finished and not r.approved and not r.site and C.authority(s,4,r.owner) then
   r.approved=true;return true
  end
 end
 return nil,"not your operation"
end
local function response(s,M,r)
 if r.finished then return end
 if not valid(s,r) then return finish(s,r,"cancelled") end
 if r.shipment then
  local rec=(r.site and s.logistics.company_receipts or s.logistics.receipts)[r.shipment]
  if not rec then return end
  r.received=rec.received
  local ok=not rec.cancelled and not rec.stranded and (rec.seized or rec.diverted or 0)==0 and
   (r.site and rec.amount==8 or not r.site and (r.regular or not s.fleet[r.owner].shortage))
  if ok and rec.received==0 then return finish(s,r,"saturated") end
  return finish(s,r,ok and "restored" or "disrupted")
 end
 if s.hour>=r.deadline then return finish(s,r,"expired") end
 if s.hour<r.due then return end
 if r.regular and s.nodes[r.target].stock>=26 then return finish(s,r,"superseded") end
 if not r.site and not r.regular and not s.fleet[r.owner].shortage and not L.offline(s,r.node) then
  return finish(s,r,"superseded")
 end
 if not r.site and C.authority(s,4,r.owner) then
  if not r.approved then return end
 elseif not s.ai then return end
 r.due=s.hour+6
 local f=r.site and s.corporate.companies[r.owner] or s.factions[r.owner]
 if r.stage=="mobilize" then
  if f.supply<6 or not r.site and (f.cash<8 or s.node_ops[r.node]) then return end
  f.supply=f.supply-3
  if not r.site then f.cash=f.cash-5 end
  r.paid=true;r.stage="repair";log(s,r,"repair");return
 end
 if r.stage=="repair" then
  if r.damage then
   if r.site then s.corporate.sites[r.node].offline=0
   elseif not s.node_ops[r.node] then s.supply_ops.damage[r.node]=nil
   else return end
  end
  r.stage="waiting";log(s,r,"reopened")
 end
 if r.stage=="waiting" then
  r.attempts=r.attempts+1
  local id
  if r.site then id=V.company(s,r.node,true)
  elseif r.regular then
   if f.supply>=16 and not s.node_ops[r.node] and not s.node_ops[r.target] then
    id=L.dispatch(s,r.owner,r.target,math.min(10,T.capacity(s.nodes[r.target])-s.nodes[r.target].stock))
   end
  else
   local d=s.fleet[r.owner].shortage
   if not d then return finish(s,r,"superseded") end
   if f.supply>=16 then id=L.dispatch(s,r.owner,r.target,math.max(10,d.missing+2),true) end
  end
  if id then
   local sh=V.find(s,id);sh.recovery=r.id;r.shipment=id;r.stage="in_transit"
   if not r.site then r.escort=V.protect(s,M,sh) end
   log(s,r,"replacement")
  end
 end
end
function S.tick(s,M)
 local q=s.supply_ops
 if not q.enabled then return end
 for node,d in pairs(q.damage) do
  if d.until_hour<=s.hour or s.nodes[node].owner~=d.owner then q.damage[node]=nil end
 end
 for _,key in ipairs(keys(q.responses)) do
  local r=q.responses[key]
  if r.finished and s.hour>=r.finished+24 then q.responses[key]=nil else response(s,M,r) end
 end
 for _,key in ipairs(keys(q.plans)) do
  local p=q.plans[key]
  if not valid(s,p) or q.responses[key] then q.plans[key]=nil;log(s,p,"cancelled")
  elseif s.hour>=p.depart then depart(s,M,p) end
 end
 if s.hour>=q.next then plan(s) end
end
local function count(x)
 return type(x)=="number" and x>=0 and x%1==0
end
local function flag(x)return x==nil or x==true end
local function binding(s,key,p)
 if p.site then
  return p.site==true and s.corporate and s.corporate.sites[key] and p.node==key and p.target==p.owner
   and s.corporate.companies[p.owner] and count(p.revision)
 end
 return not p.revision and key==p.owner and s.factions[key] and s.nodes[p.node] and s.nodes[p.target] and p.node~=p.target
end
local terminal={restored=true,disrupted=true,cancelled=true,superseded=true,expired=true,saturated=true}
function S.validate(s)
 local q=s.supply_ops;local seen={}
 assert(type(q.enabled)=="boolean" and #q.history<=64 and count(q.serial) and count(q.round)
  and count(q.raided) and count(q.scouted) and count(q.looted) and count(q.destroyed) and count(q.restored)
  and q.looted<=s.logistics.claimed and q.looted+q.destroyed<=8*q.raided,"supply operations")
 if q.enabled then assert(q.next>s.hour and q.next<=s.hour+48 and q.next%6==0,"calendar")
 else assert(not q.next and not next(q.plans) and not next(q.responses) and not next(q.damage),"inactive calendar") end
 for key,p in pairs(q.plans) do
  assert(key==p.key and binding(s,key,p) and not seen[p.id] and p.id:match("^load%d+$")
   and count(p.created) and p.created<=s.hour and p.depart>s.hour and p.depart%6==0
   and p.depart>=p.created+12 and p.depart<=p.created+24 and p.amount==8
   and flag(p.watched) and flag(p.intel) and flag(p.attempted) and (not p.intel or p.watched)
   and not p.shipment and not p.lost and not p.regular and type(p.losses)=="table"
   and (not p.attempted or count(p.paid_cash) and count(p.paid_supply) and p.paid_supply>0),"dispatch order")
  seen[p.id]=true
  for id,e in pairs(p.losses) do
   assert(p.attempted and e.id==id and id:match("^sentry[1-4]$") and e.origin=="temporary"
    and count(e.tick) and e.tick>=1 and e.tick<=18 and require("ngd_archetypes").valid(e.role),"depot casualty")
  end
 end
 for node,d in pairs(q.damage) do
  assert(s.nodes[node] and s.factions[d.owner] and d.until_hour>s.hour and d.until_hour<=s.hour+36
   and d.until_hour%6==0,"depot outage")
 end
 for key,r in pairs(q.responses) do
  assert(key==r.key and binding(s,key,r) and not seen[r.id] and r.id:match("^restore%d+$")
   and flag(r.approved) and flag(r.paid) and flag(r.damage) and flag(r.regular)
   and (not r.regular or not r.damage and not r.site) and count(r.attempts)
   and count(r.deadline) and r.deadline<=s.hour+60 and count(r.due) and r.due%6==0 and r.due<=r.deadline
   and (r.stage=="mobilize" and not r.paid or r.paid and (r.stage=="repair" or r.stage=="waiting" or r.stage=="in_transit")
    or terminal[r.stage]) and (not not terminal[r.stage])==(r.finished~=nil)
   and (not r.finished or count(r.finished) and r.finished<=s.hour)
   and (not r.shipment or r.paid and (r.finished or r.stage=="in_transit")),"recovery plan")
  seen[r.id]=true
  if r.stage=="in_transit" then
   local sh=V.find(s,r.shipment)
   assert(sh and sh.recovery==r.id and sh.faction==r.owner and sh.target==r.target and (not r.site or sh.site==key),"recovery load")
  elseif r.stage=="restored" or r.stage=="saturated" or r.stage=="disrupted" then
   local rec=(r.site and s.logistics.company_receipts or s.logistics.receipts)[r.shipment]
   assert(rec and rec.recovery==r.id and rec.received==r.received and (r.stage~="restored" or rec.received>0),"recovery receipt")
  end
 end
end
return S
