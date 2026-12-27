-- Synthetic abstract game arena for paired controller evaluation. NOT Cyberpunk physics.
-- All combatants keep the same role-specific stats across both paired policies.
local A=require("ngd_tactics")
local S={}
local function clamp(x,a,b)return math.max(a,math.min(b,x))end
local player_policies={"cover","rush","hack","relocate","heal","engage"}
local damage={veteran=.030,standard=.030,heavy=.037,netrunner=.025,elite_max_tier=.039,elite_implant_tier=.041,support=.026,scout=.028,command_guard=.030}
local function state_rng(x)return (x*48271)%2147483647 end
local lanes={"A","B","C"}
local function new_arena(roster,seed,policy,skill)
 local s={units={},target={hp=1,lane=lanes[(seed%3)+1]},seed=seed,policy=policy,skill=skill,tick=0,history={},metrics={},outcome="timeout",actions=0}
 for j,r in ipairs(roster)do s.units[r.id]={hp=1,ammo=1,lane=lanes[(j-1)%3+1],in_cover=false,suppressed=false,withdrawn=false,role=r.role}end
 return s
end
local function behavior(s,t)
 local x=state_rng((s.seed+t*97)%2147483646+1);local action
 -- Same scripted opponent behavior across paired policies, aside from observed controller effects.
 if s.policy=="cover" then action=t%6==0 and "relocate" or "cover"
 elseif s.policy=="rush" then action=t%5==0 and "cover" or "rush"
 elseif s.policy=="hack" then action=t%3==0 and "cover" or "hack"
 elseif s.policy=="relocate" then action=t%2==0 and "engage" or "relocate"
 elseif s.policy=="heal" then action=t%4==0 and "heal" or "cover"
 elseif s.policy=="open" then action="engage"
 else action=player_policies[x%#player_policies+1]end
 local lane=action=="relocate" and lanes[x%3+1] or s.target.lane
 local visible=not (t%7==0 or action=="relocate" and t%3==0)
 return action,lane,visible,x
end
function S.observation(s,roster,t)
 local action,lane,visible,x=behavior(s,t);s.target.lane=lane
 local o={tick=t,synthetic=true,scene_verified=true,protected=false,target_visible=visible,units={}}
 if visible then o.target_lane=lane;o.target_action=action end
 for _,r in ipairs(roster)do local u=s.units[r.id];local live=u.hp>0 and not u.withdrawn
  local can_move=live and not u.suppressed
  -- Alternate lane is explicitly supplied only when fictional cover geometry makes it better.
  local alternate
  if can_move and visible and (action=="cover" or action=="relocate" and r.role=="elite_implant_tier") and u.lane==lane then for _,v in ipairs(lanes)do if v~=lane then alternate=v;break end end end
  o.units[r.id]={alive=live,hp=live and u.hp or 0,ammo=u.ammo,lane=u.lane,in_cover=u.in_cover,suppressed=u.suppressed,
   can_engage=live and visible and u.ammo>.08,can_move=can_move,can_cover=live,can_support=live,
   can_reload=live,can_interfere=live and visible and r.role=="netrunner",can_retreat=live,reposition_lane=alternate,reposition_cover=alternate and true or nil}
 end
 return o,action,visible,x
end
local function metric(s,k)s.metrics[k]=(s.metrics[k] or 0)+1 end
function S.resolve(s,roster,frame,action,visible,x)
 local pressure,interfere=0,0;local dealt=0
 for _,r in ipairs(roster)do s.units[r.id].suppressed=false end
 for _,v in ipairs(frame.actions)do
  local u=s.units[v.unit];assert(u.hp>0 and not u.withdrawn)
  metric(s,v.action);s.actions=s.actions+1
  if v.action=="track" then assert(visible and v.target==s.target.lane)
  elseif v.action=="take_cover" or v.action=="brace" then u.in_cover=true
  elseif v.action=="withdraw" then u.withdrawn=true
  elseif v.action=="reload" then u.ammo=1
  elseif v.action=="reposition" or v.action=="burst_move" then u.lane=v.target;u.in_cover=true
  elseif v.action=="search" then u.lane=v.target;u.in_cover=false
  elseif v.action=="regroup" then u.in_cover=true
  elseif v.action=="support" then
   -- Same effect for both policies: abstract assistance restores a teammate's cover only.
   local ally=s.units[v.target];if ally and ally.hp>0 and not ally.withdrawn and ally~=u then ally.in_cover=true end
  elseif v.action=="interfere" then interfere=interfere+1;u.ammo=math.max(0,u.ammo-.12)
  elseif v.action=="engage" or v.action=="pressure" or v.action=="intercept" then
   assert(visible and u.ammo>.08);u.ammo=math.max(0,u.ammo-.16)
   local mult=action=="cover" and (u.lane==s.target.lane and .42 or .85) or action=="rush" and 1.12 or 1
   dealt=dealt+damage[u.role]*mult*(v.action=="pressure" and .88 or 1)
   if v.action=="pressure" then pressure=pressure+1 end
  end
 end
 s.target.hp=clamp(s.target.hp-dealt,0,1)
 if s.target.hp<=0 then s.outcome="squad_win";return end
 if action=="heal" and pressure==0 then s.target.hp=clamp(s.target.hp+.025,0,1)end
 -- Player targets one observable, nonwithdrawn unit; no controller-specific stat modifiers.
 local live={};for _,r in ipairs(roster)do local u=s.units[r.id];if not u.withdrawn and u.hp>0 then live[#live+1]=u end end
 if #live==0 then s.outcome="player_win";return end
 if visible and action~="relocate" then
  local victim
  for _,u in ipairs(live)do
   local v=u.hp+(u.in_cover and .22 or 0)
   if not victim or v<victim.hp+(victim.in_cover and .22 or 0)then victim=u end
  end
  local attack=.215*s.skill*(.92+(x%17)/100)
  if action=="rush" then attack=attack*1.20 elseif action=="cover" then attack=attack*.82 elseif action=="heal" then attack=attack*.38 elseif action=="hack" and interfere>0 then attack=attack*.38 end
  if pressure>0 then attack=attack*.84 end
  if victim.in_cover then attack=attack*.58 end
  victim.hp=clamp(victim.hp-attack,0,1);victim.suppressed=victim.hp>0
 end
 local remaining=0;for _,r in ipairs(roster)do local u=s.units[r.id];if u.hp>0 and not u.withdrawn then remaining=remaining+1 end end
 if remaining==0 then s.outcome="player_win"end
end
function S.run(roster,opt)
 local s=new_arena(roster,opt.seed,opt.policy,opt.skill);local a=A.new(roster,opt)
 local limit=opt.limit or 55
 for t=1,limit do
  s.tick=t;local o,action,visible,x=S.observation(s,roster,t)
  local plan=assert(A.plan(a,o));S.resolve(s,roster,plan,action,visible,x)
  if s.outcome~="timeout" then break end
 end
 local live,hp,withdrawn=0,0,0
 for _,u in pairs(s.units)do if u.hp>0 then hp=hp+u.hp;if u.withdrawn then withdrawn=withdrawn+1 else live=live+1 end end end
 return {outcome=s.outcome,ticks=s.tick,player_hp=s.target.hp,squad_hp=hp,survivors=live,withdrawn=withdrawn,actions=s.actions,metrics=s.metrics}
end
return S
