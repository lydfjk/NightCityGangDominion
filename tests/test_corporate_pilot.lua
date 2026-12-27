package.path="engine/corporate/?.lua;engine/pilot/?.lua;game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local Pilot=require("ngd_corp_pilot")
local D=require("ngd_corp_records")
local W=require("ngd_corporate")
local function setup()
 local _,player,w,ui,d=require("field_scene")()
 local p=Pilot.new(d,function()end)
 local api=d.api
 local known,fields={},{}
 for _,row in ipairs(D.rows) do
  known[row.id]=true
  fields[row.id..".affiliation"]=row.group
  fields[row.id..".rarity"]=row.rarity
  fields[row.id..".characterType"]=row.kind
  assert(not row.auto_spawn and not row.combat_verified)
 end
 function api.TweakDB:GetRecord(id)if known[id] then return {} end end
 function api.TweakDB:GetFlat(k)return fields[k] end
 api.Game.GetCameraSystem=function()
  return {GetActiveCameraForward=function()return {x=0,y=1,z=0} end,
   GetActiveCameraRight=function()return {x=1,y=0,z=0} end,
   ProjectPoint=function()return {x=.2,y=.1,z=1} end}
 end
 local create=w.CreateEntity
 w.attached=true;w.hostile=0
 function w:CreateEntity(spec)
  if self.fail==self.calls+1 then error("unknown outcome") end
  local id=create(self,spec)
  local a=self.entities[id]
  function a:GetEntityID()return id end
  function a:IsDead()return false end
  function a:IsIncapacitated()return false end
  function a:GetAttitudeAgent()return self end
  function a:GetAttitudeTowards()return self.attitude or "neutral" end
  function a:SetAttitudeTowards(target,attitude)
   assert(target==player and attitude=="hostile")
   self.attitude=attitude;w.hostile=w.hostile+1
  end
  return id
 end
 return p,w,ui,d,fields,player
end
local function spawn(p,w,key,n)
 local before=w.calls
 assert(p:preview(key,n) and not p:start(false) and w.calls==before)
 assert(p:start(true) and not p:start(true) and p:used()==n)
 assert(not w.spec.persistSpawn and not w.spec.persistState)
 p:update(.1)
 assert(p.state=="active")
end
local function remove(p,w)
 p:stop("manual");assert(p:used()>0)
 w.entities={};p:update(.1);assert(p:used()>0)
 p:update(.1);assert(p:used()==0 and p.state=="idle")
end
for _,key in ipairs(W.registry.order) do
 local p,w,ui,d,fields=setup()
 local id=W.registry.sites[key].home
 assert(not p:preview(nil,2) and w.calls==0)
 spawn(p,w,key,2)
 assert(not p:engage(true) and w.spec.recordID==D.get(id,"post",2).id)
 assert(not p:hit("91","3") and not p:hit("7","77"))
 assert(p.w.companies[id].heat==0)
 assert(p:hit("91","77") and not p:hit("92","77") and p.w.companies[id].attacks==1)
 remove(p,w)
 assert(p:advance(true) and not W.due(p.w))
 assert(p:advance(true) and W.due(p.w)==id)
 spawn(p,w,nil,2)
 assert(not p:engage(false) and not p:hit("93","77") and p.w.companies[id].waves==0)
 local requests=0
 function d:hostile_to_player(slot)requests=requests+1;return slot.frame.owned end
 assert(p:engage(true) and not p:engage(true) and requests==2)
 remove(p,w)
 for i=1,3 do assert(p:advance(true)) end
 spawn(p,w,nil,2)
 assert(p.team=="mercs" and p:engage(true) and requests==4)
 remove(p,w)
 assert(p.w.companies[id].waves==2 and w.calls==6 and w.removed==6)
end
print("PASS corporate field trial at 15 sites, two explicit responses each")
do
 local p,w,ui,d,fields=setup()
 fields[D.get("AR","post",2).id..".affiliation"]="Factions.Unknown"
 assert(not p:preview("park",2) and p.state=="idle" and w.calls==0)
 assert(p:preview("park",1))
 ui.menu=true;assert(not p:start(true) and w.calls==0)
 ui.menu=false;spawn(p,w,"park",1)
 w.entities[91].tag="foreign"
 assert(not p:hit("91","77"))
 p:update(.1);p:update(.1)
 assert(p.state=="quarantine" and w.removed==0 and p:used()==1)
 p,w=setup()
 w.fail=2
 assert(p:preview("sunshine",2) and not p:start(true) and p:used()==2 and w.removed==1)
 w.entities={};p:update(.1);p:update(.1)
 assert(p:used()==1 and p.state=="quarantine" and not p:preview("park",1))
end
print("PASS corporate field trial bad record, loss of ownership, partial creation")
do
 local p,w,ui,d=setup()
 spawn(p,w,"park",1)
 assert(p:hit("91","77"))
 remove(p,w)
 p:update(1,0);p:update(1,86400);assert(p.w.hour==0)
 for i=1,216 do p:update(1,86400+i*100) end
 assert(p.w.hour==6 and w.calls==1)
 d.epoch=2;p:update(1,108001)
 assert(p.w.hour==0 and p.w.companies.AR.heat==0 and w.calls==1)
end
print("PASS corporate trial clock, discontinuities and reset")
do
 local _,w,ui,d,_,player=setup()
 for k,v in pairs(d.api) do _G[k]=v end
 local hooks,observe,clicks={},{},{}
 registerForEvent=function(name,fn) hooks[name]=fn end
 Observe=function(class,name,fn) observe[class.."."..name]=fn end
 ImGuiWindowFlags={AlwaysAutoResize=1}
 ImGui={Begin=function()return true end,Text=function()end,End=function()end,
  Button=function(text)
   if clicks[1] and text:find(clicks[1],1,true) then table.remove(clicks,1);return true end
   return false
  end}
 local function click(label)
  clicks={label};hooks.onDraw();assert(#clicks==0,label)
 end
 dofile("engine/corporate/init.lua")
 hooks.onInit();hooks.onOverlayOpen();hooks.onUpdate(.25);hooks.onDraw()
 assert(w.calls==0)
 click("Проверить точку одной");click("Создать NPC")
 hooks.onUpdate(.1)
 local a=w.entities[91]
 assert(a.tag:find("corp_",1,true))
 observe["NPCPuppet.OnHit"](a,{target=a,attackData={GetInstigator=function()return player end}})
 click("Прервать");w.entities={};hooks.onUpdate(.1);hooks.onUpdate(.1)
 click("Учебный шаг");click("Учебный шаг")
 click("Проверить точки охоты");click("Создать NPC");hooks.onUpdate(.1)
 assert(w.hostile==0)
 click("Разрешить паре");assert(w.hostile==2)
 observe["FastTravelSystem.OnPerformFastTravelRequest"]()
 assert(w.removed==3)
 hooks.onShutdown()
end
print("PASS corporate pilot entry, player hit observer, scoped hostility and travel")
print("TOTAL CORPORATE PILOT 4 PASS")
