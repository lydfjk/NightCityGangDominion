-- Paid, timed development and non-duplicating garrison reservations on synthetic nodes.
local T={}
local P=require("ngd_personnel")
local function sorted(t)local a={};for k in pairs(t)do a[#a+1]=k end;table.sort(a);return a end
local function integer(x)return type(x)=="number" and x>=0 and x%1==0 end
local specs={fort={max=3,cash=25,supply=12,hours=24},depot={max=2,cash=20,supply=10,hours=24},economy={max=2,cash=35,supply=14,hours=36}}
T.specs=specs
local function event(s,k,a)a.kind=k;a.hour=s.hour;s.events[#s.events+1]=a;s.metrics[k]=(s.metrics[k] or 0)+1 end
function T.init(s)
 s.development={serial=0,orders={},last_auto={},garrison_changes=0}
 for _,n in pairs(s.nodes)do n.levels={fort=0,depot=0,economy=0};n.garrison=0;n.building=nil end
end
function T.capacity(n)return 40+10*n.levels.depot end
function T.fort(n)return 1+.12*n.levels.fort end
function T.reserved(s,fid)local k=0;for _,n in pairs(s.nodes)do if n.owner==fid then k=k+n.garrison end end;return k end
function T.adjust(s,fid,node,count,committed)
 local n,f=s.nodes[node],s.factions[fid]
 local pending=n and n.state=="stabilizing" and n.holder==fid
 if not n or not f or n.owner~=fid or not (n.state=="stable" or pending)
  or not (f.state=="active" or pending and f.state=="returning") or s.node_ops[node]
  or n.protected or not integer(count) then return nil,"ineligible reservation" end
 local total=T.reserved(s,fid)-n.garrison+count
 if count>math.max(2,math.floor(f.units*.20)) or total>math.max(pending and 1 or 0,math.floor(f.units*.4)) or total+committed>f.units then return nil,"insufficient mobile forces" end
 if n.garrison==count then return nil,"unchanged reservation" end
 if count==0 then P.release(s,fid,n.watch);n.watch=nil
 elseif not n.watch then n.watch=P.take(s,fid) end
 local old=n.garrison;n.garrison=count;n.garrison_changed_at=s.hour;s.development.garrison_changes=s.development.garrison_changes+1
 event(s,"garrison_order",{faction=fid,node=node,from=old,to=count});return true
end
function T.take(s,node,n)
 local t=s.nodes[node];local v=math.min(t.garrison,n);t.garrison=t.garrison-v
 if v>0 and t.garrison==0 then local watch=t.watch;t.watch=nil;return v,watch end
 return v
end
function T.return_defense(s,o)
 if o.defender and s.nodes[o.node].owner==o.defender then
  local n=s.nodes[o.node];n.garrison=n.garrison+math.min(o.defense_reserved or 0,o.defense_alloc)
  if n.garrison>0 and not n.watch then n.watch=o.watch;o.watch=nil end
 end
 P.release(s,o.defender,o.watch);o.watch=nil
end
function T.start(s,fid,node,kind,authority)
 local n,f,sp=s.nodes[node],s.factions[fid],specs[kind]
 if not n or not f or not sp or n.owner~=fid or n.state~="stable" or f.state~="active" or n.building or s.node_ops[node] or n.levels[kind]>=sp.max then return nil,"ineligible development" end
 local cost=sp.cash+5*n.levels[kind];local supply=sp.supply+4*n.levels[kind]
 if authority==5 and cost>25 then return nil,"deputy expenditure limit" end
 if f.cash<cost or f.supply<supply then return nil,"development resources insufficient" end
 f.cash=f.cash-cost;f.supply=f.supply-supply
 s.development.serial=s.development.serial+1;local id="build"..s.development.serial
 local o={id=id,faction=fid,node=node,kind=kind,level=n.levels[kind]+1,cash=cost,supply=supply,started=s.hour,due=s.hour+sp.hours,state="building"}
 s.development.orders[id]=o;n.building=id
 event(s,"development_started",{id=id,faction=fid,node=node,upgrade=kind});return id
end
function T.capture(s,node)
 local n=s.nodes[node]
 if n.building then local o=s.development.orders[n.building];o.state="cancelled";o.finished=s.hour;n.building=nil;event(s,"development_cancelled",{id=o.id,node=node}) end
 P.release(s,n.owner,n.watch);n.watch=nil;n.garrison=0
 for k in pairs(n.levels)do n.levels[k]=math.max(0,n.levels[k]-1) end
end
function T.requirements(s,node)
 local n=s.nodes[node]
 if not n or n.state~="stabilizing" then return end
 local inbound
 for id,sh in pairs(s.logistics.in_transit) do
  if sh.faction==n.holder and sh.target==node then inbound=id end
 end
 return {hours=math.max(0,n.stable_at-s.hour),supplies=math.max(0,4-n.stock),inbound=inbound,
  fighter=n.watch and n.watch.id,contested=s.node_ops[node]~=nil,holder=n.holder}
end
-- Routine relief brings only the deficit, paid out of the holder's stock.
-- A shipment already en route has priority. Never charge twice on reload.
function T.secure(s,M,node)
 local r=T.requirements(s,node)
 if not r or r.contested or r.hours>0 or r.supplies>0 and r.inbound then return end
 local n,f=s.nodes[node],s.factions[r.holder]
 if n.protected or f.supply<r.supplies then return end
 if n.garrison==0 and not T.adjust(s,r.holder,node,1,M.committed(s,r.holder)) then return end
 if not n.watch then n.watch=P.take(s,r.holder) end
 f.supply=f.supply-r.supplies;n.stock=n.stock+r.supplies
 event(s,"watch_ready",{node=node,faction=r.holder,unit=n.watch.id,issued=r.supplies})
 return true
end
function T.tick(s)
 for _,node in ipairs(sorted(s.nodes))do local n=s.nodes[node]
  if n.building then local o=s.development.orders[n.building]
   if n.owner~=o.faction or n.state~="stable" then o.state="cancelled";o.finished=s.hour;n.building=nil;event(s,"development_cancelled",{id=o.id,node=node})
   elseif s.node_ops[node] then o.due=o.due+6
   elseif s.hour>=o.due then n.levels[o.kind]=o.level;o.state="complete";o.finished=s.hour;n.building=nil;event(s,"development_completed",{id=o.id,node=node,upgrade=o.kind}) end
  end
 end
end
function T.auto(s,ids,M)
 for _,fid in ipairs(ids)do local f=s.factions[fid]
  if f.state=="active" and not M.career.authority(s,5,fid) and f.cash>=95 and f.supply>=32 and s.hour>=(s.development.last_auto[fid] or 0) then
   local best,kind,score
   for _,node in ipairs(sorted(s.nodes))do local n=s.nodes[node]
    if n.owner==fid and n.state=="stable" and not n.building and not s.node_ops[node] then
     for _,k in ipairs({"fort","depot","economy"})do
      if n.levels[k]<specs[k].max then
       local v=(k=="fort" and (f.headquarters==node and 8 or 4) or k=="depot" and (n.stock>=30 and 5 or 2) or 5)-n.levels[k]*2
       if not score or v>score then best,kind,score=node,k,v end
      end
     end
    end
   end
   if best and T.start(s,fid,best,kind,6) then s.development.last_auto[fid]=s.hour+168 end
  end
  -- AI garrison routine only for factions without a player commander.
  if f.state=="active" and not M.career.authority(s,4,fid) and s.hour%168==0 then
   local node=f.headquarters
   if node and s.nodes[node].owner==fid and not s.node_ops[node] then
    T.adjust(s,fid,node,math.min(8,math.max(1,math.floor(f.units*.12))),M.committed(s,fid))
   end
   -- Re-prioritize a secondary holding under recent local pressure; reservations never teleport into an active engagement.
   local alarm
   for i=#s.events,math.max(1,#s.events-500),-1 do local e=s.events[i]
    if e.hour<s.hour-168 then break end
    if e.defender==fid and e.node and e.node~=node and s.nodes[e.node].owner==fid and s.nodes[e.node].state=="stable" and not s.node_ops[e.node] then alarm=e.node;break end
   end
   if alarm then T.adjust(s,fid,alarm,math.min(4,math.max(1,math.floor(f.units*.06))),M.committed(s,fid)) end
  end
 end
end
function T.validate(s,M)
 local d=s.development;assert(type(d)=="table" and integer(d.serial) and integer(d.garrison_changes),"development ledger")
 for id,n in pairs(s.nodes)do
  assert(type(n.levels)=="table" and integer(n.garrison) and (n.owner or n.garrison==0),"territory development")
  for k,sp in pairs(specs)do assert(integer(n.levels[k]) and n.levels[k]<=sp.max,"upgrade level")end
  if n.building then local o=d.orders[n.building];assert(o and o.state=="building" and o.node==id and o.faction==n.owner,"build index")end
 end
 for id,o in pairs(d.orders)do
  assert(id==o.id and specs[o.kind] and s.nodes[o.node] and s.factions[o.faction] and (o.state=="building" or o.state=="complete" or o.state=="cancelled"),"build state")
  if o.state=="building" then assert(s.nodes[o.node].building==id and o.due>s.hour,"pending build")end
 end
 for fid,f in pairs(s.factions)do assert(T.reserved(s,fid)+M.committed(s,fid)<=f.units,"double garrison allocation")end
 return true
end
return T
