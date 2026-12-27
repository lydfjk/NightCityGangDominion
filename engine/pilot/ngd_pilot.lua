-- B1: a single session-local actor. The dedicated pilot has no campaign and
-- cannot take control of a street NPC. Exceptions never release a pending slot.
local Pilot={}
Pilot.__index=Pilot
Pilot.record="Character.spr_animals_bouncer1_ranged1_omaha_mb"
local function finite(x) return type(x)=="number" and x==x and math.abs(x)<1e7 end
local function valid(c)
 return c and c.ready==true and c.safe==true and c.player_key and c.world and c.position
  and finite(c.position.x) and finite(c.position.y) and finite(c.position.z)
end
local function same(mark,c)
 return valid(c) and c.player_key==mark.player_key and c.epoch==mark.epoch
end
local function distance(a,b)
 return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
function Pilot.new(driver,log,slot)
 return setmetatable({driver=driver,log=log,state="idle",reserved=0,serial=0,slot=slot or 1},Pilot)
end
function Pilot:set(state,why)
 if self.state~=state or self.reason~=why then
  self.state=state;self.reason=why
  self.log(state.." | "..why)
 end
end
function Pilot:mark(confirmed)
 if confirmed~=true or self.reserved~=0 then return false end
 local ok,c=pcall(self.driver.scene,self.driver)
 if not ok or not valid(c) or not c.orientation or not c.epoch then
  self:stop("verified free roam required");return false
 end
 local checked,ground=pcall(self.driver.ground,self.driver,c.position)
 if not checked then self.log("navigation: "..tostring(ground)) end
 if not checked or not ground then self:stop("unverified ground");return false end
 c.position=ground
 self.range=0;self.site=c;self.age=0;self.observed=nil;self.attitude=nil
 self:set("marked","move 6-15 m away on the same open surface")
 return true
end
function Pilot:preview(confirmed)
 if not self:mark(confirmed) then return false end
 local origin=self.site.position
 local ok,point,x,y=pcall(self.driver.preview,self.driver,self.site,self.slot)
 if not ok then self.log("preview: "..tostring(point)) end
 if not ok or not point or not finite(x) or not finite(y) then self:stop("no visible test ground");return false end
 self.site.position=point;self.site.visible_test=true;self.site.x=x;self.site.y=y
 self.range=distance(origin,point)
 self:set("marked","VISIBLE inspection only - verify clear ground")
 return true
end
function Pilot:start(confirmed,visible)
 if confirmed~=true or self.state~="marked" or self.reserved~=0 then return false end
 if (visible==true)~=(self.site.visible_test==true) then return false end
 local ok,c=pcall(self.driver.scene,self.driver)
 if not ok or not same(self.site,c) or self.age>=90 then self:stop("site invalid");return false end
 local d=distance(c.position,self.site.position)
 if d<6 or d>15 or math.abs(c.position.z-self.site.position.z)>1.5 then
  self:set("marked","need 6-15 m, same level");return false
 end
 local checked,ground=pcall(self.driver.ground,self.driver,self.site.position)
 if not checked or not ground or distance(ground,self.site.position)>.6 then self:stop("ground changed");return false end
 if visible then
  local ok2,p,x,y=pcall(self.driver.preview,self.driver,c,self.slot)
  if not ok2 or not p or distance(p,self.site.position)>.3 or math.abs(x-self.site.x)>.025 or math.abs(y-self.site.y)>.025 then
   self:stop("preview moved");return false
  end
 end
 self.site.world=c.world
 self.serial=self.serial+1
 local made,spec,tag=pcall(self.driver.prepare,self.driver,self.site,self.drill and self.drill.id or Pilot.record,self.serial.."_"..self.slot)
 if not made then self.log("prepare: "..tostring(spec)) end
 if not made or not spec or not tag then self:stop("record, tag or spec unavailable");return false end
 self.reserved=1;self.tag=tag;self.age=0;self.absent=0;self.deleting=false;self.frame=nil;self.cleared=false
 self:set("pending","one slot reserved")
 local created,id=pcall(self.driver.create,self.driver,self.site.world,spec)
 if not created or not id then
  self:set("quarantine","unknown creation result, slot locked until exit")
  return false
 end
 self.id=id
 self.key=self.driver.entityKey(id)
 self.log("create returned ID "..tostring(self.key).." for "..tostring(tag))
 return true
end
function Pilot:cleanup()
 if not self.id then return end
 local ok,obs=pcall(self.driver.inspect,self.driver,self.site.world,self.id,self.tag)
 if not ok or not obs then self.absent=0;return end
 if obs.absent==true and obs.owned==false then
  -- No success on a single missing handle or while the world is unloading.
  if not self.seen and not self.deleting then return end
  self.absent=self.absent+1
  if self.absent>=2 then
   self.id=nil;self.tag=nil;self.site=nil;self.reserved=0;self.seen=nil;self.cleared=true
   self:set("idle","absence confirmed twice")
  end
  return
 end
 self.absent=0
 if obs.unregistered==true and self.deleting then return end
 if obs.owned~=true then self:set("quarantine","ownership not proven");return end
 self.seen=true
 if not self.deleting then
  local sent,accepted=pcall(self.driver.remove,self.driver,self.site.world,self.id,self.tag)
  if sent and accepted==true then self.deleting=true;self:set("closing","awaiting disappearance") end
 end
end
function Pilot:stop(why)
 if self.reserved==0 then self.site=nil;self:set("idle",why);return end
 -- Repeated stop requests in the same frame must not advance absence twice.
 if self.state=="quarantine" or self.state=="closing" then return end
 self:set("closing",why)
 self:cleanup()
end
function Pilot:update(dt)
 self.frame=nil
 if self.state=="idle" or self.state=="quarantine" then return end
 if self.state=="closing" then self:cleanup();return end
 if not finite(dt) or dt<0 or dt>5 then self:stop("frame gap");return end
 self.age=self.age+dt
 local ok,c=pcall(self.driver.scene,self.driver,self.drill and self.contact)
 if not ok then self.log("scene: "..tostring(c));self:stop("scene unavailable");return end
 if not same(self.site,c) then self:stop(c and "new player or session" or "unsafe scene");return end
 if self.state=="marked" then
  self.range=distance(c.position,self.site.position)
  if self.age>=90 then self:stop("mark expired") end
  return
 end
 if self.age>=(self.drill and 85 or 30) or distance(c.position,self.site.position)>25 then self:stop("test limit");return end
 local seen,obs=pcall(self.driver.inspect,self.driver,self.site.world,self.id,self.tag,self.drill and self.drill.id)
 if not seen or not obs then self:stop("observation unavailable");return end
 if obs.owned~=true then
  if self.seen or self.age>=8 then self:stop("ownership lost or timed out") end
  return
 end
 self.seen=true
 if obs.attached~=true then
  if self.state=="active" or self.age>=8 then self:stop("attachment missing") end
  return
 end
 if obs.record~=true or type(obs.dead)~="boolean" then self:stop("unknown actor or health");return end
 obs.combat=c.combat
 self.frame=obs
 self.attitude=obs.attitude or "unknown"
 self.observed=obs.dead and "dead" or "alive"
 self:set("active",self.observed.." | attitude "..self.attitude)
 if not (self.drill and self.contact) and (obs.dead or obs.hostile==true) or not obs.attitude then self:stop("end observation") end
end
return Pilot
