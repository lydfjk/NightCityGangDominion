-- Injected clock/save adapter. No registration, world mutation or automatic disk writes.
-- Only a synthetic provider may advance the lab. A future verified game adapter needs its own review.
local P=require("ngd_persistence")
local B={STEP_SECONDS=21600,MAX_JUMP=21600,MAX_DELTA=5}
local function finite(n)return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function key(x)return type(x)=="string" and #x>0 and #x<=64 and x:match("^[A-Za-z0-9_-]+$")~=nil end
local function read(b)
 local ok,c=pcall(b.provider.read,b.provider)
 if not ok or type(c)~="table" then return nil,"provider unavailable" end
 if c.identity_verified~=true or not key(c.checkpoint_id) or not key(c.session_id) then return nil,"identity unknown" end
 return c
end
function B.new(core,provider,root)
 assert(type(provider)=="table" and type(provider.read)=="function" and type(root)=="string" and root~="","invalid provider/checkpoint directory")
 return setmetatable({core=core,provider=provider,root=root},{__index=B})
end
local function clear_field(self,s)
 if s.front then self.core.leave_scene(s,"runtime suspended") end
 self.core.field.clear(s)
end
function B:attach(mode,opt)
 if self.state then return nil,"detach first" end
 if self.provider.mode~="synthetic" then return nil,"live bridge disabled" end
 local c,err=read(self);if not c then return nil,err end
 local s,m,issues=P.load(self.core,self.root,c.checkpoint_id)
 if mode=="new" then
  if s or issues and #issues>0 then return nil,"existing checkpoint; load or recover explicitly" end
  s=self.core.new(opt)
 elseif mode=="load" then if not s then return nil,m end
 else return nil,"attach requires explicit new/load" end
 if not s.lab_only then return nil,"wrong campaign" end
 self.state=s;self.checkpoint_id=c.checkpoint_id;self.session_id=c.session_id
 self.invalid=false;self.previous=nil
 self.core.threats.suspend(s,"reattach");clear_field(self,s)
 return s,m
end
function B:checkpoint()
 if not self.state or self.invalid or self.provider.mode~="synthetic" then return nil,"no valid attachment" end
 local c=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;local cleanup=self.core.threats.suspend(self.state,"checkpoint identity changed");clear_field(self,self.state);return nil,"identity changed",cleanup
 end
 -- Only explicit, synthetic checkpoints. Transient encounters will be cancelled on reattach.
 return P.save(self.core,self.root,self.checkpoint_id,self.state)
end
function B:detach()
 self.details=nil
 local cleanup=self.state and self.core.threats.suspend(self.state,"detach")
 if self.state then clear_field(self,self.state) end
 self.state=nil;self.checkpoint_id=nil;self.session_id=nil;self.previous=nil;self.invalid=false;return cleanup
end
-- Both update and observation must recognize the same engagement. A faction
-- alone never grants access to a second team or another operation.
local function owns(self,s,c,requested)
 local l=s.field.leases[c.owned_field_lease_id]
 if not l or l.status~="reserved" or c.lab_sector_loaded==false then return end
 local M=self.core
 local function deployed(v)
  if not v or v.status~="reserved" then return end
  if v.kind=="mobile" then
   local g=s.mobile.groups[v.source]
   return g and g.faction==v.faction and g.state=="on_site" and M.field.at(c,g.target)
    and M.mobile.eligible(s,g.faction,g.target,g.task)
  end
  if v.kind~="operation" and v.kind~="detachment" then return end
  local o=s.active[v.source]
  local side=v.side or v.id:match(":([^:]+)$")
  return o and v.phase==o.phase and M.operation_allowed(s,o) and M.field.at(c,o.node)
   and not s.nodes[o.node].protected and v.id==v.kind..":"..o.id..":"..side
   and (side=="attack" and v.faction==o.attacker or side=="defense" and v.faction==o.defender)
 end
 if not deployed(l) then return end
 if requested and requested~=l and (l.kind=="mobile" or requested.kind=="mobile"
  or requested.source~=l.source or not deployed(requested)) then return end
 return l
