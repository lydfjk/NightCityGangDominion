-- A vehicle is either in transit (owned by its shipment/assault), turning
-- around, or ready. Field leases still account for the visible carrier.
local R=require("ngd_registry")
local C=require("ngd_career")
local W=require("ngd_corp_registry")
local F={}
local function pool(fid)
 local l=R.factions[fid].lab
 return {ground=(fid=="AL" or fid=="WR") and 4 or l.units>=60 and 3 or 2,av=l.air and 1 or 0}
end
function F.init(s)
 s.fleet={}
 for _,fid in ipairs(R.ids) do s.fleet[fid]={returning={},hold=0} end
 s.logistics.company_returns={}
 s.logistics.closures={};s.logistics.road_serial=0
end
function F.status(s,fid)
 local f=s.fleet[fid]
 if not f and not (s.corporate and W.companies[fid]) then return end
 local cap=f and pool(fid) or {ground=2,av=0}
 if f and f.expanded then cap.ground=cap.ground+1 end
 local view={ground=cap.ground,av=cap.av,capacity=cap,hold=f and f.hold or 0,returning=0,on_road=0}
 if f then view.purchase_due=f.purchase_due;view.expanded=f.expanded end
 local function occupy(mode)
  view[mode]=view[mode]-1;view.on_road=view.on_road+1
 end
 if f then
  for _,sh in pairs(s.logistics.in_transit) do
   if sh.faction==fid and sh.route.source~=sh.target then occupy("ground") end
  end
  for _,o in pairs(s.active) do
   if o.raid and (o.defender==fid or o.attacker==fid) then
    for _,t in ipairs(o.raid.transports) do
     if t.faction==fid and t.mode~="foot" and not t.finished then occupy(t.mode) end
    end
   end
  end
 else
  for _,sh in pairs(s.logistics.freight) do if sh.faction==fid then occupy("ground") end end
 end
 local returns=f and f.returning or s.logistics.company_returns[fid]
 for _,t in ipairs(returns or {}) do
  if t.ready>s.hour then
   view[t.mode]=view[t.mode]-1;view.returning=view.returning+1
   view.next_ready=math.min(view.next_ready or t.ready,t.ready)
   if t.damaged and t.ready>s.hour+6 then view.repairable=t.id end
  end
 end
 -- Schema 12 allowed more simultaneous departures. Let old trips finish.
 view.ground=math.max(0,view.ground);view.av=math.max(0,view.av)
 view.freight=math.max(0,view.ground-view.hold)
 return view
end
function F.reserve(s,n,confirm)
 local id=s.player.member
 if s.front or confirm~=true or not C.authority(s,4,id) or (n~=0 and n~=1) then return nil,"commander required" end
 s.fleet[id].hold=n
 return true
end
-- One permanent extra cargo vehicle. The order spends treasury resources
-- immediately and cannot stand in for a truck before delivery.
function F.purchase(s,confirm)
 local fid=s.player.member
 if s.front or confirm~=true or not C.authority(s,4,fid) then return nil,"commander required" end
 local f,p=s.factions[fid],s.fleet[fid]
 if p.expanded or p.purchase_due or f.cash<45 or f.supply<15 then return nil,"vehicle order unavailable" end
 f.cash=f.cash-45;f.supply=f.supply-15;p.purchase_due=s.hour+24
 return true
