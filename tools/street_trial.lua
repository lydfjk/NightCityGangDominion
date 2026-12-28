-- Installed only in the isolated QA kit. No evaluator, result setters or global changes.
local T={}
T.__index=T
local D=require("ngd_district")
local M=require("core")
function T:verified(c)
 if not c or not self.selected or self.expired or c.combat or c.zone~=1 or c.player:NGDTestLocked()~=true then return false end
 local p=c.position
 return math.abs(p.x+1877.52)<=1 and math.abs(p.y+69.91)<=1 and math.abs(p.z-7.74)<=1
  and c.seconds>=2432100 and c.seconds<=2436000
end
local function vtxt(v)return string.format("%.2f,%.2f,%.2f",v.x,v.y,v.z)end
-- Record the fight at the menu boundary, without issuing a withdrawal.
-- Only EntityID values survive the transition, never NPC or event handles.
local function combatSnapshot(t,label)
 local d=t.d
 local g=d.group
 if not g or not g.op or not g.ready or g.closing then return end
 local op=d.s.active[g.op]
 if not op then return end
 local deaths=0
 for _ in pairs(op.casualties) do deaths=deaths+1 end
 t.log(label.." "..op.id.." epoch="..g.epoch.." serial="..g.serial.." phase="..op.phase
  .." hour="..d.s.hour.." state="..d.state.." progress="..op.progress.." deaths="..deaths
  .." attack="..g[1].key.." defense="..g[2].key.." hit="..tostring(g[1].hit or g[2].hit or false)
  .." down="..tostring(g[1].down or g[2].down or false))
 if label=="select" then t.retiring={epoch=g.epoch,g[1].id,g[2].id} end
end
function T.new(ctrl,api,log)
 local t=setmetatable({d=ctrl,api=api,log=log,elapsed=0,frames=0,sum=0,peak=0,metadata={}},T)
 Observe("LoadGameMenuGameController","OnSavesForLoadReady",function()t.metadata={} end)
 Observe("LoadListItem","SetMetadata",function(_,info)
  info=info or _
  if info and info.isValid then
   local exact=info:NGDLocalManual()==true and math.abs(tonumber(info.playTime)-108244.28841)<.05
    and math.abs(tonumber(info.playthroughTime)-115623.0167677)<.05 and tonumber(info.level)==40
   t.metadata[info.saveIndex]=exact
   if exact then log("slot match "..info.saveIndex.." "..tostring(info.internalName).." stamp="..tostring(info.timestamp)) end
  end
 end)
 Observe("LoadGameMenuGameController","LoadSaveInGame",function(_,index)
  combatSnapshot(t,"select")
  -- Let the ordinary detach/loading observers retire the pair. Disarm QA
  -- immediately and stop if gameplay resumes without a session change.
  t.pendingEpoch=t.bound or t.pendingEpoch
  t.lastOp=nil;t.transfer=nil
  t.selected=t.metadata[index]==true
  t.bound=nil;t.anchor=nil;t.parent=nil;t.arrival=nil;t.note=nil;t.expired=not t.selected
  log("selected "..tostring(index).." match="..tostring(t.selected))
 end)
 return t
end
function T:frame(dt)
 self.frames=self.frames+1;self.sum=self.sum+dt;self.peak=math.max(self.peak,dt)
