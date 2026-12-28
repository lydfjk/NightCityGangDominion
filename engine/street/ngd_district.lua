-- One encounter at a time. Handles live only here, never in a checkpoint.
local M=require("core")
local Driver=require("ngd_codeware")
local Personnel=require("ngd_personnel")
local D={}
D.__index=D
-- Survey corridor, not the bounds of Watson or the entire industrial district.
local site={block="mq032",other="wat_nid_04",a={-2100.30,2900.65,7.40},b={-2073.28,2884.38,7.10}}
local function distance(p,q)
 return math.sqrt((p.x-q.x)^2+(p.y-q.y)^2+(p.z-q.z)^2)
end
-- Session-only TweakDB profiles. Never set flats on a game record or on a
-- pre-existing ID. Codeware also validates faction, type and rarity at spawn.
function D.profiles(db)
 local profiles={}
 for _,fid in ipairs({"ML","TC","SC","Street"}) do
  -- The independents use an unaffiliated generic record, never a gang slot.
  local src=fid=="Street" and {id="Character.scrappers_grunt1_ranged1_nova_ma",group="Factions.Unaffiliated",
   kind="NPCType.Human",rarity="NPCRarity.Normal"} or M.records.get(fid,"standard")
  local id="Character.NGD015_"..fid.."_Sentry"
  local drop=".dropsWeaponOnDeath"
  local before=db:GetFlat(src.id..drop)
  assert(type(before)=="boolean","no weapon flag "..fid)
  assert(db:CloneRecord(id,src.id)==true,"cannot create "..id)
  for key,value in pairs({dropsWeaponOnDeath=false,dropsMoneyOnDeath=false,dropsControlledLoot=false,dropsAmmoOnDeathChance=0}) do
   local suffix="."..key
   local old=db:GetFlat(src.id..suffix)
   if type(old)==type(value) then
    assert(db:SetFlat(id..suffix,value)==true and db:GetFlat(id..suffix)==value,"profile "..key)
    assert(db:GetFlat(src.id..suffix)==old,"source changed "..key)
   end
  end
  assert(db:GetFlat(id..drop)==false and db:GetFlat(src.id..drop)==before,"weapon drop mismatch")
  profiles[fid]={id=id,faction=fid,kind=src.kind,group=src.group,rarity=src.rarity}
 end
 return profiles
end
function D.inside(c)
 local v=c.position
 return c.zone==1 and v.x>=-2126 and v.x<=-2058 and v.y>=2883 and v.y<=2921
  and v.z>=6.45 and v.z<=8.15 and c.player:NGDArea()=="Northside"
end
function D.new(world,log)
 world.street=0
 return setmetatable({io=world,log=log,s=M.watson(),state="idle",age=0,tick=0,wait=0},D)
end
-- Keep only numbers and strings in the HUD snapshot. A native mappin does
-- not belong to this ledger and must never be retained or unregistered here.
function D:guidance(c)
 if not self.enabled or not c or not D.inside(c) then return end
 local s,g=self.s,self.group
 local node=s.nodes[s.district.node]
 local o=M.conflict(s,s.district.node)
 local marker=g and g.ready and not g.closing and o and g.op==o.id and o.kind=="territorial" and g.b
 local p=c.position
 local target=marker or {x=-2085.30,y=2900.65,z=7.19}
 local dx,dy=target.x-p.x,target.y-p.y
 local bearing
 if marker then
  local cam=self.io.api.Game.GetCameraSystem()
  local f,r=cam:GetActiveCameraForward(),cam:GetActiveCameraRight()
  local near=distance(p,target)<12
  if near then bearing="Вы на позиции"
  elseif f.x*dx+f.y*dy<0 then bearing="Позади"
  elseif math.abs(r.x*dx+r.y*dy)<2 then bearing="Впереди"
  else bearing=(r.x*dx+r.y*dy>0 and "Справа" or "Слева") end
 end
 local t=s.player.tasks[s.player.active_task]
 return {owner=node.owner,stable=node.state=="stable",watch=node.garrison,
  status=self.state,phase=o and o.kind=="territorial" and o.phase,
  progress=o and o.kind=="territorial" and math.floor(o.progress),bearing=bearing,
  meters=math.floor(distance(p,target)+.5),left=math.max(0,(node.stable_at or 0)-s.hour),
  samples=t and t.parcel and t.stage==2 and t.samples or nil}
