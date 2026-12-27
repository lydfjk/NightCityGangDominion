-- CET bindings for the B1 experiment. All native calls are made behind the
-- pilot's protected boundaries. No changes to records, relationships or saves.
local Driver={}
Driver.__index=Driver
function Driver.new(api)
 return setmetatable({api=api,epoch=1,loading=false,observers=false},Driver)
end
-- CET returns fresh Lua wrappers across calls. Compare the full 64-bit ID
-- without conversion to a Lua number. A load or fast travel changes epoch.
local function entityKey(id)
 if type(id)=="number" then return tostring(id) end
 if not id or not id.hash then return end
 return tostring(id.hash)
end
function Driver:scene(contact)
 local api=self.api
 local g=api.Game
 if not self.observers or self.loading or api.GetSingleton("inkMenuScenario"):GetSystemRequestsHandler():IsPreGame()~=false then return end
 local p=g.GetPlayer()
 if not api.IsDefined(p) or p:IsAttached()~=true or p:IsDeadNoStatPool()~=false then return end
 local combat=p:IsInCombat()
 if type(combat)~="boolean" or combat and contact~=true then return end
 local defs,boards=g.GetAllBlackboardDefs(),g.GetBlackboardSystem()
 local psm=boards:GetLocalInstanced(p:GetEntityID(),defs.PlayerStateMachine)
 if psm:GetInt(defs.PlayerStateMachine.SceneTier)~=1 or boards:Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)~=false
  or boards:Get(defs.UI_ActiveVehicleData):GetBool(defs.UI_ActiveVehicleData.IsPlayerMounted)~=false
  or boards:Get(defs.Braindance):GetBool(defs.Braindance.IsActive)~=false
  or boards:Get(defs.PhotoMode):GetBool(defs.PhotoMode.IsActive)~=false
  or g.GetTimeSystem():GetActiveTimeDilation()~=1 then return end
 local world=g.GetDynamicEntitySystem()
 if not api.IsDefined(world) or world:IsReady()~=true then return end
 local key=entityKey(p:GetEntityID())
 if not key then return end
 return {player_key=key,world=world,epoch=self.epoch,ready=true,safe=true,combat=combat,position=p:GetWorldPosition(),orientation=p:GetWorldOrientation()}
end
function Driver:ground(position)
 local nav=self.api.Game.GetNavigationSystem()
 if not self.api.IsDefined(nav) or nav:IsNavmeshStreamedInLocation(position,.75)~=true then return end
 local above=self.api.Vector4.new(position.x,position.y,position.z+.35,1)
 local p=nav:GetNearestNavmeshPointBelowOnlyHumanNavmesh(above,.55,2)
 if not p or not ((p.x-position.x)^2+(p.y-position.y)^2<.36 and math.abs(p.z-position.z)<.6) then return end
 return p
end
-- Optional visible inspection on an explicitly cleared test site. This is
-- never used by the off-screen marker or by a campaign encounter.
function Driver:preview(site,slot)
 local camera=self.api.Game.GetCameraSystem()
 local f,r=camera:GetActiveCameraForward(),camera:GetActiveCameraRight()
 if not f or not r or math.abs(f.z)>.25 or math.abs(r.z)>.1 then return end
 local origin=site.position
 local ahead,left=8,3
 if slot==2 then ahead,left=6.8,1 end
 local point
 for i=1,4 do
  local k=i/4
  local sample=self.api.Vector4.new(origin.x+k*(ahead*f.x-left*r.x),origin.y+k*(ahead*f.y-left*r.y),origin.z,1)
  point=self:ground(sample)
  if not point then return end
 end
 local screen=camera:ProjectPoint(self.api.Vector4.new(point.x,point.y,point.z,1))
 if not screen or not (math.abs(screen.x)<.8 and math.abs(screen.y)<.85 and screen.z>0) then return end
 return point,(1+screen.x)*.5,(1-screen.y)*.5
end
function Driver:check(record)
 local api=self.api
 local id=api.TweakDBID.new(record)
 local recordOK=api.IsDefined(api.TweakDB:GetRecord(id))
 local spec=api.NewObject("DynamicEntitySpec")
 local world=api.Game.GetDynamicEntitySystem()
 return recordOK==true and spec~=nil and api.IsDefined(world) and world:IsReady()==true
end
function Driver:prepare(site,record,serial)
 local api=self.api
 if not self:check(record) then return end
 local tag=api.CName.new("NGD_B1_"..self.epoch.."_"..serial)
 if site.world:IsPopulated(tag)~=false or #site.world:GetTaggedIDs(tag)~=0 then return end
 local spec=api.NewObject("DynamicEntitySpec")
 spec.recordID=api.TweakDBID.new(record)
 spec.position=site.position;spec.orientation=site.orientation
 spec.persistSpawn=false;spec.persistState=false;spec.alwaysSpawned=false
 spec.spawnInView=site.visible_test==true;spec.active=true;spec.tags={tag}
 if spec.persistSpawn~=false or spec.persistState~=false or spec.spawnInView~=(site.visible_test==true) or spec.active~=true then return end
 self.record=spec.recordID
 return spec,tag
end
function Driver:create(world,spec)
 return world:CreateEntity(spec)
end
local function sameRecord(a,b)
 return a~=nil and b~=nil and (a==b or type(a)~="string" and a.hash~=nil and a.hash==b.hash and a.length==b.length)
end
function Driver:audit(row)
 if not self:check(row.id) then return false end
 for k,v in pairs({affiliation=row.group,characterType=row.kind,rarity=row.rarity}) do
  if not sameRecord(self.api.TweakDB:GetFlat(row.id.."."..k),self.api.TweakDBID.new(v)) then return false end
 end
 return true
