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
 self.state=s;self.checkpoint_id=c.checkpoint_id;self.session_id=c.session_id
 self.invalid=false;self.previous=nil
 self.core.threats.suspend(s,"reattach");self.core.field.clear(s)
 return s,m
end
function B:checkpoint()
 if not self.state or self.invalid or self.provider.mode~="synthetic" then return nil,"no valid attachment" end
 local c=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;local cleanup=self.core.threats.suspend(self.state,"checkpoint identity changed");self.core.field.clear(self.state);return nil,"identity changed",cleanup
 end
 -- Only explicit, synthetic checkpoints. Transient encounters will be cancelled on reattach.
 return P.save(self.core,self.root,self.checkpoint_id,self.state)
end
function B:detach()
 local cleanup=self.state and self.core.threats.suspend(self.state,"detach")
 if self.state then self.core.field.clear(self.state) end
 self.state=nil;self.checkpoint_id=nil;self.session_id=nil;self.previous=nil;self.invalid=false;return cleanup
end
function B:tick(dt)
 local s=self.state;if not s or self.invalid then return nil,"not attached" end
 local c,err=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;self.core.field.clear(s);return {blocked=err or "session changed",cleanup=self.core.threats.suspend(s,"identity changed"),reattach=true}
 end
 local H=self.core.threats
 if self.provider.mode~="synthetic" or not finite(dt) or dt<0 or dt>B.MAX_DELTA then
  self.previous=nil;self.core.field.clear(s);return {blocked="invalid frame or provider",cleanup=H.suspend(s,"invalid frame")}
 end
 local ok,why=H.gate(c)
 if not ok and why=="in_combat" and c.in_combat==true and s.threats.active and s.threats.active.state=="active" and c.owned_encounter_id==s.threats.active.id and finite(c.game_seconds) and c.game_seconds>=0 then
  self.previous=nil;return {steps=0,intent=H.tick(s,c,dt),owned_combat=true}
 end
 if not ok or not finite(c.game_seconds) or c.game_seconds<0 then
  self.previous=nil;self.core.field.clear(s);return {blocked=why or "unverified game clock",cleanup=H.suspend(s,"protected context or unknown time")}
 end
 if not self.previous then self.previous=c.game_seconds;return {baseline=true,steps=0} end
 local delta=c.game_seconds-self.previous;self.previous=c.game_seconds
 if delta<0 or delta>B.MAX_JUMP then self.core.field.clear(s);return {blocked="clock discontinuity",cleanup=H.suspend(s,"clock discontinuity")} end
 s.runtime_remainder=s.runtime_remainder+delta
 local steps=math.floor(s.runtime_remainder/B.STEP_SECONDS)
 if steps>0 then s.runtime_remainder=s.runtime_remainder-steps*B.STEP_SECONDS;self.core.step(s,steps) end
 local intent=H.tick(s,c,dt)
 return {steps=steps,intent=intent}
end
-- An owned encounter may act during its own combat; native combat still wins.
local function field_context(self,id)
 local s=self.state
 if not s or self.invalid or self.provider.mode~="synthetic" then return nil,"not attached to lab"end
 local c,err=read(self)
 if not c or c.checkpoint_id~=self.checkpoint_id or c.session_id~=self.session_id then
  self.invalid=true;self.previous=nil;local cleanup=self.core.threats.suspend(s,"field identity changed");self.core.field.clear(s);return nil,err or "session changed",cleanup
 end
 local l=s.field.leases[id];if not l or l.status~="reserved" then return nil,"no field lease"end
 local ok,why=self.core.threats.gate(c)
 if not ok and why=="in_combat" and c.in_combat==true and (c.owned_field_lease_id==id or l.kind=="personal" and c.owned_encounter_id==l.source) then
  local q={};for k,v in pairs(c)do q[k]=v end;q.in_combat=false;c=q;ok,why=self.core.threats.gate(c)
 end
 if not ok then local cleanup=self.core.threats.suspend(s,"protected field frame");self.core.field.clear(s);return nil,why or "unverified field frame",cleanup end
 local node=l.kind=="operation" and s.active[l.source] and s.active[l.source].node or l.kind=="mobile" and s.mobile.groups[l.source] and s.mobile.groups[l.source].target
 if node and not self.core.field.at(c,node) then return nil,"field scene mismatch" end
 if l.kind=="personal" and not self.core.threats.active_allowed(s,l.source,c) then
  local cleanup=self.core.threats.suspend(s,"personal field context changed")
  return nil,"personal field context changed",cleanup
 end
 return s
end

function B:field_frame(id,observation)
 local s,err,cleanup=field_context(self,id)
 if not s then return nil,err,cleanup end
 return self.core.field.plan(s,id,observation)
end

function B:bastion_frame(id,observation)
 local s,err,cleanup=field_context(self,id)
 if not s then return nil,err,cleanup end
 return self.core.observe_bastion(s,id,observation)
end
return B
