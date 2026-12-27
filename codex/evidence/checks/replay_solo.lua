-- Deterministic playback against full-strength defenses. No search, no state changes except game commands from tests/assault_scene.lua.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M,A=require("core"),require("assault_scene")
local paths={
 BG01="move:left cover use:bypass hack:u03 rush:u03 use:isolate move:left hack:u01 use:link rush:u01 smoke hack:u04 use:coolant move:center cover use:cut move:right hack:u03 use:key smoke heal hack:u03 move:left cover cover hack:u04 heal fire:u04 use:antenna use:antenna rush:u02 rush:u02 cover hack:u01 use:transfer",
 ML01="rush:u01 use:bypass hack:u01 use:isolate move:right cover use:link hack:u03 use:coolant move:center smoke hack:u02 use:cut move:left heal hack:u04 cover rush:u04 smoke use:key move:right hack:u03 use:antenna move:center cover hack:u01 use:transfer",
}
for _,node in ipairs({"ML01","BG01"}) do
 local s,c,o=A.start(node,"solo",3,12,false,71)
 local n=0
 for token in paths[node]:gmatch("%S+") do
  n=n+1;local k,v=token:match("^(%w+):?(.*)$")
  local args
  if k=="use" then
   local obj=M.battle(s).objective.action
   args={object=obj,choice=(obj~=v and v or nil)}
  elseif k=="move" then args={lane=v}
  elseif v~="" then args={target=v} end
  local phase=o.phase
  A.step(s,c,k,args)
  print(node,n,phase,token,s.front and s.front.v.hp or s.last_battle.hp,o.status)
 end
 assert(o.status=="won" and s.nodes[node].state=="stabilizing" and s.nodes[node].owner=="VA" and s.last_battle.hp>0)
 M.validate(s)
 print("PASS",node,n,"hp",s.last_battle.hp,"owner",s.nodes[node].owner,s.nodes[node].state)
end
