-- Separate manual field trial. No real save identity, automatic spawns or campaign writes.
local W=require("ngd_corporate")
local Pilot=require("ngd_pilot")
local D=require("ngd_corp_records")
local P={}
P.__index=P
local function valid(n) return type(n)=="number" and n>=0 and n<math.huge end
local function audited(driver,row)
 local ok,value=pcall(driver.audit,driver,row)
 return ok and value==true
end
function P.new(driver,log)
 local p=setmetatable({driver=driver,log=log,state="idle",slots={},w=W.new(0),seconds=0,n=0},P)
 for i=1,2 do p.slots[i]=Pilot.new(driver,log,i) end
 return p
end
function P:used()
 return self.slots[1].reserved+self.slots[2].reserved
end
function P:stop(reason)
 self.reason=reason
 for _,p in ipairs(self.slots) do
  if p.state~="idle" then p:stop(reason) end
 end
 self.state=self:used()>0 and "closing" or "idle"
end
function P:reset(reason)
 self:stop(reason)
 self.w=W.new(0);self.seconds=0;self.last=nil;self.player=nil;self.epoch=nil
end
function P:preview(key,n)
 if self.state~="idle" or self:used()>0 or (n~=1 and n~=2) then return false end
 local id,team
 if key then
  local a=self.w.sites[key]
  if not a or a.guards<n then return false end
  id,team=a.operator,"post"
 else
  id,team=W.due(self.w)
  if not id or n~=2 then return false end
 end
 self.key=key;self.company=id;self.team=team;self.n=n;self.reported=false;self.dispatched=false
 self.state="preview"
 for i=1,n do
  local p=self.slots[i]
  p.drill=D.get(id,team,i);p.contact=true
  if not audited(self.driver,p.drill) or not p:preview(true) then self:stop("Нет записи или безопасной точки");return false end
  if i==1 then
   if self.player and (self.player~=p.site.player_key or self.epoch~=p.site.epoch) then
    self:reset("Смена сессии");return false
   end
   self.player=p.site.player_key;self.epoch=p.site.epoch
  else
   local a,b=self.slots[1].site,p.site
   if a.epoch~=b.epoch or a.player_key~=b.player_key or (a.position.x-b.position.x)^2+(a.position.y-b.position.y)^2<3.24 then
    self:stop("Нужны две свободные точки");return false
   end
  end
 end
 self.reason="Проверьте обе стороны площадки, отсутствие других NPC и заданий"
 return true
end
function P:start(confirmed)
 if self.state~="preview" or confirmed~=true then return false end
 for i=1,self.n do
  local p=self.slots[i]
  if not audited(self.driver,p.drill) or not p:start(true,true) or not p.key or
   i==2 and p.key==self.slots[1].key then self:stop("Ошибка создания");return false end
 end
 self.state="pending";self.reason="Ожидание подтверждения NPC"
 return true
end
-- The event belongs to this trial only when target, instigator, epoch, tag
-- and record all agree. Two hits in one encounter incur a single response.
function P:hit(target,instigator)
 if self.state~="active" or self.reported or not self.key or not target or instigator~=self.player then return end
 local c=self.driver:scene(true)
 if not c or c.player_key~=self.player or c.epoch~=self.epoch then return end
 for i=1,self.n do
  local p=self.slots[i]
  if p.state=="active" and p.key==target then
   local frame=self.driver:inspect(c.world,p.id,p.tag,p.drill.id)
   if not frame or frame.owned~=true or frame.attached~=true or frame.record~=true then return end
   self.reported=true
   local heat=W.attack(self.w,self.company,self.key)
   self.reason="Удар Ви по охране. Розыск "..heat.."/5"
   self.log("player hit "..self.company.." / "..self.key.." heat="..heat)
   return true
  end
 end
end
-- Only a user-confirmed hunter trial can ask the owned pair to target the player.
-- No attitude groups, vanilla actors, or faction records are modified.
function P:engage(confirmed)
 if confirmed~=true or self.state~="active" or self.key or self.dispatched then return false end
 local id,kind=W.due(self.w)
 if id~=self.company or kind~=self.team then return false end
 for i=1,self.n do
  local p=self.slots[i]
  local ok,hostile=pcall(self.driver.hostile_to_player,self.driver,p)
  if not ok or hostile~=true then self:stop("Враждебность не подтверждена");return false end
 end
 self.dispatched=assert(W.dispatch(self.w,id,kind,self.n))
 self.reason="Враждебность подтверждена. Проверьте фактический контакт."
 return true
end
function P:advance(confirmed)
 if self.state~="idle" or not self.player or confirmed~=true then return false end
 W.step(self.w,false)
 self.log("manual trial clock "..self.w.hour)
 return true
end
function P:clock(dt,now)
 if self.state~="idle" or not self.player or not valid(now) or not valid(dt) or dt>5 then self.last=nil;return end
 local ok,c=pcall(self.driver.scene,self.driver)
 if not ok or not c then self.last=nil;return end
 if c.player_key~=self.player or c.epoch~=self.epoch then self:reset("Смена сессии");return end
 local delta=self.last and now-self.last or 0
 self.last=now
 if delta<0 or delta>math.max(2,dt*120) then return end
 self.seconds=self.seconds+delta
 if self.seconds>=21600 then
  self.seconds=self.seconds-21600;W.step(self.w,false)
 end
end
function P:update(dt,now)
 self:clock(dt,now)
 if self.state=="idle" or self.state=="quarantine" then return end
 local active=0
 for i=1,self.n do
  local p=self.slots[i]
  p:update(dt)
  if p.state=="quarantine" then
   self:stop("Неизвестное состояние NPC. Завершите испытание.")
  elseif self.state~="closing" then
   if p.state=="active" and p.frame then
    active=active+1
    if p.frame.dead or p.frame.incapacitated then
     if self.key then
      local a=self.w.sites[self.key]
      a.guards=math.max(0,a.guards-1)
      self.w.companies[self.company].losses=self.w.companies[self.company].losses+1
     end
     self:stop("Потеря бойца")
    end
   elseif p.state~="pending" and p.state~="marked" then self:stop("Конец наблюдения") end
  end
 end
 if self.state=="closing" then
  local locked=0
  for _,p in ipairs(self.slots) do if p.state=="quarantine" then locked=locked+1 end end
  if self:used()==0 then self.state="idle"
  elseif self:used()==locked then self.state="quarantine" end
 elseif self.state=="pending" and active==self.n then
  self.state="active"
  self.reason=self.key and "Пост выставлен. Удар Ви откроет заказ." or "Для проверки охоты подтвердите бой отдельно."
 end
end
return P
