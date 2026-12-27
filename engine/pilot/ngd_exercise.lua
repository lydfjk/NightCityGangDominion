-- Explicit field tests only. Shares the B1 slots and their cleanup barrier.
-- Never overrides an attitude or claims the player caused an observed death.
local S=require("ngd_sortie")
local Catalog=require("ngd_records")
local X={}
X.__index=X
local cost={standard=1,veteran=2,heavy=3,scout=2,netrunner=3,elite_max_tier=4,elite_implant_tier=4}
function X.new(team,driver,log)
 return setmetatable({team=team,driver=driver,log=log,index=1,verified={},reports={},sequence=0,
  state="idle",cooldown=0},X)
end
function X:note(message)
 self.reason=message;self.log("B2 "..message)
end
function X:close(reason)
 self.state="closing";self:note(reason)
 for i=1,self.size do
  local p=self.team.slots[i]
  if p.state~="idle" then p:stop(reason) end
 end
 self:finish()
end
function X:finish()
 if self.team:used()~=0 then return end
 local t=self.task
 if t then
  local count=#t.losses
  local passed=t.state=="formed" and self.reason=="complete drill"
  if passed and #t.units==1 then self.verified[self.row.id]=true end
  local report={id=t.id,paid=self.price,arrivals=t.arrived,orders=t.orders,losses=t.losses,
   engaged=t.engaged==true,reason=self.reason,cleared=self.size,units=t.units}
  self.reports[#self.reports+1]=report
  self.run.losses=self.run.losses+count
  self:note(string.format("%s %s | arrived %d/%d | combat %s | dead %d | cleared %d",
   t.id,report.reason,t.arrived,t.orders,tostring(report.engaged),count,self.size))
  self.cooldown=5
 end
 for i=1,self.size do
  local p=self.team.slots[i]
  p.drill=nil;p.contact=nil;p.post=nil
 end
 self.task=nil;self.size=0;self.state="idle"
 if self.reset then self.run=nil;self.verified={};self.reports={};self.reset=nil end
end
function X:suspend(reason)
 if self.state=="idle" then self.run=nil;self.verified={};self.reports={};return end
 self.reset=true;self:close(reason)
end
function X:preview(index,n)
 local row=Catalog.rows[index]
 if self.state~="idle" or self.team.state~="idle" or self.team:used()~=0 or not self.team.session.passed[2]
  or not row or (n~=1 and n~=2) or self.cooldown>0 then return false end
 local regular=Catalog.get(row.faction,"standard")
 if self.run and self.run.row~=row or row~=regular and not self.verified[regular.id]
  or n==2 and not self.verified[row.id] then self:note("Complete the solo drill first");return false end
 local price=cost[row.role]+n-1
 if self.run and self.run.supply<price then self:note("Out of exercise supplies");return false end
 self.size=n;self.row=row;self.price=price
 for i=1,n do
  local p=self.team.slots[i]
  p.drill=i==1 and row or regular
  local ok,valid=pcall(self.driver.audit,self.driver,p.drill)
  if not ok or not valid or not p:preview(true) then self:close("record or preview rejected");return false end
  local checked,v=pcall(self.driver.post,self.driver,p.site.position)
  if not checked or not v then self:close("no verified post");return false end
  p.post=v
 end
 if n==2 then
  local a,b=self.team.slots[1],self.team.slots[2]
  local function near(x,y)return (x.x-y.x)^2+(x.y-y.y)^2<3.24 end
  if near(a.site.position,b.site.position) or near(a.post,b.post) or near(a.post,b.site.position)
   or a.site.epoch~=b.site.epoch or a.site.player_key~=b.site.player_key then
   self:close("overlapping positions");return false
  end
 end
 self.state="preview";self:note("Check both spawn and 4 m ahead for each lane");return true
end
function X:start(confirmed)
 if confirmed~=true or self.state~="preview" or self.team:used()~=0 then return false end
 local roster={}
 for i=1,self.size do
  local p=self.team.slots[i]
  local ok,valid=pcall(self.driver.audit,self.driver,p.drill)
  if not ok or not valid or not p:start(true,true) or not p.key then self:close("partial deployment");return false end
  roster[i]={actor=p.key,record=p.drill.id,role=p.drill.role,unit="b2_"..(self.sequence+1).."_"..i}
 end
 local t=S.new("B2_"..(self.sequence+1),self.row.faction,roster)
 if not t then self:close("duplicate actor");return false end
 self.run=self.run or {row=self.row,waves=0,losses=0,supply=12}
 self.run.supply=self.run.supply-self.price;self.run.waves=self.run.waves+1
 self.sequence=self.sequence+1;self.task=t;self.state="active"
 self:note(t.id.." wave "..self.run.waves.." | assembling")
 return true
end
function X:advance()
 local t=self.task
 if self.state~="active" or t.state~="ready" then return false end
 local i=t.arrived+1
 local p=self.team.slots[i]
 if not S.can_move(t,i,p.post) then self:close("lane unavailable");return false end
 local ok,sent=pcall(self.driver.move,self.driver,p,p.post)
 if not ok or not S.dispatch(t,i,p.post,sent) then self:close("move rejected");return false end
 self:note(t.id.." move sent to "..p.key);return true
end
function X:contact(confirmed)
 if self.state~="active" or self.size~=2 or not S.arm(self.task,confirmed) then return false end
 for i=1,self.size do self.team.slots[i].contact=true end
 self:note("Combat observation enabled. Native attitudes unchanged.");return true
end
function X:complete()
 if self.state~="active" or self.task.state~="formed" then return false end
 self:close("complete drill");return true
end
function X:withdraw(i)
 if self.state~="active" then return false end
 local goal=S.fallback_goal(self.task,i)
 if not goal then return false end
 local p=self.team.slots[i]
 local ok,sent=pcall(self.driver.move,self.driver,p,goal,true)
 if not ok or not S.withdraw(self.task,i,sent) then self:note("withdraw rejected");return false end
 self:note(self.task.id.." withdraw sent to "..p.key);return true
end
function X:update(dt)
 if self.state=="idle" then
  if self.cooldown>0 and type(dt)=="number" and dt>0 and dt<=1 then
   local ok,c=pcall(self.driver.scene,self.driver)
   if ok and c then self.cooldown=math.max(0,self.cooldown-dt) end
  end
  return
 end
 if self.state=="closing" then
  for i=1,self.size do self.team.slots[i]:update(dt) end
  self:finish();return
 end
 if dt==0 then return end
 if type(dt)~="number" or not (dt>0 and dt<=1) then self:close("invalid interval");return end
 local t=self.task
 local actors,ready,combat={},true,nil
 for i=1,self.size do
  local p=self.team.slots[i]
  p:update(dt)
  if not t then
   if p.state~="marked" then self:close("invalid preview");return end
  elseif t.units[i].state~="dead" then
   local a=p.frame
   if p.state=="pending" then ready=false
   elseif p.state~="active" or not a or a.owned~=true or not a.record or not a.distance or not (a.distance<25)
    or combat~=nil and a.combat~=combat then self:close("lost contact or invalid scene");return
   else
    combat=a.combat
    actors[p.key]={pos=a.pos,attached=a.attached,owned=a.owned,record=p.drill.id,dead=a.dead,dead_flag=a.dead_flag,
     incapacitated=a.incapacitated,hostile=a.hostile,fighting=a.fighting}
   end
  end
 end
 if not t or not ready then return end
 local arrived,losses=t.arrived,#t.losses
 local state,err=S.observe(t,{id=t.id,tick=t.tick+1,dt=dt,combat=combat,actors=actors})
 if not state then self:close(err);return end
 for _,u in ipairs(t.units) do
  if u.first_combat==t.tick then self:note(t.id.." combat state "..u.actor) end
 end
 if arrived~=t.arrived then
  for _,u in ipairs(t.units) do
   if u.order and u.order.arrival==t.tick then self:note(t.id.." arrived "..u.actor) end
   if u.fallback and u.fallback.arrival==t.tick then self:note(t.id.." withdrew "..u.actor) end
  end
 end
 for i=losses+1,#t.losses do
  local e=t.losses[i]
  self:note(t.id.." loss "..e.actor.." / "..e.unit.." / "..e.role.." tick "..e.tick)
  self.team.slots[t.by_id[e.actor]]:stop("confirmed death")
 end
 if state=="stopped" then self:close(t.reason) end
end
return X
