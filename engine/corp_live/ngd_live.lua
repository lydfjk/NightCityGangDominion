local W=require("ngd_corporate")
local posts=require("ngd_posts")
local Live={}
Live.__index=Live
local function distance(p,q)
 return math.sqrt((p.x-q.x)^2+(p.y-q.y)^2+(p.z-q.z)^2)
end
local function nearest(p)
 local best,range=nil,56
 for _,r in ipairs(posts) do
  local d=math.sqrt((p.x-r.a[1])^2+(p.y-r.a[2])^2+(p.z-r.a[3])^2)
  if d<range then best,range=r,d end
 end
 return best,range
end
local function fresh(self)
 self.w=W.new(0)
 self.incidents={}
 self.deadline={}
 self.nextWave=0
 self.shifts={}
 self.time=nil
 self.remainder=0
 self.player=nil
 self.statusLogged=false
 self.probed=false
 self.quiet=0
 self.delay=8
end
function Live.new(io,log)
 local self=setmetatable({io=io,log=log,enabled=true,elapsed=0,reason="warmup"},Live)
 fresh(self)
 return self
end
function Live:drain()
 local g=self.group
 if not g or not g.closing then return end
 local world=self.io:world()
 if not world then return end
 local empty=true
 for i=1,2 do
  local ok,gone=pcall(self.io.retire,self.io,world,g[i])
  if not ok or not gone then empty=false end
 end
 g.empty=empty and (g.empty or 0)+1 or 0
 if g.empty>=2 then self.group=nil end
end
function Live:stop(reason)
 self.reason=reason
 local g=self.group
 if g and not g.closing then
  self.log("withdraw "..g.id.." "..reason)
  g.closing=true
  self.delay=math.max(self.delay,15)
  pcall(self.drain,self)
 end
end
function Live:reset(travel)
 self:stop(travel and "travel" or "session")
 if not travel then fresh(self) end
 self.quiet=0
 self.delay=15
end
function Live:pause(on)
 self.overlay=on
 self.delay=math.max(self.delay,12)
 if on then self:stop("overlay") end
end
function Live:clock(t)
 if self.time and t<self.time then self:reset(false) end
 local delta=self.time and t-self.time or 0
 self.time=t
 if delta>90 then self:stop("time skip");self.delay=math.max(self.delay,8) end
 -- A very long skip expires all contracts and refills every shift.
 self.remainder=self.remainder+math.min(delta,7*86400)
 while self.remainder>=21600 do
  self.remainder=self.remainder-21600
  W.step(self.w,false)
 end
end
-- OnHit is synchronous. Never store a borrowed object or damage event for later.
function Live:hit(actor,evt)
 if not self.enabled or self.overlay or not self.player or self.io.d.loading then return end
 local victim,who,p=self.io:hit(actor,evt)
 if not victim or who~=self.player then return end
 local g=self.group
 local own=g and (victim==g[1].key and g[1] or victim==g[2].key and g[2])
 if g and (g.closing or not own or not g.post or g.alert) then return end
 local id=own and g.id or p:NGDCWCompany(actor)
 if not W.registry.companies[id] or self.incidents[id] then return end
 local c=self.io:frame()
 if not c or c.player_key~=who then return end
 local post=own and g.post or nearest(c.position)
 if own then
  local v=self.io:inspect(c,own)
  if not v or not v.attached or not v.record or not self.io:clear(c,g) then return end
 else
  if distance(c.position,actor:GetWorldPosition())>65 then return end
  if not self.io:jobsClear(c,post) then return end
 end
 if not self.time or c.seconds<self.time or c.seconds-self.time>90 then return end
 local heat=W.attack(self.w,id,own and post.key or nil)
 if not heat then return end
 if heat==1 then self.deadline[id]=c.seconds+43200 end
 if own then g.alert=true;g.grace=3 end
 self.quiet=0
 self.incidents[id]=true
 self.log("incident "..id.." heat="..heat)
end
function Live:begin(c,post,id,kind)
 local a,b=self.io:points(c,post)
 if post and not (a and b) then
  for _,option in ipairs(posts) do
   if option.key==post.key and option~=post then
    a,b=self.io:points(c,option)
    if a and b then post=option;break end
   end
  end
 end
 if not a or not b or distance(a,b)<2 then self.reason="route / camera";return end
 local g={post=post,id=id,kind=kind,a=a,b=b,age=0,alert=not post,grace=3}
 if not self.io:clear(c,g) then self.reason="job / occupied";return end
 if not self.io:prepare(c,g) then self.reason="record / tags";return end
 self.group=g
 if not self.io:spawn(c,g[1]) or not self.io:spawn(c,g[2]) or g[1].key==g[2].key then
  return self:stop("incomplete request")
 end
 self.reason="attaching"
 self.log("requested "..id.." "..(post and post.key or kind))
end
local function valid(v)
 return v.record==true and type(v.distance)=="number" and v.distance<=60
  and type(v.dead)=="boolean" and type(v.dead_flag)=="boolean" and type(v.incapacitated)=="boolean"
