-- Small unit exercise shared by the CET adapter and the strategic test port.
-- All coordinates are observed at runtime. A command receipt is not arrival.
local S={}
local function point(p)
 if type(p)~="table" then return false end
 for _,k in ipairs({"x","y","z"}) do
  if type(p[k])~="number" or not (math.abs(p[k])<1e6) then return false end
 end
 return true
end
local function copy(p)return {x=p.x,y=p.y,z=p.z} end
local function dist(a,b)return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function key(x)return type(x)=="string" and #x>0 and #x<=128 end
function S.new(id,faction,roster)
 if not key(id) or not key(faction) or type(roster)~="table" or #roster<1 or #roster>2 then return end
 local t={id=id,faction=faction,units={},by_id={},state="assembling",tick=0,clock=0,losses={},arrived=0,orders=0}
 local seen={}
 for i,r in ipairs(roster) do
  if type(r)~="table" or not key(r.actor) or not key(r.unit) or not key(r.record) or not key(r.role)
   or t.by_id[r.actor] or seen[r.unit] then return end
  seen[r.unit]=true;t.by_id[r.actor]=i
  t.units[i]={actor=r.actor,unit=r.unit,role=r.role,record=r.record,state="pending"}
 end
 return t
end
function S.can_move(t,index,goal)
 local u=t.units[index]
 if t.state~="ready" or index~=t.arrived+1 or not u or u.state~="ready"
  or not point(goal) or dist(u.pos,goal)<2 or dist(u.pos,goal)>8 or math.abs(u.pos.z-goal.z)>1 then return false end
 for _,ally in ipairs(t.units) do
  if ally~=u and dist(ally.pos,goal)<1.8 then return false end
 end
 return true
end
function S.dispatch(t,index,goal,accepted)
 if accepted~=true or not S.can_move(t,index,goal) then return false end
 local u=t.units[index]
 t.orders=t.orders+1
 u.order={from=copy(u.pos),goal=copy(goal),issued=t.tick,elapsed=0,dwell=0,samples=0}
 t.state="moving";u.state="moving"
 return true
end
function S.arm(t,confirmed)
 if t.state~="formed" or confirmed~=true then return false end
 t.state="contact";return true
end
-- A withdrawal is an independent, reversible movement order. Keep observing
-- every loss while it is in progress, including the withdrawing fighter.
function S.fallback_goal(t,index)
 local u=t.units[index]
 if t.state~="contact" or not t.engaged or not u or not u.engaged or u.state~="arrived" or u.fallback
  or u.down or not u.hostile or (u.samples or 0)>0 then return end
 local dest=u.order.from
 local delta=dist(u.pos,dest)
 if delta<2 or delta>8 or math.abs(u.pos.z-dest.z)>1 then return end
 for _,ally in ipairs(t.units) do
  if ally~=u and ally.state~="dead" and dist(ally.pos,dest)<1.8 then return end
 end
 return copy(dest)
end
function S.withdraw(t,index,accepted)
 local goal=S.fallback_goal(t,index)
 if not goal or accepted~=true then return false end
 local u=t.units[index]
 u.fallback={from=copy(u.pos),goal=goal,issued=t.tick,elapsed=0,dwell=0,samples=0}
 t.orders=t.orders+1
 return true
end
local function monitor(o,pos,t)
 o.elapsed=o.elapsed+t.dt
 if o.elapsed>12 then return "timeout" end
 if dist(pos,o.goal)<=1 and dist(pos,o.from)>=1.5 then
  o.dwell=o.dwell+t.dt;o.samples=o.samples+1
 else o.dwell=0;o.samples=0 end
 if o.samples>=2 and o.dwell>=.25 then o.arrival=t.tick;return "arrived" end
end
local function valid(t,f)
 if type(f)~="table" or f.id~=t.id or f.tick~=t.tick+1 or type(f.dt)~="number" or not (f.dt>0 and f.dt<=1)
  or type(f.combat)~="boolean" or type(f.actors)~="table" then return false end
 for id in pairs(f.actors) do if not t.by_id[id] then return false end end
 for _,u in ipairs(t.units) do
  local a=f.actors[u.actor]
  if u.state=="dead" then
   if a then return false end
  elseif type(a)~="table" or a.owned~=true or a.attached~=true or a.record~=u.record or not point(a.pos)
   or type(a.hostile)~="boolean" or type(a.dead)~="boolean" or type(a.dead_flag)~="boolean"
   or type(a.incapacitated)~="boolean" or a.fighting~=nil and type(a.fighting)~="boolean" then return false end
 end
 return true
end
local function stop(t,why)t.state="stopped";t.reason=why;return t.state end
function S.observe(t,f)
 if t.state=="stopped" or not valid(t,f) then return nil,"invalid detail frame" end
 t.tick=f.tick;t.clock=t.clock+f.dt
 local matched,dying=false,false
 for _,u in ipairs(t.units) do
  local a=f.actors[u.actor]
  if a then
   if t.state~="contact" and (a.dead or a.dead_flag or a.incapacitated or a.hostile or f.combat or a.fighting) then
    return stop(t,"unexpected contact")
   end
   if a.hostile and f.combat then matched=true end
   if u.engaged and a.dead and a.dead_flag then dying=true end
  end
 end
 if f.combat and not matched and not dying then return stop(t,"unattributed combat") end
 local live,incap=0,0
 for _,u in ipairs(t.units) do
  local a=f.actors[u.actor]
  if a then
   u.pos=copy(a.pos)
   if t.state=="contact" then
    u.down=a.incapacitated or a.dead_flag or a.dead;u.hostile=f.combat and a.hostile and a.fighting==true
    if u.fallback and not u.fallback.result and not u.down then
     local result=monitor(u.fallback,u.pos,f)
     u.fallback.result=result
     if result=="arrived" then t.arrived=t.arrived+1 end
    end
    -- A downed, detached or missing actor is not proof of death. Require a
    -- previous living observation and two independent, consecutive readings.
    if u.hostile and not u.down and not u.engaged then
     u.engaged=true;u.first_combat=f.tick;t.engaged=true
    end
    if a.dead and a.dead_flag then
     u.samples=(u.samples or 0)+1
     if u.samples>=2 then
      u.state="dead"
      t.losses[#t.losses+1]={unit=u.unit,actor=u.actor,role=u.role,operation=t.id,tick=f.tick,engaged=u.engaged==true}
     end
    else
     u.samples=0
     if a.incapacitated and not a.dead and not a.dead_flag then incap=incap+1 end
    end
   elseif u.state=="moving" then
    local result=monitor(u.order,u.pos,f)
    if result=="timeout" then return stop(t,"movement timeout") end
    if result=="arrived" then
     u.state="arrived";t.arrived=t.arrived+1
     t.state=t.arrived==#t.units and "formed" or "ready"
    end
   elseif u.state=="arrived" and dist(u.pos,u.order.goal)>1.5 then
    return stop(t,"formation broken")
   elseif u.state=="pending" then u.state="ready" end
   if u.state~="dead" then live=live+1 end
  end
 end
 if t.state=="assembling" then t.state="ready" end
 if live==0 then return stop(t,"all deaths confirmed") end
 if live==incap then return stop(t,"incapacitated") end
 if t.clock>=75 then return stop(t,"exercise timeout") end
 return t.state
end
return S
