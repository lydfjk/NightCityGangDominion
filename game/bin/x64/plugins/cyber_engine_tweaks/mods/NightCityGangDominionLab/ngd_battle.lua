-- Turn resolver for the laboratory. Both sides use the same tactical planner
-- and commit decisions before damage. No actors or machine-specific state.
local F=require("ngd_field")
local B={}
local lanes={"left","center","right"}
local damage={standard=5,veteran=5,heavy=7,elite_max_tier=7,elite_implant_tier=7,netrunner=4,
 command_guard=5,support=4,scout=4}
local function next_lane(lane)
 return lane=="left" and "center" or lane=="center" and "right" or "left"
end
function B.player()
 return {hp=100,ammo=6,lane="center",cover=true,meds=2,smoke=2,hack=0}
end
function B.group(l)
 local g={lease=l.id,faction=l.faction,wave=l.wave_id,units={}}
 for i,r in ipairs(l.tactical.roster) do
  g.units[i]={id=r.id,role=r.role,lane=lanes[(i-1)%3+1],hp=100,ammo=6,cover=false}
 end
 return g
end
local function up(u)return u and u.hp>0 and not u.left end
function B.live(g)
 local n=0
 if g then for _,u in ipairs(g.units) do if up(u) then n=n+1 end end end
 return n
end
local function pick(g)
 local best,score
 if g then
  for _,u in ipairs(g.units) do
   if up(u) then
    local s=u.hp+(u.cover and 30 or 0)-(u.role=="netrunner" and 12 or 0)
    if not best or s<score then best=u;score=s end
   end
  end
 end
 return best
end
function B.target(b,id)
 local g=b.assist=="defense" and b.attack or b.defense
 if not id then return pick(g) or pick(b.rearguard) end
 if g then for _,u in ipairs(g.units) do if u.id==id and up(u) then return u end end end
 if b.rearguard then for _,u in ipairs(b.rearguard.units) do if u.id==id and up(u) then return u end end end
end
local function plan(s,b,side,target,action)
 local g=b[side]
 if not g or B.live(g)==0 then return {} end
 local l=s.field.leases[g.lease]
 local visible=target~=nil
 local obs={tick=l.tactical.last_tick+1,scene_verified=true,synthetic=true,protected=false,
  target_visible=visible,units={}}
 if visible then obs.target_action=action;obs.target_lane=target.lane end
 if target==b.v and b.exposed_objective and not target.cover then obs.exposed_objective=true end
 if b.kind=="depot" then
  obs.depot_lane=({gate="left",cargo="right",exit="center"})[b.storage.goal]
  if visible and b.storage.goal=="gate" and not b.storage.locked then obs.secure_cargo=true end
 elseif b.kind=="convoy" then
  obs.truck={side=side,lane=b.road.lane,stopped=b.road.stop>0,exposed=b.turn%2==0 and b.road.mode=="escort"}
 end
 for _,u in ipairs(g.units) do
  local live=up(u)
  local move=live and not u.pinned
  local armed=live and u.ammo>0 and not u.jammed
  local alternate=move and visible and target.lane==u.lane and (target.cover or action=="relocate"
   or action=="rush" and u.role=="elite_implant_tier")
  obs.units[u.id]={alive=live,hp=live and u.hp/100 or 0,ammo=u.ammo/6,lane=u.lane,in_cover=u.cover,
   suppressed=u.pinned==true,can_engage=visible and armed,can_move=move,can_cover=live,can_support=live and not u.jammed,
   can_reload=live,can_retreat=move,can_interfere=armed and visible and u.role=="netrunner",
   reposition_lane=alternate and next_lane(u.lane) or nil,reposition_cover=alternate and true or nil}
 end
 local p=assert(F.plan(s,g.lease,obs))
 if p.maneuver then b.maneuvers=b.maneuvers+1 end
 return p.actions
end
local function byid(g,id)
 for _,u in ipairs(g.units) do if u.id==id then return u end end
