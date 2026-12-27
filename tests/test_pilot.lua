package.path="engine/pilot/?.lua;game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;"..package.path
local Pilot=require("ngd_pilot")
local scene=dofile("tests/field_scene.lua")
local function launch()
 local b,p,w,boards,d=scene()
 assert(not b:start(true) and not b:mark(false))
 assert(b:mark(true) and not b:start(true))
 p.position={x=9,y=0,z=0}
 assert(not b:start(false) and b:start(true) and not b:start(true))
 assert(b.reserved==1 and w.calls==1 and not w.spec.persistSpawn and not w.spec.persistState and not w.spec.spawnInView)
 assert(w.spec.position.x==0 and w.spec.recordID==Pilot.record)
 return b,p,w,boards,d
end
local b,p,w,ui,d=launch()
b:update(1);assert(b.state=="pending")
w.attached=true;b:update(1);assert(b.state=="active" and b.observed=="alive" and b.attitude=="neutral")
w.dead=true;b:update(1);assert(b.observed=="dead" and w.removed==1 and b.reserved==1)
b:stop("again");assert(w.removed==1 and b.reserved==1)
w.entities[91]=nil;w.leftover={};b:update(1);b:update(1);assert(b.reserved==1)
w.leftover=nil;b:update(1);assert(b.reserved==1);b:update(1);assert(b.reserved==0)
print("PASS one manually requested actor, life state and delayed disappearance")

b,p,w,ui,d=launch();w.attached=true;b:update(.1);w.entities[91].tag="foreign"
b:stop("cancel");assert(w.removed==0 and b.state=="quarantine" and b.reserved==1)
assert(not b:mark(true) and not b:start(true))
b,p,w,ui,d=scene();assert(b:mark(true));p.position={x=9,y=0,z=0};w.fault=true
assert(not b:start(true) and b.state=="quarantine" and not b:start(true) and w.calls==1)
print("PASS ambiguous creation or changed ownership quarantines the slot")

b,p,w,ui,d=scene();ui.menu=true;assert(not b:mark(true))
ui.menu=false;w.ready=false;assert(not b:mark(true))
w.ready=true;assert(b:mark(true));d.epoch=2;p.position={x=8,y=0,z=0}
assert(not b:start(true) and w.calls==0)
for _,change in ipairs({"menu","loading","timeout","hostile","clock","teleport","record"}) do
 b,p,w,ui,d=launch()
 if change=="menu" then ui.menu=true
 elseif change=="loading" then d.loading=true
 elseif change=="timeout" then b:update(5)
 elseif change=="hostile" then w.attached=true;w.attitude="hostile"
 elseif change=="teleport" then p.position={x=80,y=0,z=0}
 elseif change=="record" then w.attached=true;d.record="unknown" end
 b:update(change=="clock" and 6 or 4)
 assert(w.removed==1 and b.state=="closing" and b.reserved==1,change)
end
print("PASS scene, hostile attitude, record, time, travel and session gates")

local handlers={}
registerForEvent=function(name,fn) handlers[name]=fn end
Observe=function()end
ImGuiWindowFlags={AlwaysAutoResize=1}
ImGui={Begin=function()return true end,Text=function()end,Button=function()return false end,End=function()end}
dofile("engine/pilot/init.lua")
handlers.onInit();handlers.onOverlayOpen();handlers.onDraw();handlers.onUpdate(.1);handlers.onOverlayClose();handlers.onShutdown()
print("PASS idle entry point has no automatic NPC creation")
b,p,w,ui,d=scene()
d.api.Game.GetPlayer=function()return setmetatable({},{__index=p})end
d.api.Game.GetDynamicEntitySystem=function()return setmetatable({},{__index=w})end
function p:GetEntityID()return {hash="9234567890123456781ULL"} end
local nav=d.api.Game.GetNavigationSystem()
nav.blocked=true;assert(not b:mark(true));nav.blocked=false
assert(b:mark(true));b:update(.1);assert(b.state=="marked")
function p:GetEntityID()return {hash="9234567890123456782ULL"} end
b:update(.1);assert(b.state=="idle" and w.calls==0)
assert(b:mark(true));p.position={x=9,y=0,z=0}
nav.blocked=true;assert(not b:start(true) and b.state=="idle" and w.calls==0)
print("PASS fresh wrappers, changed 64-bit identity and second ground check")
local function preview()
 local b,p,w,ui,d=scene()
 local camera={}
 function camera:GetActiveCameraForward()return {x=0,y=1,z=0} end
 function camera:GetActiveCameraRight()return {x=1,y=0,z=0} end
 function camera:ProjectPoint(v)return {x=-.3,y=-.2,z=1}end
 d.api.Game.GetCameraSystem=function()return camera end
 assert(b:preview(true) and not b:start(true) and not b:start(false,true) and w.calls==0)
 return b,p,w,d
end
b,p,w=preview();p.position.x=1;assert(not b:start(true,true) and w.calls==0)
b,p,w=preview();assert(b:start(true,true) and w.spec.spawnInView and w.spec.position.x==-3 and w.spec.position.y==8)
w.attached=true;b:update(.1);assert(b.observed=="alive");b:stop("manual")
assert(w.removed==1)
print("PASS visible manual inspection needs distinct confirmation and stable preview")
local Team=require("ngd_team")
b,p,w,d=preview()
local team=Team.new(d,function()end)
assert(not team:mark(2,true))
assert(team:mark(1,true) and team:start(1,true) and not team:start(1,true))
w.attached=true
for i=1,6 do team:update(1) end
assert(team:used()==1 and team.state=="closing" and team.session.intel==0)
w.entities[91]=nil;team:update(.05);team:update(.05)
assert(team.session.intel==1 and team.state=="idle")
assert(team:mark(2,true) and team:start(2,true))
assert(team:used()==2 and w.entities[92].tag~=w.entities[93].tag)
for i=1,6 do team:update(1) end
assert(w.removed==3)
w.entities[92]=nil;team:update(.05);team:update(.05)
assert(team:used()==1 and team.state=="closing" and team.session.intel==1)
w.entities[93]=nil;team:update(.05);team:update(.05)
assert(team.session.intel==3 and team.state=="idle")
assert(team:mark(2,true) and team:start(2,true))
ui=w.entities[94];ui.IsDeadNoStatPool=function()return true end
team:update(.05);assert(team.state=="closing" and w.removed==5)
w.entities={};team:update(.05);team:update(.05)
assert(team.session.reports[3].outcome=="failed" and team.session.reports[3].members["94"].state=="dead" and team.session.intel==3)
print("PASS two independent IDs, cleanup barrier, confirmed death and no duplicate reward")
local R=require("ngd_recon")
local session=R.new()
local t=assert(R.begin(session,{"id"}))
local member={attached=true,record=true,owned=true,in_frame=true,distance=9,hostile=false,dead=false}
local function track(tick)return R.observe(t,{operation=1,tick=tick,dt=1,members={id=member}})end
assert(track(1) and not track(1) and t.time==1)
member.distance=20;assert(track(2) and t.time==0)
member.distance=10;member.in_frame=false;assert(track(3) and t.time==0)
member.in_frame=true
for i=4,9 do assert(track(i)) end
assert(t.outcome=="identified" and not R.finish(session,1,{other=true}))
assert(R.finish(session,1,{id=true}).gain==1 and not R.finish(session,1,{id=true}))
print("PASS moving out of range or frame resets tracking and stale reports do not pay")
print("TOTAL PILOT 8 PASS")
