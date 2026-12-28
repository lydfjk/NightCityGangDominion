-- Optional manual-save adapter. No game file access and no request to save.
-- A verified new save creates one immutable record in CET's own directory.
local M=require("core")
local Codec=require("ngd_persistence")
local Journal={}
Journal.__index=Journal
local function valid(n,max)
 return type(n)=="number" and n>=0 and n<max
end
local function digits(value)
 local str=tostring(value)
 return str:match("^(%d+)ULL$") or str:match("^(%d+)$")
end
function Journal.metadata(info)
 if not info or info.isValid~=true or info:NGDLocalManual()~=true then return end
 local branch=info.playthroughID
 local elapsed,played=tonumber(info.playthroughTime),tonumber(info.playTime)
 local stamp,size=digits(info.timestamp),digits(info.fileSize)
 if type(branch)~="string" or #branch~=16 or not branch:match("^[%x]+$") or branch:match("^0+$")
  or not valid(elapsed,1e9) or not valid(played,1e9) or not stamp or #stamp>12 or tonumber(stamp)==0
  or not size or #size>12 or tonumber(size)==0 then return end
 -- The list index changes across loads. Two clocks and the playthrough form
 -- the lookup key. A mismatch in the remaining evidence vetoes the read.
 local id=string.format("ws_%s_%.0f_%.0f",branch,elapsed*1000,played*1000)
 return {id=id,branch=branch,elapsed=elapsed,played=played,stamp=tonumber(stamp),size=size}
end
local function same(a,b)
 return a and b and a.id==b.id and a.branch==b.branch and a.elapsed==b.elapsed
  and a.played==b.played and a.size==b.size and a.stamp==b.stamp