end
-- Effects depend on actual available ammo and observed lanes. Interference
-- counters a hack this turn. A support order protects its designated partner.
local function execute(b,g,actions,target,hits)
 for _,v in ipairs(actions) do
  local u=byid(g,v.unit)
  local k=v.action;b.actions[k]=(b.actions[k] or 0)+1
  u.last_action=k
  u.partner=k=="support" and v.target or nil
  u.aimed_at_v=target==b.v and (k=="pressure" or k=="interfere" or k=="intercept" or k=="engage") or nil
  if k=="reload" then u.ammo=6
  elseif k=="secure_cargo" then
   b.storage.locked=u.id
  elseif k=="guard_lane" then
   u.lane=v.target;u.cover=true;u.burst=u.role=="elite_implant_tier" or nil
  elseif k=="cutoff" and target==b.v and u.ammo>0 then
   u.ammo=u.ammo-1;u.aimed_at_v=true;b.cutoff=u.id
  elseif k=="restart" or k=="screen_truck" or k=="block_route" or k=="guard_lock" then
   u.ammo=u.ammo-1
   b.road[k]=u.id
   if k=="block_route" then u.lane=v.target;u.cover=false
   elseif k=="screen_truck" or k=="guard_lock" then u.cover=true end
  elseif k=="take_cover" or k=="brace" or k=="regroup" then u.cover=true
  elseif k=="search" or k=="burst_move" or k=="reposition" then
   u.lane=v.target;u.cover=k~="search";u.burst=k=="burst_move"
  elseif k=="withdraw" then u.left=true
  elseif k=="support" then
   local ally=byid(g,v.target)
   if up(ally) then
    ally.cover=true;ally.guarded=true
    if (u.role=="command_guard" or u.role=="elite_max_tier") and u.hp>=65 and ally.hp<55 then
     ally.protector=u.id
    end
   end
  elseif k=="interfere" and target and u.ammo>0 then
   target.counter=true;u.ammo=u.ammo-1
  elseif (k=="engage" or k=="intercept" or k=="pressure") and target and u.ammo>0 then
   u.ammo=u.ammo-1
   hits[#hits+1]={from=u,to=target,base=damage[u.role],pin=k=="pressure"}
  end
 end
end
local function reset(g)
 if not g then return end
 for _,u in ipairs(g.units) do u.pinned=nil;u.guarded=nil;u.counter=nil;u.jammed=nil;u.burst=nil;u.protector=nil end
end
local function apply(hits)
 for _,h in ipairs(hits) do
  local v=h.to
  local mult=v.cover and (v.lane==h.from.lane and .48 or .73) or 1
  if v.guarded then mult=mult*.7 end
  if h.pin then v.pinned=true;mult=mult*.85 end
  h.amount=math.max(1,math.floor(h.base*mult+.5))
 end
 for _,h in ipairs(hits) do h.to.hp=math.max(0,h.to.hp-h.amount) end
end
local function cover_action(target)return target and target.cover and "cover" or "engage" end
function B.round(s,b,cmd)
 local v=b.v
 b.cutoff=nil
 local yard=b.kind=="depot" and ({unlock=true,loot=true,wreck=true,extract=true})[cmd.action]
 b.exposed_objective=cmd.action=="use" or cmd.action=="unseal" or yard or nil
 b.screened=nil
 local selected=B.target(b,cmd.target)
 local original_lane=selected and selected.lane
 local involved=b.kind~="clash" or b.assist
 local hidden=cmd.action=="smoke" or cmd.action=="hide" or v.obscured and cmd.action~="fire" and cmd.action~="rush" and cmd.action~="break_lock"
 v.obscured=nil
 if v.blackout then
  if hidden and v.blackout>1 then
   v.blackout=v.blackout-1;v.obscured=true
  else v.blackout=nil end
 end
 local target=pick(b.defense) or pick(b.rearguard)
 local victim=pick(b.attack)
 local arriving=pick(b.support)
 if arriving and (not victim or arriving.hp+(arriving.cover and 30 or 0)<victim.hp+(victim.cover and 30 or 0)) then
  victim=arriving
 end
 if involved and not hidden then
  if b.assist=="defense" then
   if not target or b.turn%3~=0 then target=v end
  elseif not victim or b.turn%3~=0 then victim=v end
 end
 local observed=({move="relocate",heal="heal",hack="hack",override="hack",stall="hack",cover="cover",rush="rush"})[cmd.action] or "engage"
 local atk=plan(s,b,"attack",target,target==v and observed or cover_action(target))
 local support_target=pick(b.rearguard) or target
 local support=plan(s,b,"support",support_target,cover_action(support_target))
 local def=plan(s,b,"defense",victim,victim==v and observed or cover_action(victim))
 if b.exposed_objective then
  for _,a in ipairs(def) do if a.action=="cutoff" then b.exposed_objective=nil;break end end
 end
 local rear=plan(s,b,"rearguard",victim,victim==v and observed or cover_action(victim))
 b.exposed_objective=nil
 reset(b.attack);reset(b.support);reset(b.defense);reset(b.rearguard)
 local hits={}
 local suppressed=v.pinned
 v.counter=nil;v.pinned=nil
 execute(b,b.attack,atk,target,hits)
 execute(b,b.support,support,support_target,hits)
 execute(b,b.defense,def,victim,hits)
 execute(b,b.rearguard,rear,victim,hits)
 local k=cmd.action
 -- An anticipated hack may draw interference even if V chose another action.
 if k~="hack" and k~="stall" and k~="override" then v.counter=nil end
 if k=="fire" or k=="rush" then
  local enemy=selected
  -- A shield order was chosen from the previous injury, before V's target
  -- was applied. Transfer this shot once, never duplicate its damage.
  if k=="fire" and enemy.protector then
   local g=b.assist=="defense" and b.attack or b.defense
   if b.rearguard and byid(b.rearguard,enemy.id)==enemy then g=b.rearguard end
   enemy=assert(byid(g,enemy.protector))
   b.screened=enemy.id
  end
  if k=="rush" then v.lane=original_lane end
  if k=="rush" and enemy.burst and enemy.lane~=original_lane then
   b.evaded=enemy.id;b.evasions=(b.evasions or 0)+1
  else
   hits[#hits+1]={from=v,to=enemy,base=(k=="rush" and 110 or 77)*(suppressed and .7 or 1)}
  end
  v.ammo=v.ammo-1;v.cover=false
 elseif k=="break_lock" then v.ammo=v.ammo-1;v.cover=false
 elseif k=="disrupt" or k=="stall" or k=="override" then v.hack=4;v.cover=false
 elseif k=="hack" then
  v.hack=4
  if not v.counter then
   local u=selected
   u.jammed=true;u.pinned=true;u.cover=false
   hits[#hits+1]={from=v,to=u,base=54}
  end
 elseif k=="move" then v.lane=cmd.lane;v.cover=true
 elseif k=="reload" then v.ammo=6
 elseif k=="cover" or k=="hide" then v.cover=true
 elseif k=="smoke" then v.smoke=v.smoke-1;v.cover=true;v.obscured=true
 elseif k=="heal" then
  -- A visible suppressing volley can interrupt a heal. Smoke and diversion
  -- protect the action, and neither consumes an additional turn of firing.
  local interrupted=false
  for _,h in ipairs(hits) do if h.to==v and h.pin then interrupted=true end end
  if not interrupted then v.meds=v.meds-1;v.hp=math.min(100,v.hp+50) end
  b.interrupted=interrupted
 elseif k=="use" or yard then v.cover=false end
 v.hack=math.max(0,v.hack-1)
 local before=v.hp
 apply(hits)
 b.received=before-v.hp
 local fallen={}
 for _,slot in ipairs({"attack","support","defense","rearguard"}) do
  local g=b[slot]
  local side=slot=="rearguard" and "defense" or slot=="support" and "attack" or slot
  if g then for _,u in ipairs(g.units) do
   if u.hp==0 and not u.fallen then
    u.fallen=true;b.losses[side]=b.losses[side]+1
    fallen[#fallen+1]={lease=g.lease,id=u.id,side=side,role=u.role}
   end
  end end
 end
 return fallen
end
function B.validate(s,g)
 local l=s.field.leases[g.lease]
 assert(l and l.status=="reserved" and l.faction==g.faction and l.wave_id==g.wave and #g.units==l.units,"battle group binding")
 for i,u in ipairs(g.units) do
  local r=l.tactical.roster[i]
  assert(u.id==r.id and u.role==r.role and damage[u.role] and u.hp>=0 and u.hp<=100 and u.hp%1==0
   and u.ammo>=0 and u.ammo<=6 and u.ammo%1==0 and type(u.cover)=="boolean" and
   (u.lane=="left" or u.lane=="right" or u.lane=="center") and (u.hp==0)==(u.fallen==true),"battle unit")
 end
end
return B
