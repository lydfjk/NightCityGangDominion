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
A.profiles=profiles
local roles={standard=true,heavy=true,netrunner=true,elite_max_tier=true,elite_implant_tier=true,support=true,scout=true}
local patterns={none=true,engage=true,cover=true,rush=true,hack=true,relocate=true,heal=true}
local function finite(v)return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function integer(x,lo,hi)return finite(x) and x%1==0 and x>=lo and x<=hi end
local function norm(x)return finite(x) and x>=0 and x<=1 end
local function key(x)return type(x)=="string" and #x>=1 and #x<=40 and x:match("^[%w_-]+$")~=nil end
function A.roster(eligible,n,phase)
 assert(integer(n,1,A.MAX_UNITS) and integer(phase,1,4),"roster size/phase")
 local allowed={};for _,r in ipairs(eligible or {})do if roles[r] then allowed[r]=true end end
 local order={"standard"}
 if allowed.heavy then order[#order+1]="heavy" end
 if allowed.netrunner then order[#order+1]="netrunner" end
 if phase>=2 and allowed.elite_max_tier then order[#order+1]="elite_max_tier" end
 if phase>=3 and allowed.elite_implant_tier then order[#order+1]="elite_implant_tier" end
 if n>=4 then order[#order+1]="support" end
 if n>=5 then order[#order+1]="scout" end
 local out={};for i=1,n do out[i]={id=string.format("u%02d",i),role=order[i<=#order and i or 1]}end
 return out
end
function A.new(roster,opt)
 opt=opt or {};local fid=opt.faction or "ambient";local level=opt.level or 2;local phase=opt.phase or 1
 assert(profiles[fid] and integer(level,1,3) and integer(phase,1,4),"tactical configuration")
 local a={roster={},faction=fid,level=level,phase=phase,mode=opt.mode or "coordinated",objective=opt.objective or "hold",last_tick=0,
  pattern="none",pattern_count=0,last_seen_tick=0,observed=false,cooldowns={},orders=0}
 assert((a.mode=="coordinated" or a.mode=="baseline") and (a.objective=="hold" or a.objective=="raid" or a.objective=="patrol"),"tactical mode/objective")
 assert(type(roster)=="table" and #roster>=1 and #roster<=A.MAX_UNITS,"roster")
 local used={};for i,u in ipairs(roster)do assert(key(u.id) and roles[u.role] and not used[u.id],"roster unit");used[u.id]=true;a.roster[i]={id=u.id,role=u.role};a.cooldowns[u.id]={interfere=0,regroup=0,reposition=0}end
 return a
end
function A.validate(a)
 assert(type(a)=="table" and profiles[a.faction] and integer(a.level,1,3) and integer(a.phase,1,4) and (a.mode=="coordinated" or a.mode=="baseline") and (a.objective=="hold" or a.objective=="raid" or a.objective=="patrol"),"AI config")
 assert(integer(a.last_tick,0,1e9) and integer(a.last_seen_tick,0,a.last_tick) and integer(a.pattern_count,0,12) and patterns[a.pattern] and type(a.observed)=="boolean" and (not a.last_lane or key(a.last_lane)) and integer(a.orders,0,1e9),"AI memory")
 assert(type(a.roster)=="table" and #a.roster>=1 and #a.roster<=A.MAX_UNITS and type(a.cooldowns)=="table","AI roster")
 local seen={};for _,u in ipairs(a.roster)do assert(key(u.id) and roles[u.role] and not seen[u.id],"AI duplicate");seen[u.id]=true
  local c=a.cooldowns[u.id];assert(c and integer(c.interfere,0,1e9) and integer(c.regroup,0,1e9) and integer(c.reposition,0,1e9),"AI cooldown")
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
 local seen={};for _,r in ipairs(a.roster)do
  local u=o.units[r.id];if type(u)~="table" or not norm(u.hp) or not norm(u.ammo) or not key(u.lane) then return false,"invalid unit observation"end
  for _,b in ipairs(bools)do if type(u[b])~="boolean" then return false,"unknown unit affordance"end end
  if u.alive~=(u.hp>0) or u.can_engage and not o.target_visible or u.can_interfere and not o.target_visible then return false,"inconsistent observation"end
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
 if o.target_visible then
  if o.target_action==a.pattern and a.observed and tick-a.last_seen_tick<=2 then a.pattern_count=math.min(12,a.pattern_count+1) else a.pattern=o.target_action;a.pattern_count=1 end
  a.last_lane=o.target_lane;a.last_seen_tick=tick;a.observed=true
 elseif not a.observed or tick-a.last_seen_tick>math.min(A.MAX_MEMORY,1+a.level+math.floor(a.phase/2)) then a.last_lane=nil;a.pattern="none";a.pattern_count=0;a.observed=false end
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
 -- The highest level covers vulnerable teammates or interrupts observed recovery with
 -- one shooter. The remaining members keep their own firing, cover and reload orders.
 local screen=a.level==3 and (o.target_action=="heal" or o.target_action=="engage" and cover_needed)
 local pressure_unit,pressure_score
 if a.mode=="coordinated" and a.level>=2 and o.target_visible and ready>=2 and (o.target_action=="rush" or pattern=="heal" or screen) then
  for _,r in ipairs(a.roster)do local u=o.units[r.id]
   if u.alive and u.can_engage and u.ammo>.24 and (u.in_cover or not u.suppressed) and u.hp>=.45 then
    local equipped=r.role=="heavy" or r.role=="elite_max_tier" or r.role=="elite_implant_tier"
    if equipped or screen or ready>=3 and a.level==3 and pattern=="rush" then
     local score=(equipped and 2 or 0)+u.hp+(u.in_cover and .25 or 0)
     if not pressure_score or score>pressure_score then pressure_score=score;pressure_unit=r.id end
    end
   end
  end
 end
 local reposition_limit=math.max(1,math.floor(living*(a.level==3 and .5 or .33)))
 for _,r in ipairs(a.roster)do
  local u=o.units[r.id];local c=a.cooldowns[r.id];local action,target
  if u.alive then
   if a.mode=="baseline" then
    if u.ammo<=.08 and u.can_reload then action="reload"
    elseif u.suppressed and not u.in_cover and u.can_cover then action="take_cover"
    elseif u.can_engage then action="engage" else action="hold" end
   elseif squad_retreat and u.can_retreat then action="withdraw"
   elseif u.ammo<=.08 and u.can_reload then action="reload"
   elseif u.hp<profile.nerve and u.can_retreat and can_withdraw then action="withdraw"
   elseif (u.suppressed or u.hp<.55) and not u.in_cover and u.can_cover then action="take_cover"
   elseif not o.target_visible then
    if a.last_lane and u.can_move and not u.in_cover and moved<reposition_limit and (r.role=="scout" or a.objective~="hold" or profile.bias=="advance") then action="search";target=a.last_lane;moved=moved+1
    elseif u.can_support and tick>=c.regroup and supports==0 then action="regroup";c.regroup=tick+3;supports=supports+1
    else action="hold" end
   elseif r.role=="netrunner" and a.level>=2 and (o.target_action=="hack" or pattern=="hack") and u.can_interfere and tick>=c.interfere and interferes==0 then
    action="interfere";c.interfere=tick+(a.level==3 and 3 or 5);interferes=interferes+1
   elseif (r.role=="support" or profile.bias=="support" and r.role=="standard") and u.can_support and support_target and support_target~=r.id and supports==0 and tick>=c.regroup then
    action="support";target=support_target;c.regroup=tick+3;supports=supports+1
   elseif (mode=="adapt_reposition" or profile.bias=="reposition" and o.target_action=="cover" or not u.can_engage or r.role=="scout") and u.hp>=.65 and u.reposition_lane and (u.reposition_cover==true or not u.can_engage and not u.in_cover) and tick>=c.reposition and moved<reposition_limit and (ready>=2 or not u.can_engage) and a.level>=2 and mode~="adapt_hold" then
    action="reposition";target=u.reposition_lane;moved=moved+1;c.reposition=tick+3
   elseif u.can_engage and u.ammo>.08 then
    if pressures==0 and (pressure_unit==r.id or not pressure_unit and (r.role=="heavy" or r.role=="elite_max_tier") and ready>=2 and a.level>=2 and moved>0) then action="pressure";pressures=pressures+1 else action="engage" end
   elseif not u.in_cover and u.can_cover then action="take_cover"
   else action="hold" end
   assign(actions,r,action,target)
  end
 end
 a.orders=a.orders+#actions
 return {tick=tick,mode=mode,style=profile.style,pattern=pattern,actions=actions,synthetic=true,live_allowed=false}
end
return A