end
function D:note(msg)
 if self.state~=msg then self.state=msg;self.log(msg) end
end
function D:drain()
 local g=self.group
 if not g or not g.closing then return end
 local w=self.io:world()
 if not w then return end
 local gone=true
 for _,slot in ipairs(g) do
  local ok,absent=pcall(self.io.retire,self.io,w,slot)
  if slot.reclaimed and not slot.reported then
   self.log("reclaimed "..slot.key.." stacks="..slot.reclaimed)
   slot.reported=true
  end
  if not ok or not absent then
   gone=false
   slot.attempts=(slot.attempts or 0)+1
   if slot.attempts==12 or not ok and not slot.logged then
    self.log("pending retirement "..tostring(slot.key).." "..tostring(absent))
    slot.logged=true
   end
  end
 end
 g.empty=gone and #w:GetTaggedIDs(self.io:owner())==0 and (g.empty or 0)+1 or 0
 if g.empty>=3 then
  self.group=nil
  for _,slot in ipairs(g) do
   if slot.requested then
    self.log("retired "..tostring(slot.key).." epoch="..g.epoch.." serial="..g.serial.." empty="..g.empty)
   end
  end
  self.log("clean serial="..g.serial.." slots=0 tags=0")
  local d=self.s.district
  if g.op and d.engaged==g.op and g.session==d then
   d.engaged=nil
   if self.s.active[g.op] then self.log("handoff "..g.op.." "..g.reason.." hour="..self.s.hour) end
  end
 end
end
function D:stop(why)
 if why=="idle" or why=="fault" then self.background=nil end
 local g=self.group
 if g and not g.closing then
  if g.personal then
   local a=self.s.threats.active
   if a and a.id==g.personal then
    if why=="outside" and a.state=="active" then M.threats.resolve(self.s,a.id,"escaped")
    else M.threats.suspend(self.s,why) end
   end
   self.log("end personal "..g.personal.." "..why.." owner="..self.s.nodes[self.s.district.node].owner)
  end
  if g.patrol and g.ready then
   self.usedPatrol=g.patrol
   local t=self.s.player.tasks[self.s.player.active_task]
   if t and t.parcel and t.stage==2 and t.patrol==g.patrol then
    t.samples=0;t.cursor=1;t.first=nil;t.patrol=nil;t.serial=nil
   end
  end
  g.closing=true;g.session=self.s.district;g.reason=why;self.wait=12
  self.log("withdraw "..g.serial.." "..why)
  pcall(self.drain,self)
 end
 self.confirm=nil
 -- Until the coordinator confirms retirement, the strategic resolver
 -- must still see this operation as physical. Discard no other session.
 if not g or not g.op then self.s.district.engaged=nil end
 self:note(why)
end
function D:reset(travel)
 self:stop("session")
 self.io.d.epoch=self.io.d.epoch+1
 self.player=nil;self.time=nil;self.wait=5;self.deferred=0;self.away=nil
 if not travel then
  self.background=nil;self.s=M.watson();self.enabled=false;self.patrol=nil;self.usedPatrol=nil
  self.ambient=false;self.nextHour=nil;self.nextClash=nil
 end
