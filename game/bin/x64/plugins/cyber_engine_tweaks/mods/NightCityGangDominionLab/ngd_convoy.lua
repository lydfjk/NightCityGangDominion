-- A road encounter shares the regular combat resolver, clock and field budget.
local F=require("ngd_field")
local B=require("ngd_battle")
local G=require("ngd_mobile")
local V=require("ngd_freight")
local W=require("ngd_corporate")
local K=require("ngd_archetypes")
local X={}
local lanes={"center","left","right"}
local R=require("ngd_registry")
local function clear(s,row,c)
 if not row or row.blocked or not F.gate(c) or not F.at(c,row.node) or s.threats.active or c.lab_sector_loaded~=true
  or c.player_in_vehicle~=false or c.lab_vehicle_control~=true or c.lab_route_verified~=true
  or c.lab_road_verified~=true or c.lab_drop_verified~=true or c.lab_cleanup_verified~=true
  or c.shipment~=row.id or c.from~=row.from or type(c.session_id)~="string" or c.session_id=="" then return false end
 if row.site then
  return c.corp_clear==true and c.existing_guards==0 and
   (c.corp_story=="before" or c.corp_story=="after" or c.corp_story=="clear")
 end
 local n=s.nodes[row.node]
 return n and not n.protected and not s.node_ops[row.node] and not R.nodes[row.node].bastion
end
local function team(roles,prefix)
 local out={}
 for i,role in ipairs(roles) do out[i]={id=prefix..i,role=role} end
 return out
end
local function guards(s,M,row)
 local p=W.registry.companies[row.faction]
 if p then return team({p.guard,p.specialist,"veteran"},"guard"),0,0 end
 local available={}
 local roles=M.roles(s,row.faction,row.node,row.elite and 3 or 1)
 for _,role in ipairs(roles) do available[role]=true end
 local lineup={available.heavy and "heavy" or "veteran",available.netrunner and "netrunner" or "standard"}
 if row.elite then
  lineup[3]=available.elite_max_tier and "elite_max_tier" or available.elite_implant_tier and "elite_implant_tier" or "veteran"
  if available.elite_max_tier and available.elite_implant_tier then lineup[4]="elite_implant_tier" end
 end
 local defenders=team(lineup,"guard")
 local cash,stock=K.price(defenders);local f=s.factions[row.faction]
 if f.cash<cash+12 or f.supply<stock+12 then return team({"veteran","standard"},"guard"),0,0 end
 return defenders,cash,stock