end
function F.release(s,fid,id,mode,damaged)
 if mode=="foot" then return end
 local f=s.fleet[fid]
 local t=f and f.returning or s.logistics.company_returns[fid]
 if not t then t={};s.logistics.company_returns[fid]=t end
 local delay=mode=="av" and 12 or 6
 t[#t+1]={id=id,mode=mode,ready=s.hour+delay+(damaged and 12 or 0),damaged=damaged or nil}
end
function F.repair(s,id,confirm)
 local fid=s.player.member
 if s.front or confirm~=true or not C.authority(s,4,fid) then return nil,"commander required" end
 local f=s.factions[fid]
 if f.cash<5 or f.supply<2 then return nil,"repair costs 5 cash and 2 supply" end
 for _,t in ipairs(s.fleet[fid].returning) do
  if t.id==id and t.damaged and t.ready>s.hour+6 then
   f.cash=f.cash-5;f.supply=f.supply-2
   t.ready=s.hour+6;t.damaged=nil
   return true
  end
 end
 return nil,"no damaged vehicle"
end
function F.tick(s)
 local function prune(t)
  for i=#t,1,-1 do if t[i].ready<=s.hour then table.remove(t,i) end end
 end
 for fid,f in pairs(s.fleet) do
  prune(f.returning)
  if f.hold>0 and not C.authority(s,4,fid) then f.hold=0 end
  if s.factions[fid].state=="dispersed" then
   f.expanded=nil;f.purchase_due=nil
  elseif f.purchase_due and s.hour>=f.purchase_due then
   f.expanded=true;f.purchase_due=nil
  end
  local d=f.shortage
  if d and (d.until_hour<=s.hour or s.factions[fid].headquarters~=d.node) then f.shortage=nil end
 end
 for _,t in pairs(s.logistics.company_returns) do prune(t) end
end
-- Lost consignments contain readiness kits for the fort. Ordinary local
-- production still fills the warehouse but cannot replace those kits instantly.
function F.disrupt(s,fid,node,loss)
 local f=s.fleet[fid];local d=f.shortage
 local missing=d and d.node==node and d.missing or 0
 f.shortage={node=node,missing=math.min(16,missing+loss),until_hour=s.hour+72}
end
function F.delivery(s,sh,received,seized)
 if sh.route.source==sh.target then return end
 local loss=sh.stranded and sh.amount or seized
 F.release(s,sh.faction,sh.id,"ground",loss>0)
 if not sh.relief or s.factions[sh.faction].headquarters~=sh.target then return end
 local f=s.fleet[sh.faction];local d=f.shortage
 local missing=d and d.node==sh.target and d.missing or 0
 if loss>0 then
  F.disrupt(s,sh.faction,sh.target,loss)
 elseif d and received>0 then
  d.missing=missing-received
  if d.missing<=0 then f.shortage=nil end
 end
end
function F.defense(s,id,node)
 local f=s.fleet[id]
 if not f or not node or s.factions[id].headquarters~=node then return 0,0 end
 local d=f.shortage
 local missing=d and d.node==node and d.until_hour>s.hour and d.missing or 0
 local empty=s.nodes[node].stock<8
 return (missing>=8 or missing>0 and empty) and 2 or (missing>0 or empty) and 1 or 0,missing
end
function F.delay(s,o)
 local level=F.defense(s,o.defender,o.node)
 -- Reserves behind the second perimeter have a shorter run to the objective.
 return level==0 and 0 or math.max(1,2*level-o.phase+1)
end
function F.validate(s)
 local seen={}
 local function validate(t,company)
  for _,v in ipairs(t) do
   assert(type(v.id)=="string" and not seen[v.id] and (v.mode=="ground" or not company and v.mode=="av")
    and v.ready%6==0 and v.ready>s.hour and v.ready<=s.hour+24 and (not v.damaged or v.damaged==true),"vehicle return")
   seen[v.id]=true
  end
 end
 for _,id in ipairs(R.ids) do
  local f=s.fleet[id];local d=f.shortage
  assert(f.hold==0 or f.hold==1,"vehicle reserve")
  assert((f.expanded==nil or f.expanded==true) and (not f.purchase_due or not f.expanded
   and f.purchase_due%6==0 and f.purchase_due>s.hour and f.purchase_due<=s.hour+24),"vehicle purchase")
  assert(not d or s.nodes[d.node] and d.missing>0 and d.missing<=16 and d.missing%1==0
   and d.until_hour%6==0 and d.until_hour>s.hour and d.until_hour<=s.hour+72,"fort shortage")
  validate(f.returning,false)
 end
 for fid,t in pairs(s.logistics.company_returns) do
  assert(s.corporate and W.companies[fid],"company depot");validate(t,true)
 end
 for id in pairs(s.logistics.in_transit) do assert(not seen[id],"truck already returned") end
 for _,sh in pairs(s.logistics.freight) do assert(not seen[sh.id],"operator truck already returned") end
end
return F