end
function D:clock(now)
 if self.time and now<self.time then self:reset(false);return end
 local delta=self.time and now-self.time or 0
 self.time=now
 if delta>90 and self.group then self:stop("time skip") end
 local s=self.s
 self.deferred=(self.deferred or 0)+delta
 if not self.group then
  local t=s.runtime_remainder+math.min(self.deferred,86400*7)
  self.deferred=0
  s.runtime_remainder=t%21600
  if t>=21600 then
   M.step(s,math.floor(t/21600))
   local n=s.nodes[s.district.node]
   self.log("hour "..s.hour.." "..n.state.." "..n.owner.." watch="..(n.watch and n.watch.id or "-").." stock="..n.stock.." income="..(n.income_total or 0))
  end
 end
end
function D:request(kind,c)
 local s=self.s
 if not self.enabled or self.group or s.district.engaged or not c or c.combat or c.slow or not D.inside(c)
  or not self.io:jobsClear(c,site) then return nil,"unsafe" end
 local node=s.district.node
 local n=s.nodes[node]
 if kind=="patrol" then
  local id,why=M.mobile.dispatch(s,M,n.owner,node,"patrol",2,true)
  if not id then return nil,why end
  self.patrol=id
  return id,s.mobile.groups[id].eta
 end
 if kind=="clash" then
  local o,why=M.begin(s,n.owner=="ML" and "TC" or "ML",node)
  if not o then return nil,why end
  s.district.engaged=o.id
  return o.id,o.arrives
 end
end
-- A report is built in the observer from the current task, never from an outcome button.
function D:report(c,extra)
 local s=self.s
 local p=s.player
 local t=p.tasks[p.active_task]
 if not self.enabled or not t or not t.parcel or not c or c.combat or c.slow or not D.inside(c)
  or not self.io:jobsClear(c,site) then return end
 extra.area=s.district.area;extra.task=t.id;extra.hour=s.hour;extra.affiliation=p.affiliation
 extra.owner=s.nodes[t.node].owner;extra.cursor=t.cursor;extra.clear=true
 local value,why=M.career.observe(s,extra)
 if value then
  self.log("assignment "..t.id.." step="..t.cursor.." state="..t.state.." rank="..p.rank)
  if t.state=="success" then self.confirm=nil end
 end
 return value,why
end
function D:offer(c)
 local s=self.s
 if not c or c.combat or c.slow or not D.inside(c) or not self.io:jobsClear(c,site)
  or M.conflict(s,s.district.node) or s.threats.active or s.player.active_task or s.player.member then return end
 local id=M.career.assignment(s,"TC","entry")
 if not id or not M.career.accept(s,id) then return end
 self.enabled=true
 self.log("contact TC accepted "..id)
 if not self.group and not s.mobile.groups[self.patrol] then self:request("patrol",c) end
 return true
end
function D:assault(c,explicit)
 local s=self.s
 local d=s.district
 if not self.enabled or self.group or not c or c.combat or c.slow or not D.inside(c)
  or not self.io:jobsClear(c,site) or not d.surveyed or s.nodes[d.node].owner~="ML"
  or not M.career.authority(s,1,"TC") or M.conflict(s,d.node) then self.confirm=nil;return end
 if explicit~=true then
  self.confirm={area=d.area,node=d.node,owner="ML",affiliation=s.player.affiliation,epoch=self.io.d.epoch,hour=s.hour}
  return
 end
 local a=self.confirm;self.confirm=nil
 if not a or d.node~=a.node or a.area~=d.area or a.epoch~=self.io.d.epoch or s.player.affiliation~=a.affiliation
  or s.hour~=a.hour or s.nodes[a.node].owner~=a.owner then return end
 local o,why=M.player_escalate(s,"TC",a.node,{mode="participate",confirm=true})
 if o then
  self.denied=nil
  self.log("assault "..o.id.." TC -> ML "..a.area.." arrival="..o.arrives)
  d.engaged=o.id;self.patrol=nil
  return o
 end
 self.denied=why;self.log("denied "..tostring(why))
