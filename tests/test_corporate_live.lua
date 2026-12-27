package.path="engine/corp_live/?.lua;engine/corporate/?.lua;engine/pilot/?.lua;game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local W=require("ngd_corporate")
local R=require("ngd_corp_records")
local Live=require("ngd_live")
local World=require("ngd_live_world")
local posts=require("ngd_posts")
local function setup(post)
 local _,p,w,ui,driver=require("field_scene")()
 local api=driver.api
 local fields={}
 for _,row in ipairs(R.rows) do
  fields[row.id..".affiliation"]=row.group
  fields[row.id..".rarity"]=row.rarity
  fields[row.id..".characterType"]=row.kind
 end
 function api.TweakDB:GetRecord()return {} end
 function api.TweakDB:GetFlat(k)return fields[k] end
 api.EAIAttitude.AIA_Neutral="neutral"
 api.GameTime={GetSeconds=function() return p.now end}
 api.gamemappinsMappinTargetType={World=0}
 api.Game.GetMappinSystem=function() return {
  GetMappins=function(_,layer) assert(layer==0);return p.pins or {} end
 } end
 api.Game.GetTimeSystem=function()return {GetGameTime=function()return p.now end,GetActiveTimeDilation=function()return 1 end} end
 p.now=900000;p.zone=1;p.combat=false
 function p:IsInCombat()return self.combat end
 function p:NGDCWZone() return self.zone end
 function p:NGDCWJobsClear(block,other)
  assert(block and other)
  self.block=block
  return not self.job
 end
 function p:NGDCWRoute()return not self.wall end
 function p:NGDCWAreaClear()return not self.foreign end
 function p:NGDCWEngage(a)
  assert(a.owner=="NGD_CW_Auto")
  a.relation="hostile"
  return not self.fail
 end
 function p:NGDCWContact(a)return self.contact==true and a.relation=="hostile" end
 function p:NGDCWCompany(a) return not a.owner and a.native or "" end
 function p:visit(r)
  self.position={x=r.a[1],y=r.a[2]+24,z=r.a[3]}
 end
 if post then p:visit(post) end
 api.Game.GetCameraSystem=function()
  return {GetActiveCameraForward=function()return {x=0,y=p.visible and -1 or 1,z=0} end,
   ProjectPoint=function()return {x=.2,y=.1,z=1} end}
 end
 w.attached=true
 local create=w.CreateEntity
 function w:CreateEntity(spec)
  assert(not spec.persistSpawn and not spec.persistState and not spec.spawnInView and not spec.alwaysSpawned)
  assert(spec.tags[2]=="NGD_CW_Auto")
  local id=create(self,spec)
  local a=self.entities[id]
  a.owner=spec.tags[2]
  function a:GetEntityID()return id end
  function a:IsDead() return self.killed==true end
  function a:IsQuest()return false end
  function a:IsIncapacitated()return false end
  function a:GetAttitudeAgent()return self end
  function a:GetAttitudeTowards()return self.relation or "neutral" end
  function a:SetAttitudeTowards(target,attitude)
   assert(target==p and attitude=="neutral");self.relation=attitude
  end
  if self.failAfter==self.calls then error("creation failed after registration") end
  return id
 end
 function w:GetTaggedIDs(tag)
  local ids={}
  for id,a in pairs(self.entities) do if a.tag==tag or a.owner==tag then ids[#ids+1]=id end end
  return ids
 end
 function w:IsTagged(id,tag)
  local a=self.entities[id]
  return a and (a.tag==tag or a.owner==tag) or false
 end
 function w:DeleteEntity(id)
  assert(self.entities[id].owner=="NGD_CW_Auto")
  self.entities[id]=nil;self.removed=self.removed+1
  return true
 end
 local io=World.new(api);io.d.observers=true
 local ctl=Live.new(io,function()end)
 local function step(seconds,fail)
  for _=1,seconds*2 do ctl:update(.5) end
  if not fail then assert(not ctl.error,ctl.error) end
  W.validate(ctl.w,ctl.w.hour)
 end
 local function shoot(a,source,target)
  ctl:hit(a,{target=target or a,attackData={GetInstigator=function()return source or p end}})
 end
 return ctl,p,w,step,shoot,ui
end
local checked={}
for _,post in ipairs(posts) do
 local s,p,w,t=setup(post)
 t(10)
 assert(s.group and s.group.active and w.calls==2,post.key.." "..s.reason)
 assert(s.group.post.key==post.key and s.group.id==W.registry.sites[post.key].home)
 assert(p.block==(post.block or ""))
 assert(w.entities[91].relation=="neutral" and s.w.companies[s.group.id].heat==0)
 t(12);assert(w.calls==2)
 p.job=true;t(2);assert(not s.group and w.removed==2)
 checked[post.key]=true
end
local n=0
for _ in pairs(checked) do n=n+1 end
assert(n>=10)
do
 local s,p,w,t,shoot=setup(posts[1])
 local pin={IsActive=function()return true end,IsPlayerTracked=function()return true end,
  GetWorldPosition=function()return p.position end}
 p.pins={pin}
 t(12);assert(w.calls==0)
 local a={GetEntityID=function()return 321 end,GetWorldPosition=function()return p.position end,native="AR"}
 shoot(a);assert(s.w.companies.AR.heat==0)
 p.pins={};t(5);assert(w.calls==2)
 p.pins={pin};shoot(w.entities[91]);t(2)
 assert(not s.group and w.removed==2 and s.w.companies.AR.heat==0)
end
for _,k in ipairs({"job","foreign","wall","visible","combat","zone"}) do
 local s,p,w,t=setup(posts[1])
 p[k]=k=="zone" and -1 or true;t(25)
 assert(w.calls==0 and not s.group,k)
end
do
 local s,p,w,t,shoot,ui=setup(posts[1])
 t(10)
 local first,second=w.entities[91],w.entities[92]
 shoot(first,second);shoot(first,p,second)
 local ar=s.w.companies.AR
 assert(ar.heat==0)
 p.combat=true
 shoot(first);shoot(second);shoot(first)
 assert(ar.heat==1 and ar.attacks==1)
 first.killed=true;p.contact=true;t(1)
 assert(second.relation=="hostile" and ar.losses==1)
 second.killed=true;t(2);assert(ar.losses==2 and w.removed==2)
 p.combat=false;t(40);assert(w.calls==2)
 p.position={x=0,y=0,z=0}
 ui.menu=true;p.now=p.now+12*3600;t(5);assert(w.calls==2)
 ui.menu=false;p.foreign=true;t(20);assert(w.calls==2 and ar.waves==0)
 p.contact=false;p.foreign=false;t(3);assert(w.calls==4 and s.group.kind=="agents" and ar.waves==0)
 p.combat=true;t(.5);assert(ar.waves==0)
 p.contact=true;t(.5);assert(ar.waves==1)
 shoot(w.entities[93]);assert(ar.heat==1)
 p.job=true;t(2);assert(w.removed==4 and not s.group)
 p.job=false;p.combat=false;p.now=p.now+18*3600;t(16)
 assert(w.calls==6 and s.group.kind=="mercs")
 p.combat=true;t(1);assert(ar.waves==2)
 s:reset(true);t(2);assert(w.removed==6 and ar.heat==1)
 p.now=p.now+18*3600;p.combat=false;t(22);assert(ar.heat==0 and w.calls==6)
end
do
 local s,p,w,t,shoot=setup()
 t(10)
 local a={GetEntityID=function()return 321 end,GetWorldPosition=function()return p.position end}
 shoot(a);a.native="MT";p.job=true;shoot(a)
 assert(s.w.companies.MT.heat==0)
 p.job=false;shoot(a);shoot(a);assert(s.w.companies.MT.heat==1)
 t(16);shoot(a);assert(s.w.companies.MT.heat==2)
 p.now=p.now+43200;p.zone=3;t(22);assert(w.calls==0)
 p.zone=1;t(10);assert(s.w.companies.MT.waves==0 and w.removed==2)
 s:reset(false);assert(s.w.companies.MT.heat==0)
end
do
 local s,p,w,t=setup(posts[1])
 w.failAfter=2;t(12,true)
 assert(s.error and w.removed==2 and not s.group)
end
do
 local s,p,w,t=setup(posts[1])
 w.attached=false;t(19);assert(w.removed==2 and not s.group)
end
do
 local s,p,w,t=setup(posts[1])
 t(10)
 w.entities[92].owner="another mod"
 s:pause(true);t(2);assert(w.removed==1 and w.entities[92] and s.group.closing)
 s:pause(false);t(30);assert(w.calls==2)
end
do
 local s,p,w,t=setup(posts[1])
 t(10);p.foreign=true;t(2);assert(w.removed==2 and not s.group)
 p.foreign=false;t(20);assert(w.calls==4)
 s:pause(true);t(2);assert(not s.group and w.removed==4)
 t(40);assert(w.calls==4)
end
print("PASS corporate live: "..n.." sites, two-phase dispatch, native hits, cleanup and isolation (simulated)")
