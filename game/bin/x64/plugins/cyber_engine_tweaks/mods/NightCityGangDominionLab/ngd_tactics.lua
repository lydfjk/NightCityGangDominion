-- Engine-independent, original tactical planner. All action names are synthetic game intents.
-- It reads verified observations only. No health, damage, aim, movement or NPC changes.
local A={MAX_UNITS=64,MAX_MEMORY=5}
local profiles={
 ML={style="cybernetic_pressure",bias="advance",nerve=.22},TC={style="coordinated_mobility",bias="reposition",nerve=.27},
 VA={style="team_cohesion",bias="support",nerve=.30},["6S"]={style="disciplined_defense",bias="hold",nerve=.27},
 AN={style="close_pressure",bias="advance",nerve=.22},VB={style="network_disruption",bias="interfere",nerve=.31},
 MX={style="protective_defense",bias="hold",nerve=.36},SC={style="opportunistic_crew",bias="reposition",nerve=.35},
 WR={style="roving_pressure",bias="advance",nerve=.30},AL={style="convoy_cohesion",bias="support",nerve=.37},
 BG={style="organized_security",bias="hold",nerve=.23},ambient={style="loose_crew",bias="reposition",nerve=.43}
}
for id,p in pairs(require("ngd_corp_registry").companies) do profiles[id]=p.tactics end
A.profiles=profiles
local K=require("ngd_archetypes")
A.valid_role=K.valid
local patterns={none=true,engage=true,cover=true,rush=true,hack=true,relocate=true,heal=true}
local function finite(v)return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function integer(x,lo,hi)return finite(x) and x%1==0 and x>=lo and x<=hi end
local function norm(x)return finite(x) and x>=0 and x<=1 end
local function key(x)return type(x)=="string" and #x>=1 and #x<=40 and x:match("^[%w_-]+$")~=nil end
function A.roster(eligible,n,phase)
 assert(integer(n,1,A.MAX_UNITS) and integer(phase,1,4),"roster size/phase")
 local allowed={};for _,r in ipairs(eligible or {})do if K.valid(r) then allowed[r]=true end end
 local order={"standard"}
 if phase==4 and allowed.command_guard then table.insert(order,1,"command_guard") end
 if allowed.heavy then order[#order+1]="heavy" end
 if allowed.netrunner then order[#order+1]="netrunner" end
 if phase>=2 and allowed.elite_max_tier then order[#order+1]="elite_max_tier" end
 if phase>=3 and allowed.elite_implant_tier then order[#order+1]="elite_implant_tier" end
 if n>=4 then order[#order+1]="support" end
 if n>=5 then order[#order+1]="scout" end
 local out={};for i=1,n do out[i]={id=string.format("u%02d",i),role=order[i] or "standard"}end
 return out
end
-- First slots matter when other encounters already use the field budget.
-- Keep the command post guard, then give scarce late-wave slots to specialists.
-- Older paid waves retain their original order and equipment price.
function A.wave_roster(roles,n,phase,layout)
 local team=A.roster(roles,n,phase)
 if not layout then return team end
 assert(layout==2,"unknown wave layout")
 if phase<3 then return team end
 local allowed={}
 for _,role in ipairs(roles) do allowed[role]=true end
 local order={}
 for _,role in ipairs({"command_guard","elite_implant_tier","elite_max_tier","heavy","netrunner"}) do
  if allowed[role] and (role~="command_guard" or phase==4) then order[#order+1]=role end
 end
 -- Keep a line fighter before adding extra specialists in larger formations.
 if #order>=3 then table.insert(order,order[1]=="command_guard" and 4 or 3,"standard")
 else order[#order+1]="standard" end
 if n>=4 then order[#order+1]="support" end
 if n>=5 then order[#order+1]="scout" end
 for i,u in ipairs(team) do u.role=order[i] or "standard" end
 return team
end
function A.new(roster,opt)
 opt=opt or {};local fid=opt.faction or "ambient";local level=opt.level or 2;local phase=opt.phase or 1
 assert(profiles[fid] and integer(level,1,3) and integer(phase,1,4),"tactical configuration")
 local a={roster={},faction=fid,level=level,phase=phase,mode=opt.mode or "coordinated",objective=opt.objective or "hold",last_tick=0,
  pattern="none",pattern_count=0,last_seen_tick=0,observed=false,cooldowns={},orders=0}
 assert((a.mode=="coordinated" or a.mode=="baseline") and (a.objective=="hold" or a.objective=="raid" or a.objective=="patrol"),"tactical mode/objective")
 assert(type(roster)=="table" and #roster>=1 and #roster<=A.MAX_UNITS,"roster")
 local used={};for i,u in ipairs(roster)do assert(key(u.id) and K.valid(u.role) and not used[u.id],"roster unit");used[u.id]=true;a.roster[i]={id=u.id,role=u.role};a.cooldowns[u.id]={interfere=0,regroup=0,reposition=0}end
 return a
end
function A.validate(a)
 assert(not a.next_cutoff or integer(a.next_cutoff,1,a.last_tick+4),"invalid objective cooldown")
 assert(not a.next_rotation or integer(a.next_rotation,1,a.last_tick+4),"invalid guard cooldown")
 assert(type(a)=="table" and profiles[a.faction] and integer(a.level,1,3) and integer(a.phase,1,4) and (a.mode=="coordinated" or a.mode=="baseline") and (a.objective=="hold" or a.objective=="raid" or a.objective=="patrol"),"AI config")
 assert(integer(a.last_tick,0,1e9) and integer(a.last_seen_tick,0,a.last_tick) and integer(a.pattern_count,0,12) and patterns[a.pattern] and type(a.observed)=="boolean" and (not a.last_lane or key(a.last_lane)) and integer(a.orders,0,1e9),"AI memory")
 assert(type(a.roster)=="table" and #a.roster>=1 and #a.roster<=A.MAX_UNITS and type(a.cooldowns)=="table","AI roster")
 local seen={};for _,u in ipairs(a.roster)do assert(key(u.id) and K.valid(u.role) and not seen[u.id],"AI duplicate");seen[u.id]=true
  local c=a.cooldowns[u.id];assert(c and integer(c.interfere,0,1e9) and integer(c.regroup,0,1e9) and integer(c.reposition,0,1e9) and integer(c.special or 0,0,1e9+6) and integer(c.pressure or 0,0,1e9+3),"AI cooldown")
 end
 for id in pairs(a.cooldowns)do assert(seen[id],"orphan AI cooldown")end;return true
end
-- Each unit provides explicit affordances. Unknown state rejects the full frame, not guessed.
local bools={"alive","in_cover","suppressed","can_engage","can_move","can_cover","can_support","can_reload","can_interfere","can_retreat"}
local function observations(a,o)
 if type(o)~="table" or o.synthetic~=true or o.scene_verified~=true or o.protected~=false or not integer(o.tick,a.last_tick+1,1e9)
  or type(o.target_visible)~="boolean" or type(o.units)~="table" then return false,"unverified/stale observation" end
 if o.target_visible and (not key(o.target_lane) or not patterns[o.target_action]) then return false,"missing observed target" end
 if not o.target_visible and (o.target_lane~=nil or o.target_action~=nil) then return false,"hidden target state forbidden" end
 if o.exposed_objective~=nil and (not o.target_visible or o.exposed_objective~=true) then return false,"unobserved interaction" end
 if o.secure_cargo~=nil and (o.secure_cargo~=true or o.depot_lane~="left" or not o.target_visible) then
  return false,"invalid cargo alarm"
 end
 if o.depot_lane~=nil and (o.truck or o.depot_lane~="left" and o.depot_lane~="right" and o.depot_lane~="center") then
  return false,"invalid guard sector"
 end
 if o.truck and (type(o.truck)~="table" or (o.truck.side~="attack" and o.truck.side~="defense")
  or (o.truck.lane~="left" and o.truck.lane~="right" and o.truck.lane~="center")
  or type(o.truck.stopped)~="boolean" or type(o.truck.exposed)~="boolean") then return false,"invalid truck" end
 local seen={};for _,r in ipairs(a.roster)do
  local u=o.units[r.id];if type(u)~="table" or not norm(u.hp) or not norm(u.ammo) or not key(u.lane) then return false,"invalid unit observation"end
  for _,b in ipairs(bools)do if type(u[b])~="boolean" then return false,"unknown unit affordance"end end
  if u.alive~=(u.hp>0) or u.can_engage and not o.target_visible or u.can_interfere and (not o.target_visible or r.role~="netrunner") then return false,"inconsistent observation"end
  if u.reposition_lane~=nil and (not key(u.reposition_lane) or not u.can_move or u.reposition_lane==u.lane or type(u.reposition_cover)~="boolean") then return false,"unverified reposition"end
  if u.reposition_lane==nil and u.reposition_cover~=nil then return false,"orphan reposition affordance"end
  seen[r.id]=true
 end
 for id in pairs(o.units)do if not seen[id] then return false,"unknown unit" end end
 return true
end
A.observations=observations
local function assign(cmd,u,action,target)
 cmd[#cmd+1]={unit=u.id,role=u.role,action=action,target=target,synthetic=true,live_allowed=false}
end
-- Broad actions refer to abstract game lanes/roles, not coordinates. Baseline is a deliberately
-- simple comparator (visible-target engagement/reload/search), not Cyberpunk's built-in AI.
function A.plan(a,o)
 local ok,err=observations(a,o);if not ok then return nil,err end
 local tick=o.tick;local profile=profiles[a.faction]
 -- The whole team cannot rotate onto a moving target in the same update.
 -- Use only the current sighting and the last visible lane. A lost contact
 -- cannot be followed through a hidden frame, even by an implant user.
 local moving=o.target_visible and o.target_action=="relocate"
 local memory=math.min(A.MAX_MEMORY,1+a.level+math.floor(a.phase/2))
 local fresh=a.observed and tick-a.last_seen_tick<=memory
 local continuous=fresh and a.last_seen_tick==tick-1
 local reacquire=o.target_visible and fresh and a.last_lane~=o.target_lane and a.last_seen_tick<tick-1
 local repeated_move=moving and fresh and a.pattern=="relocate" and a.last_lane==o.target_lane and a.last_seen_tick==tick-1
 if o.target_visible then
  if o.target_action==a.pattern and a.observed and tick-a.last_seen_tick<=2 then a.pattern_count=math.min(12,a.pattern_count+1) else a.pattern=o.target_action;a.pattern_count=1 end
  a.last_lane=o.target_lane;a.last_seen_tick=tick;a.observed=true
 elseif not fresh then a.last_lane=nil;a.pattern="none";a.pattern_count=0;a.observed=false end
 a.last_tick=tick
 local living,weak,ready=0,0,0
 local support_target,cover_needed
 for _,r in ipairs(a.roster)do
  local u=o.units[r.id]
  if u.alive then
   living=living+1
   if u.hp<=profile.nerve+.12 then
    weak=weak+1
    if not u.in_cover and (u.ammo<=.08 or not u.can_cover) and (not support_target or u.hp<o.units[support_target].hp) then
     support_target=r.id
    end
   end
   if u.can_engage and u.ammo>.08 then ready=ready+1 end
   if (u.ammo<=.08 and u.can_reload) or (u.suppressed and not u.in_cover and u.can_cover) then cover_needed=true end
  end
 end
 local mode="hold";local threshold=({4,3,2})[a.level];local pattern=a.pattern_count>=threshold and a.pattern or "none"
 if o.target_visible then mode=(pattern=="cover" and "adapt_reposition" or pattern=="hack" and "adapt_disrupt" or pattern=="rush" and "adapt_hold" or pattern=="heal" and "adapt_pressure" or "engage")
 elseif a.last_lane then mode="search" else mode="regroup" end
 local can_withdraw=a.objective~="hold" and a.phase<4
 local squad_retreat = can_withdraw and living>0 and (living<=math.floor(#a.roster*.34) or weak/living>=.68)
 if squad_retreat and a.mode~="baseline" then mode="withdraw" end
 if a.mode=="baseline" then mode=o.target_visible and "engage" or "idle" end
 local actions={};local moved,supports,interferes,pressures=0,0,0,0
 -- Assign the helper before its partner chooses an action. An exposed combatant
 -- can then finish a reload or cover a withdrawal instead of duplicating cover.
 local advanced=a.level==3 and a.mode=="coordinated" and not squad_retreat
 local helper,partner
 local guard
 if advanced then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if r.role=="command_guard" and u.alive and not u.suppressed and u.can_support and u.hp>=.55 and u.ammo>.08
    and tick>=a.cooldowns[r.id].regroup then guard=r.id;break end
  end
 end
 if advanced and o.target_visible and living>=2 then
  local best
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if u.alive and (not u.in_cover or guard and u.suppressed and u.hp<.55)
    and (u.suppressed or u.ammo<=.08 or u.hp<.55) then
    local specialist=r.role=="elite_implant_tier" or r.role=="elite_max_tier" or r.role=="netrunner"
    local score=(u.ammo<=.08 and 2 or 0)+1-u.hp+(specialist and guard and 1.5 or 0)
    if not best or score>best then partner=r.id;best=score end
   end
  end
  if partner and guard and partner~=guard then helper=guard
  elseif partner then
   for _,r in ipairs(a.roster) do
    local u=o.units[r.id]
    if r.id~=partner and u.alive and u.can_support and not u.suppressed and u.hp>=.55 and u.ammo>.08
     and tick>=a.cooldowns[r.id].regroup and (r.role=="support" or r.role=="veteran" or r.role=="command_guard" or profile.bias=="support" and r.role=="standard") then
     helper=r.id;break
    end
   end
  end
 end
 -- The highest level covers vulnerable teammates or interrupts observed recovery with
 -- one shooter. The remaining members keep their own firing, cover and reload orders.
 local flank
 if advanced and o.target_action=="cover" then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if u.alive and r.role=="elite_implant_tier" and u.lane==o.target_lane and u.reposition_cover
    and u.hp>=.65 and u.ammo>.08 and not u.suppressed and tick>=a.cooldowns[r.id].reposition then
    flank=r.id;break
   end
  end
 end
 local screen=advanced and (o.target_action=="heal" or o.target_action=="engage" or o.target_action=="hack"
  or o.target_action=="cover" and (flank or cover_needed or pattern=="cover" or ready>=3))
 local reaction
 if (moving or reacquire) and not squad_retreat and a.mode=="coordinated" and a.level>=2 then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if r.role=="elite_max_tier" and u.alive and u.can_engage and u.ammo>.24 and not u.suppressed
    and u.hp>=.55 and tick>=(a.cooldowns[r.id].special or 0) then reaction=r.id;break end
  end
 end
 -- A solo specialist can still interrupt observed recovery. Require a
 -- confirmed pattern, ammunition and a free special cooldown.
 local deny
 -- A repeated visible rush gives an interceptor one chance to cover an
 -- implant partner's sidestep. Neither unit gets a second action.
 if advanced and o.target_visible and pattern=="rush" and o.target_action=="rush" and ready>=2 then
  local partner_ready=false
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id];local c=a.cooldowns[r.id]
   if r.role=="elite_implant_tier" and u.alive and u.can_move and u.reposition_cover and u.lane==o.target_lane
    and u.hp>=.55 and not u.suppressed and tick>=c.reposition and tick>=(c.special or 0) then partner_ready=true end
  end
  if partner_ready then
   for _,r in ipairs(a.roster) do
    local u=o.units[r.id];local c=a.cooldowns[r.id]
    if r.role=="elite_max_tier" and u.alive and u.can_engage and u.ammo>.24 and u.hp>=.55
     and not u.suppressed and tick>=(c.special or 0) and tick>=(c.pressure or 0) then deny=r.id;break end
   end
  end
 end
 if advanced and o.target_visible and o.target_action=="heal" and pattern=="heal" and ready==1 then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id];local c=a.cooldowns[r.id]
   if (r.role=="elite_max_tier" or r.role=="elite_implant_tier") and r.id~=helper and u.alive
    and u.can_engage and u.ammo>.24 and u.hp>=.55 and not u.suppressed and tick>=(c.pressure or 0)
    and tick>=(c.special or 0) then deny=r.id;break end
  end
 end
 -- With the guard occupied, a prepared interceptor can screen a teammate
 -- pinned in the open. It must forgo its own shot and movement reaction.
 if advanced and not helper and partner and o.units[partner].suppressed and not moving and not reacquire then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id];local c=a.cooldowns[r.id]
   if r.role=="elite_max_tier" and r.id~=partner and u.alive and u.can_support
    and u.in_cover and not u.suppressed and u.hp>=.65 and u.ammo>.24
    and tick>=c.regroup and tick>=(c.special or 0) then helper=r.id;break end
  end
 end
 local pressure_unit,pressure_score
 if a.mode=="coordinated" and a.level>=2 and o.target_visible and ready>=2 and (o.target_action=="rush" or pattern=="heal" or screen) then
  for _,r in ipairs(a.roster)do local u=o.units[r.id]
   if u.alive and u.can_engage and u.ammo>.24 and (u.in_cover or not u.suppressed) and u.hp>=.45
    and tick>=(a.cooldowns[r.id].pressure or 0) and r.id~=helper and not (r.role=="netrunner" and u.can_interfere and o.target_action=="hack" and tick>=a.cooldowns[r.id].interfere) then
    local equipped=r.role=="heavy" or r.role=="elite_max_tier" or r.role=="elite_implant_tier" or r.role=="command_guard"
    if equipped or screen or ready>=3 and a.level==3 and pattern=="rush" then
     local score=(equipped and 2 or 0)+u.hp+(u.in_cover and .25 or 0)
     if r.id==flank then score=score-4 end
     if advanced and o.target_action=="cover" and u.lane==o.target_lane and not u.reposition_lane then score=score+3 end
     if not pressure_score or score>pressure_score then pressure_score=score;pressure_unit=r.id end
    end
   end
  end
 end
 if deny then pressure_unit=deny end
 -- One steady shooter and one mover agree on a protected lane before either
 -- takes an action. No role gains an extra attack or a hidden destination.
 local bound,overwatch
 if advanced and pressure_unit and o.units[pressure_unit].hp>=.55 and not o.units[pressure_unit].suppressed
  and o.target_action=="cover" and not reacquire then
  local best
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   local c=a.cooldowns[r.id]
   if r.id~=pressure_unit and r.id~=helper and u.alive and u.hp>=.65 and u.ammo>.08
    and not u.suppressed and u.lane==o.target_lane and u.reposition_lane and u.reposition_cover
    and tick>=c.reposition then
    local score=(r.role=="elite_implant_tier" and 3 or r.role=="scout" and 2 or 0)+u.ammo
    if not best or score>best then best=score;bound=r.id;overwatch=pressure_unit end
   end
  end
 end
 -- Repeated, directly visible motion in the SAME lane lets one prepared
 -- implant user respond while the team tracks. No lead through occlusion.
 if advanced and repeated_move and not reaction then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if r.role=="elite_implant_tier" and u.alive and u.can_engage and u.lane==o.target_lane
    and u.hp>=.55 and not u.suppressed and u.ammo>.24 and tick>=(a.cooldowns[r.id].special or 0) then
    reaction=r.id;break
   end
  end
 end
 -- A covered defender already guarding the observed destination can pick up
 -- a crossing. Keep the rest tracking. A break in sight cancels the handoff.
 if advanced and moving and continuous and not reaction and ready>=2 then
  local best
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if u.alive and u.in_cover and not u.suppressed and u.can_engage and u.lane==o.target_lane
    and u.hp>=.55 and u.ammo>.24 and tick>=(a.cooldowns[r.id].special or 0) and r.id~=helper then
    local duty=(r.role=="command_guard" or r.role=="heavy" or r.role=="veteran") and 2 or 0
    if not best or duty+u.ammo>best then reaction=r.id;best=duty+u.ammo end
   end
  end
 end
 -- While a teammate covers, rotate ONE exposed member behind cover before
 -- the next rush. Reload, medical support and special reactions take priority.
 local shelter
 if advanced and not bound and pressure_unit and ready>=3 and (pattern=="rush" or pattern=="hack" or pattern=="engage"
  or o.target_action=="rush" and a.objective=="hold" and ready>=4)
  and not moving and not reacquire and o.target_visible and not cover_needed then
  local best
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if u.alive and not u.in_cover and u.can_cover and u.can_engage and u.ammo>.08 and u.hp>=.55
    and r.id~=pressure_unit and r.id~=helper and r.role~="netrunner" then
    local score=(r.role=="heavy" and 1 or 0)+1-u.hp
    if not best or score>best then shelter=r.id;best=score end
   end
  end
 end
 -- Avoid a synchronized empty magazine. While a moving contact is being
 -- tracked, conserve a loaded interceptor and rotate the lowest magazine first.
 local rotate,low
 if advanced and ready>=2 and (moving or reacquire) then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id]
   if r.id~=reaction and r.id~=helper and r.id~=bound and u.alive and u.can_reload and u.ammo>.08
    and u.ammo<=.64 and not u.suppressed and (not low or u.ammo<low) then rotate=r.id;low=u.ammo end
  end
 end
 -- The truck is public. One specialist can spend a turn on it, even if V is hidden.
 -- Never redirect the pair already committed to a bound or a medical assist.
 local road,order,priority
 local truck=o.truck
 if truck and a.level>=2 and a.mode=="coordinated" and not squad_retreat then
  for _,r in ipairs(a.roster) do
   local id=r.id;local u=o.units[id];local c=a.cooldowns[id]
   if u.alive and u.hp>=.5 and u.ammo>.08 and u.can_support and not u.suppressed
    and id~=helper and id~=bound and id~=overwatch and tick>=(c.special or 0) then
    local action,rank
    if truck.side=="defense" and truck.stopped and (r.role=="elite_implant_tier" or r.role=="netrunner") then
     action,rank="restart",4
    elseif truck.side=="defense" and truck.stopped and r.role=="elite_max_tier" and u.can_cover then
     action,rank="guard_lock",3
    elseif truck.exposed and truck.side=="defense" and u.can_cover and
     (r.role=="heavy" or r.role=="veteran" or r.role=="elite_max_tier") then
     action,rank="screen_truck",r.role=="elite_max_tier" and 3 or 1
    elseif truck.exposed and truck.side=="attack" and u.can_move and
     (r.role=="scout" or r.role=="elite_implant_tier") then
     action,rank="block_route",r.role=="elite_implant_tier" and 3 or 1
    end
    if action and (not priority or rank>priority) then road,order,priority=id,action,rank end
   end
  end
 end
 -- A visible, exposed interaction can be broken by ONE short covering
 -- burst. Conserve the last round and keep the team off cooldown together.
 local cutoff
 if advanced and o.exposed_objective and tick>=(a.next_cutoff or 0) then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id];local c=a.cooldowns[r.id]
   if (r.role=="elite_max_tier" or r.role=="elite_implant_tier" or r.role=="command_guard")
    and u.alive and u.can_engage and u.ammo>.24 and u.hp>=.55 and not u.suppressed
    and (u.lane==o.target_lane or u.lane=="center" or o.target_lane=="center" or u.in_cover)
    and r.id~=road and r.id~=helper and r.id~=bound and r.id~=overwatch and tick>=(c.special or 0) then
    cutoff=r.id;break
   end
  end
 end
 -- Secure the next exposed part of the yard. The alarm reports the
 -- objective, never V's hidden position. A rotation spends the whole action.
 local lock
 if advanced and o.secure_cargo and o.target_visible and not cutoff and not bound then
  for _,r in ipairs(a.roster) do
   local u=o.units[r.id];local c=a.cooldowns[r.id]
   if (r.role=="elite_max_tier" or r.role=="elite_implant_tier" or r.role=="netrunner" or r.role=="command_guard")
    and u.alive and u.lane=="right" and u.hp>=.55 and u.can_support and u.can_engage and u.ammo>.08
    and not u.suppressed and r.id~=helper and r.id~=deny and tick>=(c.special or 0) then
    lock=r.id;break
   end
  end
 end
 local relief_guard,covering
 if o.depot_lane and a.mode=="coordinated" and a.level>=2 and not squad_retreat
  and not bound and not cutoff and not lock and tick>=(a.next_rotation or 0) then
  local best=0
  for _,r in ipairs(a.roster) do
   local id=r.id;local u=o.units[id];local c=a.cooldowns[id]
   if u.alive and u.can_support and not u.suppressed and u.ammo>.08 then
    if u.lane==o.depot_lane then relief_guard=nil;break end
    local rank=({elite_implant_tier=4,elite_max_tier=3,command_guard=2,veteran=1})[r.role] or 0
    if rank>best and u.hp>=.55 and u.can_move and u.can_cover and id~=helper and id~=deny
     and tick>=c.reposition and tick>=(c.special or 0) then relief_guard=id;best=rank end
    if advanced and (r.role=="heavy" or r.role=="elite_max_tier") and u.can_engage
     and u.hp>=.55 and u.ammo>.24 and id~=helper and tick>=(c.pressure or 0) then covering=id end
   end
  end
  if not relief_guard or relief_guard==covering or deny then covering=nil end
  if covering then pressure_unit=covering end
 end
 local reposition_limit=math.max(1,math.floor(living*(a.level==3 and .5 or .33)))
 local reserved=(bound or relief_guard) and 1 or 0
 for _,r in ipairs(a.roster)do
  local u=o.units[r.id];local c=a.cooldowns[r.id];local action,target
  if u.alive then
   local tracking=moving or reacquire and u.lane~=o.target_lane
   if a.mode=="baseline" then
    if u.ammo<=.08 and u.can_reload then action="reload"
    elseif u.suppressed and not u.in_cover and u.can_cover then action="take_cover"
    elseif tracking and u.can_engage then action="track";target=o.target_lane
    elseif u.can_engage then action="engage" else action="hold" end
   elseif squad_retreat and u.can_retreat then action="withdraw"
   elseif r.id==lock then
    action="secure_cargo";target="right";c.special=tick+3
   elseif r.id==relief_guard then
    action="guard_lane";target=o.depot_lane;moved=moved+1;reserved=0
    c.special=tick+4;c.reposition=tick+3;a.next_rotation=tick+4
   elseif r.id==covering then
    action="pressure";target=o.target_lane;pressures=1;c.pressure=tick+3
   elseif r.id==cutoff then
    action="cutoff";target=o.target_lane;c.special=tick+4;a.next_cutoff=tick+4
   elseif road==r.id then
    action=order;target=truck.lane
    c.special=tick+(priority>=3 and a.level==3 and 3 or 5)
   elseif helper==r.id then
    action="support";target=partner;supports=1;c.regroup=tick+3
    if r.role=="elite_max_tier" then c.special=tick+3 end
   elseif u.ammo<=.08 and u.can_reload then action="reload"
   elseif u.hp<profile.nerve and u.can_retreat and can_withdraw then action="withdraw"
   elseif (u.suppressed or u.hp<.55) and not u.in_cover and u.can_cover and not (helper and partner==r.id) then action="take_cover"
   elseif advanced and not o.target_visible and u.ammo<=.60 and u.can_reload and (u.in_cover or not u.suppressed) then action="reload"
   elseif advanced and not o.target_visible and not u.in_cover and u.can_cover and r.role~="scout" and (a.objective=="hold" or u.suppressed) then action="take_cover"
   elseif not o.target_visible then
    if a.last_lane and u.can_move and not u.in_cover and moved<reposition_limit and (r.role=="scout" or a.objective~="hold" or profile.bias=="advance") then action="search";target=a.last_lane;moved=moved+1
    elseif u.can_support and tick>=c.regroup and supports==0 then action="regroup";c.regroup=tick+3;supports=supports+1
    else action="hold" end
   elseif r.id==deny then
    action="pressure";target=o.target_lane;pressures=1;c.pressure=tick+2;c.special=tick+4
   elseif r.id==shelter then
    action="take_cover"
   elseif r.id==overwatch then
    action="pressure";target=o.target_lane;pressures=1;c.pressure=tick+2
   elseif r.id==bound then
    local burst=r.role=="elite_implant_tier" and tick>=(c.special or 0)
    action=burst and "burst_move" or "reposition";target=u.reposition_lane
    if burst then c.special=tick+5 end
    c.reposition=tick+3;reserved=0;moved=moved+1
   elseif reaction==r.id then
    action="intercept";target=o.target_lane;c.special=tick+(advanced and 4 or 6)
   elseif r.role=="elite_implant_tier" and a.level>=2 and u.can_move and u.reposition_lane and u.reposition_cover
    and u.hp>=.55 and moved+reserved<reposition_limit and (moving or o.target_action=="cover"
     or advanced and o.target_action=="rush" and u.lane==o.target_lane and not u.suppressed)
    and tick>=(c.special or 0) and tick>=c.reposition then
    action="burst_move";target=u.reposition_lane;moved=moved+1;c.special=tick+5;c.reposition=tick+3
   elseif tracking and r.role=="heavy" and a.level>=2 and u.can_cover and not u.in_cover and tick>=(c.special or 0) then
    action="brace";c.special=tick+2
   elseif tracking and u.can_engage then
    if r.id==rotate or advanced and u.ammo<=.44 and u.can_reload and ready>2 then action="reload"
    elseif advanced and continuous and not u.in_cover and u.can_cover and ready>=2 and r.role~="scout" then action="take_cover"
    else action="track";target=o.target_lane end
   elseif r.role=="netrunner" and a.level>=2 and (o.target_action=="hack" or pattern=="hack") and u.can_interfere and tick>=c.interfere and interferes==0 then
    action="interfere";c.interfere=tick+(a.level==3 and 3 or 5);interferes=interferes+1
   elseif not helper and (r.role=="support" or profile.bias=="support" and r.role=="standard") and u.can_support and support_target and support_target~=r.id and supports==0 and tick>=c.regroup then
    action="support";target=support_target;c.regroup=tick+3;supports=supports+1
   elseif (mode=="adapt_reposition" or (advanced or profile.bias=="reposition") and o.target_action=="cover" or not u.can_engage or r.role=="scout") and u.hp>=.65 and u.reposition_lane and (u.reposition_cover==true or not u.can_engage and not u.in_cover) and tick>=c.reposition and moved+reserved<reposition_limit and (ready>=2 or not u.can_engage) and a.level>=2 and mode~="adapt_hold" then
    action="reposition";target=u.reposition_lane;moved=moved+1;c.reposition=tick+3
   elseif u.can_engage and u.ammo>.08 then
    if tick>=(c.pressure or 0) and pressures==0 and (pressure_unit==r.id or not pressure_unit and (r.role=="heavy" or r.role=="elite_max_tier") and ready>=2 and a.level>=2 and moved>0) then action="pressure";pressures=pressures+1;c.pressure=tick+2 else action="engage" end
   elseif not u.in_cover and u.can_cover then action="take_cover"
   else action="hold" end
   assign(actions,r,action,target)
  end
 end
 a.orders=a.orders+#actions
 return {tick=tick,mode=mode,style=profile.style,pattern=pattern,actions=actions,
  maneuver=bound and {mover=bound,cover=overwatch} or nil,synthetic=true,live_allowed=false}
end
return A