end
function D:watch(c,g,dt)
 local s=self.s
 local p=s.player
 local t=p.tasks[p.active_task]
 if not t or not t.parcel or g.incident or g.warning or g[1].fid~="ML" then return end
 if t.stage==1 then self:report(c,{approach=true});return end
 if t.stage~=2 then return end
 local x=g[t.samples+1]
 local v=self.io:inspect(c,x)
 if not v or not v.record or not v.attached or not v.in_frame or v.distance>28 or c.slow
  or c.player:NGDSeen(c.world:GetEntity(x.id))~=true then g.view=0;return end
 g.view=(g.view or 0)+dt
 if g.view>=2 then
  g.view=0
  local progress=self:report(c,{sighted=true,actor=x.key,serial=g.serial,patrol=g.patrol})
  if progress and t.stage==3 then self:stop("return") end
 end
end
local function alive(o,side)
 if o.people then
  for _,u in ipairs(o.people[side]) do if Personnel.deployable(u) then return u.id end end
 end
end
-- World:frame already checked prologue, health, control, menu, calls, travel,
-- vehicle, zone, police and scenes. Recheck the local jobs and bystanders.
function D:personalContext(c,g)
 if not c or not D.inside(c) then return nil,"outside" end
 -- A combat implant can slow time. Only continue a fight that has
 -- actually targeted V, with fresh contact and the same live threat.
 if c.slow then
  local a=self.s.threats.active
  if not (c.combat and g and g.attacking and g.ready and a and a.id==g.personal
   and a.state=="active" and a.serial==g.serial and g.lastContact and g.age-g.lastContact<=2
   and (not g[1].down and g[1].contact==c.player_key or not g[2].down and g[2].contact==c.player_key)) then
   return nil,"time dilation"
  end
 end
 if type(c.combat)~="boolean" or self.io.d.loading then return nil,"loading or combat unknown" end
 if g then
  if g.closing or not g.personal or g.epoch~=self.io.d.epoch then return nil,"expired group" end
  local ok,reason=self.io:clear(c,g)
  if not ok then return nil,reason or "area" end
 elseif not self.io:jobsClear(c,site) or c.player:NGDGangClear(c.position,c.position)~=true then return end
 local h=math.floor(c.seconds/3600)%24
 return {area=self.s.district.area,scene_verified=true,protected_scenes_clear=true,free_roam=true,
  prologue_done=true,player_alive=true,quest_protected=false,safe_zone=false,native_encounter=false,
  menu_open=false,loading=false,paused=false,fast_travel=false,in_combat=c.combat,night=h>=22 or h<6,
  owned_encounter_id=g and (g.attacking or g.incident) and g.personal or nil}
end
function D:danger(c,dt,kind)
 local s=self.s
 if not self.enabled or not self.profiles or self.group or not c or c.combat or c.slow
  or s.threats.active or s.threats.level==0 or s.player.active_task or s.district.engaged
  or next(s.active) or s.front or s.mobile.groups[self.patrol] or s.nodes[s.district.node].state~="stable" then return end
 local ctx=self:personalContext(c)
 if not ctx then return end
 local a
 if kind then a=M.threats.street_request(s,ctx,kind)
 else a=M.threats.tick(s,ctx,dt) end
 if not a or a.cleanup then return end
 if a.synthetic~=false or a.units~=2 or not M.threats.pending_allowed(s,a.id,ctx) then
  M.threats.suspend(s,"invalid request");return
 end
 self.log("personal "..a.id.." "..a.kind.." "..a.incident.variant)
 self:begin(c,nil,nil,a)
 if not self.group and s.threats.active then M.threats.ack(s,a.id,false) end
 return self.group~=nil
end
function D:answer(c,id,amount)
 local g,s=self.group,self.s
 if not self.enabled or not c or c.combat or not g or not g.ready or g.personal~=id
  or g.incident or g.attacking or self.state~="demand" then return end
 local a=s.threats.active
 local ctx=self:personalContext(c,g)
 if not a or a.id~=id or not ctx or a.incident.stage~="demand" then return end
 local visible=false
 for _,x in ipairs(g) do
  if not x.down and c.player:NGDSpotted(c.world:GetEntity(x.id))==true then visible=true end
 end
 if not visible then return end
 if amount==false then
  g.refused=true;self.log("refusal "..id)
 elseif not g.refused and M.threats.pay(s,id,ctx,amount,true) then
  self.log("paid "..id.." credits="..amount)
  return self:stop("paid")
 end
