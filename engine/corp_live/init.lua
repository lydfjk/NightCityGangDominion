local Live=require("ngd_live")
local World=require("ngd_live_world")
local R=require("ngd_corp_registry")
local live,ioWorld,overlay,travel,last
local messages,previous={},nil
local function log(s)
 print("[NightCityCorporateWar] "..s)
 messages[#messages+1]=s
 if #messages>30 then table.remove(messages,1) end
 pcall(function()
  local file=io.open("cw-status.txt","w")
  if file then file:write(table.concat(messages,"\n"));file:close() end
 end)
end
local function overlayChange(on)
 overlay=on
 if live then live:pause(on) end
end
registerForEvent("onInit",function()
 ioWorld=World.new({Game=Game,GetSingleton=GetSingleton,IsDefined=IsDefined,NewObject=NewObject,
  TweakDB=TweakDB,TweakDBID=TweakDBID,CName=CName,Vector4=Vector4,EAIAttitude=EAIAttitude,
  gamedataNPCHighLevelState=gamedataNPCHighLevelState,GameTime=GameTime,
  gamemappinsMappinTargetType=gamemappinsMappinTargetType})
 live=Live.new(ioWorld,log)
 local ok,err=pcall(function()
  Observe("FastTravelSystem","OnPerformFastTravelRequest",function()
   travel=true
   live:reset(true)
  end)
  Observe("LoadingScreenProgressBarController","SetProgress",function(_,value)
   if type(value)~="number" then return end
   if value<1 and not ioWorld.d.loading then live:reset(travel==true) end
   ioWorld.d.loading=value<1
   if value>=1 then travel=false end
  end)
  Observe("LoadingScreenProgressBarController","OnUninitialize",function()
   ioWorld.d.loading=false
   travel=false
  end)
  Observe("PlayerPuppet","OnDetach",function()
   live:reset(travel==true)
  end)
  Observe("NPCPuppet","OnHit",function(actor,evt)
   local seen,why=pcall(live.hit,live,actor,evt)
   if not seen and last~=tostring(why) then last=tostring(why);log(last) end
  end)
 end)
 ioWorld.d.observers=ok
 if not ok then log(tostring(err)) end
 if overlay then live:pause(true) end
 log("1.0.1 auto observers="..tostring(ok))
end)
registerForEvent("onOverlayOpen",function() overlayChange(true) end)
registerForEvent("onOverlayClose",function() overlayChange(false) end)
registerForEvent("onUpdate",function(dt)
 if not live then return end
 live:update(dt)
 if previous~=live.reason and not overlay then
  previous=live.reason
  if previous=="protected zone" then
   local ok,why=pcall(ioWorld.explain,ioWorld)
   if ok then log(why) end
  end
  if previous~="waiting" and messages[#messages]~="state "..previous then log("state "..previous) end
 end
end)
registerForEvent("onShutdown",function()
 if live then live:stop("shutdown");pcall(live.drain,live) end
end)
local function setEnabled(on)
 if live then
  live.enabled=on==true
  if not live.enabled then live:stop("disabled") end
 end
end
registerForEvent("onDraw",function()
 if not overlay or not live then return end
 pcall(function() ImGui.SetNextWindowPos(300,45,ImGuiCond.FirstUseEver) end)
 if ImGui.Begin("Война корпоратов##NGDCW1") then
  local labels={patrol="свободный режим",loading="загрузка",waiting="ожидание",vehicle="транспорт",
   ["job / occupied"]="задание или другие NPC",["protected zone"]="защищённая зона",
   ["route / camera"]="нет свободного места вне кадра",["scene tier"]="сюжетная сцена",
   agents="агенты",mercs="наёмники",["perimeter / recovery"]="ожидание смены"}
  ImGui.Text("До открытия CET — "..(labels[previous] or R.sites[previous] and R.sites[previous].name or previous or "…"))
  ImGui.Text("Пока открыт CET, отряды отозваны.")
  ImGui.Text("Охота действует до загрузки сохранения.")
  if ImGui.Button(live.enabled and "Выключить до перезапуска" or "Включить автопосты и охоту") then
   setEnabled(not live.enabled)
  end
  if not ioWorld.d.observers then ImGui.Text("Нет доступа к событиям") end
  if live.error then ImGui.TextWrapped(live.error) end
  for _,id in ipairs(R.ids) do
   local f=live.w.companies[id]
   if f.heat>0 then
    ImGui.Text(string.format("%s   розыск %d/5   выходов %d   ожидание %.1f ч",
     R.companies[id].name,f.heat,f.waves,math.max(0,(math.max(live.deadline[id] or 0,live.nextWave)-(live.time or 0))/3600)))
   end
  end
 end
 ImGui.End()
end)
-- Optional cooperation with other CET encounter controllers.
return {
 busy=function() return live~=nil and live.group~=nil end,
 yieldField=function()
  if live then live:stop("external encounter");live.delay=30 end
 end,
 status=function() return live and live.reason or "offline" end,
}
