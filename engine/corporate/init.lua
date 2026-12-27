-- Optional manual pilot, never part of the read-only diagnostic mod.
local Driver=require("ngd_codeware")
local Pilot=require("ngd_corp_pilot")
local W=require("ngd_corporate")
local R=W.registry
local p,driver,overlay,index
local function log(s) print("[NGD Corporations] "..s) end
local function reset(reason)
 if not p then return end
 driver.epoch=driver.epoch+1
 p:reset(reason)
end
local function hit(actor,evt)
 if not IsDefined(actor) or not evt or not evt.attackData then return end
 local source=evt.attackData:GetInstigator()
 if not IsDefined(source) or not IsDefined(evt.target) then return end
 local key=Driver.entityKey(actor:GetEntityID())
 if key and key==Driver.entityKey(evt.target:GetEntityID()) then
  p:hit(key,Driver.entityKey(source:GetEntityID()))
 end
end
local function hostile_to_player(self,slot)
 local c=self:scene(true)
 if not c or c.epoch~=slot.site.epoch or c.player_key~=slot.site.player_key then return false end
 local frame=self:inspect(c.world,slot.id,slot.tag,slot.drill.id)
 if not frame or not frame.owned or not frame.attached or not frame.record or frame.dead~=false
  or frame.incapacitated~=false or not frame.attitude then return false end
 local actor=c.world:GetEntity(slot.id)
 if not IsDefined(actor) or Driver.entityKey(actor:GetEntityID())~=slot.key then return false end
 local agent,target=actor:GetAttitudeAgent(),Game.GetPlayer():GetAttitudeAgent()
 if not IsDefined(agent) or not IsDefined(target) then return false end
 if frame.hostile~=true then agent:SetAttitudeTowards(target,EAIAttitude.AIA_Hostile) end
 return agent:GetAttitudeTowards(target)==EAIAttitude.AIA_Hostile
end
registerForEvent("onInit",function()
 driver=Driver.new({Game=Game,GetSingleton=GetSingleton,IsDefined=IsDefined,NewObject=NewObject,
  TweakDB=TweakDB,TweakDBID=TweakDBID,CName=CName,Vector4=Vector4,EAIAttitude=EAIAttitude,
  gamedataNPCHighLevelState=gamedataNPCHighLevelState})
 driver.hostile_to_player=hostile_to_player
 function driver:prepare(site,record,serial)
  return Driver.prepare(self,site,record,"corp_"..serial)
 end
 p=Pilot.new(driver,log);index=1
 local ok=pcall(function()
  Observe("LoadingScreenProgressBarController","SetProgress",function(_,v)
   if type(v)~="number" then return end
   if v<1 and not driver.loading then reset("Загрузка") end
   driver.loading=v<1
  end)
  Observe("FastTravelSystem","OnPerformFastTravelRequest",function() reset("Перемещение") end)
  Observe("NPCPuppet","OnHit",function(actor,evt)
   if p.state=="active" and p.key and not p.reported then
    local seen=pcall(hit,actor,evt)
    if not seen then log("hit observation unavailable") end
   end
  end)
 end)
 driver.observers=ok
 log("manual trial observers="..tostring(ok))
end)
registerForEvent("onUpdate",function(dt)
 if not p then return end
 local seconds
 if p.state=="idle" and p.player then
  local ok,n=pcall(function()return GameTime.GetSeconds(Game.GetTimeSystem():GetGameTime()) end)
  if ok then seconds=n end
 end
 p:update(dt,seconds)
end)
registerForEvent("onOverlayOpen",function() overlay=true end)
registerForEvent("onOverlayClose",function() overlay=false end)
registerForEvent("onShutdown",function() reset("Отключение") end)
local function controls()
 ImGui.Text("Ручное испытание после пролога. Не сохраняйтесь при активных NPC.")
 ImGui.Text("Только на пустой площадке вне заданий. Охрана может атаковать.")
 ImGui.Text("Состояние "..p.state.."   Мест занято "..p:used().."/2   Время модели "..p.w.hour.." ч")
 ImGui.Text(p.reason or "Выберите профиль поста. Координаты не проверены.")
 if not driver.observers then ImGui.Text("Наблюдение недоступно");return end
 for _,id in ipairs(R.ids) do
  local f=p.w.companies[id]
  if f.heat>0 then
   ImGui.Text(R.companies[id].name.."   Розыск "..f.heat.."/5   Выход через "..math.max(0,f.due-p.w.hour).." ч")
  end
 end
 if p.state=="idle" then
  if ImGui.Button("Следующий профиль поста") then index=index%#R.order+1 end
  local key=R.order[index]
  local site=p.w.sites[key]
  ImGui.Text(R.companies[site.operator].name.."   "..R.sites[key].name.."   Осталось "..site.guards)
  if ImGui.Button("Проверить точку одной охраны") then p:preview(key,1);return end
  if ImGui.Button("Проверить точки пары охраны") then p:preview(key,2);return end
  local id,team=W.due(p.w)
  if id and ImGui.Button("Проверить точки охоты   "..R.companies[id].name.." / "..team) then p:preview(nil,2);return end
  if p.player and ImGui.Button("Учебный шаг +6 ч только в модели") then p:advance(true) end
  return
 end
 for i=1,p.n do
  local a=p.slots[i]
  ImGui.Text(a.drill.id)
  if p.state=="preview" then
   ImGui.Text(string.format("Точка %d   %.1f м   %.1f%% слева, %.1f%% сверху",i,a.range,a.site.x*100,a.site.y*100))
  else
   ImGui.Text((a.key or "?").."   "..a.state.."   "..(a.attitude or "?").."   Бой "..tostring(a.frame and a.frame.fighting))
  end
 end
 if p.state=="preview" and ImGui.Button("Площадка свободна, заданий нет. Создать NPC ("..p.n..")") then p:start(true) end
 if p.state=="active" and not p.key and not p.dispatched and ImGui.Button("Разрешить паре охотников атаковать Ви") then p:engage(true) end
 if ImGui.Button("Прервать и убрать своих NPC") then p:stop("Остановлено") end
end
registerForEvent("onDraw",function()
 if not p or not overlay then return end
 if ImGui.Begin("NGD | Война корпоратов | Тест",true,ImGuiWindowFlags.AlwaysAutoResize) then controls() end
 ImGui.End()
end)