end
function B:tick(dt)
 local s=self.state;if not s or self.invalid then return nil,"not attached" end
 local c,err=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;clear_field(self,s);return {blocked=err or "session changed",cleanup=self.core.threats.suspend(s,"identity changed"),reattach=true}
 end
 local H=self.core.threats
 if self.provider.mode~="synthetic" or not finite(dt) or dt<0 or dt>B.MAX_DELTA then
  self.previous=nil;clear_field(self,s);return {blocked="invalid frame or provider",cleanup=H.suspend(s,"invalid frame")}
 end
 local ok,why=H.gate(c)
 -- An idle guard post must not freeze the strategic clock.
 local post=s.front and s.front.kind=="corporate" and s.front.mode=="post"
 if post then
  local interrupted=self.core.check_scene(s,c)
  if interrupted then self.previous=nil;return {steps=0,cleanup=interrupted} end
 elseif s.front then
  self.previous=nil
  if not finite(c.game_seconds) or c.game_seconds<0 then return {blocked="unknown time",cleanup=self.core.leave_scene(s,"unknown time")} end
  local interrupted=self.core.check_scene(s,c)
  return {steps=0,battle=self.core.battle(s),cleanup=interrupted,owned_combat=c.in_combat and not interrupted}
 end
 if not ok and why=="in_combat" and c.in_combat==true and finite(c.game_seconds) and c.game_seconds>=0 then
  local l=owns(self,s,c)
  if l then
   self.previous=nil
   return {steps=0,owned_combat=true,operation=l.kind~="mobile" and l.source or nil,lease=l.id}
  end
 end
 if not ok and why=="in_combat" and c.in_combat==true and s.threats.active and s.threats.active.state=="active" and c.owned_encounter_id==s.threats.active.id and finite(c.game_seconds) and c.game_seconds>=0 then
  self.previous=nil;return {steps=0,intent=H.tick(s,c,dt),owned_combat=true}
 end
 if not ok or not finite(c.game_seconds) or c.game_seconds<0 then
  self.previous=nil;clear_field(self,s);return {blocked=why or "unverified game clock",cleanup=H.suspend(s,"protected context or unknown time")}
 end
 for id,l in pairs(s.field.leases) do
  if (l.kind=="operation" or l.kind=="detachment") and (not s.active[l.source] or not self.core.field.at(c,s.active[l.source].node) or not self.core.operation_allowed(s,s.active[l.source])) then
   self.core.field.release(s,id)
  end
 end
 if not self.previous then self.previous=c.game_seconds;return {baseline=true,steps=0} end
 local delta=c.game_seconds-self.previous;self.previous=c.game_seconds
 if delta<0 or delta>B.MAX_JUMP then clear_field(self,s);return {blocked="clock discontinuity",cleanup=H.suspend(s,"clock discontinuity")} end
 s.runtime_remainder=s.runtime_remainder+delta
 local steps=math.floor(s.runtime_remainder/B.STEP_SECONDS)
 if steps>0 then s.runtime_remainder=s.runtime_remainder-steps*B.STEP_SECONDS;self.core.step(s,steps) end
 if self.provider.local_battles==true then
  if post and s.front then return {steps=steps,battle=self.core.battle(s)} end
  local id,err=self.core.street(s,c,dt)
  return {steps=steps,battle=id and self.core.battle(s),blocked=err}
 end
 local intent=H.tick(s,c,dt)
 return {steps=steps,intent=intent}
end
function B:battle_turn(command)
 if not self.state or self.invalid or self.provider.mode~="synthetic" then return nil,"no laboratory session" end
 local c=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;clear_field(self,self.state);return nil,"session changed"
 end
 if not finite(c.game_seconds) or c.game_seconds<0 then return self.core.leave_scene(self.state,"unknown time") end
 return self.core.battle_turn(self.state,command,c)
end
-- An owned encounter may act during its own combat; native combat still wins.
local function field_context(self,id)
 local s=self.state
 if not s or self.invalid or self.provider.mode~="synthetic" then return nil,"not attached to lab"end
 local c,err=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;local cleanup=self.core.threats.suspend(s,"field identity changed");clear_field(self,s);return nil,err or "session changed",cleanup
 end
 local site=type(id)=="string" and id:match("^site:(op%d+)$")
 local l=s.field.leases[id]
 if site and s.active[site] then l={kind="operation",source=site,status="reserved"} end
 if not l or l.status~="reserved" then return nil,"no field lease"end
 local combat=c.in_combat
 local ok,why=self.core.threats.gate(c)
 if not site and not ok and why=="in_combat" and c.in_combat==true and (owns(self,s,c,l) or l.kind=="personal" and c.owned_encounter_id==l.source) then
  local q={};for k,v in pairs(c)do q[k]=v end;q.in_combat=false;c=q;ok,why=self.core.threats.gate(c)
 end
 if not ok then local cleanup=self.core.threats.suspend(s,"protected field frame");clear_field(self,s);return nil,why or "unverified field frame",cleanup end
 local node=(l.kind=="operation" or l.kind=="detachment") and s.active[l.source] and s.active[l.source].node or l.kind=="mobile" and s.mobile.groups[l.source] and s.mobile.groups[l.source].target
 if node and not self.core.field.at(c,node) then return nil,"field scene mismatch" end
 if l.kind=="personal" and not self.core.threats.active_allowed(s,l.source,c) then
  local cleanup=self.core.threats.suspend(s,"personal field context changed")
  return nil,"personal field context changed",cleanup
 end
 if (l.kind=="operation" or l.kind=="detachment") and (not s.active[l.source] or not self.core.operation_allowed(s,s.active[l.source])) then
  return nil,"operation no longer allowed"
 end
 return s,nil,nil,c,combat
end

