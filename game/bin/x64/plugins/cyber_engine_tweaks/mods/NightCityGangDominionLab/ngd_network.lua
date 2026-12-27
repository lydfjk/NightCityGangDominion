-- A camp is a logistics origin on the lab graph, never a territorial claim.
local N={}
local R=require("ngd_registry")
local C=require("ngd_career")
local models={
 AN={kind="contracts",cash=16,supply=9},SC={kind="cells",cash=11,supply=7},
 AL={kind="convoy",cash=9,supply=12},WR={kind="camp",cash=10,supply=9},
 MX={kind="community",cash=7,supply=6},VB={kind="relay",cash=9,supply=6}
}
function N.at(s,node)
 for fid,h in pairs(s.networks) do if h.anchor==node then return fid end end
end
local function vacant(s,node)
 local n=s.nodes[node]
 return n and not n.protected and n.state=="unassigned" and not s.node_ops[node] and not N.at(s,node)
end
function N.init(s,selection)
 s.networks={}
 for _,fid in ipairs(selection or {}) do
  local model=assert(models[fid],"no mobile profile")
  assert(not s.networks[fid],"duplicate mobile headquarters")
  local f=s.factions[fid]
  s.networks[fid]={kind=model.kind,anchor=f.headquarters,contracts=0,earnings=0,deliveries=0,relocations=0}
  f.headquarters=nil;f.peak=0
  for node,n in pairs(s.nodes) do
   if n.owner==fid then
    n.owner=nil;n.stable_owner=nil;n.state="unassigned";s.ownership_history[node][fid]=nil
   end
  end
 end
end
function N.route_allowed(s,fid,node,task)
 local h,n=s.networks[fid],s.nodes[node]
 if not h or not h.anchor or not n or n.protected or s.node_ops[node] or s.node_ops[h.anchor] then return false end
 if task=="relocate" then return vacant(s,node) end
 if node==h.anchor then return task=="patrol" or task=="reserve" end
 if vacant(s,node) then return task=="escort" or task=="recon" or task=="patrol" end
 if n.owner and n.owner~=fid and n.state=="stable" and task=="escort" then
  local status=s.relations[R.key(fid,n.owner)].status
  return status=="pact" or status=="alliance"
 end
 return false
end
function N.destination(s,fid)
 local best,score
 for node,n in pairs(s.nodes) do
  if N.route_allowed(s,fid,node,"escort") then
   local v=n.owner and 2 or 1
   if not best or v>score or v==score and node<best then best=node;score=v end
  end
 end
 return best
end
local function earn(f,h,cash,supply)
 local credit=math.max(0,math.min(cash,800-f.cash))
 f.cash=f.cash+credit;h.earnings=h.earnings+credit
 f.supply=f.supply+math.max(0,math.min(supply,600-f.supply))
end
function N.arrive(s,g)
 local h=s.networks[g.faction]
 if not h or not N.route_allowed(s,g.faction,g.target,g.task) then return end
 if g.task=="relocate" then
  h.anchor=g.target;h.relocations=h.relocations+1
 elseif g.task=="escort" then
  local ally=s.nodes[g.target].owner
  local f=s.factions[g.faction]
  -- Foreign deliveries are trades, not additional contract income.
  if ally then
   local buyer=s.factions[ally]
   if buyer.cash<9 or buyer.supply>594 or f.supply<6 or f.cash>791 then return end
   f.supply=f.supply-6;buyer.supply=buyer.supply+6;buyer.cash=buyer.cash-9
   earn(f,h,9,0)
  else earn(f,h,6,5) end
  h.deliveries=h.deliveries+1
  return true
 end
end
function N.daily(s,M,fid)
 local h=s.networks[fid];if not h then return end
 local f,model=s.factions[fid],models[fid]
 if f.state=="reforming" and s.recovery and f.units>=16 and s.hour>=f.ready_at and f.cash>=25 and f.supply>=16 then
  local anchor
  for node in pairs(s.nodes) do if vacant(s,node) and (not anchor or node<anchor) then anchor=node end end
  if anchor then
   h.anchor=anchor;f.cash=f.cash-25;f.supply=f.supply-16
   f.state="active";f.crisis=false;f.recoveries=f.recoveries+1
   C.revived(s,fid)
   s.events[#s.events+1]={kind="mobile_revived",hour=s.hour,faction=fid,node=anchor}
   s.metrics.mobile_revived=(s.metrics.mobile_revived or 0)+1
  end
 elseif f.state=="active" and h.anchor and not s.node_ops[h.anchor] and M.free(s,fid)>=2 then
  earn(f,h,model.cash,model.supply);h.contracts=h.contracts+1
 end
end
function N.validate(s,M)
 local seen={}
 for fid,h in pairs(s.networks) do
  local f=s.factions[fid]
  assert(models[fid] and models[fid].kind==h.kind and not f.headquarters and M.owned(s,fid,false)==0,"mobile profile")
  if f.state=="active" then
   assert(s.nodes[h.anchor] and not s.nodes[h.anchor].owner and not seen[h.anchor],"mobile base")
   seen[h.anchor]=true
  else assert(not h.anchor,"inactive camp") end
  for _,k in ipairs({"contracts","earnings","deliveries","relocations"}) do
   assert(type(h[k])=="number" and h[k]>=0 and h[k]<math.huge,"contract accounting")
  end
 end
end
return N
