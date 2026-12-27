-- Tactical scenes at synthetic loading yards. The same order binds
-- surveillance, guards, stock and the later convoy.
local B=require("ngd_battle")
local F=require("ngd_field")
local S=require("ngd_supply")
local W=require("ngd_corporate")
local K=require("ngd_archetypes")
local D={}
local lanes={"left","center","right"}
local routes={{"left","right","center"},{"right","center","left"},{"center","left","right"}}
local function step(r,turn)return lanes[(turn*r.direction)%3+1] end
local objectives={gate="left",cargo="right",exit="center"}
local function clear(s,p,c)
 if not F.gate(c) or not F.at(c,p.node) or c.lab_depot_verified~=true or c.lab_sector_loaded~=true
  or c.lab_cleanup_verified~=true or c.order~=p.id or c.player_in_vehicle~=false or type(c.session_id)~="string"
  or c.session_id=="" or s.threats.active then return false end
 if not p.site then return true end
 return c.corp_clear==true and c.existing_guards==0 and
  (c.corp_story=="clear" or c.corp_story=="before" or c.corp_story=="after")
end
local function roster(s,M,p)
 local team={}
 local function add(role)team[#team+1]={id="sentry"..(#team+1),role=role} end
 if p.site then
  local r=W.registry.companies[p.owner];local f=s.corporate.companies[p.owner]
  add(r.guard);add("veteran");add(r.specialist)
  if not p.intel and f.supply>=12 then add("support") end
  if f.supply>=#team+4 then return team,f,0,#team end
 else
  local f=s.factions[p.owner];local roles=M.roles(s,p.owner,p.node,3);local use={}
  for _,role in ipairs(roles) do use[role]=true end
  add(use.heavy and "heavy" or "standard");add("veteran")
  add(use.elite_max_tier and "elite_max_tier" or use.elite_implant_tier and "elite_implant_tier" or "scout")
  if not p.intel then add(use.netrunner and "netrunner" or "support") end
  local cash,supply=K.price(team)
  if f.cash>=cash+10 and f.supply>=supply+8 then return team,f,cash+2,supply+1 end
  if f.cash>=4 and f.supply>=3 then
   team={};add("standard");add("veteran");return team,f,2,1
  end
 end
end
function D.enter(s,M,id,mode,c,confirm,start)
 local p=S.find(s,id)
 if s.front or not S.available(s,p) or not clear(s,p,c) or confirm~=true or
  not (mode=="watch" and not p.watched and not p.attempted or mode=="raid" and S.can_raid(s,M,p)) then
  return nil,"depot unavailable"
 end
 local g
 if mode=="raid" then
  local team,f,cash,supply=roster(s,M,p)
  if not team then return nil,"guard duty unfunded" end
  local l,why=F.depot(s,id,p.owner,team,c)
  if not l then return nil,why end
  f.supply=f.supply-supply
  if not p.site then
   f.cash=f.cash-cash
   local profile=s.player.profiles[p.owner];profile.rep=math.max(-100,profile.rep-5)
  else W.attack(s.corporate,p.owner,p.node) end
  p.attempted=true;p.paid_cash=cash;p.paid_supply=supply;g=B.group(l)
 else p.watched=true end
 local b=start(s,"depot",id,c)
 b.story=p.site and c.corp_story or nil
 b.defense=g
 b.storage={mode=mode,owner=p.owner,site=p.site,progress=0,alarm=0,patrol=lanes[1],
  goal=mode=="watch" and "watch" or p.intel and "cargo" or "gate",informed=p.intel}
 if mode=="watch" then
  local index=tonumber(p.id:match("%d+$"))
  b.storage.route=1+(index-1)%3
  b.storage.direction=index%2==0 and 1 or -1
  b.storage.next=routes[b.storage.route][1]
 elseif p.intel then b.v.obscured=true end
 return b.id
end
function D.scene(s,M,b,c)
 local p=S.find(s,b.source)
 return S.available(s,p) and clear(s,p,c) and b.storage.owner==p.owner and (not p.site or b.story==c.corp_story) and
  (b.storage.mode=="watch" or S.can_raid(s,M,p,true))
end
local function contested(b)
 if b.v.obscured then return false end
 for _,u in ipairs(b.defense.units) do
  if u.hp>0 and not u.left and not u.jammed and u.lane==b.v.lane then return true end
 end
 return false
end
function D.legal(b,cmd)
 local r,k=b.storage,cmd.action
 if k=="leave" or k=="move" then return end
 if r.mode=="watch" then return k=="wait" or k=="scan" and b.v.lane==r.next end
 if k=="override" or k=="break_lock" then
  return r.goal=="cargo" and r.locked~=nil and b.v.lane=="right"
   and (k=="override" and b.v.hack==0 or k=="break_lock" and b.v.ammo>0)
 end
 local goal=({unlock="gate",loot="cargo",wreck="cargo",extract="exit"})[k]
 if goal then
  return r.goal==goal and b.v.lane==objectives[goal] and not contested(b)
   and (goal~="cargo" or not r.locked and cmd.confirm==true)
 end
end
function D.turn(s,b,c,cmd)
 local r,k=b.storage,cmd.action
 local p=assert(S.find(s,b.source))
 if r.mode=="watch" then
  if k=="move" then b.v.lane=cmd.lane
  elseif k=="scan" then
   if b.v.lane==r.patrol then r.alarm=r.alarm+1 else r.progress=r.progress+1 end
  end
  r.patrol=step(r,b.turn);r.next=routes[r.route][r.progress+1]
  if r.progress==3 then
   p.intel=true;s.supply_ops.scouted=s.supply_ops.scouted+1
   r.depart=p.depart;r.amount=p.amount;r.target=p.target
   return "schedule"
  end
  if b.turn>=10 or r.alarm>=2 then return "spotted" end
  return
 end
 for _,e in ipairs(B.round(s,b,cmd)) do
  assert(not p.losses[e.id],"duplicate guard loss")
  p.losses[e.id]={role=e.role,id=e.id,tick=b.turn,origin="temporary"}
  if p.site then
   local f=s.corporate.companies[p.owner];f.losses=f.losses+1
  end
 end
 if b.v.hp<=0 then return "v_down" end
 if not b.cutoff then
  if k=="unlock" then r.goal="cargo"
  elseif k=="break_lock" or k=="override" and not b.v.counter then r.locked=nil
  elseif k=="loot" or k=="wreck" then r.choice=k;r.goal="exit"
  elseif k=="extract" then
   r.extracting=true
   r.lost=S.raid(s,p,r.choice)
   r.extracting=nil
   return r.choice=="loot" and "looted" or "wrecked"
  end
 end
 if b.turn>=18 then return "expired" end
end
function D.validate(s,b)
 local p=assert(S.find(s,b.source));local r=b.storage
 assert(p.node==b.node and p.owner==r.owner and r.site==p.site and not b.attack and not b.assist and
  not r.lost and not r.depart and not r.extracting and not b.phase and p.depart>s.hour,"depot binding")
 assert(not p.site or b.story=="before" or b.story=="after" or b.story=="clear","depot story phase")
 if r.mode=="watch" then
  assert(p.watched and not p.intel and not p.attempted and r.goal=="watch" and not b.defense
   and b.turn<10 and r.progress%1==0 and r.next and routes[r.route][r.progress+1]==r.next
   and (r.direction==1 or r.direction==-1) and r.patrol==step(r,b.turn)
   and (r.alarm==0 or r.alarm==1),"surveillance progress")
 else
  assert(r.mode=="raid" and p.attempted and r.informed==p.intel and b.defense.faction==p.owner
   and b.turn<18 and objectives[r.goal] and (r.goal=="exit")==(r.choice~=nil)
   and (not r.choice or r.choice=="loot" or r.choice=="wreck"),"raid progress")
  local n=0
  local lock=false
  for _,u in ipairs(b.defense.units) do
   if r.locked==u.id then lock=true end
   local e=p.losses[u.id]
   assert((u.hp==0)==(e~=nil) and (not e or e.role==u.role and e.id==u.id),"guard loss")
   if e then n=n+1 end
  end
  assert(n==b.losses.defense and (not r.locked or lock and b.actions.secure_cargo==1
   and not r.informed and r.goal~="exit"),"guard losses or lock")
 end
end
return D