-- Exercise the same identity and observation pipeline as the manual pilot.
-- Actor bindings are transient. Only the resulting strategic losses persist.
function B:bind_detail(id,actors)
 local s,err,_,c,combat=field_context(self,id)
 if not s then return nil,err end
 local l=s.field.leases[id]
 if not l or not l.deployment or not l.side or combat or not self.core.field.gate(c)
  or type(actors)~="table" or #actors~=l.units or l.units>2 then return nil,"invalid detail" end
 self.details=self.details or {}
 for k,b in pairs(self.details) do
  if s.field.leases[k]~=b.lease or b.hour~=s.hour then self.details[k]=nil
  else
   if b.lease==l then return nil,"already bound" end
   for _,actor in ipairs(actors) do if b.task.by_id[actor] then return nil,"actor in use" end end
  end
 end
 local roster={}
 local o=s.active[l.source]
 for i,u in ipairs(l.tactical.roster) do
  local row=self.core.records.get(l.faction,u.role)
  if not row or o.casualties[l.wave_id and (l.wave_id..":"..u.id) or u.id] then return nil,"unmapped or fallen unit" end
  roster[i]={unit=u.id,role=u.role,actor=actors[i],record=row.id}
 end
 local task=self.core.sortie.new(id..":"..l.deployment..":"..s.hour,l.faction,roster)
 if not task then return nil,"bad actor identity" end
 self.details[id]={lease=l,hour=s.hour,task=task}
 return task.id
end
function B:detail_frame(id,f)
 local s,err,_,c,combat=field_context(self,id)
 if not s then return nil,err end
 local b=self.details and self.details[id]
 local l=s.field.leases[id]
 if not b or b.lease~=l or b.hour~=s.hour or type(f)~="table" or f.synthetic~=true or f.id~=b.task.id
  or combat~=f.combat then return nil,"stale detail" end
 local t,S=b.task,self.core.sortie
 if f.kind=="withdraw" and combat and f.tick==t.tick then return S.withdraw(t,f.index,f.accepted) end
 if f.kind=="move" or f.kind=="arm" then
  if combat or f.tick~=t.tick or t.tick==0 then return nil,"stale order" end
  if f.kind=="move" then return S.dispatch(t,f.index,f.goal,f.accepted) end
  return S.arm(t,f.confirmed)
 end
 if f.kind~="observe" or type(f.tick)~="number" or f.tick<l.tactical.last_tick or f.tick<(l.loss_tick or 0) then
  return nil,"stale reading"
 end
 local o=s.active[l.source]
 for _,u in ipairs(t.units) do
  if u.state~="dead" and o.casualties[l.wave_id and (l.wave_id..":"..u.unit) or u.unit] then return nil,"unit lost" end
 end
 local before=#t.losses
 local state,why=S.observe(t,f)
 if not state then return nil,why end
 local entries={}
 for i=before+1,#t.losses do
  local loss=t.losses[i]
  local entry,reason=self.core.observe_casualty(s,id,{synthetic=true,verified=true,confirmed_dead=true,
   operation=o.id,hour=s.hour,node=o.node,phase=o.phase,side=l.side,faction=l.faction,
   deployment=l.deployment,unit=loss.unit,tick=loss.tick},c)
  if not entry then return nil,reason end
  entries[#entries+1]=entry
 end
 return state,entries
end

function B:field_frame(id,observation)
 local s,err,cleanup=field_context(self,id)
 if not s then return nil,err,cleanup end
 return self.core.field.plan(s,id,observation)
end

function B:casualty_frame(id,observation)
 local s,err,cleanup,c=field_context(self,id)
 if not s then return nil,err,cleanup end
 return self.core.observe_casualty(s,id,observation,c)
end
function B:operation_frame(id,observation)
 local s,err,cleanup,c=field_context(self,id)
 if not s then return nil,err,cleanup end
 return self.core.observe_operation(s,id,observation,c)
end
function B:corporate_attack(e)
 if not self.state or self.invalid or self.provider.mode~="synthetic" then return nil,"not attached to lab" end
 local c=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;clear_field(self,self.state)
  return nil,"session changed",self.core.threats.suspend(self.state,"corporate identity changed")
 end
 if not finite(c.game_seconds) or c.game_seconds<0 then return nil,"unknown time" end
 return self.core.observe_corporate_attack(self.state,c,e)
end
function B:assignment_frame(e)
 if not self.state or self.invalid or self.provider.mode~="synthetic" then return nil,"not attached to lab" end
 local c=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;clear_field(self,self.state)
  return nil,"session changed",self.core.threats.suspend(self.state,"assignment identity changed")
 end
 return self.core.observe_assignment(self.state,e,c)
end

-- Compatibility adapter for v0.7.1. Only a verified bastion lease supplies missing identity.
function B:bastion_frame(id,observation)
 local s,err,cleanup,c=field_context(self,id)
 if not s then return nil,err,cleanup end
 local l=s.field.leases[id]
 local o=l and l.kind=="operation" and s.active[l.source]
 if not o or o.phases~=4 or type(observation)~="table" then return nil,"no bastion" end
 local e={kind="zone",operation=o.id,node=o.node,hour=s.hour}
 for k,v in pairs(observation) do e[k]=v end
 if e.kind~="zone" then return nil,"expected control sample" end
 return self.core.observe_operation(s,id,e,c)
end
return B
