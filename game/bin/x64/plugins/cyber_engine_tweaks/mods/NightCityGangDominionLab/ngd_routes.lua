-- Alternate paths on the same fictional graph as strategic operations.
-- All path searches are deterministic. Never give out the shared route arrays.
local R=require("ngd_registry")
local D={}
local edges,base,ids
function D.init(graph,paths,nodes)edges,base,ids=graph,paths,nodes end
local function key(a,b)return a<b and a.."/"..b or b.."/"..a end
local function closed(s,a,b,hour)
 return (s.logistics.closures[key(a,b)] or 0)>hour
end
-- Adapter events can only affect a known road for a bounded time.
function D.block(s,e)
 if s.front or type(e)~="table" or e.synthetic~=true or e.verified~=true or e.hour~=s.hour
  or e.serial~=s.logistics.road_serial+1 or not edges[e.from] or not edges[e.from][e.to]
  or (e.hours~=6 and e.hours~=12 and e.hours~=18) then return nil,"unverified closure" end
 local k=key(e.from,e.to)
 s.logistics.closures[k]=math.max(s.logistics.closures[k] or 0,s.hour+e.hours)
 s.logistics.road_serial=e.serial
 return true
end
local function index(sh,hour)
 local r=sh.route
 local p=r.path or base[r.source][sh.target].path
 local i=1+math.floor((#p-1)*math.max(0,1-(sh.eta-hour)/r.hours))
 return p,math.min(#p,i)
end
function D.leg(sh,hour)
 local p,i=index(sh,hour)
 return p[i],p[i+1]
end
function D.closed(s,sh)
 local a,b=D.leg(sh,s.hour)
 return b and closed(s,a,b,s.hour)
end
function D.open(s,src,dst)
 local path=base[src][dst].path
 for i=2,#path do
  if closed(s,path[i-1],path[i],s.hour) or s.nodes[path[i]].protected
   or i<#path and s.node_ops[path[i]] then return false end
 end
 return true
end
function D.check(s)
 local q=s.logistics
 assert(type(q.road_serial)=="number" and q.road_serial%1==0 and q.road_serial>=0,"road event cursor")
 for k,h in pairs(q.closures) do
  local a,b=k:match("^([%w_]+)/([%w_]+)$")
  assert(edges[a] and edges[a][b] and k==key(a,b) and h>s.hour and h<=s.hour+18 and h%6==0,"road closure")
 end
end
local function unsafe(s,node,target)
 return s.nodes[node].protected or node~=target and (s.node_ops[node] or R.nodes[node].bastion)
end
local function alternate(s,sh,hour,avoid)
 local p,at=index(sh,hour)
 local src,dst=p[at],sh.target
 if not src or src==dst or s.nodes[src].protected or s.nodes[dst].protected then return end
 avoid=avoid or key(src,p[at+1])
 local cost,prev,done={[src]=0},{},{}
 for i=1,at-1 do done[p[i]]=true end
 for _=1,#ids do
  local best,d
  for _,v in ipairs(ids) do
   if not done[v] and cost[v] and (not d or cost[v]<d) then best,d=v,cost[v] end
  end
  if not best then return end
  if best==dst then break end
  done[best]=true
  for v,w in pairs(edges[best]) do
   if not done[v] and key(best,v)~=avoid and not closed(s,best,v,hour) and not unsafe(s,v,dst) then
    local n=s.nodes[v]
    local foreign=v~=dst and n.owner and n.owner~=sh.faction
    local score=d+w+(foreign and 2 or 0)
    if not cost[v] or score<cost[v] then cost[v]=score;prev[v]=best end
   end
  end
 end
 if not prev[dst] then return end
 local path={dst};local distance,foreign=0,0
 local v=dst
 while v~=src do
  distance=distance+edges[v][prev[v]]
  if v~=dst and s.nodes[v].owner and s.nodes[v].owner~=sh.faction then foreign=foreign+1 end
  v=prev[v];table.insert(path,1,v)
 end
 -- A diversion consumes at least one extra strategic interval. Preserve the
 -- expenses already incurred on the completed portion of the journey.
 local hours=math.max(sh.eta-hour+6,math.ceil(cost[dst]/3)*6)
 local elapsed=1-(sh.eta-hour)/sh.route.hours
 local efficiency=math.max(.35,1-(1-sh.route.efficiency)*elapsed-.035*cost[dst])
 return {path=path,origin=src,distance=distance,foreign=foreign,cost=cost[dst],hours=hours,
  efficiency=efficiency,eta=hour+hours,original_eta=sh.eta,source=sh.route.source,target=dst}
end
function D.preview(s,sh)
 if not sh or sh.road or sh.detour or sh.eta<=s.hour then return end
 if sh.site then
  local a=s.corporate.sites[sh.site]
  if a.operator~=sh.faction or a.offline~=0 or (a.revision or 0)~=sh.revision or
   a.contract>0 and a.contract<=sh.eta+6 or s.corporate.companies[sh.faction].supply<2 then return end
  return {path={sh.site,"outer_"..sh.site,sh.faction},eta=sh.eta+6,original_eta=sh.eta}
 end
 return alternate(s,sh,s.hour)
end
local function apply(s,sh,plan,reason)
 sh.detour=reason;sh.eta=plan.eta
 if sh.site then
  local f=s.corporate.companies[sh.faction]
  f.supply=f.supply-2
 else
  sh.route=plan
  local g=s.mobile.groups[sh.escort]
  if g and g.state=="outbound" and g.shipment==sh.id then
   g.travel=g.travel+sh.eta-g.eta;g.eta=sh.eta
  end
 end
 return true
end
function D.change(s,sh)
 local plan=D.preview(s,sh)
 if not plan then return nil,"no safe detour" end
 return apply(s,sh,plan,"ordered")
end
function D.avoid(s,sh)
 local plan=D.preview(s,sh)
 if plan and not sh.site and plan.foreign<=sh.route.foreign and plan.eta<=sh.eta+6 and plan.efficiency>=.8 then
  return apply(s,sh,plan,"precaution")
 end
end
-- Test the segment actually crossed this tick, including short edges passed
-- within one interval. Replan from the last reached junction, never from HQ.
function D.advance(s,sh)
 if sh.route.source==sh.target then return end
 local hour=s.hour-6
 local p,i=index(sh,hour);local _,last=index(sh,s.hour)
 for j=i,last-1 do
  local a,b=p[j],p[j+1]
  local blocked=(s.logistics.closures[key(a,b)] or 0)>hour or s.nodes[b].protected
   or b~=sh.target and s.node_ops[b]~=nil
  if blocked then
   local plan=not sh.detour and alternate(s,sh,hour,key(a,b))
   if plan then return apply(s,sh,plan,"blocked") end
   -- No safe path. The vehicle returns for repairs, undelivered freight
   -- enters the existing spoilage ledger and the escort is sent home.
   sh.stranded=true;sh.eta=s.hour
   local g=s.mobile.groups[sh.escort]
   if g and g.state=="outbound" and g.shipment==sh.id then g.eta=s.hour;g.aborted=true end
   return
  end
 end
end
function D.validate(s,sh)
 local r=sh.route
 if not sh.detour then assert(not r.path,"unrecorded route change");return end
 local p=r.path
 assert((sh.detour=="ordered" or sh.detour=="blocked" or sh.detour=="precaution") and #p>=2 and p[1]==r.origin and p[#p]==sh.target
  and sh.eta==r.eta and sh.eta>=r.original_eta+6 and r.hours>=12,"detour record")
 local seen,distance={},0
 for i,v in ipairs(p) do
  assert(edges[v] and not seen[v] and (i==1 or i==#p or not R.nodes[v].bastion),"invalid road")
  seen[v]=true
  if i>1 then distance=distance+assert(edges[p[i-1]][v],"unknown edge") end
 end
 assert(distance==r.distance and r.cost==distance+r.foreign*2,"route cost")
end
return D
