-- CET boundary. Never keep object handles across a load.
local Driver=require("ngd_codeware")
local Records=require("ngd_corp_records")
local World={}
World.__index=World
function World.new(api)
 local d=Driver.new(api)
 return setmetatable({api=api,d=d},World)
end
local function key(obj) return Driver.entityKey(obj:GetEntityID()) end
function World:world()
 if self.d.loading then return end
 local w=self.api.Game.GetDynamicEntitySystem()
 if self.api.IsDefined(w) and w:IsReady()==true then return w end
end
function World:frame()
 local api=self.api
 if not self.d.observers or self.d.loading or api.GetSingleton("inkMenuScenario"):GetSystemRequestsHandler():IsPreGame()~=false then return nil,"loading" end
 local p=api.Game.GetPlayer()
 if not api.IsDefined(p) or p:IsAttached()~=true or p:IsDeadNoStatPool()~=false then return nil,"player" end
 local world=self:world()
 if not world then return nil,"world" end
 local boards,defs=api.Game.GetBlackboardSystem(),api.Game.GetAllBlackboardDefs()
 if boards:Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)~=false or boards:Get(defs.PhotoMode):GetBool(defs.PhotoMode.IsActive)~=false then
  return nil,"paused"
 end
 local psm=boards:GetLocalInstanced(p:GetEntityID(),defs.PlayerStateMachine)
 if psm:GetInt(defs.PlayerStateMachine.SceneTier)~=1 then return nil,"scene tier" end
 if boards:Get(defs.UI_ActiveVehicleData):GetBool(defs.UI_ActiveVehicleData.IsPlayerMounted)~=false then return nil,"vehicle" end
 if boards:Get(defs.Braindance):GetBool(defs.Braindance.IsActive)~=false then return nil,"braindance" end
 local time=api.Game.GetTimeSystem()
 local c={world=world,player=p,player_key=key(p),position=p:GetWorldPosition(),combat=p:IsInCombat(),
  seconds=api.GameTime.GetSeconds(time:GetGameTime()),slow=time:GetActiveTimeDilation()~=1,zone=p:NGDCWZone()}
 if not c.player_key or type(c.combat)~="boolean" or type(c.zone)~="number"
  or type(c.seconds)~="number" or c.seconds<0 then return nil,"invalid context" end
 if c.zone<0 then return nil,"protected zone" end
 return c
