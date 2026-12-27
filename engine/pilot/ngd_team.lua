-- One owner for the two physical slots. Each slot retains its own Codeware
-- tag and handle until removal is independently confirmed.
local Pilot=require("ngd_pilot")
local R=require("ngd_recon")
local Team={}
Team.__index=Team
function Team.new(driver,log)
 local self=setmetatable({log=log,slots={},state="idle",size=0,session=R.new()},Team)
 for i=1,2 do self.slots[i]=Pilot.new(driver,log,i) end
 return self
end
function Team:used()return self.slots[1].reserved+self.slots[2].reserved end
function Team:stop(reason)
 for i=1,self.size do
  local p=self.slots[i]
  if p.state~="idle" then p:stop(reason) end
 end
 self.state="closing";self.reason=reason
 self:finish()
end
function Team:finish()
 if self:used()~=0 then return end
 local t=self.session.task
 if t then
  local cleared={}
  for i=1,self.size do local p=self.slots[i];cleared[p.key]=p.cleared end
  local report=R.finish(self.session,t.id,cleared)
  if not report then return end
  self.reason="Recon "..report.id.." | "..report.outcome.." | intel +"..report.gain
  self.log(self.reason.." | cleared="..report.size)
 end
 self.state="idle";self.size=0
 if self.reset then self.session=R.new();self.reset=nil end
end
function Team:mark(n,visible)
 if self.state~="idle" or self:used()~=0 or (n~=1 and n~=2) or
  (n==2 and (not self.session.passed[1] or visible~=true)) then return false end
 self.visible=visible;self.size=n
 for i=1,n do
  local p=self.slots[i]
  local ok
  if visible then ok=p:preview(true) else ok=p:mark(true) end
  if not ok then self:stop(p.reason);return false end
 end
 if n==2 then
  local a,b=self.slots[1].site,self.slots[2].site
  if a.epoch~=b.epoch or a.player_key~=b.player_key or (a.position.x-b.position.x)^2+(a.position.y-b.position.y)^2<3.24 then
   self:stop("need two distinct clear sites");return false
  end
 end
 self.state="marked";self.reason=self.slots[1].reason
 return true
end
function Team:start(n,visible)
 if self.state~="marked" or self.size~=n or self.visible~=visible then return false end
 local ids={}
 for i=1,n do
  local p=self.slots[i]
  if not p:start(true,visible) or not p.key then self:stop(p.reason or "start denied");return false end
  ids[i]=p.key
 end
 if not R.begin(self.session,ids) then self:stop("duplicate identity");return false end
 self.state="tracking";self.reason="Keep every scout on screen at 6-15 m"
 return true
end
function Team:update(dt)
 if self.state=="idle" then return end
 local members,ready={},true
 for i=1,self.size do
  local p=self.slots[i]
  p:update(dt)
  if self.state=="marked" and p.state~="marked" then self:stop(p.reason);return end
  if self.state=="tracking" then
   if p.frame then members[p.key]=p.frame else ready=false end
  end
 end
 if self.state=="closing" then self:finish();return end
 if self.state~="tracking" then return end
 local t=self.session.task
 if ready then
  local state,err=R.observe(t,{operation=t.id,tick=t.tick+1,dt=dt,members=members})
  if state~="tracking" then self:stop(state or err);return end
 end
 for i=1,self.size do
  local p=self.slots[i]
  if p.state~="active" and p.state~="pending" then self:stop(p.reason);return end
 end
end
return Team
