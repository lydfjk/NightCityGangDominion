-- Corporate control means a site security contract, never legal ownership
-- of a district. This optional layer uses the same six-hour campaign clock.
local R=require("ngd_corp_registry")
local W={registry=R}
local function integer(n,hi)
 return type(n)=="number" and n>=0 and n%1==0 and n<=(hi or 1e9)
end
local function log(w,kind,id,site,other)
 w.history[#w.history+1]={hour=w.hour,kind=kind,company=id,site=site,other=other}
 if #w.history>48 then table.remove(w.history,1) end
end
function W.new(hour)
 local w={version=1,hour=hour,companies={},sites={},history={},cooldown=0,receipt=0}
 for _,id in ipairs(R.ids) do
  local p=R.companies[id]
  w.companies[id]={supply=p.budget,heat=0,attacks=0,waves=0,due=0,expires=0,losses=0}
 end
 for key,p in pairs(R.sites) do
  w.sites[key]={operator=p.home,guards=p.capacity,contract=0,offline=0}
 end
 return w
end
function W.enable(s)
 if s.corporate or not s.lab_only or s.front then return nil,"campaign busy or already enabled" end
 s.corporate=W.new(s.hour)
 return true
end
local function clear(f)
 f.heat=0;f.due=0;f.expires=0
end
-- A single receipt per incident, never per bullet. A new incident cannot
-- postpone a pending response. Defending against a pursuit is not a new raid.
function W.attack(w,id,site)
 local f=w.companies[id]
 if not f or site and (not w.sites[site] or w.sites[site].operator~=id) then return end
 if f.heat==0 then f.due=w.hour+12;f.waves=0 end
 f.attacks=f.attacks+1;f.heat=math.min(5,f.heat+1)
 f.expires=w.hour+36+12*f.heat
 log(w,"attack",id,site)
 return f.heat
end
function W.due(w)
 if w.hour<w.cooldown then return end
 local selected,earliest
 for _,id in ipairs(R.ids) do
  local f=w.companies[id]
  if f.heat>0 and w.hour>=f.due and f.supply>=4 and (not earliest or f.due<earliest) then
   selected,earliest=id,f.due
  end
 end
 if not selected then return end
 local f=w.companies[selected]
 local size=math.min(5,2+math.floor(f.heat/2)+math.min(1,math.floor(f.waves/2)),math.floor(f.supply/2))
 return selected,f.waves%2==0 and "agents" or "mercs",size
end
-- Dispatch only after a complete group has been reserved.
function W.dispatch(w,id,kind,n)
 local target,team,limit=W.due(w)
 if not target or id~=target or team~=kind or not integer(n,limit) or n<1 then return end
 local f=w.companies[id]
 f.waves=f.waves+1;f.supply=f.supply-2*n
 f.due=w.hour+(f.heat>=3 and 12 or 18);w.cooldown=w.hour+6
 log(w,kind,id)
 return true
end
function W.finish(w,site,action,sponsor)
 local a=w.sites[site]
 local id=a.operator
 local f=w.companies[id]
 if action=="erase" then
  clear(f)
 elseif action=="sabotage" then
  a.offline=w.hour+24;f.supply=math.max(0,f.supply-12)
 elseif action=="transfer" then
  assert(sponsor==R.companies[id].rival and a.guards==0)
  a.operator=sponsor;a.contract=sponsor==R.sites[site].home and 0 or w.hour+72
  a.guards=1;a.offline=0
 else error("invalid corporate objective") end
 if action=="transfer" or action=="sabotage" then a.revision=(a.revision or 0)+1 end
 log(w,action,id,site,sponsor)
end

function W.step(w,ai,freight)
 w.hour=w.hour+6
 for _,id in ipairs(R.ids) do
  local f=w.companies[id]
  if f.heat>0 and w.hour>=f.expires then clear(f);log(w,"expired",id) end
  f.supply=math.min(R.companies[id].budget,f.supply+1)
 end
 for _,key in ipairs(R.order) do
  local a,p=w.sites[key],R.sites[key]
  if a.contract>0 and w.hour>=a.contract then
   log(w,"returned",p.home,key,a.operator)
   a.operator=p.home;a.contract=0;a.guards=0
   a.revision=(a.revision or 0)+1
  end
  local f=w.companies[a.operator]
  if a.offline<=w.hour then
   a.offline=0
   local trip=freight and freight[key]
   if trip and trip.faction==a.operator and trip.revision==(a.revision or 0) then
    trip.funded=trip.funded+2
   else
    f.supply=math.min(R.companies[a.operator].budget,f.supply+2)
   end
  end
  -- A skeleton shift still secures a damaged facility. No instant respawn.
  if a.guards<p.capacity and (a.offline==0 or a.guards==0) and f.supply>=1 then
   a.guards=a.guards+1;f.supply=f.supply-1
  end
 end
 -- One funded proxy clash per day, no autonomous transfers or heat on V.
 if ai and w.hour%24==0 then
  local key=R.order[1+(w.hour/24-1)%#R.order]
  local a=w.sites[key]
  local id=R.companies[a.operator].rival
  local attacker,defender=w.companies[id],w.companies[a.operator]
  if attacker.supply>=10 and defender.supply>=6 and a.guards>=2 and a.offline==0 then
   attacker.supply=attacker.supply-4
   if attacker.supply>defender.supply/2+a.guards*2 then
    a.guards=a.guards-1;defender.losses=defender.losses+1;defender.supply=defender.supply-4
   else
    attacker.losses=attacker.losses+1;defender.supply=defender.supply-2
   end
   log(w,"clash",id,key,a.operator)
  end
 end
end
local events={clash=true,attack=true,returned=true,agents=true,mercs=true,expired=true,erase=true,sabotage=true,transfer=true}
function W.validate(w,hour)
 assert(w.version==1 and w.hour==hour and integer(hour) and hour%6==0 and integer(w.receipt)
  and integer(w.cooldown,hour+6) and w.cooldown%6==0 and #w.history<=48,"corporate clock")
 for id in pairs(w.companies) do assert(R.companies[id],"unknown company") end
 for key in pairs(w.sites) do assert(R.sites[key],"unknown site") end
 local previous=0
 for _,e in ipairs(w.history) do
  assert(events[e.kind] and R.companies[e.company] and integer(e.hour,hour) and e.hour>=previous and e.hour%6==0
   and (e.site==nil or R.sites[e.site]) and (e.other==nil or R.companies[e.other]),"corporate history")
  previous=e.hour
 end
 for id,p in pairs(R.companies) do
  local f=w.companies[id]
  assert(integer(f.supply,p.budget) and integer(f.heat,5) and integer(f.waves) and integer(f.attacks)
   and f.attacks>=f.heat and integer(f.losses) and integer(f.due,hour+18) and integer(f.expires,hour+96)
   and f.due%6==0 and f.expires%6==0 and (f.heat==0 and f.due==0 and f.expires==0
    or f.heat>0 and f.due>0 and f.expires>hour),"invalid contract")
 end
 for key,p in pairs(R.sites) do
  local a=w.sites[key]
  assert(R.companies[a.operator] and integer(a.revision or 0) and integer(a.guards,p.capacity) and integer(a.contract,hour+72)
   and (a.operator==p.home and a.contract==0 or a.operator~=p.home and a.contract>hour)
   and integer(a.offline,hour+24) and (a.offline==0 or a.offline>hour)
   and a.contract%6==0 and a.offline%6==0,"invalid garrison")
 end
end
return W