end
function D:protect(reason)
 self.log("guard "..self.group.serial.." "..reason)
 return self:stop("protected")
end
function D:encounter(c,g,dt)
 local s,H=self.s,M.threats
 local a=s.threats.active
 local ctx,reason=self:personalContext(c,g)
 if not ctx then return self:protect(reason) end
 if not a or a.id~=g.personal or a.synthetic~=false then return self:protect("stale threat") end
 if g.slow~=c.slow then
  if c.slow or g.slow then self.log("combat dilation "..a.id.." "..tostring(c.slow)) end
  g.slow=c.slow
 end
 if a.state=="requested" then
  if not H.pending_allowed(s,a.id,ctx) or not H.ack(s,a.id,true) then return self:protect("request declined") end
  a.serial=g.serial
 end
 local ended=H.tick(s,ctx,dt)
 if ended then return self:stop(ended.result) end
 if g[1].down and g[2].down then
  H.resolve(s,a.id,"defeated")
  return self:stop("both down")
 end
 local visible=false
 local nearest=math.huge
 for _,x in ipairs(g) do
  if not x.down then
   local npc=c.world:GetEntity(x.id)
   if c.player:NGDSpotted(npc)==true then
    visible=true
    if not x.spotted then self.log("spotted "..x.key.." -> "..c.player_key);x.spotted=true end
   end
   nearest=math.min(nearest,distance(c.position,npc:GetWorldPosition()))
  end
 end
 local reply=g.incident and "fight" or g.refused and "refuse" or "none"
 local result=H.observe(s,a.id,ctx,{verified=true,encounter=a.id,serial=g.serial,visible=visible,
  departing=nearest>25,response=reply})
 if not result then return self:protect("observation declined") end
 if result.cleanup then return self:stop(result.result) end
 local stage=a.incident.stage
 if stage=="combat" then
  if not g.attacking then
   g.attacking=true;g.lastContact=g.age
   self.log("engage "..a.id.." "..a.kind.." response="..reply.." credits="..s.player.personal_cash)
   for _,x in ipairs(g) do x.alert=true end
   self:note(a.faction=="SC" and "scav fight" or "street fight")
  end
 elseif stage=="pursuit" then self:note("evading")
 elseif not visible then self:note("unseen")
 elseif stage=="warning" then self:note("intimidation")
 else self:note(stage) end
 return true
end
function D:begin(c,o,patrol,personal)
 local s,io=self.s,self.io
 if not self.profiles then self.wait=10;return self:note("no profiles") end
 local d=s.district
 local g={post=site,age=0,rows={},epoch=io.d.epoch,serial=d.serial+1}
 local found=false
 for _,turn in ipairs({0,.7854,-.7854,1.57,-1.57}) do
  local a,b=io:points(c,nil,turn)
  if a and b and distance(a,b)>=3 and math.abs(a.z-c.position.z)<.61 and math.abs(b.z-c.position.z)<.61 then
   found=true;g.a=a;g.b=b
   if io:clear(c,g) then break end
   g.a=nil;g.b=nil
  end
 end
 if not g.a then self.wait=2;return self:note(found and "occupied" or "route") end
 if o then
  if not M.operation_allowed(s,o) or o.elapsed==0 then return self:note("mobilizing") end
  g.op=o.id;g.phase=o.phase
  g.rows={self.profiles[o.attacker],self.profiles[o.defender]}
  g.units={alive(o,"attack"),alive(o,"defense")}
  if not g.units[1] or not g.units[2] then
   -- No free respawn. Let the strategic clock assess remaining resources.
   d.engaged=nil;self.wait=6
   return self:note("no personnel")
  end
 elseif personal then
  local row=self.profiles[personal.faction or "Street"]
  g.rows={row,row};g.personal=personal.id
 else
  local row=self.profiles[patrol.faction]
  g.rows={row,row};g.patrol=patrol.id
  if patrol.detail then return self:note("patrol ended") end
 end
 io.street=g.serial
 if not io:prepare(c,g) then return self:note("tags or record") end
 d.serial=g.serial;self.group=g
 if o then d.engaged=o.id end
 for i=1,2 do
  local x=g[i]
  x.side=i==1 and "attack" or "defense"
  x.fid=g.rows[i].faction
  if not io:spawn(c,x) or i==2 and g[1].key==x.key then return self:stop("incomplete") end
  self.log("request "..g.serial.." "..x.fid.." "..x.key.." "..x.record)
 end
 self:note("attaching")