end
local function deploy(s,fid,defenders,n)
 local pool=s.personnel[fid];local detail={}
 for i=1,n do
  local p=table.remove(pool.standby)
  if not p then pool.serial=pool.serial+1;p={id=fid.."_p"..pool.serial,tours=0} end
  detail[p.id]=p
  defenders[#defenders+1]={id=p.id,role=i==1 and "veteran" or "standard"}
 end
 return detail
end
function X.enter(s,M,id,mode,c,start)
 local sh=V.find(s,id);local row=V.describe(s,sh)
 if s.front or not clear(s,row,c) or sh.road or not V.allowed(s,M,sh,mode) then return nil,"convoy unavailable" end
 local defense,cash,stock=guards(s,M,row)
 local rival=V.enemy(s,M,sh)
 local p=W.registry.companies[rival]
 local attack=team(p and (row.detour and {p.specialist,"scout"} or {p.specialist,"scout",p.guard}) or
  (row.risk>=2 and {"scout","veteran","standard","support"} or {"scout","standard","veteran"}),"raider")
 local count=math.min(row.guard,3)
 if row.site then
  stock=#defense
  if s.corporate.companies[row.faction].supply<stock or s.corporate.companies[rival].supply<#attack then
   return nil,"company crews unavailable"
  end
 end
 if F.available(s)<1+#attack+#defense+count or s.field.leases[id..":attack"] or s.field.leases[id..":defense"] then
  return nil,"insufficient road capacity"
 end
 local detail=deploy(s,row.faction,defense,count)
 local a=assert(F.convoy(s,id,"attack",rival,attack,c))
 local d=assert(F.convoy(s,id,"defense",row.faction,defense,c))
 if row.site then
  local companies=s.corporate.companies
  companies[row.faction].supply=companies[row.faction].supply-stock
  companies[rival].supply=companies[rival].supply-#attack
 else
  local f=s.factions[row.faction];f.cash=f.cash-cash;f.supply=f.supply-stock
 end
 local b=start(s,"convoy",id,c)
 b.assist=mode=="escort" and "defense" or "attack"
 b.attack=B.group(a);b.defense=B.group(d)
 local locks=2
 for _,u in ipairs(defense) do
  if u.role=="elite_max_tier" or u.role=="elite_implant_tier" then locks=3 end
 end
 b.road={mode=mode,from=row.from,site=row.site,faction=row.faction,eta=row.eta,amount=row.amount,step=1,lane=lanes[1],detour=row.detour,
  hp=5,repair=1,stop=0,pace=0,locks=locks-(row.tagged and mode=="intercept" and 1 or 0),initial_locks=locks,
  tagged=row.tagged,detail=detail,guard=sh.escort}
 sh.road={mode=mode,result="active",seized=0,casualties={},rival=rival,paid_cash=cash,paid_supply=stock,
  rival_supply=row.site and #attack or 0}
 return b.id
end
function X.scene(s,M,b,c)
 local sh=V.find(s,b.source);local row=V.describe(s,sh)
 if not clear(s,row,c) or row.result~="active" or not V.allowed(s,M,sh,b.road.mode) then return false end
 if not b.attack or not b.defense or not s.field.leases[b.defense.lease] or not s.field.leases[b.defense.lease].truck then return false end
 return not next(b.road.detail) or V.guard(s,sh)~=nil
end
function X.legal(b,k)
 local r,v=b.road,b.v
 local escort=r.mode=="escort"
 local near=v.lane==r.lane
 if k=="drive" then return escort and near end
 if k=="repair" then return escort and near and r.repair>0 and r.hp<5 end
 if k=="stall" then return not escort and near and r.stop==0 and v.hack==0 end
 if k=="unseal" then return not escort and near and r.stop>0 and r.locks>0 end
 if k=="seize" then return not escort and near and r.stop>0 and r.locks==0 end
end
local function observe(s,b,sh,losses)
 for _,e in ipairs(losses) do
  local p=b.road.detail[e.id]
  e.faction=b[e.side].faction;e.tick=b.turn;e.hour=s.hour;e.origin=p and "mobile" or "temporary"
  local ledger=sh.road.casualties
  assert(not ledger[e.id],"duplicate convoy loss")
  ledger[e.id]=e
  if p then
   G.escort_loss(s,sh.escort,sh.id)
   b.road.detail[e.id]=nil
   s.personnel[sh.faction].lost[e.id]=sh.id
  end
  if sh.site and e.faction then
   local f=s.corporate.companies[e.faction];f.losses=f.losses+1
  end
 end
end
local aggression={fire=true,rush=true,hack=true,stall=true}
local function provoke(s,b,sh,k)
 if sh.road.provoked or not aggression[k] then return end
 local enemy=b.assist=="attack" and b.defense.faction or b.attack.faction
 if sh.site then
  W.attack(s.corporate,enemy,b.assist=="attack" and sh.site or nil)
 elseif enemy then
  local profile=s.player.profiles[enemy]
  profile.rep=math.max(-100,profile.rep-3)
 end
 sh.road.provoked=true
end
local function advance(r)
 r.step=r.step+1;r.lane=lanes[r.step];r.pace=0
 return r.step>3
end
function X.turn(s,b,c,cmd)
 local r,k=b.road,cmd.action
 local sh=assert(V.find(s,b.source))
 r.block_route=nil;r.screen_truck=nil;r.restart=nil;r.hit=nil;r.guard_lock=nil
 provoke(s,b,sh,k)
 local smoke=b.v.obscured or k=="smoke"
 observe(s,b,sh,B.round(s,b,cmd))
 if b.v.hp<=0 then return "v_down" end
 if r.mode=="escort" then
  if k=="repair" then r.repair=0;r.hp=math.min(5,r.hp+2) end
  if b.turn%2==0 and B.live(b.attack)>0 and not smoke and not r.screen_truck then
   r.hit=r.block_route and 2 or 1;r.hp=math.max(0,r.hp-r.hit)
  end
  if r.hp==0 then return "breached" end
  if k=="drive" and (not r.block_route or r.screen_truck or smoke) and advance(r) then return "escorted" end
 else
  if k=="stall" and not b.v.counter then r.stop=4
  elseif r.stop>0 then
   if k=="unseal" and not r.guard_lock and not b.cutoff then r.locks=r.locks-1 end
   if k=="seize" then return "intercepted" end
   r.stop=math.max(0,r.stop-(r.restart and 2 or 1))
  else
   r.pace=r.pace+1
   if r.pace==3 and advance(r) then return "convoy_escaped" end
  end
 end
 if b.turn>=18 then return r.mode=="escort" and "breached" or "convoy_escaped" end
end
function X.finish(s,b)
 local why=b.road.verdict
 local sh=assert(V.find(s,b.source));local road=sh.road
 local ids={}
 for id in pairs(b.road.detail) do ids[#ids+1]=id end
 table.sort(ids)
 for _,id in ipairs(ids) do
  local p=b.road.detail[id]
  local pool=s.personnel[sh.faction]
  pool.standby[#pool.standby+1]={id=id,tours=p.tours+(b.turn>0 and 1 or 0)}
 end
 road.result="closed"
 if why=="escorted" then
  road.result=why
  local m=V.contract(s,sh)
  if m then m.observed=s.hour end
 elseif why=="intercepted" then
  road.result=why;road.seized=math.ceil(sh.amount/2)
 elseif why=="breached" or why=="v_down" and road.mode=="escort" then
  road.result="breached";road.seized=math.floor(sh.amount/3)
 end
 return {faction=sh.faction,eta=sh.eta,seized=road.seized,hp=b.road.hp,mode=road.mode}
end
function X.validate(s,b)
 local sh=assert(V.find(s,b.source));local r=b.road;local row=V.describe(s,sh)
 assert(row and row.result=="active" and row.node==b.node and row.from==r.from and row.faction==r.faction
  and r.site==sh.site and r.eta==sh.eta and r.amount==sh.amount and r.mode==sh.road.mode and b.turn<18
  and b.assist==(r.mode=="escort" and "defense" or "attack") and b.defense.faction==r.faction
  and b.attack.faction==sh.road.rival and lanes[r.step] and r.lane==lanes[r.step],"convoy binding")
 for k,max in pairs({hp=5,stop=4,pace=2,locks=3,repair=1}) do
  assert(r[k]>=0 and r[k]<=max and r[k]%1==0,"convoy status")
 end
 assert(not r.verdict and r.hp>0 and (r.initial_locks==2 or r.initial_locks==3) and r.tagged==sh.tagged
  and r.locks<=r.initial_locks-(r.tagged and r.mode=="intercept" and 1 or 0)
  and (r.mode=="intercept" or r.stop==0 and r.locks==r.initial_locks),"convoy stage")
 local detail=0
 for _,side in ipairs({"attack","defense"}) do
  local n=0
  for _,u in ipairs(b[side].units) do
   local loss=sh.road.casualties[u.id]
   assert((loss~=nil)==(u.hp==0),"convoy casualty mismatch")
   if loss then n=n+1;assert(loss.side==side and loss.role==u.role,"convoy casualty") end
   if r.detail[u.id] then detail=detail+1;assert(side=="defense" and u.hp>0,"invalid road detail") end
  end
  assert(n==b.losses[side],"convoy total losses")
 end
 for _ in pairs(r.detail) do detail=detail-1 end
 assert(detail==0 and (not next(r.detail) or V.guard(s,sh)),"unbound road detail")
end
return X