end
function T:sample(label,c)
 if self.frames>0 then
  self.log(string.format("perf %s n=%d mean=%.2fms peak=%.2fms fps=%.1f tags=%d",label,self.frames,
   1000*self.sum/self.frames,self.peak*1000,self.frames/self.sum,#c.world:GetTaggedIDs(self.d.io:owner())))
 end
 self.frames=0;self.sum=0;self.peak=0
end
local function summary(d)
 local s=d.s
 local n=s.nodes[s.district.node]
 local p=s.player
 local ledger=p.member and p.profiles[p.member]
 return "hour="..s.hour.." rank="..p.rank.." owner="..n.owner.." "..n.state
  .." watch="..(n.watch and n.watch.id or "-").." garrison="..n.garrison
  .." stock="..n.stock.." income="..(n.income_total or 0).." points="..(ledger and ledger.points or 0)
  .." rep="..(ledger and ledger.rep or 0).." serial="..s.district.serial.." remainder="..s.runtime_remainder
end
-- Disposable NGD-only branches. Never scanned or auto-selected by the release.
-- The player chooses a branch explicitly after a fresh, verified vanilla load.
function T:panel(c,j,ui)
 local d=self.d
 if not j or not j.trial or not self.anchor or not self.selected or self.expired
  or self.bound~=d.io.d.epoch or self.transfer or d.group or not c or c.combat or c.slow
  or not D.inside(c) or c.player:NGDTestLocked()~=true or #c.world:GetTaggedIDs(d.io:owner())~=0 then return end
 if self.note then ui.Text(self.note) end
 local resume=not d.enabled and not self.parent and d.s.hour==0 and d.s.district.serial==0
  and not d.s.player.active_task and not d.s.district.checkpoint
 if not resume and not d.enabled then return end
 ui.Text("Только NGD. Запись игры заблокирована.")
 for i=1,3 do
  local key="qa_"..i
  if i>1 then ui.SameLine() end
  if ui.Button((resume and "Открыть " or "Записать ")..i) then
   local ok
   if resume then
    ok=j:recover(c,self.anchor,key)
   else
    ok=j:write(j:capture(self.parent or self.anchor.id),self.anchor,key)
   end
   self.note=ok and ("Снимок "..i.." / час "..d.s.hour) or "Отказ. Снимок отсутствует, занят или недоступен."
   if ok then self.parent=key end
   self.log("branch "..i..(resume and " open " or " write ")..tostring(ok==true).." "..summary(d))
   return
  end
 end
end
-- One data-only checkpoint for a cold restart on the same locked copy.
-- Use the regular codec and lookup key. Never ask the engine for a save.
function T:archiveDeparture(c,j)
 local d=self.d
 if not j or j.trial~=true or not self.anchor or self.anchor~=j.anchor or j.current
  or not self.selected or self.expired or self.transfer or self.bound~=d.io.d.epoch
  or not d.enabled or d.group or d.s.district.engaged or d.s.district.checkpoint
  or not c or c.combat or c.slow or c.zone~=1 or c.player:NGDTestLocked()~=true
  or D.inside(c) or c.player:NGDArea()~="Northside" or #c.world:GetTaggedIDs(d.io:owner())~=0 then return end
 local op=M.conflict(d.s,d.s.district.node)
 if not op or op.kind~="territorial" or d.away~=op.id or not M.operation_allowed(d.s,op) then return end
 return j:write(j:capture("qa_departure"),self.anchor,self.anchor.id)
end
function T:step(c,why,dt,j)
 local d=self.d
 self.elapsed=self.elapsed+dt
 if self.expired then return end
 if self.transfer then
  local q=self.transfer
  if self.elapsed>q.timeout or not self.selected then
   self.transfer=nil;self.expired=true;d.enabled=false;d:stop("transfer expired");return
  end
  if not c or c.player:NGDTestLocked()~=true or c.player_key~=q.player or c.seconds<q.at or c.seconds>q.at+240
   or math.abs(c.position.x-q[1])>1 or math.abs(c.position.y-q[2])>1 or math.abs(c.position.z-q[3])>1
   or c.combat or c.zone~=1 or self.elapsed<q.after then return end
  self.bound=d.io.d.epoch;self.transfer=nil
  self.log("transfer verified "..vtxt(c.position).." epoch="..self.bound)
 end
 if self.bound and (self.bound~=d.io.d.epoch or self.elapsed>600) then
  d.enabled=false;d:stop("trial end");self.expired=true;return
 end
 if not c then
  if why~=self.last then
   if why=="paused" then combatSnapshot(self,"pause") end
   self.log("gate "..tostring(why));self.last=why
  end
  return
 end
 if self.pendingEpoch then
  if self.pendingEpoch==d.io.d.epoch then d.enabled=false;d:stop("idle") end
  self.pendingEpoch=nil
 end
 if c.player:NGDTestLocked()~=true then
  d.enabled=false;d:stop("unlocked")
  if self.bound then self.expired=true end
  if not self.warn then self.warn=true;self.log("lock missing") end
  return
 end
 local api=self.api
 local active=M.conflict(d.s,d.s.district.node)
 if active then self.lastOp=active.id end
 if self.last~=d.state then
  self.log("scene "..d.state.." "..c.player:NGDArea().." "..vtxt(c.position).." t="..c.seconds.." combat="..tostring(c.combat))
  self.last=d.state;self:sample(d.state,c)
 end
 local file=io.open("step.txt","r")
 if not file then return end
 local token=file:read("*l");file:close()
 if not token or token==self.token then return end
 self.token=token
 local cmd=token:match("%S+$")
 self.log("step "..token)
 if cmd=="inspect" then
  self:sample("probe",c)
  local prior=self.retiring
  if prior and prior.epoch~=d.io.d.epoch then
   local absent=0
   for _,id in ipairs(prior) do
    local w=c.world
    if w:IsManaged(id)==false and w:IsSpawned(id)==false and w:IsSpawning(id)==false
     and not d.io.api.IsDefined(w:GetEntity(id)) and not d.io.api.IsDefined(api.Game.FindEntityByID(id)) then
     absent=absent+1
    end
   end
   self.log("previous epoch="..prior.epoch.." absent="..absent.."/"..#prior
    .." current="..d.io.d.epoch.." slots="..(d.group and #d.group or 0))
  end
  self.log(summary(d))
  local op=active or d.s.completed[self.lastOp]
  if op then
   local function losses(team)
    local result={}
    for _,u in ipairs(team or {}) do if u.dead or u.down then result[#result+1]=u.id..(u.dead and "/dead" or "/down") end end
    return table.concat(result,",")
   end
   if op.people then
    local entries={}
    for _,side in ipairs({"attack","defense"}) do
     for _,u in ipairs(op.people[side]) do
      local e=op.casualties[u.id]
      if e then entries[#entries+1]=e.id.."/"..e.cause.."/"..e.hour end
     end
    end
    self.log("ledger TC="..d.s.factions.TC.units.." ML="..d.s.factions.ML.units
     .." entries="..table.concat(entries,","))
    self.log("roster attack="..losses(op.people.attack).." defense="..losses(op.people.defense))
   end
   self.log("handover away="..tostring(d.away).." observed="..tostring(op.observed_at)
    .." member="..tostring(op.authorization and op.authorization.member).." area="..tostring(op.parcel))
   self.log("operation "..op.id.." "..op.status.." phase="..op.phase.." progress="..op.progress
    .." elapsed="..op.elapsed.." physical="..tostring(d.s.district.engaged).." war="..M.relation(d.s,"TC","ML").status)
  end
  if d.group then
   for _,slot in ipairs(d.group) do
    local v=d.io:inspect(c,slot)
    if v and v.attached then self.log("npc "..slot.key.." "..vtxt(v.pos).." view="..tostring(v.in_frame).." line="..tostring(c.player:NGDSeen(c.world:GetEntity(slot.id)))) end
   end
  end
  self.log("position "..vtxt(c.position).." area="..c.player:NGDArea().." time="..c.seconds.." "..d.io:explain())
  self.log("locked=true active="..tostring(d.enabled).." match="..tostring(self.selected).." epoch="..d.io.d.epoch.." status="..d.state.." background="..tostring(d.background==true))
  return
 end
 if cmd=="arm" and not self.bound then
  if not j or not j.trial or not j.anchor or not self:verified(c) then return self.log("wrong checkpoint") end
  self.anchor=j.anchor;self.bound=d.io.d.epoch;self.elapsed=0;self.log("armed isolated branch");return
 end
 if not self.bound then return self.log("not armed") end
 if cmd=="stop" then d.enabled=false;d:stop("idle");self:sample("end",c);return end
 if cmd=="end" then d.enabled=false;d:stop("idle");self.expired=true;return end
 if c.combat or c.slow or c.zone~=1 or c.player:NGDCWJobsClear("mq032","wat_nid_04")~=true then return self.log("veto") end
 if cmd=="survey" then
  local io=d.io
  self.log("area "..c.player:NGDArea().." at "..vtxt(c.position).." jobs="..tostring(io:jobsClear(c)))
  for i=0,7 do
   local p=c.position
   local f=i*math.pi/4
   local function point(side)
    local v=io.d:ground(api.Vector4.new(p.x+16*math.cos(f)-side*math.sin(f),p.y+16*math.sin(f)+side*math.cos(f),p.z,1))
    if v and c.player:NGDCWRoute(v,true) then return v end
   end
   local a,b=point(-2.5),point(2.5)
   if a and b then self.log("approach "..i.." "..vtxt(a).." "..vtxt(b).." clear="..tostring(c.player:NGDGangClear(a,b))) end
  end
  return
 end
 if cmd=="look" and not d.group then
  api.Game.GetTeleportationFacility():Teleport(c.player,c.position,api.EulerAngles.new(0,0,90))
  return
 end
 -- Cross the perimeter on checked human navmesh. The controller observes
 -- the position in a later frame. Never withdraw a team from this command.
 if cmd=="depart" and active and active.kind=="territorial" and d.group and d.group.ready
  and not d.group.closing and d.group.op==active.id and D.inside(c) and d.io:clear(c,d.group) then
  local p=c.position
  for _,xy in ipairs({{p.x,2881},{p.x,2923},{-2056,p.y},{-2128,p.y},{-2073,2881},{-2100,2923}}) do
   local q=d.io.d:ground(api.Vector4.new(xy[1],xy[2],p.z,1))
   if q and math.abs(q.z-p.z)<.45 and c.player:NGDCWRoute(q,false) and c.player:NGDGangClear(q,p)
    and not D.inside({position=q,zone=c.zone,player=c.player}) then
    self.log("prepare departure "..vtxt(q))
    api.Game.GetTeleportationFacility():Teleport(c.player,q,api.EulerAngles.new(0,0,-90))
    return
   end
  end
  return self.log("no exit route")
 end
 if cmd=="approach" and d.group and d.group.ready and d.state=="hold" and D.inside(c) then
  local b,p=d.group.b,c.position
  local q=d.io.d:ground(api.Vector4.new((b.x+p.x)/2,(b.y+p.y)/2,p.z,1))
  if not q or not c.player:NGDCWRoute(q,true) or not d.io:clear(c,d.group) or not c.player:NGDGangClear(q,b)
   then return self.log("approach obstructed") end
  self.log("move to approach "..vtxt(q))
  api.Game.GetTeleportationFacility():Teleport(c.player,q,api.EulerAngles.new(0,0,-math.deg(math.atan2(b.x-p.x,b.y-p.y))))
  return
 end
 if cmd=="contact" and d.group and d.group.patrol and d.group.ready and not d.group.closing
  and d.state=="patrol" and D.inside(c) and d.io:clear(c,d.group) then
  -- Approach only. No attack, damage, attitude, task or outcome command.
  local actor=c.world:GetEntity(d.group[1].id)
  if not actor or c.player:NGDSeen(actor)~=true then return self.log("contact out of sight") end
  local p,v=c.position,actor:GetWorldPosition()
  local dx,dy=p.x-v.x,p.y-v.y
  local m=math.sqrt(dx*dx+dy*dy)
  if m<2 or m>24 then return self.log("contact range") end
  local q=d.io.d:ground(api.Vector4.new(v.x+dx*1.35/m,v.y+dy*1.35/m,v.z,1))
  if not q or not c.player:NGDCWRoute(q,true) or not c.player:NGDGangClear(q,v)
   or not D.inside({position=q,zone=c.zone,player=c.player}) then return self.log("contact veto") end
  self.log("approach patrol "..vtxt(q))
  api.Game.GetTeleportationFacility():Teleport(c.player,q,api.EulerAngles.new(0,0,-math.deg(math.atan2(v.x-q.x,v.y-q.y))))
  return
 end
 if cmd=="face" and d.group and d.group.ready then
  local p=c.position
  local v=c.world:GetEntity(d.group[1].id):GetWorldPosition()
  local b=c.world:GetEntity(d.group[2].id):GetWorldPosition()
  v=api.Vector4.new((v.x+b.x)*.5,(v.y+b.y)*.5,v.z,1)
  local dx,dy=v.x-p.x,v.y-p.y
  api.Game.GetTeleportationFacility():Teleport(c.player,p,api.EulerAngles.new(0,0,-math.deg(math.atan2(dx,dy))))
  return
 end
 if d.group then return self.log("busy") end
 if cmd=="archive" then
  local ok=self:archiveDeparture(c,j)
  self.log("departure snapshot "..tostring(ok==true).." "..summary(d))
  return
 end
 if cmd=="street" or cmd=="base" then
  local q=cmd=="base" and {-1877.52,-69.91,7.74} or {-2085.30,2900.65,7.19}
  q.timeout=self.elapsed+23;q.after=self.elapsed+3;q.at=c.seconds;q.player=c.player_key;self.transfer=q
  self.log("prepare transfer")
  api.Game.GetTeleportationFacility():Teleport(c.player,api.Vector4.new(q[1],q[2],q[3]+.15,1),api.EulerAngles.new(0,0,-90))
  return
 end
 if cmd=="hunt" or cmd=="crime" then
  d.enabled=true
  local ok=d:danger(c,0,cmd=="hunt" and "scavenger_hunt" or "street_crime")
  if not ok then self.log("personal unavailable") end
  return
 end
 if cmd=="patrol" or cmd=="clash" then
  d.enabled=true
  local id,eta=d:request(cmd,c)
  self.log("request "..tostring(id).." eta="..tostring(eta))
  if id then self.arrival=eta end
  return
 end
 if cmd=="before" and D.inside(c) and d.enabled and not active then
  local r=M.territory.requirements(d.s,d.s.district.node)
  if r and r.hours>6 and r.hours<=48 then
   self.log("prepare before "..(r.hours-6).."h")
   api.Game.GetTimeSystem():SetGameTimeBySeconds(c.seconds+(r.hours-6)*3600+3)
  end
  return
 end
 -- Competing garrison orders are setup only. Use the ordinary allocation
 -- rules on a copy. Never assign status, inventory, income or casualties.
 if cmd=="reserve" and D.inside(c) and d.enabled and not active and j and j.trial and self.anchor
  and not d.s.threats.active and #c.world:GetTaggedIDs(d.io:owner())==0 then
  local t,node=M.territory,d.s.district.node
  local r=t.requirements(d.s,node)
  if not r or r.holder~="TC" or r.hours~=6 or not r.fighter or r.supplies>0 then return self.log("reserve unavailable") end
  local a=M.restore(M.snapshot(d.s))
  local limit=math.floor(a.factions.TC.units*.4)
  local function reserve(id,n)return t.adjust(a,"TC",id,n,M.committed(a,"TC"))end
  if not reserve(node,0) then return self.log("cannot reassign") end
  for i=1,7 do
   local id="TC0"..i
   local left=limit-t.reserved(a,"TC")
   if left==0 then break end
   reserve(id,math.min(math.floor(a.factions.TC.units*.2),a.nodes[id].garrison+left))
  end
  if t.reserved(a,"TC")~=limit then return self.log("partial reservation refused") end
  M.validate(a)
  d.s=a
  self.log("competing reservations "..limit.."/"..limit.." previous="..r.fighter.." "..summary(d))
  return
 end
 local finished=d.away and d.s.completed[d.away]
 local settling=finished and finished.status=="won" and finished.parcel==d.s.district.area
  and not active and d.s.nodes[d.s.district.node].owner=="TC"
 if cmd=="shift" and (D.inside(c) or d.away and active and d.away==active.id or settling)
  and (d.enabled or d.background) and not d.s.district.engaged then
  self.log("prepare shift 6h")
  api.Game.GetTimeSystem():SetGameTimeBySeconds(c.seconds+21603)
  return
 end
 if cmd=="wait" and D.inside(c) and d.enabled and not d.s.district.engaged and not d.group then
  local s=d.s
  local n=s.nodes[s.district.node]
  local wait=math.max(6,math.min(48,(n.stable_at or s.factions.TC.cooldown)-s.hour))
  self.log("prepare wait "..wait.."h")
  api.Game.GetTimeSystem():SetGameTimeBySeconds(c.seconds+wait*3600+3)
  return
 end
 if cmd=="advance" and D.inside(c) then
  local o=d.s.active[d.s.district.engaged]
  local patrol=d.s.mobile.groups[d.patrol]
  self.arrival=o and o.arrives or patrol and patrol.eta or self.arrival
  if not self.arrival or self.arrival<=d.s.hour then return self.log("no pending move") end
  local nextTime=c.seconds+(self.arrival-d.s.hour)*3600+3
  self.arrival=nil;self.log("prepare clock "..nextTime)
  api.Game.GetTimeSystem():SetGameTimeBySeconds(nextTime)
 end
end
return T