end
local function owned(world,id,tag)
 return world:IsReady()==true and world:IsManaged(id)==true and world:IsTagged(id,tag)==true
  and #world:GetTaggedIDs(tag)==1
end
function Driver:remove(world,id,tag)
 if not owned(world,id,tag) then return false end
 return world:DeleteEntity(id)
end
function Driver:inspect(world,id,tag,expected)
 local api=self.api
 if world:IsReady()~=true then return end
 if not owned(world,id,tag) then
  local absent=world:IsManaged(id)==false and world:IsSpawned(id)==false and world:IsSpawning(id)==false
   and #world:GetTaggedIDs(tag)==0 and not api.IsDefined(world:GetEntity(id))
   and not api.IsDefined(api.Game.FindEntityByID(id))
  return {owned=false,absent=absent,unregistered=world:IsManaged(id)==false}
 end
 local result={owned=true}
 -- Missing optional actor bindings must not prevent ownership-based cleanup.
 pcall(function()
  if world:IsSpawned(id)~=true then return end
  local actor=world:GetEntity(id)
  if not api.IsDefined(actor) or actor:IsAttached()~=true then return end
  result.attached=true;local rid=actor:GetRecordID()
  result.record=sameRecord(rid,expected and api.TweakDBID.new(expected) or self.record)
  result.dead=actor:IsDeadNoStatPool()
  if expected then
   result.dead_flag=actor:IsDead()
   result.incapacitated=actor:IsIncapacitated()
   -- An unavailable blackboard never proves participation in combat.
   pcall(function()
    local high=actor:GetHighLevelStateFromBlackboard()
    local combat=api.gamedataNPCHighLevelState.Combat
    if high~=nil and combat~=nil then result.fighting=high==combat end
   end)
  end
  local relation=actor:GetAttitudeAgent():GetAttitudeTowards(api.Game.GetPlayer():GetAttitudeAgent())
  if relation~=nil then
   result.hostile=relation==api.EAIAttitude.AIA_Hostile
   result.attitude=tostring(relation)
  end
  local pos,player=actor:GetWorldPosition(),api.Game.GetPlayer():GetWorldPosition()
  result.pos={x=pos.x,y=pos.y,z=pos.z}
  result.distance=math.sqrt((pos.x-player.x)^2+(pos.y-player.y)^2+(pos.z-player.z)^2)
  local camera=api.Game.GetCameraSystem()
  local q=camera:ProjectPoint(api.Vector4.new(pos.x,pos.y,pos.z+1,1))
  local forward=camera:GetActiveCameraForward()
  local ahead=(pos.x-player.x)*forward.x+(pos.y-player.y)*forward.y
  result.in_frame=ahead>0 and math.abs(q.x)<.92 and math.abs(q.y)<.9 and q.z>0
 end)
 return result
end
-- Short parallel movement lanes, sampled from the manually checked preview.
-- Never bypass navigation or teleport an actor if a command is rejected.
function Driver:post(origin)
 local f=self.api.Game.GetCameraSystem():GetActiveCameraForward()
 if not f or math.abs(f.z)>.25 then return end
 local goal
 for step=1,4 do
  goal=self:ground(self.api.Vector4.new(origin.x+step*f.x,origin.y+step*f.y,origin.z,1))
  if not goal then return end
 end
 return {x=goal.x,y=goal.y,z=goal.z}
end
function Driver:move(p,goal,withdraw)
 local api=self.api
 local c=self:scene(withdraw==true and p.contact)
 if not c or not p.drill or c.player_key~=p.site.player_key or c.epoch~=p.site.epoch
  or not owned(c.world,p.id,p.tag) then return false end
 local actor=c.world:GetEntity(p.id)
 if not api.IsDefined(actor) or actor:IsAttached()~=true or actor:IsDead()~=false or actor:IsIncapacitated()~=false
  or not sameRecord(actor:GetRecordID(),api.TweakDBID.new(p.drill.id)) then return false end
 local point
 if withdraw then
  local combat=api.gamedataNPCHighLevelState.Combat
  if not c.combat or combat==nil or actor:GetHighLevelStateFromBlackboard()~=combat or
   actor:GetAttitudeAgent():GetAttitudeTowards(api.Game.GetPlayer():GetAttitudeAgent())~=api.EAIAttitude.AIA_Hostile then return false end
  local start=actor:GetWorldPosition()
  if (start.x-goal.x)^2+(start.y-goal.y)^2>64 or math.abs(start.z-goal.z)>1
   or (c.position.x-goal.x)^2+(c.position.y-goal.y)^2<36 then return false end
  for i=1,8 do
   local k=i/8
   point=self:ground(api.Vector4.new(start.x+k*(goal.x-start.x),start.y+k*(goal.y-start.y),start.z+k*(goal.z-start.z),1))
   if not point then return false end
  end
 else point=self:post(p.site.position) end
 if not point or math.abs(point.x-goal.x)+math.abs(point.y-goal.y)+math.abs(point.z-goal.z)>.3 then return false end
 local ctrl=actor:GetAIControllerComponent()
 if not api.IsDefined(ctrl) then return false end
 local worldPos=api.WorldPosition.new()
 worldPos:SetVector4(api.Vector4.new(point.x,point.y,point.z,1))
 local dest=api.AIPositionSpec.new()
 dest:SetWorldPosition(worldPos)
 local cmd=api.AIMoveToCommand.new()
 cmd.movementTarget=dest;cmd.movementType=api.moveMovementType.Run
 cmd.desiredDistanceFromTarget=.45;cmd.finishWhenDestinationReached=true
 cmd.ignoreNavigation=false;cmd.useStart=true;cmd.useStop=true
 return ctrl:SendCommand(cmd)~=false
end
Driver.entityKey=entityKey
return Driver
