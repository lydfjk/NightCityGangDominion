package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local A,S=M.tactics,require("arena")
local roster={{id="front",role="heavy"},{id="guard",role="command_guard"},{id="runner",role="netrunner"}}
local function unit(role)
 return {hp=1,ammo=1,lane="A",in_cover=false,suppressed=false,withdrawn=false,role=role}
end
local s={units={},target={hp=1,lane="A"},seed=5,policy="hack",skill=1.7,actions=0,metrics={}}
for _,r in ipairs(roster) do s.units[r.id]=unit(r.role) end
s.units.front.suppressed=true;s.units.front.ammo=.04
local a=A.new(roster,{faction="VB",phase=4,level=3})
local obs,action,visible,x=S.observation(s,roster,1)
obs.units.guard.can_interfere=true
assert(not A.plan(a,obs) and a.last_tick==0)
obs.units.guard.can_interfere=false
local plan=assert(A.plan(a,obs))
S.resolve(s,roster,plan,action,visible,x)
assert(s.metrics.reload==1 and s.metrics.interfere==1 and s.metrics.support==1)
assert(s.units.front.in_cover and s.units.front.ammo==1 and s.units.runner.ammo<1)
assert(not A.plan(a,obs))
s.units.front.ammo=.48
obs,action,visible,x=S.observation(s,roster,7)
assert(not visible)
S.resolve(s,roster,assert(A.plan(a,obs)),action,visible,x)
assert(s.units.front.ammo==1 and not s.metrics.engage)
print("PASS executed helper, reload and interference with explicit capabilities")

local sim=M.new()
local total,better=0,0
for _,policy in ipairs({"cover","rush","hack","relocate","heal","engage"}) do
 local medium,high,n=0,0,0
 for _,fid in ipairs(M.registry.ids) do
  for seed=401,460 do
   local ph=1+seed%4
   local team=A.roster(M.roles(sim,fid,fid.."01",ph),3+seed%3,ph)
   local opt={seed=seed*913+1,policy=policy,skill=1.2+.55*(seed%4),phase=ph,level=2,faction=fid}
   local lo=S.run(team,opt);opt.level=3
   local hi=S.run(team,opt)
   if lo.outcome=="squad_win" then medium=medium+1 end
   if hi.outcome=="squad_win" then high=high+1 end
   n=n+1
  end
 end
 print(string.format("PAIRED style=%s pairs=%d medium=%d high=%d",policy,n,medium,high))
 assert(high>0 and high<n and medium>0 and medium<n)
 total=total+high-medium
 if high>medium then better=better+1 end
end
assert(total>0 and better>=4)
print("PASS paired tactical comparison across six styles")
local team={{id="h",role="heavy"},{id="m",role="elite_max_tier"},{id="i",role="elite_implant_tier"},{id="n",role="standard"}}
local ai=A.new(team,{faction="ML",phase=4,level=3})
local world={units={},target={hp=1,lane="A"},seed=6,policy="relocate",skill=1.6,actions=0,metrics={}}
for _,r in ipairs(team) do world.units[r.id]=unit(r.role) end
local frame=S.observation(world,team,1)
frame.units.i.reposition_lane="B";frame.units.i.reposition_cover=true
local plan=assert(A.plan(ai,frame))
S.resolve(world,team,plan,"relocate",true,0)
assert(world.units.h.in_cover and world.units.i.lane=="B" and world.units.i.in_cover)
assert(world.units.m.ammo<1 and world.units.n.ammo==1 and world.target.hp<1)
assert(world.metrics.intercept==1 and world.metrics.brace==1 and world.metrics.burst_move==1 and world.metrics.track==1)
frame.tick=2
for _,cmd in ipairs(assert(A.plan(ai,frame)).actions) do
 assert(cmd.action~="intercept" and cmd.action~="burst_move" and cmd.action~="brace")
end
assert(A.validate(ai))
print("PASS movement suppresses ordinary fire, specialist reactions execute and cool down")
local K=M.archetypes
assert(not K.profile("MX","elite_implant_tier") and not K.profile("AN","elite_max_tier"))
local cost,stock=K.price(team)
assert(cost==7 and stock==6 and not K.profile("ML","elite_max_tier").physical_spawn_allowed)
local final=A.roster({"standard","command_guard","heavy"},8,4)
assert(final[1].role=="command_guard" and final[8].role=="standard")
print("PASS specialist prices, faction eligibility and single command guard")
print("TOTAL COORDINATION 4 PASS")
