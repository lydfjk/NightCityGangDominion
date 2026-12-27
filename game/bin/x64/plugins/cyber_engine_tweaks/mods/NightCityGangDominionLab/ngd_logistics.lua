-- Synthetic board-graph logistics; not actual Night City geography.
local L={}
local T=require("ngd_territory")
local function sorted(t) local r={};for k in pairs(t) do r[#r+1]=k end;table.sort(r);return r end
local function cap(x,a,b) return math.min(b,math.max(a,x)) end
local routes={}
function L.build(R)
 local ids=sorted(R.nodes);local edge={}
 for _,id in ipairs(ids) do edge[id]={};routes[id]={} end
 local function link(a,b,w) if a~=b then edge[a][b]=math.min(edge[a][b] or 999,w);edge[b][a]=edge[a][b] end end
 -- Same-profile local links + abstract ring and bridges, independent of current owner.
 for i,id in ipairs(ids) do
  local nextid=ids[i%#ids+1];link(id,nextid,2)
  for j=i+1,#ids do local b=ids[j];if R.nodes[id].lab_owner and R.nodes[id].lab_owner==R.nodes[b].lab_owner then link(id,b,1) end end
  link(id,ids[(i+8-1)%#ids+1],4)
 end
 for _,src in ipairs(ids) do
  local dist,prev,done={[src]=0},{},{}
  for _=1,#ids do
   local best,d
   for _,v in ipairs(ids) do if not done[v] and dist[v] and (not d or dist[v]<d) then best,d=v,dist[v] end end
   if not best then break end;done[best]=true
   for _,v in ipairs(sorted(edge[best])) do local nextd=d+edge[best][v];if not dist[v] or nextd<dist[v] then dist[v]=nextd;prev[v]=best end end
  end
  for _,dst in ipairs(ids) do
   local path={dst};local v=dst
   while v~=src do v=assert(prev[v]);table.insert(path,1,v) end
   routes[src][dst]={distance=dist[dst],path=path}
  end
 end
end
function L.init(s,R)
 s.logistics={serial=0,in_transit={},delivered=0,spoiled=0,dispatched=0,receipts={}}
 for id,n in pairs(s.nodes) do n.stock=n.owner and ((R.nodes[id].bastion and 24) or 12) or 0 end
end
function L.route(s,fid,target)
 local best;local f=s.factions[fid]
 for _,id in ipairs(sorted(s.nodes)) do local n=s.nodes[id]
  if n.owner==fid and n.state=="stable" then
   local r=routes[id][target];local foreign=0
   for index=2,#r.path-1 do local x=s.nodes[r.path[index]];if x.owner and x.owner~=fid then foreign=foreign+1 end end
   local cost=r.distance+foreign*2
   if not best or cost<best.cost then
    best={source=id,target=target,distance=r.distance,foreign=foreign,cost=cost,
     hours=math.max(6,math.ceil(cost/3)*6),efficiency=cap(1-.035*r.distance-.07*foreign,.35,1)}
   end
  end
 end
 if not best then best={source=nil,target=target,distance=12,foreign=0,cost=12,hours=24,efficiency=.55,external=true} end
 return best
end
function L.dispatch(s,fid,target,amount)
 local f,n=s.factions[fid],s.nodes[target]
 if not f or not n or n.owner~=fid or n.state~="stable" or type(amount)~="number" or amount~=amount or amount%1~=0 or amount<=0 or amount>f.supply then return nil,"invalid shipment" end
 for _,v in pairs(s.logistics.in_transit) do if v.target==target then return nil,"already inbound" end end
 -- Supply originates from strategic headquarters when available, not destination itself.
 local source=f.headquarters
 local r=L.route(s,fid,target)
 if source and s.nodes[source] and s.nodes[source].owner==fid and s.nodes[source].state=="stable" then
  local p=routes[source][target];local foreign=0
  for i=2,#p.path-1 do local x=s.nodes[p.path[i]];if x.owner and x.owner~=fid then foreign=foreign+1 end end
  r={source=source,target=target,distance=p.distance,foreign=foreign,cost=p.distance+2*foreign,
   hours=math.max(6,math.ceil((p.distance+2*foreign)/3)*6),efficiency=cap(1-.035*p.distance-.07*foreign,.35,1)}
 end
 if not r.source then return nil,"no stable depot" end
 f.supply=f.supply-amount;s.logistics.serial=s.logistics.serial+1
 local id="ship"..s.logistics.serial
 s.logistics.in_transit[id]={id=id,faction=fid,target=target,amount=amount,route=r,eta=s.hour+r.hours}
 s.logistics.dispatched=s.logistics.dispatched+amount;return id
end
function L.tick(s)
 for _,id in ipairs(sorted(s.logistics.in_transit)) do local sh=s.logistics.in_transit[id]
  if s.hour>=sh.eta then
   local n=s.nodes[sh.target];local received=0
   if n.owner==sh.faction and n.state=="stable" then
    -- Route efficiency models abstract transit losses, actual destination stock capped.
    received=math.min(math.floor(sh.amount*sh.route.efficiency),T.capacity(n)-n.stock);n.stock=n.stock+received
   end
   s.logistics.delivered=s.logistics.delivered+received;s.logistics.spoiled=s.logistics.spoiled+sh.amount-received
   s.logistics.receipts[id]={id=id,faction=sh.faction,target=sh.target,amount=sh.amount,received=received,hour=s.hour}
   s.logistics.in_transit[id]=nil
  end
 end
end
function L.auto(s,ids)
 for _,fid in ipairs(ids) do local f=s.factions[fid]
  if f.supply>=24 and (f.state=="active" or f.state=="returning") then
   local target,worst
   for _,node in ipairs(sorted(s.nodes)) do local n=s.nodes[node]
    if n.owner==fid and n.state=="stable" and n.stock<26 then
     local v=(26-n.stock)+(s.node_ops[node] and 20 or 0)
     if not worst or v>worst then worst=v;target=node end
    end
   end
   if target then L.dispatch(s,fid,target,math.min(16,math.floor(f.supply/3),T.capacity(s.nodes[target])-s.nodes[target].stock)) end
  end
 end
end
function L.validate(s)
 local cargo=0
 for id,sh in pairs(s.logistics.in_transit) do
  assert(sh.id==id and s.factions[sh.faction] and s.nodes[sh.target] and sh.amount>0 and sh.eta>s.hour,"logistics cargo")
  cargo=cargo+sh.amount
 end
 assert(s.logistics.dispatched==s.logistics.delivered+s.logistics.spoiled+cargo,"shipment conservation")
 for k,n in pairs(s.nodes) do assert(type(n.stock)=="number" and n.stock>=0 and n.stock<=T.capacity(n),"local stock "..k) end
 return true
end
return L