end
-- This encounter is on one level of the quay. Movement on the road and
-- stepping on a car are possible. A fall below the deck is not a combat kill.
local function onDeck(p)
 return p and type(p.z)=="number" and p.z>=5 and p.z<=10
end
function D:hit(actor,evt)
 local g=self.group
 if not g or g.closing or not g.ready or g.epoch~=self.io.d.epoch then return end
 local c=self.io:frame()
 if not c or not D.inside(c) or not self.io:clear(c,g) or not evt or not evt.attackData then return end
 local A=self.io.api
 local src=evt.attackData:GetInstigator()
 if not A.IsDefined(src) or not A.IsDefined(evt.target) or not A.IsDefined(actor) then return end
 local from,to=Driver.entityKey(src:GetEntityID()),Driver.entityKey(actor:GetEntityID())
 if to~=Driver.entityKey(evt.target:GetEntityID()) then return end
 for i,x in ipairs(g) do
  local other=g[3-i]
  if to==x.key and not x.down and (from==c.player_key or from==other.key and g.op) then
   -- A rollback can replay the same serial with the same entity IDs.
   -- Match the receiver, damage target and instigator against this world.
   local victim=c.world:GetEntity(x.id)
   local shooter=from==c.player_key and c.player or c.world:GetEntity(other.id)
   if c.player:NGDSameActor(actor,victim)~=true or c.player:NGDSameActor(evt.target,victim)~=true
    or c.player:NGDSameActor(src,shooter)~=true then return end
   local v=self.io:inspect(c,x)
   if not v or not v.attached or not v.record or not onDeck(v.pos) then return end
   if from~=c.player_key then
    local source=self.io:inspect(c,other)
    if not source or not source.attached or not source.record or not onDeck(source.pos) then return end
   end
   if not x.hit then self.log("hit "..from.." -> "..to) end
   x.hit=true;x.hitAge=g.age;x.shooter=from
   if from==c.player_key and g.personal then
    g.incident=x.fid
   elseif from==c.player_key and not g.incident then
    local p=self.s.player.profiles[x.fid]
    p.rep=math.max(-100,p.rep-4)
    g.incident=x.fid
    g.lastContact=g.age
    if g.patrol then self:note("incident") end
    self.log("incident "..x.fid.." rep="..p.rep)
   end
   if from==c.player_key and g.incident==x.fid then
    for _,u in ipairs(g) do if u.fid==x.fid then u.alert=true end end
   end
  end
 end
