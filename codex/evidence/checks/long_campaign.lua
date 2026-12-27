-- Stress test, no game writes. No player, intense background with optional subsystems.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M,P=require("core"), require("ngd_persistence")
local s=M.new{seed=3821,ai=true,intensity=3,mobile_ai=true,mobile_hq={"AL","SC"},supply_war=true,corporate=true}
local function size(t)local n=0;for _ in pairs(t) do n=n+1 end;return n end
local days={[0]=true,[30]=true,[90]=true,[180]=true,[365]=true,[540]=true,[730]=true,[1095]=true}
print("limit",P.MAX,"seed",3821)
print("day ops shipments mobile events captures dispersals coalitions active_factions wars bytes codec")
for day=0,1095 do
 if day>0 then M.step(s,4) end
 if days[day] then
  local active,wars=0,0
  for _,f in pairs(s.factions) do if f.state=="active" then active=active+1 end end
  for _,r in pairs(s.relations) do if r.status=="war" then wars=wars+1 end end
  local n=day+1
  local z,e=P.encode(M,s,"audit",n)
  if not z then print("ENCODE_FAILURE",day,e);break end
  local r,why=P.decode(M,z,"audit")
  if not r then print("DECODE_FAILURE",day,why);break end
  assert(r.hour==s.hour and r.serial==s.serial and r.logistics.serial==s.logistics.serial)
  print(day,size(s.completed),s.logistics.serial,s.mobile.serial,#s.events,s.metrics.capture or 0,s.metrics.dispersed or 0,s.metrics.coalition_formed or 0,active,wars,#z,"ok")
  io.flush()
 end
end
