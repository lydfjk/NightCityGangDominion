local Pilot=require("ngd_pilot")
local Driver=require("ngd_codeware")
local function scene()
 local world={ready=true,entities={},calls=0,removed=0}
 local player={position={x=0,y=0,z=0}}
 function player:IsAttached()return true end
 function player:IsInCombat()return false end
 function player:IsDeadNoStatPool()return false end
 function player:GetEntityID()return 77 end
 function player:GetWorldPosition()return self.position end
 function player:GetWorldOrientation()return {} end
 function player:GetAttitudeAgent()return self end
 function world:IsReady()return self.ready end
 function world:GetTaggedIDs(tag)
  local ids={}
  for k,v in pairs(self.entities) do if v.tag==tag then ids[#ids+1]=k end end
  return ids
 end
 function world:IsPopulated(tag)return #self:GetTaggedIDs(tag)>0 end
 function world:IsManaged(id)return self.entities[id]~=nil end
 function world:IsTagged(id,tag)return self.entities[id].tag==tag end
 function world:IsSpawned(id)return self.attached==true and self:IsManaged(id) end
 function world:IsSpawning(id)return self:IsManaged(id) and not self:IsSpawned(id) end
 function world:GetEntity(id)return self.entities[id] end
 function world:CreateEntity(spec)
  self.calls=self.calls+1;self.spec=spec
  if self.fault then error("unreported result") end
  local id=90+self.calls
  self.entities[id]={tag=spec.tags[1],GetWorldPosition=function()return spec.position end,IsAttached=function()return true end,GetRecordID=function()return spec.recordID end,
   IsDeadNoStatPool=function()return self.dead==true end,
   GetAttitudeAgent=function()return {GetAttitudeTowards=function()return self.attitude or "neutral" end} end}
  return id
 end
 function world:DeleteEntity(id)assert(self.entities[id]);self.removed=self.removed+1;return true end
 local boards={}
 function boards:GetLocalInstanced()return self end
 function boards:GetInt()return 1 end
 function boards:Get()return self end
 function boards:GetBool(k)return self.menu==true and k=="menu" end
 local nav={}
 function nav:IsNavmeshStreamedInLocation() return self.blocked~=true end
 function nav:GetNearestNavmeshPointBelowOnlyHumanNavmesh(v) return {x=v.x,y=v.y,z=v.z-.35} end
 local api={Vector4={new=function(x,y,z)return {x=x,y=y,z=z}end},Game={GetNavigationSystem=function()return nav end,GetPlayer=function()return player end,GetDynamicEntitySystem=function()return world end,
  GetAllBlackboardDefs=function()return {PlayerStateMachine={},UI_System={IsInMenu="menu"},Braindance={},PhotoMode={},UI_ActiveVehicleData={}} end,
  GetBlackboardSystem=function()return boards end,GetTimeSystem=function()return {GetActiveTimeDilation=function()return 1 end} end,
  FindEntityByID=function(id)return world.leftover or world.entities[id] end},
  GetSingleton=function()return {GetSystemRequestsHandler=function()return {IsPreGame=function()return false end}end}end,
  TweakDBID={new=tostring},CName={new=tostring},EAIAttitude={AIA_Hostile="hostile"},
  TweakDB={GetRecord=function(_,id)if id==Pilot.record then return {} end end},
  NewObject=function(name)assert(name=="DynamicEntitySpec");return {} end,IsDefined=function(obj)return obj~=nil end}
 local driver=Driver.new(api);driver.observers=true
 return Pilot.new(driver,function()end),player,world,boards,driver
end
return scene