end
function D:updateGroup(c,g,dt,panelOpen)
 local s,io=self.s,self.io
 local o=s.active[g.op]
 local patrol=s.mobile.groups[g.patrol]
 if g.patrol and (not patrol or patrol.state~="on_site" or not M.mobile.eligible(s,patrol.faction,patrol.target,patrol.task)) then
  return self:stop("patrol ended")
 end
 if g.epoch~=io.d.epoch then return self:protect("session changed") end
 if g.op and (not o or not M.operation_allowed(s,o) or o.phase~=g.phase) then return self:protect("operation changed") end
 local safe,reason=io:clear(c,g)
 if not safe then return self:protect(reason or "area") end
 if c.combat and not g.incident and not g.warning and not g.attacking then return self:stop("external combat") end
 g.age=g.age+dt
 local ready=0
 for i,x in ipairs(g) do
  if not x.down then
   local v=io:inspect(c,x)
   if not v or not v.attached then
    if x.attached or g.age>8 then return self:stop("lost entity") end
   else
    if not v.record or not v.pos or v.distance>58 or type(v.dead)~="boolean" or type(v.dead_flag)~="boolean"
     or type(v.incapacitated)~="boolean" then return self:stop("bad actor") end
    if not onDeck(v.pos) then
     self.log("off deck "..x.key.." z="..tostring(v.pos.z))
     return self:stop("off deck")
    end
    if not x.attached then
     if distance(v.pos,i==1 and g.a or g.b)>3 or not io:order(c,x,false) then return self:stop("wrong spawn") end
     x.attached=true
     self.log(string.format("attached %s %s %.2f %.2f %.2f",x.fid,x.key,v.pos.x,v.pos.y,v.pos.z))
    end
    ready=ready+1
    if v.dead or v.dead_flag or v.incapacitated then
     if not g.ready or not x.hit or g.age-x.hitAge>4 then return self:stop("unattributed") end
     x.down=true
     local dead=v.dead_flag==true
     local counted=o and M.district_report(s,{id=o.id,phase=g.phase,serial=g.serial,side=x.side,
      unit=g.units[i],contact=true,tick=self.tick,dead=dead,incapacitated=v.incapacitated})
     if g.personal then
      local a=s.threats.active
      counted=a and a.id==g.personal and a.serial==g.serial and x.shooter==c.player_key
      if counted then self.log("personal loss "..a.id.." "..x.key.." dead="..tostring(dead)) end
     elseif g.patrol then
      counted=M.mobile.patrol_loss(s,g.patrol,g.serial,g.units[i],dead,v.incapacitated)
     end
     if counted~=true then return self:stop("unmatched loss") end
     self.log("down "..x.key.." dead="..tostring(dead).." incapacitated="..tostring(v.incapacitated).." ledger="..tostring(counted))
    end
   end
  else ready=ready+1 end
 end
 if ready<2 then return end
 if not g.ready then
  g.ready=true
  if g.patrol then
   local team=M.mobile.post(s,patrol.id,g.serial)
   if not team then return self:stop("patrol ended") end
   g.units={team[1].id,team[2].id}
   if g[1].fid=="ML" then s.district.surveyed=true end
  end
  if o then
   self.log("deployed "..o.id.." phase="..g.phase.." serial="..g.serial
    .." attack="..g.units[1].."/"..g[1].key.." defense="..g.units[2].."/"..g[2].key)
  end
  if not g.personal then self:note(o and "clash" or "patrol") end
 end
 if g.personal and not self:encounter(c,g,dt) then return end
 if o and o.disabled then
  if o.kind=="territorial" and o.disabled.attack then
   local status=M.district_control(s,o.id,g.phase,dt)
   return self:stop(status=="lost" and "defeated" or "attack repelled")
  end
  if g.age>=150 then return self:stop("timeout") end
  if o.kind=="territorial" then self:note("hold") end
  if o.kind=="skirmish" or not panelOpen and distance(c.position,g.b)<12 and not c.combat then
   local status=M.district_control(s,o.id,g.phase,dt)
   if status=="won" and o.kind=="territorial" then
    self.log("provisional "..o.node.." control="..s.nodes[o.node].owner)
   end
   if status~="active" or g.phase~=o.phase then
    self.log("resolve "..o.id.." "..tostring(status).." owner="..s.nodes[o.node].owner.." relation="..M.relation(s,o.attacker,o.defender).status)
    return self:stop("resolved")
   end
  end
  return
 end
 if g.patrol and not g.incident and not panelOpen then
  self:watch(c,g,dt)
  if g.closing then return end
 end
 if g.patrol and not g.incident and M.threats.hostile(s,g[1].fid) and g.age>=4 then
  g.warning=true;self:note("warning")
  if g.age>=13 then for _,x in ipairs(g) do x.alert=true end end
 end
 local contact=false
 for i,x in ipairs(g) do
  local y=g[3-i]
  if not x.down and (x.alert or o and not y.down) then
   local npc=c.world:GetEntity(x.id)
   local target=x.alert and c.player or c.world:GetEntity(y.id)
   if not io.api.IsDefined(target) then return self:stop("target lost") end
   local key=Driver.entityKey(target:GetEntityID())
   if x.order~=key then
    if not c.player:NGDFight(npc,target) then return self:stop("order refused") end
    x.order=key
    self.log("order "..x.key.." -> "..key)
   elseif c.player:NGDTarget(npc,target)==true then
    if x.contact~=key then self.log("target "..x.key.." -> "..key);x.contact=key end
    contact=true
   end
  end
 end
 if g[1].down and g[2].down then return self:stop("both down") end
 if contact then g.lastContact=g.age end
 if (o or g.incident or g.attacking or g.warning and g.age>=13) and g.age-(g.lastContact or (g.warning and 13 or 0))>12 then return self:stop("lost contact") end
 if g.age>=150 then self:stop("timeout") end