end
function Live:updateGroup(c,g,dt)
 g.age=g.age+dt
 if not self.io:clear(c,g) then return self:stop("job / occupied") end
 if not g.post and g.age>120 then return self:stop("hunt timeout") end
 if not g.post and not g.dispatched then
  local id,kind=W.due(self.w)
  if id~=g.id or kind~=g.kind then return self:stop("contract changed") end
 end
 if c.combat and not g.alert then return self:stop("other combat") end
 local count,ready,fighting=0,0,false
 for i=1,2 do
  local s=g[i]
  if not s.down then
   local v=self.io:inspect(c,s)
   if not v or not v.attached then
    if s.attached or g.age>7 then return self:stop("attachment lost") end
   else
    if not valid(v) then return self:stop("invalid actor / range") end
    s.attached=true
    if v.dead or v.dead_flag or v.incapacitated then
     s.down=true
     if g.post then
      local site=self.w.sites[g.post.key]
      site.guards=math.max(0,site.guards-1)
      local f=self.w.companies[g.id]
      f.losses=f.losses+1
      self.shifts[g.post.key]=self.time+21600
     end
    else
     count=count+1
     if not g.alert and s.ordered and (v.fighting or v.hostile) then return self:stop("unprovoked combat") end
     if not s.ordered then
      if not self.io:order(c,s,false) then return self:stop("neutrality failed") end
      s.ordered=true
     end
     fighting=fighting or (s.engaged and v.contact and v.hostile)
    end
   end
  end
  if s.attached then ready=ready+1 end
 end
 if ready<2 then return end
 if count==0 then return self:stop("defeated") end
 if not g.post and not g.dispatched and count<2 then return self:stop("incomplete hunt") end
 if not g.active then
  g.active=true
  self.log("attached "..g.id.." "..(g.post and g.post.key or g.kind))
 end
 self.reason=g.post and g.post.key or g.kind
 if not g.alert then return end
 for i=1,2 do
  local s=g[i]
  if not s.down and not s.engaged then
   if not self.io:order(c,s,true) then return self:stop("engage failed") end
   s.engaged=true
  end
 end
 if fighting and c.combat then
  g.grace=4
  if not g.post and not g.dispatched then
   if not W.dispatch(self.w,g.id,g.kind,2) then return self:stop("contract expired") end
   g.dispatched=true
   self.nextWave=c.seconds+21600
   self.deadline[g.id]=c.seconds+(self.w.companies[g.id].heat>=3 and 43200 or 64800)
   self.log("combat "..g.id.." "..g.kind)
  end
 else
  g.grace=g.grace-dt
  if g.grace<=0 then return self:stop("no contact") end
 end
end
function Live:tick(dt)
 if self.group and self.group.closing then self:drain();return end
 if not self.enabled or self.overlay or self.io.d.loading then return end
 local c,reason=self.io:frame()
 if not c then
  if reason~="paused" then self:stop(reason or "protected");self.quiet=0 end
  return
 end
 if self.player and c.player_key~=self.player then self:reset(false) end
 self:clock(c.seconds)
 self.player=c.player_key
 if not self.statusLogged then
  self.statusLogged=true
  self.log("free roam ready zone="..c.zone.." combat="..tostring(c.combat))
  local ok,why=pcall(self.io.explain,self.io)
  if ok then self.log(why) end
 end
 self.quiet=c.combat and 0 or self.quiet+dt
 if self.quiet>=15 then self.incidents={} end
 if self.group then
  if not self.group.closing then self:updateGroup(c,self.group,dt) end
  return
 end
 self.delay=math.max(0,self.delay-dt)
 if self.quiet<5 or c.slow or self.delay>0 or c.combat then self.reason="waiting";return end
 if not self.probed then
  self.probed=true
  local ok,why=pcall(self.io.probe,self.io,c)
  self.log((ok and "preflight " or "preflight error ")..tostring(why))
 end
 local post,range=nearest(c.position)
 local id,kind=W.due(self.w)
 if post then
  local site=self.w.sites[post.key]
  if range>47 or (self.shifts[post.key] or 0)>self.time or site.guards<2 then self.reason="perimeter / recovery";return end
  id,kind=site.operator,"post"
 elseif not id or c.zone~=1 or self.quiet<15 or c.seconds<math.max(self.nextWave,self.deadline[id] or 0) then
  self.reason="patrol";return
 end
 self.delay=2
 self:begin(c,post,id,kind)
end
function Live:update(dt)
 if type(dt)~="number" or dt~=dt or dt<=0 then return end
 self.elapsed=self.elapsed+math.min(dt,1)
 if self.elapsed<.4 then return end
 local elapsed=self.elapsed
 self.elapsed=0
 local ok,err=pcall(self.tick,self,elapsed)
 if not ok then
  self:stop("check failed")
  self.delay=10
  if self.error~=tostring(err) then self.error=tostring(err);self.log(self.error) end
 end
end
return Live
