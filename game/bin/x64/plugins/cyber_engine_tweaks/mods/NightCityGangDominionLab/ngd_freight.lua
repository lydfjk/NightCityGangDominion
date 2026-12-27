-- The road board projects paid shipments. A sortie never creates supply.
local L=require("ngd_logistics")
local R=require("ngd_registry")
local W=require("ngd_corporate")
local Fleet=require("ngd_fleet")
local Routes=require("ngd_routes")
local C=require("ngd_career")
local V={}
local function keys(t)
 local k={};for id in pairs(t) do k[#k+1]=id end;table.sort(k);return k
end
local function count(n,max)return type(n)=="number" and n>=0 and n%1==0 and n<=max end
function V.init(s)
 local q=s.logistics
 q.intercepted=0;q.cache=0;q.claimed=0;q.unloaded=0;q.freight={};q.company_serial=0;q.company_receipts={}
end
function V.find(s,id)
 local q=s.logistics
 if q.in_transit[id] then return q.in_transit[id] end
 for _,sh in pairs(q.freight) do if sh.id==id then return sh end end
end
function V.contract(s,sh)
 local m=s.missions.board[s.missions.active]
 if m and m.kind=="escort" and m.shipment==sh.id and m.state=="accepted" then return m end
end
local function eligible(s,sh,arriving)
 if not sh or sh.eta<=s.hour and not arriving then return false end
 if sh.site then
  local a=s.corporate and s.corporate.sites[sh.site]
  return a and a.operator==sh.faction and a.offline==0 and (a.revision or 0)==sh.revision
 end
 local n=s.nodes[sh.target]
 local origin=s.nodes[sh.route.source]
 return n and origin and origin~=n and not n.protected and not origin.protected
  and (sh.relief or not R.nodes[sh.target].bastion) and (sh.relief or not s.node_ops[sh.target]) and not s.node_ops[sh.route.source]
  and n.state=="stable" and n.owner==sh.faction and origin.state=="stable" and origin.owner==sh.faction
end
function V.can_route(s,sh)
 if s.front or not eligible(s,sh) or sh.detour or sh.road then return false end
 local m=V.contract(s,sh)
 return sh.site~=nil or C.authority(s,4,sh.faction) or m and not m.observed
end
function V.preview(s,id)
 local sh=V.find(s,id)
 if V.can_route(s,sh) then return Routes.preview(s,sh) end
end
function V.reroute(s,sh)
 if V.find(s,sh.id)~=sh or not V.can_route(s,sh) then return nil,"route unavailable" end
 return Routes.change(s,sh)
end
local function danger(sh)
 local risk=math.min(3,1+(sh.site and 1 or sh.route.foreign)+(sh.amount>=16 and 1 or 0))
 return math.max(0,risk-(sh.detour and 1 or 0))
end
function V.guard(s,sh)
 local g=s.mobile.groups[sh.escort]
 if g and g.shipment==sh.id and not g.aborted and g.state=="outbound" and g.eta==sh.eta
  and g.faction==sh.faction and g.target==sh.target and g.task=="escort" then return g end
end
function V.describe(s,sh)
 if not eligible(s,sh) then return end
 local g=V.guard(s,sh)
 local from,node
 if sh.site then from=sh.site;node=(sh.detour and "outer_" or "road_")..sh.site
 else
  from,node=L.leg(sh,s.hour)
  -- The last interception point is on the approach, never inside the fort.
  if sh.relief and node==sh.target then node=from end
  if not node or R.nodes[node].bastion or s.nodes[node].protected or s.node_ops[node] then return end
 end
 local risk=danger(sh)
 return {id=sh.id,site=sh.site,faction=sh.faction,from=from,node=node,
  target=sh.target,amount=sh.amount,eta=sh.eta,guard=g and g.units or 0,risk=risk,detour=sh.detour,relief=sh.relief,
  tagged=sh.tagged,recovery=sh.recovery,
  blocked=not sh.site and Routes.closed(s,sh) or false,
  elite=sh.faction=="BG" or sh.faction=="6S" or sh.faction=="AR" or sh.faction=="MT" or risk==3,
  result=sh.road and sh.road.result,engaged=sh.road~=nil}
end
function V.list(s)
 local rows={}
 for _,t in ipairs({s.logistics.in_transit,s.logistics.freight}) do
  for _,key in ipairs(keys(t)) do
   local row=V.describe(s,t[key]);if row then rows[#rows+1]=row end
  end
 end
 return rows
end
local function bind(s,sh,group)
 local g=s.mobile.groups[group]
 sh.escort=group;g.shipment=sh.id;g.origin=sh.route.source;g.eta=sh.eta;g.travel=sh.eta-s.hour
 return group
end
function V.protect(s,M,sh)
 if sh.escort or sh.site or sh.road or not eligible(s,sh) or C.authority(s,4,sh.faction) then return end
 local patrol=M.mobile.redirect(s,sh.faction,sh.target,sh.eta)
 if patrol then return bind(s,sh,patrol) end
 local size=math.min(3,M.free(s,sh.faction),math.floor(s.factions[sh.faction].units*.2))
 if size<2 then return end
 local group=M.mobile.dispatch(s,M,sh.faction,sh.target,"escort",size)
 if group then return bind(s,sh,group) end
end
function V.assign(s,M,id,units,confirm)
 local sh=s.logistics.in_transit[id]
 if s.front or not eligible(s,sh) or sh.faction~=s.player.member or sh.escort or sh.road then return nil,"unavailable shipment" end
 local group,err=M.player_mobile(s,sh.target,"escort",units,confirm)
 if not group then return nil,err end
 return bind(s,sh,group)
end
-- A separate locker can hold stolen crates for a freelancer. No overflow or sale for free.
function V.unload(s,amount,confirm)
 local f=s.factions[s.player.member];local q=s.logistics
 if confirm~=true or s.front or not f or s.player.suspended or f.state~="active" or not count(amount,q.cache) or amount==0
  or amount+f.supply>600 then return nil,"cannot unload" end
 f.supply=f.supply+amount;q.cache=q.cache-amount;q.unloaded=q.unloaded+amount;return true
end
local function claim(q,n)
 q.cache=q.cache+n;q.claimed=q.claimed+n
end
local function hostile(s,a,d)
 local r=s.relations[R.key(a,d)]
 return r and (r.status=="war" or r.status=="peace" and r.tension>=26)
end
function V.enemy(s,M,sh)
 if sh.site then return W.registry.companies[sh.faction].rival end
 local best,power
 for _,id in ipairs(R.ids) do
  local f=s.factions[id]
  if id~=sh.faction and f.state=="active" and M.free(s,id)>=3 and f.supply<600
   and hostile(s,id,sh.faction) and not M.protection(s,id,sh.faction) then
   local score=s.relations[R.key(id,sh.faction)].tension
   if not best or score>power then best,power=id,score end
  end
 end
 return best
end
-- Under the existing mobile AI switch, guard high-risk runs before assigning
-- routine patrols. An active player commander retains the dispatch decision.
function V.auto(s,M)
 if not s.ai or not s.mobile.enabled then return end
 for _,row in ipairs(V.list(s)) do
  local sh=s.logistics.in_transit[row.id]
  local fid=row.faction
  if sh and not sh.road and not sh.escort and sh.amount>=8 and not s.networks[fid]
   and not M.career.authority(s,4,fid) and V.enemy(s,M,sh) then
   local group=M.mobile.redirect(s,fid,row.target,sh.eta)
   if not group and row.risk>=2 and s.factions[fid].supply>=30 then
    local size=math.min(4,M.free(s,fid),math.floor(s.factions[fid].units*.2))
    if size>=2 then group=M.mobile.dispatch(s,M,fid,row.target,"escort",size,true) end
   end
   if group then bind(s,sh,group)
   elseif row.risk>=2 and not row.relief and s.nodes[row.target].stock>=4 and not V.contract(s,sh) then
    Routes.avoid(s,sh)
   end
  end
 end
end
function V.allowed(s,M,sh,mode)
 local m=V.contract(s,sh)
 local fid=s.player.member
 if m and (m.observed or mode~="escort") then return false end
 if sh.site then return mode=="escort" or mode=="intercept" end
 if fid and (s.player.suspended or s.factions[fid].state~="active") then return false end
 if mode=="escort" then
  if not fid or fid==sh.faction then return true end
  local enemy=sh.road and sh.road.rival or V.enemy(s,M,sh)
  if enemy==fid or hostile(s,fid,sh.faction) then return false end
  local r=enemy and s.relations[R.key(fid,enemy)]
  return not r or r.status=="peace" or r.status=="war"
 end
 if mode~="intercept" or fid==sh.faction then return false end
 return not fid or hostile(s,fid,sh.faction) and not M.protection(s,fid,sh.faction)
end
-- Settlement happens once at ETA, never during a replayable field turn.
function V.resolve(s,M,sh)
 local q=s.logistics;local road=sh.road
 if q.in_transit[sh.id]~=sh or sh.resolved or s.hour<sh.eta then return nil,"not due" end
 sh.resolved=true
 local g=V.guard(s,sh)
 if not sh.relief and not sh.stranded and (not road or road.result=="closed") and s.ai and sh.amount>=6 and eligible(s,sh,true) then
  local risk=danger(sh)
  local roll=(tonumber(sh.id:match("%d+$"))*7+math.floor(s.hour/6)*3+s.rng)%13
  if roll<risk then
   local rival=V.enemy(s,M,sh)
   if rival then
    local loss=math.max(0,math.min(4,math.floor(sh.amount/3))- (g and g.units or 0))
    local f=s.factions[rival]
    loss=math.min(loss,math.floor(600-f.supply))
    f.supply=f.supply+loss
    road=road or {casualties={}}
    road.result=loss>0 and "raided" or "repelled";road.seized=loss;road.raider=rival
    sh.road=road
   end
  end
 end
 local taken=road and road.seized or 0
 if road and road.result=="intercepted" then claim(q,taken)
 elseif road and road.result=="breached" and road.rival then
  local f=s.factions[road.rival]
  if f and f.state=="active" then
   road.recovered=math.max(0,math.min(taken,math.floor(600-f.supply)))
   f.supply=f.supply+road.recovered
  end
 end
 q.intercepted=q.intercepted+taken
 return taken
end
-- Opt in per post. Four real +2 income ticks fund one consignment.
function V.company(s,site,confirm)
 local w,q=s.corporate,s.logistics
 local a=w and w.sites[site]
 if confirm~=true or s.front or not a or q.freight[site] or a.offline~=0 or a.guards==0
  or a.contract>0 and a.contract<=s.hour+24 then return nil,"post unavailable" end
 if Fleet.status(s,a.operator).freight==0 then return nil,"operator fleet busy" end
 q.company_serial=q.company_serial+1
 local sh={id="corp_ship"..q.company_serial,site=site,faction=a.operator,target=a.operator,
  amount=8,funded=0,eta=s.hour+24,revision=a.revision or 0}
 q.freight[site]=sh
 return sh.id
end
-- Only unfinished freight draws site income. An extra transit interval
-- belongs to the operator, independently of the standalone corporate mod.
function V.income(s)
 local open={}
 for site,sh in pairs(s.logistics.freight) do
  if sh.funded<sh.amount then open[site]=sh end
 end
 return open
end
function V.settle(s,M)
 local q,w=s.logistics,s.corporate
 for _,site in ipairs(keys(q.freight)) do
  local sh=q.freight[site];local a=w.sites[site]
  local cancelled=a.operator~=sh.faction or a.offline~=0 or (a.revision or 0)~=sh.revision
  if cancelled or s.hour>=sh.eta then
   local f=w.companies[sh.faction];local road=sh.road
   local diverted=0
   if not cancelled and road then
    diverted=math.min(sh.funded,road.seized+(road.result=="escorted" and 1 or 0))
    if road.result=="intercepted" or road.result=="escorted" then claim(q,diverted) end
   end
   local received=cancelled and 0 or math.min(sh.funded-diverted,W.registry.companies[sh.faction].budget-f.supply)
   f.supply=f.supply+received
   Fleet.release(s,sh.faction,sh.id,"ground",cancelled or road and road.seized>0)
   q.company_receipts[sh.id]={site=site,faction=sh.faction,hour=s.hour,amount=sh.funded,received=received,detour=sh.detour,
    diverted=diverted,spoiled=sh.funded-received-diverted,cancelled=cancelled,road=road,recovery=sh.recovery,order=sh.order}
   q.freight[site]=nil
   if M and not cancelled and road and road.seized>0 then M.supply.loss(s,sh) end
  end
 end
end
local function validate_trip(s,sh)
 local r=sh.road
 if not r then return end
 assert(count(r.seized,sh.amount) and type(r.casualties)=="table" and (r.mode=="escort" or r.mode=="intercept"),"convoy manifest")
 assert(r.result=="active" and s.front and s.front.kind=="convoy" and s.front.source==sh.id and r.seized==0
  or r.result=="intercepted" and r.mode=="intercept" and r.seized==math.ceil(sh.amount/2) and r.provoked==true
  or r.result=="escorted" and r.mode=="escort" and r.seized==0
  or r.result=="breached" and r.mode=="escort" and r.seized==math.floor(sh.amount/3)
  or r.result=="closed" and r.seized==0,"convoy result")
 for id,e in pairs(r.casualties) do
  assert(id==e.id and (e.side=="attack" or e.side=="defense") and e.tick>=1 and e.tick<=18
   and (e.origin=="temporary" or e.origin=="mobile" and not sh.site and s.personnel[sh.faction].lost[id]==sh.id),
   "convoy casualty record")
 end
end
function V.validate(s)
 local q=s.logistics
 assert(count(q.cache,1e9) and count(q.intercepted,q.dispatched) and count(q.company_serial,1e9),"supply ledger")
 assert(count(q.unloaded,1e9) and count(q.claimed,1e9) and q.unloaded+q.cache==q.claimed,"locker conservation")
 for id,sh in pairs(q.in_transit) do
  assert(not sh.resolved and not q.receipts[id] and sh.route and s.nodes[sh.route.source] and sh.route.target==sh.target
   and sh.route.hours>=sh.eta-s.hour and sh.route.hours%6==0 and sh.route.efficiency>0 and sh.route.efficiency<=1,
   "unbound shipment")
  validate_trip(s,sh)
 end
 for id,g in pairs(s.mobile.groups) do
  if g.shipment then
   local sh=q.in_transit[g.shipment] or q.receipts[g.shipment]
   assert(sh and sh.escort==id and sh.faction==g.faction and sh.target==g.target and g.task=="escort"
    and (g.state=="returning" or V.guard(s,sh)==g),"unbound mobile escort")
  end
 end
 for site,sh in pairs(q.freight) do
  assert(s.corporate and s.corporate.sites[site] and sh.site==site and sh.id:match("^corp_ship%d+$")
   and W.registry.companies[sh.faction] and sh.target==sh.faction and not q.company_receipts[sh.id]
   and sh.amount==8 and count(sh.revision,1e9) and (not sh.detour or sh.detour=="ordered")
   and count(sh.funded,sh.detour and 8 or 6) and sh.eta-s.hour==(sh.detour and 30 or 24)-sh.funded*3,"company manifest")
  validate_trip(s,sh)
 end
 for _,r in pairs(q.company_receipts) do
  assert(count(r.received,8) and count(r.spoiled,8) and count(r.diverted,8)
   and r.received+r.spoiled+r.diverted==r.amount and r.amount<=8,"post income conservation")
 end
end
return V