end
-- One read-only diagnostic snapshot per transition. No positions, names or save IDs.
function World:explain()
 local g=self.api.Game
 local p=g.GetPlayer()
 local out={}
 local function read(name,fn)
  local ok,v=pcall(fn)
  out[#out+1]=name.."="..(ok and tostring(v) or "?")
 end
 read("zone",function()return p:NGDCWZone()end)
 read("psm",function()return p:GetPlayerStateMachineBlackboard():GetInt(g.GetAllBlackboardDefs().PlayerStateMachine.Zones)end)
 read("level",function()return p:GetPlayerStateMachineBlackboard():GetInt(g.GetAllBlackboardDefs().PlayerStateMachine.HighLevel)end)
 read("act",function()return g.GetQuestsSystem():GetFactStr("q101_done")end)
 read("johnny",function()return g.GetQuestsSystem():GetFactStr(g.GetPlayerSystem():GetPossessedByJohnnyFactName())end)
 read("scene",function()return g.GetSceneSystem():GetScriptInterface():IsEntityInScene(p:GetEntityID())end)
 read("dialogue",function()return g.GetSceneSystem():GetScriptInterface():IsEntityInDialogue(p:GetEntityID())end)
 read("workspot",function()return g.GetWorkspotSystem():IsActorInWorkspot(p)end)
 read("safe",function()return g.GetSafeAreaManager():IsPointInSafeArea(p:GetWorldPosition())end)
 read("jobsClear",function()return self:jobsClear({player=p,position=p:GetWorldPosition()})end)
 read("record",function()return self.d:audit(Records.get("AR","post",1))end)
 read("area",function()local v=p:GetWorldPosition();return p:NGDCWAreaClear(v,v,false)end)
 return table.concat(out," ")
end
-- Read-only compatibility probe. Build specs in memory, never submit them.
function World:probe(c)
 local g={id="AR",kind="post",a=c.position,b=c.position}
 local prepared=self:prepare(c,g)
 local a,b=self:points(c,nil)
 return "spec="..tostring(prepared).." rearRoutes="..tostring(a~=nil).."/"..tostring(b~=nil)
end
function World:hit(actor,evt)
 local api=self.api
 if not api.IsDefined(actor) or not evt or not evt.attackData or not api.IsDefined(evt.target) then return end
 local src=evt.attackData:GetInstigator()
 local p=api.Game.GetPlayer()
 if not api.IsDefined(src) or not api.IsDefined(p) then return end
 local who,victim=key(p),key(actor)
 if not who or not victim or key(src)~=who or key(evt.target)~=victim then return end
 return victim,who,p
end
function World:points(c,post,turn)
 local api=self.api
 local f=api.Game.GetCameraSystem():GetActiveCameraForward()
 if not f or math.abs(f.z)>.65 then return end
 local pos=c.position
 local function check(x,y,z)
  local dx,dy=x-pos.x,y-pos.y
  local range=math.sqrt(dx*dx+dy*dy)
  if range<10 or range>48 or math.abs(z-pos.z)>6 then return end
  -- Require rear hemisphere or fully beyond a side edge of the screen.
  if dx*f.x+dy*f.y>=-1 then
   local screen=api.Game.GetCameraSystem():ProjectPoint(api.Vector4.new(x,y,z+1,1))
   if not screen or not (math.abs(screen.x)>1.18) then return end
  end
  local n=self.d:ground(api.Vector4.new(x,y,z,1))
  if n then
   local v=api.Vector4.new(n.x,n.y,n.z,1)
   if c.player:NGDCWRoute(v,not post)==true then return v end
  end
 end
 if post then
  return check(post.a[1],post.a[2],post.a[3]),check(post.b[1],post.b[2],post.b[3])
 end
 local function ambush(side)
  local cos,sin=math.cos(turn or 0),math.sin(turn or 0)
  local x,y=f.x*cos-f.y*sin,f.x*sin+f.y*cos
  return check(pos.x-16*x+side*y,pos.y-16*y-side*x,pos.z)
 end
 return ambush(-2.5),ambush(2.5)
end
-- Street stories can have a tracked DefaultQuestVariant but no journal
-- distance or objective pin. Read the destination, never the routed waypoint.
function World:jobsClear(c,post)
 if c.player:NGDCWJobsClear(post and post.block or "",post and post.other or "")~=true then return false end
 local api=self.api
 local pins=api.Game.GetMappinSystem():GetMappins(api.gamemappinsMappinTargetType.World)
 if type(pins)~="table" then return false end
 for _,pin in ipairs(pins) do
  if api.IsDefined(pin) and pin:IsActive()
    and (pin:IsPlayerTracked() or pin:IsQuestMappin()
    or pin:IsQuestAreaMappin() or pin:IsQuestEntityMappin() or pin:IsQuestNPCMappin()) then
   local v=pin:GetWorldPosition()
   local p=c.position
   if not v or (v.x-p.x)^2+(v.y-p.y)^2+(v.z-p.z)^2<155^2 then return false end
  end
 end
 return true
end
local blockers={"systems","safe area","prevention area","target component","foreign managed NPC",
 "quest or companion","dialogue or scene","bystander","noncivilian"}
function World:clear(c,g)
 local a,b=g.a,g.b
 local post=g.post
 if not post and c.zone~=1 then return false,"zone" end
 if not self:jobsClear(c,post) then return false,"jobs or mappins" end
 if not self.street then return c.player:NGDCWAreaClear(a,b,not post)==true end
 local code=c.player:NGDGangBlock(a,b)
 if code~=0 then return false,blockers[code] or "unknown area status" end
 return true
end
function World:tag(i)
 return self.api.CName.new(self.street and ("NGD_Gang_"..self.d.epoch.."_"..self.street.."_"..i) or "NGD_CW_Slot"..i)
end
function World:owner() return self.api.CName.new(self.street and "NGD_Gang" or "NGD_CW_Auto") end
-- Reserve both unique tags before issuing either asynchronous request.
function World:prepare(c,g)
 if #c.world:GetTaggedIDs(self:owner())~=0 then return false end
 for i=1,2 do
  local row
  if self.street then row=g.rows and g.rows[i] else row=Records.get(g.id,g.kind,i) end
  local tag=self:tag(i)
  if not row or not self.d:audit(row) or #c.world:GetTaggedIDs(tag)~=0 then return false end
  local spec=self.d:prepare({world=c.world,position=i==1 and g.a or g.b,
   orientation=c.player:GetWorldOrientation()},row.id,"cw_"..i)
  if not spec then return false end
  spec.tags={tag,self:owner()}
  g[i]={tag=tag,spec=spec,record=row.id}
 end
 return true
end
function World:spawn(c,s)
 s.requested=true
 s.id=self.d:create(c.world,s.spec)
 s.key=Driver.entityKey(s.id)
 s.spec=nil
 return s.key~=nil
end
function World:inspect(c,s)
 local v=self.d:inspect(c.world,s.id,s.tag,s.record)
 if v and v.owned and c.world:IsTagged(s.id,self:owner())==true then
  if s.engaged and v.attached then v.contact=c.player:NGDCWContact(c.world:GetEntity(s.id))==true end
  return v
 end
end
function World:order(c,s,attack)
 local actor=c.world:GetEntity(s.id)
 if not self.api.IsDefined(actor) or key(actor)~=s.key or actor:IsQuest()~=false then return false end
 if attack then return c.player:NGDCWEngage(actor)==true end
 if self.street and c.player:NGDPrepare(actor)~=true then return false end
 local agent,target=actor:GetAttitudeAgent(),c.player:GetAttitudeAgent()
 local neutral=self.api.EAIAttitude.AIA_Neutral
 if not self.api.IsDefined(agent) or not self.api.IsDefined(target) or not neutral then return false end
 agent:SetAttitudeTowards(target,neutral)
 return agent:GetAttitudeTowards(target)==neutral
end
-- If the call threw after registration, recover only a single double-tagged
-- entity. Never delete by affiliation, proximity, a recycled ID or a tag alone.
function World:retire(world,s)
 if not s.requested then return true end
 local ids=world:GetTaggedIDs(s.tag)
 if #ids==0 then
  if not s.id then return not self.street end
  local v=self.d:inspect(world,s.id,s.tag,s.record)
  return v~=nil and v.absent==true
 end
 if #ids~=1 or world:IsTagged(ids[1],self:owner())~=true then return false end
 if s.key and s.key~=Driver.entityKey(ids[1]) then return false end
 if self.street then
  local v=self.d:inspect(world,ids[1],s.tag,s.record)
  if not v or not v.owned or v.attached and not v.record then return false end
  s.id=ids[1];s.key=Driver.entityKey(s.id)
  if v.attached then
   local actor=world:GetEntity(s.id)
   if actor:NGDTemporaryActor()~=true then return false end
   if s.down and not s.sent and s.reclaimed==nil and (v.dead_flag or v.incapacitated) then
    -- Retiring the entity still takes priority if the optional query fails.
    local ok,count=pcall(function() return actor:NGDReclaimDrops(s.tag) end)
    s.reclaimed=ok and count or -1
    if s.reclaimed>0 then return false end
   end
  end
 end
 if not s.sent then s.sent=self.d:remove(world,ids[1],s.tag)==true end
 return false
end
return World
