-- Strategic mobile patrols: allocate existing personnel, no territorial claim or offensive war.
-- Routes are fictional laboratory graph, not game coordinates. Automatic dispatch is opt-in.
local G={}
local F=require("ngd_field")
local R=require("ngd_registry")
local C=require("ngd_career")
local durations={patrol=12,escort=18,recon=6,reserve=12}
local cells={AN=true,SC=true,AL=true}
local function sorted(t)local a={};for k in pairs(t)do a[#a+1]=k end;table.sort(a);return a end
local function integer(x,lo,hi)return type(x)=="number" and x==x and x%1==0 and x>=lo and x<=hi end
function G.init(s,opt)s.mobile={groups={},serial=0,enabled=opt and opt.mobile_ai==true or false,cooldown={},departed=0,returned=0,cancelled=0}end
function G.reserved(s,fid)local n=0;for _,g in pairs(s.mobile.groups)do if g.faction==fid then n=n+g.units end end;return n end
local function eligible(s,fid,target,task)
 local f,n=s.factions[fid],s.nodes[target]
 if not f or not n or not durations[task] then return false end
 if f.state=="active" and n.owner==fid and n.state=="stable" and not s.node_ops[target] then return true end
 -- Exiled cell may reconnoiter an unassigned laboratory node, without occupying or claiming it.
 return cells[fid]==true and f.state=="reforming" and task=="recon" and n.owner==nil and n.state=="unassigned" and not s.node_ops[target]
end
G.eligible=eligible
function G.dispatch(s,M,fid,node,task,units,routine)
 local t=s.mobile
 if not eligible(s,fid,node,task) or not integer(units,1,8) or G.reserved(s,fid)>0 or (t.cooldown[fid] or 0)>s.hour then return nil,"mobile group unavailable" end
 local f=s.factions[fid]
 if M.free(s,fid)<units or units>math.max(1,math.floor(f.units*.20)) then return nil,"no free personnel" end
 local cost=2+math.ceil(units/3);local local_stock,cash,central=0,0,cost
 if routine==true then
  -- Short patrol from an existing owned node: use one local stock plus treasury.
  -- Personnel's normal daily upkeep is already paid by strategy. No new supply/units.
  if f.state~="active" or s.nodes[node].owner~=fid or task=="recon" or s.nodes[node].stock<1 or f.cash<cost+12 then return nil,"insufficient local patrol funding"end
  local_stock=1;cash=cost;central=0
 elseif f.supply<cost+6 then return nil,"insufficient supply" end
 local route=M.logistics.route(s,fid,node)
 if f.state=="active" and not route.source then return nil,"no stable origin"end
 f.supply=f.supply-central;f.cash=f.cash-cash;s.nodes[node].stock=s.nodes[node].stock-local_stock;t.serial=t.serial+1;t.departed=t.departed+1
 local id="MG"..t.serial;local eta=s.hour+route.hours
 t.groups[id]={id=id,faction=fid,target=node,origin=route.source,task=task,units=units,state="outbound",
  eta=eta,started=s.hour,travel=route.hours,paid_supply=central,paid_cash=cash,paid_local_stock=local_stock,synthetic=true,territorial_claim=false,physical_spawn_allowed=false}
 return id
end
local function retire(s,id,cancel)
 local t=s.mobile;local g=t.groups[id];if not g then return false end
 F.release_source(s,"mobile",id);t.groups[id]=nil;t.cooldown[g.faction]=s.hour+24
 if cancel then t.cancelled=t.cancelled+1 else t.returned=t.returned+1 end
 return true
end
function G.cancel_faction(s,fid)
 for _,id in ipairs(sorted(s.mobile.groups))do if s.mobile.groups[id].faction==fid then retire(s,id,true)end end
end
function G.tick(s)
 for _,id in ipairs(sorted(s.mobile.groups))do
  local g=s.mobile.groups[id];local f=s.factions[g.faction]
  if f.state=="dispersed" then retire(s,id,true)
  elseif g.state~="returning" and not eligible(s,g.faction,g.target,g.task) then
   F.release_source(s,"mobile",id);g.state="returning";g.eta=s.hour+g.travel;g.aborted=true
  elseif s.hour>=g.eta then
   if g.state=="outbound" then g.state="on_site";g.eta=s.hour+durations[g.task]
   elseif g.state=="on_site" then F.release_source(s,"mobile",id);g.state="returning";g.eta=s.hour+g.travel
   else retire(s,id,g.aborted==true)end
  end
 end
end
function G.auto(s,M)
 if not s.mobile.enabled or not s.ai then return end
 for _,fid in ipairs(R.ids)do
  if not C.authority(s,4,fid) and G.reserved(s,fid)==0 and (s.mobile.cooldown[fid] or 0)<=s.hour then
   local f=s.factions[fid];local node
   if f.state=="active" then
    for _,id in ipairs(sorted(s.nodes))do if eligible(s,fid,id,"patrol") and id~=f.headquarters and s.nodes[id].stock>=1 and (not node or s.nodes[id].stock>s.nodes[node].stock) then node=id end end
    if not node and f.headquarters and eligible(s,fid,f.headquarters,"reserve") and s.nodes[f.headquarters].stock>=1 then node=f.headquarters end
   elseif cells[fid] and f.state=="reforming" then for _,id in ipairs(sorted(s.nodes))do if eligible(s,fid,id,"recon") then node=id;break end end end
   local units=math.min(4,math.floor(f.units*.10),M.free(s,fid))
   if node and units>=2 then G.dispatch(s,M,fid,node,f.state=="reforming" and "recon" or fid=="AL" and "escort" or "patrol",units,f.state=="active")end
  end
 end
end
function G.validate(s)
 local t=s.mobile;assert(type(t)=="table" and type(t.groups)=="table" and type(t.cooldown)=="table" and type(t.enabled)=="boolean","mobile registry")
 for _,k in ipairs({"serial","departed","returned","cancelled"})do assert(integer(t[k],0,1e9),"mobile count")end
 assert(t.serial==t.departed,"mobile serial")
 local seen,n={},0
 for id,g in pairs(t.groups)do
  assert(id==g.id and id:match("^MG%d+$") and s.factions[g.faction] and not seen[g.faction] and s.nodes[g.target] and (not g.origin or s.nodes[g.origin]) and durations[g.task],"mobile identity")
  assert(g.state=="outbound" or g.state=="on_site" or g.state=="returning","mobile state")
  assert(integer(g.units,1,8) and integer(g.eta,s.hour,1e9) and integer(g.travel,6,1e6) and g.travel%6==0 and integer(g.paid_supply,0,8) and integer(g.paid_cash,0,8) and integer(g.paid_local_stock,0,1) and (g.paid_supply>0 and g.paid_cash==0 and g.paid_local_stock==0 or g.paid_supply==0 and g.paid_cash>0 and g.paid_local_stock==1) and g.synthetic==true and g.territorial_claim==false and g.physical_spawn_allowed==false and s.factions[g.faction].state~="dispersed","mobile invariant")
  seen[g.faction]=true;n=n+1
 end
 for fid,v in pairs(t.cooldown)do assert(s.factions[fid] and integer(v,0,1e9),"mobile cooldown")end
 assert(t.departed==t.returned+t.cancelled+n,"unbalanced mobile lifecycle");return true
end
return G