end
function D:update(c,why,dt,panelOpen)
 self.tick=self.tick+1
 if self.group and self.group.closing then return self:drain() end
 if self.enabled then self.background=nil end
 if not self.enabled and not self.background then return self:stop("idle") end
 if not c then
  if why~="paused" then self:stop(why or "protected") end
  return
 end
 if self.player and self.player~=c.player_key then return self:reset(false) end
 self.player=c.player_key
 self:clock(c.seconds)
 if not self.enabled and not self.background then return end
 if not D.inside(c) then
  local op=M.conflict(self.s,self.s.district.node)
  if op and op.kind=="territorial" and self.away~=op.id then
   self.away=op.id
   self.log("left "..op.id.." phase="..op.phase.." progress="..op.progress.." hour="..self.s.hour)
  end
  return self:stop("outside")
 end
 if self.away then
  self.log("return "..self.away.." hour="..self.s.hour)
  self.away=nil
 end
 if not self.enabled then return self:note("idle") end
 if self.group and self.group.closing then return end
 -- CET captures input, but the game keeps running. Continue the safety
 -- checks, encounter clock and loss accounting without crediting the player.
 if self.group then return self:updateGroup(c,self.group,dt,panelOpen) end
 if panelOpen then return end
 self.wait=math.max(0,self.wait-dt)
 if self.wait>0 or c.combat or c.slow then return end
 local o=M.conflict(self.s,self.s.district.node)
 local patrol=self.s.mobile.groups[self.patrol]
 if o and o.elapsed==0 or not o and patrol and patrol.state=="outbound" then return self:note("mobilizing") end
 local parcel=self.s.nodes[self.s.district.node]
 if parcel.state=="stabilizing" and not o then return self:note("relief") end
 if o then
  if o.disabled and o.disabled.defense then o.disabled=nil end
  return self:begin(c,o)
 end
 local t=self.s.player.tasks[self.s.player.active_task]
 if t and t.stage==3 then return self:note("return") end
 if patrol and patrol.state=="on_site" and patrol.units>=2 and self.usedPatrol~=patrol.id then
  return self:begin(c,nil,patrol)
 end
 if not patrol and (self.ambient or self.s.threats.clock<self.s.threats.cooldown) and self:danger(c,dt) then return end
 if self.ambient and not patrol and not self.s.player.active_task and self.s.hour>=(self.nextHour or 0) then
  local kind=self.s.district.surveyed and self.nextClash and "clash" or "patrol"
  local id=self:request(kind,c)
  if id then self.nextClash=kind=="patrol";self.nextHour=self.s.hour+24;return self:note("mobilizing") end
  self.wait=5
 end
 self:note("clear")
end
return D
