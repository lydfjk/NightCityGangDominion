-- Contextual field assignments. World state and explicit synthetic observations,
-- never base-game quest flags. Only territorial authorization in core changes ownership.
local Q={}
local function sorted(t)local a={};for k in pairs(t)do a[#a+1]=k end;table.sort(a);return a end
local N=require("ngd_network")
local kinds={circuit="logistics",escort="logistics",defense="defense",recon="service",mediation="diplomacy",service="service",recovery="logistics",command="command"}
local function event(s,k,m)s.events[#s.events+1]={kind=k,hour=s.hour,id=m.id,faction=m.faction,mission_type=m.kind,node=m.node};s.metrics[k]=(s.metrics[k] or 0)+1 end
function Q.init(s)s.missions={serial=0,board={},last_offer={},active=nil,paid=0,refunded=0,forfeited=0,escrowed=0,world_events={},event_serial=0,last_incident={}}end
local function issue(s,fid,kind,node,other,op)
 local b=s.missions;local key=fid..":"..kind..":"..(node or other or "-")..":"..(op or "-")
 if (b.last_offer[key] or -1)>s.hour then return nil end
 local open=0
 for _,m in pairs(b.board)do
  if m.faction==fid and (m.state=="offered" or m.state=="accepted") then open=open+1;if m.kind==kind and m.node==node and m.other==other and m.op==op then return nil end end
 end
 if open>=4 then
  if kind~="defense" and kind~="command" then return nil end
  local oldest
  for _,mid in ipairs(sorted(b.board))do local m=b.board[mid]
   if m.faction==fid and m.state=="offered" and m.kind~="defense" and m.kind~="command" and (not oldest or m.created<oldest.created) then oldest=m end
  end
  if not oldest then return nil end
  oldest.state="expired";oldest.finished=s.hour;event(s,"mission_expired",oldest)
 end
 b.serial=b.serial+1;local id="mission"..b.serial
 local m={id=id,faction=fid,kind=kind,node=node,other=other,op=op,created=s.hour,expires=s.hour+(kind=="defense" and 18 or 48),state="offered",reward=0}
 b.board[id]=m;b.last_offer[key]=s.hour+(kind=="defense" and 24 or 72);event(s,"mission_offered",m)
 return id
end
local function valid(s,m)
 local f=s.factions[m.faction];local n=m.node and s.nodes[m.node]
 if m.kind=="recovery" then return f.state=="reforming" or f.state=="returning" end
 if f.state~="active" then return false end
 if m.kind=="circuit" then return N.route_allowed(s,m.faction,m.node,"escort") end
 if m.kind=="defense" then local o=s.active[m.op];return o and o.defender==m.faction and n and n.owner==m.faction end
 if m.kind=="recon" then return n and n.owner==m.other and m.other~=m.faction end
 if m.kind=="mediation" then local r=s.relations[m.faction<m.other and m.faction.."|"..m.other or m.other.."|"..m.faction];return r and r.status=="peace" and r.tension>=18 end
 return n and n.owner==m.faction and n.state=="stable"
end
local function incident(s,kind,fid,node,other)
 local q=s.missions;local k=kind..":"..fid..":"..(node or other or "-")
 if (q.last_incident[k] or -1)>s.hour then return false end
 q.last_incident[k]=s.hour+72;q.event_serial=q.event_serial+1
 local v={id="incident"..q.event_serial,kind=kind,faction=fid,node=node,other=other,hour=s.hour}
 q.world_events[#q.world_events+1]=v
 s.metrics["incident_"..kind]=(s.metrics["incident_"..kind] or 0)+1
 return true
end
function Q.scan(s,M)
 -- Once per applicable context + cooldown; board offers do not initiate hostilities.
 for _,id in ipairs(sorted(s.active))do local o=s.active[id]
  if o.defender then incident(s,"local_conflict",o.defender,o.node,o.attacker);issue(s,o.defender,"defense",o.node,o.attacker,id)end
 end
 if s.hour%24~=0 then return end
 -- Expired offers without career links are ephemeral. Active/resolved career-linked records are retained.
 for id,m in pairs(s.missions.board)do if m.state=="expired" and s.hour-m.finished>=168 then s.missions.board[id]=nil end end
 for k,when in pairs(s.missions.last_offer)do if when<=s.hour then s.missions.last_offer[k]=nil end end
 for k,when in pairs(s.missions.last_incident)do if when<=s.hour then s.missions.last_incident[k]=nil end end
 while #s.missions.world_events>500 do table.remove(s.missions.world_events,1)end
 for _,fid in ipairs(M.registry.ids)do local f=s.factions[fid]
  if f.state=="reforming" or f.state=="returning" then incident(s,"recovery",fid);issue(s,fid,"recovery")
  elseif f.state=="active" then
   if s.networks[fid] then
    local node=N.destination(s,fid)
    if node then issue(s,fid,"circuit",node) end
   end
   local low,ln,own
   for _,node in ipairs(sorted(s.nodes))do local n=s.nodes[node];if n.owner==fid and n.state=="stable" then
    if not own then own=node end
    if n.stock<20 and (not ln or n.stock<ln) then low,ln=node,n.stock end
   end end
   if low then incident(s,"supply_shortage",fid,low);issue(s,fid,"escort",low)end
   if own then issue(s,fid,"service",own);if M.career.authority(s,4,fid) then issue(s,fid,"command",own)end end
   local other,highest
   for _,r in pairs(s.relations)do local candidate=r.a==fid and r.b or r.b==fid and r.a or nil
    if candidate and r.status=="peace" and r.tension>=26 and (not highest or r.tension>highest or r.tension==highest and candidate<other) then other,highest=candidate,r.tension end
   end
   if other then
    incident(s,"diplomatic_pressure",fid,nil,other);issue(s,fid,"mediation",nil,other)
    for _,node in ipairs(sorted(s.nodes))do if s.nodes[node].owner==other then issue(s,fid,"recon",node,other);break end end
   end
   if f.crisis or (s.player.member==fid and s.player.warning) then incident(s,"leadership_pressure",fid,own)end
   if f.morale<.65 then incident(s,"internal_dispute",fid,own);if own then issue(s,fid,"service",own)end end
   for _,key in ipairs(sorted(s.relations))do local r=s.relations[key]
    local partner=r.a==fid and r.b or r.b==fid and r.a or nil
    if partner and (r.status=="pact" or r.status=="alliance") and r.score<35 and math.min(f.supply,s.factions[partner].supply)<35 then
     incident(s,"suspected_betrayal",fid,own,partner)
     if own then issue(s,fid,"service",own)end
    end
   end
  end
 end
end
local function settle(s,m,status,M)
 if m.state~="accepted" or s.missions.active~=m.id then return nil,"not active" end
 local q=s.missions;local f=s.factions[m.faction]
 if not M.career.field_outcome(s,m.task,m.id,status) then return nil,"career link invalid" end
 if status=="success" then q.paid=q.paid+m.reward
 elseif f.state=="dispersed" then q.forfeited=q.forfeited+m.reward
 else
  local ceiling=(f.state=="reforming" or f.state=="returning") and 170 or 800
  local refund=math.min(m.reward,math.max(0,ceiling-f.cash));f.cash=f.cash+refund;q.refunded=q.refunded+refund;q.forfeited=q.forfeited+m.reward-refund
 end
 m.state=status;m.finished=s.hour;m.escrow=0;q.active=nil;event(s,"mission_"..status,m);return true
end
function Q.accept(s,id,M)
 local q=s.missions;local m=q.board[id]
 if not m or m.state~="offered" or s.hour>=m.expires or q.active or not valid(s,m) then return nil,"mission unavailable" end
 local f=s.factions[m.faction];local reward=M.career.field_pay(kinds[m.kind])
 if f.cash<reward then return nil,"employer cannot fund reward" end
 if m.kind=="escort" then
  if M.logistics.offline(s,m.node) then return nil,"depot offline" end
  if f.supply<12 then return nil,"supply unavailable" end
  if f.headquarters~=m.node and M.fleet.status(s,m.faction).freight==0 then return nil,"no freight vehicle" end
  for _,sh in pairs(s.logistics.in_transit)do if sh.target==m.node then return nil,"shipment already inbound" end end
 end
 local task,err=M.career.bind_field(s,m.faction,kinds[m.kind],id);if not task then return nil,err end
 f.cash=f.cash-reward;m.task=task;m.reward=reward;m.escrow=reward;m.state="accepted";m.accepted=s.hour;m.deadline=s.hour+72;q.active=id;q.escrowed=q.escrowed+reward
 if m.kind=="command" then m.initial_garrison=s.nodes[m.node].garrison end
 if m.kind=="circuit" then
  local id=M.mobile.dispatch(s,M,m.faction,m.node,"escort",2)
  if not id then settle(s,m,"cancelled",M);return nil,"convoy unavailable" end
  local g=s.mobile.groups[id]
  m.group=id;g.mission=m.id;m.deadline=s.hour+2*g.travel+30
 end
 if m.kind=="escort" then
  m.shipment=M.logistics.dispatch(s,m.faction,m.node,12)
  if not m.shipment then settle(s,m,"cancelled",M);return nil,"shipment unavailable" end
 end
 event(s,"mission_accepted",m);return true
end
function Q.observe(s,id,kind,M)
 local m=s.missions.board[id]
 if not m or m.state~="accepted" or m.kind~=kind or m.observed or s.hour>=m.deadline then return nil,"invalid observation" end
 -- This is an explicit test adapter observation, not proof of real gameplay.
 if kind=="circuit" then
  local g=s.mobile.groups[m.group]
  if not g or g.state~="on_site" or g.mission~=id or not valid(s,m) then return nil,"meet the convoy at its destination" end
  m.observed=s.hour;return true
 end
 if kind=="escort" and not s.logistics.in_transit[m.shipment] then return nil,"escort must join before arrival" end
 if kind=="escort" and s.logistics.in_transit[m.shipment].road then return nil,"field escort already committed" end
 if kind=="defense" and not valid(s,m) then return nil,"defense already ended" end
 if kind~="escort" and kind~="defense" then
  if s.hour<m.accepted+6 or not valid(s,m) then return nil,"objective not ready" end
  if kind=="command" then
   if not M.career.authority(s,4,m.faction) or s.nodes[m.node].garrison==0 or s.nodes[m.node].garrison==m.initial_garrison or (s.nodes[m.node].garrison_changed_at or -1)<m.accepted then return nil,"new reserve assignment required" end
  end
 end
 m.observed=s.hour
 if kind=="escort" or kind=="defense" then return true end
 local f=s.factions[m.faction]
 if kind=="recovery" then f.supply=math.min(125,f.supply+8)
 elseif kind=="service" then local n=s.nodes[m.node];n.stock=math.min(M.territory.capacity(n),n.stock+3)
 elseif kind=="mediation" then
  -- Do not edit formal status or bypass coalition invariants: a small personal mediation improves score only.
  local r=s.relations[M.registry.key(m.faction,m.other)];r.score=math.min(100,r.score+4)
 end
 return settle(s,m,"success",M)
end
function Q.withdraw(s,id,M)local m=s.missions.board[id];if not m then return nil,"unknown mission" end;return settle(s,m,"cancelled",M)end
function Q.tick(s,M)
 local q=s.missions
 for _,id in ipairs(sorted(q.board))do local m=q.board[id]
  if m.state=="offered" and (s.hour>=m.expires or not valid(s,m)) then m.state="expired";m.finished=s.hour;event(s,"mission_expired",m)
  elseif m.state=="accepted" then
   if m.kind=="circuit" then
    if m.returned then settle(s,m,m.delivered and m.observed and "success" or "failed",M)
    elseif s.hour>=m.deadline or not s.mobile.groups[m.group] then settle(s,m,"failed",M) end
   elseif m.kind=="escort" then local r=s.logistics.receipts[m.shipment]
    if r then settle(s,m,m.observed and r.received>=6 and "success" or "failed",M)
    elseif s.hour>=m.deadline then settle(s,m,"failed",M)end
   elseif m.kind=="defense" then local o=s.completed[m.op]
    if o then
     local outcome=o.status=="cancelled" and "cancelled" or (m.observed and o.status=="lost" and s.nodes[m.node].owner==m.faction and "success" or "failed")
     settle(s,m,outcome,M)
    elseif s.hour>=m.deadline then settle(s,m,"failed",M)end
   elseif not valid(s,m) then settle(s,m,"cancelled",M)
   elseif s.hour>=m.deadline then settle(s,m,"failed",M)end
  end
 end
end
function Q.validate(s)
 local q=s.missions;local active,held=0,0
 for id,m in pairs(q.board)do
  assert(m.id==id and kinds[m.kind] and s.factions[m.faction] and (not m.node or s.nodes[m.node]),"mission identity")
  assert(m.state=="offered" or m.state=="expired" or m.state=="accepted" or m.state=="success" or m.state=="failed" or m.state=="cancelled","mission state")
  if m.state=="accepted" then
   active=active+1;held=held+m.escrow;assert(q.active==id and s.player.active_task==m.task and s.player.tasks[m.task].mission==id and m.escrow==m.reward,"mission link")
  elseif m.escrow then assert(m.escrow==0,"terminal mission escrow")end
 end
 assert(active==(q.active and 1 or 0) and q.escrowed==q.paid+q.refunded+q.forfeited+held,"mission escrow conservation")
 return true
end
return Q
