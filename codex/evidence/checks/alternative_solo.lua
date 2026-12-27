-- Search for a legal solo win with the unmodified initial resources.
-- Stop at the first witness per site/level. This is not a random sample.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M,A=require("core"),require("assault_scene")
local function decide(s,p)
 local b=M.battle(s)
 local v,g=b.v,b.objective
 local choice=g.action=="gate" and (p.quiet and "bypass" or "force") or g.action=="generator" and (p.cut and "cut" or "salvage") or nil
 local lane=g.lane or (g.action=="gate" and (p.quiet and "left" or "center") or (p.cut and "center" or "left"))
 if v.meds>0 and v.hp<=p.threshold and (not v.obscured or not v.blackout) then
  if not v.obscured and v.smoke>0 then return "smoke" end
  return "heal"
 end
 local u
 for _,slot in ipairs({"defense","rearguard"}) do for _,x in ipairs(b[slot] and b[slot].units or {}) do
  if x.hp>0 and not x.left and not x.jammed and (x.lane==lane or g.action=="transfer" and x.role=="command_guard") and choice~="force" then
   if not u or x.role=="command_guard" then u=x end
  end
 end end
 if u then
  if v.hack==0 and (p.hack==1 or p.hack==2 and (v.ammo==0 or v.obscured or v.lane==lane) or p.hack==3 and (v.obscured or v.pinned or v.ammo==0)) then
   return "hack",{target=u.id}
  end
  if v.ammo==0 then return "reload" end
  if p.move and v.lane~=lane then return "move",{lane=lane} end
  return "rush",{target=u.id}
 end
 if v.lane~=lane then return "move",{lane=lane} end
 if not v.obscured and p.screen<=b.phase and v.smoke>0 and (b.phase==4 or v.smoke>1) then return "smoke" end
 return "use",{object=g.action,choice=choice}
end
local function search(node,level)
 local n=0
 for _,quiet in ipairs({true,false}) do for _,cut in ipairs({true,false}) do
 for _,move in ipairs({false,true}) do for _,hack in ipairs({1,2,3,0}) do
 for _,screen in ipairs({5,4,3,2}) do for _,threshold in ipairs({49,60,40,70,30}) do
  n=n+1;local trace={}
  local s,c,o=A.start(node,"solo",level,12,false,71)
  while s.front and s.front.turn<80 do
   local k,a=decide(s,{quiet=quiet,cut=cut,move=move,hack=hack,screen=screen,threshold=threshold})
   trace[#trace+1]=k..(a and ":"..tostring(a.lane or a.target or a.choice or a.object) or "")
   A.step(s,c,k,a)
  end
  M.validate(s)
  if o.status=="won" then
   print("WITNESS",node,level,"try",n,"turns",#trace,"quiet",quiet,"cut",cut,"move_first",move,"hack",hack,"screen",screen,"heal",threshold)
   print(table.concat(trace," "));io.flush();return
  end
 end end end end end end
 print("NO_WITNESS",node,level,n);io.flush()
end
for _,level in ipairs({3,2,1}) do for _,node in ipairs({"ML01","BG01"}) do search(node,level) end end