end
local function path(id)
 assert(#id<=64 and id:match("^[%w_]+$"))
 return "ngd_"..id..".dat"
end
local disk={}
function disk.read(id)
 local f=io.open(path(id),"rb")
 if not f then return nil end
 local data=f:read(Codec.MAX+33)
 f:close()
 return data or ""
end
function disk.create(id,bytes)
 -- CET may not offer os.rename. Never truncate an earlier checkpoint.
 -- A partial file fails the codec and cannot become a parent.
 local f=io.open(path(id),"ab")
 if not f then return false end
 local written=f:seek("end")==0 and f:write(bytes)
 local closed=f:close()
 return written and closed and disk.read(id)==bytes
end
function Journal.new(controller,log,trial,store)
 return setmetatable({d=controller,log=log,trial=trial,store=store or disk,rows={}},Journal)
end
function Journal:select(index,elapsed)
 local meta=self.rows[index]
 local previous=self.landing
 self.landing=nil
 local resume=previous and same(previous.meta,meta) and same(self.current or self.anchor,meta)
  and valid(elapsed,1e9) and elapsed>=meta.elapsed and previous or nil
 self.pending=nil;self.anchor=nil;self.list=nil;self.rows={};self.current=nil;self.status=nil
 self.loading=meta and {meta=meta,age=0,resume=resume,elapsed=elapsed} or nil
 self.log(meta and "checkpoint manual selected" or "checkpoint unknown selection")
 if resume then self.log("checkpoint repeat selection elapsed="..math.floor(elapsed-meta.elapsed)) end
end
function Journal:reset(travel,loading)
 self.pending=nil
 if travel and self.current then self.epoch=self.d.io.d.epoch
 elseif not travel then self.current=nil;self.anchor=nil;self.status=nil;self.landing=nil end
 if travel then self.loading=nil
 elseif loading and self.loading then self.loading.seen=true end
end
-- Only a committed record can reach the controller. Validate the complete
-- snapshot before replacing the current state or touching the game clock.
local function ready(s)
 return s and not s.lab_only and s.scenario=="watson-1" and s.district
  and not s.district.engaged and not s.threats.active and not s.front and not next(s.field.leases)
end
local function decode(data,key,meta)
 local s=Codec.decode(M,data,key)
 local ref=ready(s) and s.district.checkpoint
 if type(ref)=="table" and type(ref.meta)=="table" and same(meta,ref.meta)
  and type(ref.parent)=="string" and ref.parent~=key then return s,ref end
end
function Journal:recover(c,meta,key)
 local d=self.d
 if not c or not meta or d.enabled or d.group or d.s.district.checkpoint then return false end
 local data=self.store.read(key)
 if data==nil then return nil end
 local s,ref=decode(data,key,meta)
 if not s then return false end
 d.s=s;d.patrol=ref.patrol;d.usedPatrol=ref.used
 d.nextHour=ref.nextHour;d.nextClash=ref.nextClash
 d.time=c.seconds;d.player=c.player_key;d.deferred=0;d.confirm=nil
 self.log("checkpoint restored hour="..s.hour)
 return true
end
-- On a pause-menu reload GetPlaythroughTime may include time spent
-- since the previous load. Accept continuity only for the last verified
-- snapshot, with a fresh load event and the same in-world landing.
local function repeatLanding(load,c,now)
 local a,p=load.resume,c.position
 return a and p and valid(c.seconds,1e9) and math.abs(c.seconds-a.seconds)<=10
  and now>=load.elapsed-1 and now<=load.elapsed+120
  and math.abs(p.x-a.x)<=1 and math.abs(p.y-a.y)<=1 and math.abs(p.z-a.z)<=1
end
function Journal:attach(c,dt,allowTrialRead,why)
 if self.current and self.epoch~=self.d.io.d.epoch then self:reset(false,false) end
 local load=self.loading
 if not load then return end
 -- The game can wait indefinitely for Space after a confirmed load.
 -- Keep timing unconfirmed selections and other unavailable contexts.
 if load.seen and not c and why=="loading" then return end
 load.age=load.age+dt
 if load.age>120 then
  self.loading=nil;self.status="Загрузка не подтверждена. Сессия временная."
  self.log("checkpoint selection expired");return
 end
 if not load.seen or not c then return end
 self.loading=nil
 local meta,d=load.meta,self.d
 local now=c.player:NGDElapsed()
 local late=valid(now,1e9) and now>meta.elapsed+120
 if d.group or d.enabled or not valid(now,1e9) or now<meta.elapsed-1 or (late and not repeatLanding(load,c,now)) then
  self.status="Загрузка не подтверждена. Сессия временная."
  self.log("checkpoint runtime mismatch elapsed="..tostring(valid(now,1e9) and math.floor(now-meta.elapsed)).." group="..tostring(d.group~=nil));return
 end
 if self.trial then
  self.anchor=meta
  self.log("checkpoint verified read-only")
  if allowTrialRead~=true then return end
 end
 local restored=self:recover(c,meta,meta.id)
 if restored==false or (late and not restored) then
  self.log("checkpoint mismatch");self.status="Снимок не совпал. Сессия временная.";return
 elseif restored then
  -- Resume only previously authorized territory work. Physical encounters
  -- still require the player to opt in, even on a verified manual load.
  local s=d.s
  local site=s.district.node
  local op=M.conflict(s,site)
  d.background=(op and op.kind=="territorial" and op.parcel==s.district.area and M.operation_allowed(s,op))
   or (s.nodes[site].owner=="TC" and s.player.member=="TC")
  local p=c.position
  if p and valid(c.seconds,1e9) then
   self.landing=load.resume or {meta=meta,seconds=c.seconds,x=p.x,y=p.y,z=p.z}
  end
  if late then
   self.log("checkpoint same landing elapsed="..math.floor(now-meta.elapsed).." since selection="..math.floor(now-load.elapsed))
  end
  self.status="Район восстановлен."
 else
  self.status=self.trial and "У этого слота нет снимка NGD." or "Новая ветвь. Используйте ручное сохранение."
  self.log("checkpoint verified new branch")
 end
 if not self.trial then self.current=meta;self.epoch=d.io.d.epoch end
end
function Journal:capture(parent)
 local d=self.d
 if not parent or not (d.enabled or d.background) or d.group or not ready(d.s) then return end
 local snap=M.snapshot(d.s)
 -- A patrol observation with only one witness must start over after load.
 for _,t in pairs(snap.player.tasks) do
  if t.parcel then
   if t.stage==2 then t.cursor=1;t.samples=0 end
   t.first=nil;t.serial=nil;t.patrol=nil
  end
 end
 snap.district.checkpoint={parent=parent,patrol=d.patrol,used=d.usedPatrol,
  nextHour=d.nextHour,nextClash=d.nextClash}
 return snap
end
function Journal:write(snap,meta,key)
 if not snap or not meta or self.store.read(key)~=nil then return end
 snap.district.checkpoint.meta=meta
 local bytes=Codec.encode(M,snap,key,1)
 if not bytes or not decode(bytes,key,meta) or not self.store.create(key,bytes)
  or self.store.read(key)~=bytes then
  self.status="Запись NGD не подтверждена.";self.log("checkpoint write failed");return
 end
 self.log("checkpoint committed hour="..snap.hour.." bytes="..#bytes)
 return true
end
function Journal:stage(now)
 self.pending=nil
 local d=self.d
 if self.trial or not self.current or self.epoch~=d.io.d.epoch
  or not valid(now,1e9) or now<=self.current.elapsed then return end
 local snap=self:capture(self.current.id)
 if snap then self.pending={snap=snap,time=now,epoch=d.io.d.epoch,source=self.current,before=self.list} end
end
function Journal:complete(success)
 local t=self.pending
 if success~=true or not t or t.success then self.pending=nil;return end
 t.success=true
end
function Journal:commit(meta)
 local t=self.pending
 self.pending=nil
 if not t or not t.success or not t.refreshed or self.trial or not meta or self.current~=t.source
  or t.epoch~=self.d.io.d.epoch or self.d.group or meta.branch~=self.current.branch
  or meta.id==self.current.id or meta.stamp<=self.current.stamp or meta.elapsed<=self.current.elapsed
  or math.abs(meta.elapsed-t.time)>1 or meta.played<=self.current.played then return end
 if not self:write(t.snap,meta,meta.id) then return end
 self.current=meta
 self.status="Район записан на часе "..t.snap.hour
 return true
end
-- The engine can reorder the menu or send metadata out of order. Accept
-- exactly one addition to a complete list, never whichever row arrives first.
function Journal:refresh(count)
 local t=self.pending
 self.list={count=count,received=0,rows={},manual={}}
 if t then
  if not t.success or t.refreshed or not t.before or count~=t.before.count+1 then
   self.pending=nil
  else t.refreshed=true end
 end
end
function Journal:row(info)
 local list=self.list
 if not list then return end
 local i=info.saveIndex
 if not valid(i,list.count) or list.rows[i] then
  self.list=nil;self.pending=nil;return
 end
 list.rows[i]=true;list.received=list.received+1
 local meta=Journal.metadata(info)
 if meta then
  if list.manual[meta.id] then self.list=nil;self.pending=nil;return end
  list.manual[meta.id]=meta
 end
 local t=self.pending
 if not t or not t.refreshed or list.received~=list.count then return end
 local before=t.before.manual
 for id,old in pairs(before) do
  if not same(old,list.manual[id]) then self.pending=nil;return end
 end
 local new
 for id,value in pairs(list.manual) do
  if not before[id] then
   if new then self.pending=nil;return end
   new=value
  end
 end
 return self:commit(new)
end
function Journal:connect(observe,getPlayer)
 local load="LoadGameMenuGameController"
 local save="SaveGameMenuGameController"
 local function listen(class,method,cb)
  observe(class,method,function(...)
   local ok=pcall(cb,...)
   if not ok then
    self.current=nil;self.loading=nil;self.pending=nil;self.anchor=nil;self.landing=nil;self.list=nil;self.rows={}
    self.status="Сессия временная. Связь со слотом потеряна."
    self.log("checkpoint unavailable "..method)
   end
  end)
 end
 listen(load,"OnSavesForLoadReady",function()self.rows={} end)
 listen(load,"OnSaveMetadataReady",function(_,info)
  info=info or _
  self.rows[info.saveIndex]=Journal.metadata(info)
  if self.trial and info.isValid and info:NGDLocalManual() then
   self.log("manual metadata valid="..tostring(self.rows[info.saveIndex]~=nil))
  end
 end)
 listen(load,"LoadSaveInGame",function(_,index)
  local p=self.landing and getPlayer()
  self:select(index,p and p:NGDElapsed())
 end)
 listen(load,"OnLoadSaveInGameCanceled",function()self.loading=nil end)
 if self.trial then return end
 listen(save,"OnSaveFile",function(menu,e)
  self.pending=nil
  if menu:NGDNewSave(e)==true then
   self.status="Снимок NGD не подтверждён."
   local list=self.list
   if list and list.received==list.count and self.current and same(self.current,list.manual[self.current.id]) then
    self:stage(getPlayer():NGDElapsed())
   else self.log("checkpoint incomplete source list") end
  end
 end)
 listen(save,"OnSavingComplete",function(_,ok)self:complete(ok)end)
 listen(save,"OnSavesForSaveReady",function(menu)self:refresh(menu:NGDListedSaves())end)
 listen(save,"OnSaveMetadataReady",function(_,info)self:row(info or _)end)
 listen(save,"OnUninitialize",function()self.pending=nil;self.list=nil end)
end
return Journal
