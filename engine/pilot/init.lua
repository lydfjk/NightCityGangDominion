-- Manual B1 reconnaissance and B2 field trials. No ambient spawn or save writes.
local Exercise=require("ngd_exercise")
local rows=require("ngd_records").rows
local drill
local Team=require("ngd_team")
local R=require("ngd_recon")
local Pilot=require("ngd_pilot")
local Codeware=require("ngd_codeware")
local team,driver,overlay,recordReady
local function log(message) print("[NGD Pilot] "..message) end
local function suspend(reason)
 if driver then driver.epoch=driver.epoch+1;recordReady=false end
 if drill then drill:suspend(reason) end
 if team then team.reset=true;team:stop(reason) end
end
registerForEvent("onInit",function()
 driver=Codeware.new({Game=Game,GetSingleton=GetSingleton,IsDefined=IsDefined,NewObject=NewObject,
  TweakDB=TweakDB,TweakDBID=TweakDBID,CName=CName,Vector4=Vector4,EAIAttitude=EAIAttitude,
  WorldPosition=WorldPosition,AIPositionSpec=AIPositionSpec,AIMoveToCommand=AIMoveToCommand,moveMovementType=moveMovementType,
  gamedataNPCHighLevelState=gamedataNPCHighLevelState})
 team=Team.new(driver,log)
 drill=Exercise.new(team,driver,log)
 local ok=pcall(function()
  Observe("LoadingScreenProgressBarController","SetProgress",function(_,value)
   if type(value)~="number" then return end
   if value<1 and not driver.loading then suspend("loading") end
   driver.loading=value<1
  end)
  Observe("FastTravelSystem","OnPerformFastTravelRequest",function() suspend("fast travel") end)
 end)
 driver.observers=ok
 log("0.9.0 manual mode, observers registered="..tostring(ok))
end)
registerForEvent("onOverlayOpen",function() overlay=true end)
registerForEvent("onOverlayClose",function() overlay=false end)
registerForEvent("onUpdate",function(dt)
 if not team then return end
 if drill.state=="idle" then team:update(dt) end
 drill:update(dt)
end)
registerForEvent("onShutdown",function() suspend("shutdown") end)
local function controls()
 local d=drill
 ImGui.Text("B2 | manual field test | "..d.state)
 ImGui.Text(d.reason or "Use a clear, isolated test site. NPCs may attack.")
 if d.run then
  ImGui.Text(string.format("Wave %d | supplies %d | confirmed losses %d",d.run.waves,d.run.supply,d.run.losses))
 end
 local row=rows[d.index]
 ImGui.Text(row.faction.." / "..row.role.." / "..row.rarity)
 ImGui.Text(row.id)
 if d.state=="idle" then
  if d.run then
   if ImGui.Button("End exercise") then d.run=nil;d.reason=nil;return end
  else
   if ImGui.Button("Next candidate") then d.index=d.index%#rows+1;return end
   if ImGui.Button("Previous candidate") then d.index=(d.index-2)%#rows+1;return end
  end
  if d.cooldown>0 then ImGui.Text(string.format("Regrouping %.1f s",d.cooldown));return end
  if ImGui.Button("Preview solo movement") then d:preview(d.index,1) end
  if d.verified[row.id] and ImGui.Button(d.run and "Preview reinforcement pair" or "Preview combat pair") then d:preview(d.index,2) end
 else
  for i=1,d.size do
   local p=team.slots[i]
   if d.state=="preview" then
    ImGui.Text(string.format("#%d  %.1f m | %.1f%% left / %.1f%% top",i,p.range,100*p.site.x,100*p.site.y))
   else ImGui.Text("#"..i.." "..(p.key or "?").." "..p.state.." | "..(p.reason or "")) end
  end
  if d.state=="preview" then
   if ImGui.Button("Confirm empty lanes | spawn "..d.size.." | cost "..d.price) then d:start(true) end
  elseif d.state=="active" then
   local t=d.task
   ImGui.Text(string.format("%s | %d arrived / %d sent | losses %d",t.state,t.arrived,t.orders,#t.losses))
   if t.state=="ready" and ImGui.Button("Advance unit "..(t.arrived+1)) then d:advance() end
   if t.state=="contact" then
    for i,u in ipairs(t.units) do
     ImGui.Text(u.actor.." combat observed "..tostring(u.engaged==true))
     if u.fallback then ImGui.Text(u.actor.." withdrawal "..(u.fallback.result or "pending"))
     elseif u.state~="dead" and u.engaged and ImGui.Button("Withdraw unit "..i) then d:withdraw(i) end
    end
   end
   if t.state=="formed" then
    if ImGui.Button("Finish movement drill") then d:complete();return end
    if d.size==2 and ImGui.Button("Enable combat observation | risk to V") then d:contact(true) end
   end
  end
  if ImGui.Button("Abort B2 and clean up") then d:close("manual abort") end
 end
end
registerForEvent("onDraw",function()
 if not overlay or not team then return end
 if ImGui.Begin("NGD | B1 recon and B2 field tests",true,ImGuiWindowFlags.AlwaysAutoResize) then
  ImGui.Text("Manual | "..team.state.." | slots "..team:used().."/2 | session intel "..team.session.intel.."/3")
  if drill.state~="idle" or (team.state=="idle" and team.session.passed[2]) then controls() end
  if drill.state~="idle" or drill.run then ImGui.End();return end
  ImGui.Text(team.reason or "Post-prologue test save only")
  if team.state=="idle" then
   if ImGui.Button("Check record and scene (read only)") then
    local ok,available=pcall(driver.check,driver,Pilot.record)
    local observed,scene=pcall(driver.scene,driver)
    recordReady=ok and available==true and observed and scene~=nil
    team.reason=recordReady and "Ready for site verification" or "Record or scene unavailable"
    log(team.reason)
   end
   if recordReady then
    ImGui.Text("Clear open site only. No mission, traffic, safe zone or other NPC.")
    ImGui.Text("Keep targets in frame for 6s at 6-15 m. No combat.")
    if ImGui.Button("Mark my position for ONE scout") then team:mark(1,false) end
    if ImGui.Button("Preview ONE visible scout") then team:mark(1,true) end
    if team.session.passed[1] and ImGui.Button("Preview TWO visible scouts") then team:mark(2,true) end
   end
  elseif team.state=="marked" then
   for i=1,team.size do
    local p=team.slots[i]
    ImGui.Text(string.format("#%d  %.1f m | expires in %.0f s",i,p.range,90-p.age))
    if team.visible then ImGui.Text(string.format("Check %.1f%% from left, %.1f%% from top",100*p.site.x,100*p.site.y)) end
   end
   ImGui.Text("Verify clear ground. Animals may be hostile.")
   if ImGui.Button("Confirm clear site | request "..team.size..(team.visible and " visible" or " off screen")) then
    team:start(team.size,team.visible);recordReady=false
   end
  else
   if team.session.task then ImGui.Text(string.format("Track %.1f / %d seconds",team.session.task.time,R.seconds)) end
   for i=1,team.size do
    local p=team.slots[i]
    ImGui.Text("#"..i.." "..p.state.." | "..(p.reason or ""))
   end
  end
  if team.state~="idle" and ImGui.Button("Abort and remove owned NPCs") then recordReady=false;team:stop("manual abort") end
 end
 ImGui.End()
end)
