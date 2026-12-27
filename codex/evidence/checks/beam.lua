-- Select possible legal command sequences using simulated copies; verify the final path on a fresh campaign.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M,A,R=require("core"),require("assault_scene"),require("ngd_relay")
local function clone(t) if type(t)~="table" then return t end;local r={};for k,v in pairs(t)do r[k]=clone(v) end;return r end
local function goal(s)
 local b=s.front;local o=s.active[b.source];local g=R.describe(o)
 local a=g.action
 local choice=a=="gate" and "bypass" or a=="generator" and "cut" or nil
 local lane=g.lane or (a=="gate" and "left" or "center")
 return a,lane,choice
end
local function evaluate(s)
 local b=s.front;local o=s.active[b.source];local v=b.v
 local action,lane=goal(s)
 local pending=0;local hit=0;local living=0
 local sig={v.lane,v.meds,v.smoke,v.ammo,action,v.hack,v.obscured and 1 or 0,v.pinned and 1 or 0,v.cover and 1 or 0}
 for _,slot in ipairs({"defense","rearguard"}) do for _,x in ipairs(b[slot] and b[slot].units or {}) do
  if x.hp>0 and not x.left then
   living=living+1;hit=hit+x.hp
   if not x.jammed and (x.lane==lane or action=="transfer" and x.role=="command_guard") then pending=pending+1 end
   sig[#sig+1]=x.lane..x.id..x.hp..(x.jammed and 'j' or 'a')
  end
 end end
 local score=65*#o.raid.log+v.hp+42*v.meds+21*v.smoke+3*v.ammo-2*v.hack+(v.cover and 6 or 0)+(v.obscured and 12 or 0)+(v.lane==lane and 17 or 0)-living*12-hit*.07-pending*16+(o.raid.cut and 10 or 0)+(v.blackout or 0)*4
 return score,table.concat(sig,".")
end
local function search(node,level,width)
 local s,c,o=A.start(node,"solo",level,12,false,71)
 local list={{s=s,trace={}}}
 for turn=1,46 do
  local best={}
  for _,row in ipairs(list) do
   local b=row.s.front;local v=b.v;local action,lane,choice=goal(row.s)
   local function take(k,a)
    local cmd=M.battle_option(row.s,k,a)
    if not cmd then return end
    local x=clone(row.s)
    assert(M.battle_turn(x,cmd,c))
    local trace={table.unpack(row.trace)}
    trace[#trace+1]={k,a}
    if not x.front then
     if x.completed[o.id] and x.completed[o.id].status=="won" then
      local xx,cc,oo=A.start(node,"solo",level,12,false,71)
      local path={}
      for _,c1 in ipairs(trace) do
       local k,a=c1[1],c1[2]
       A.step(xx,cc,k,a)
       path[#path+1]=k..(a and ":"..tostring(a.target or a.lane or a.choice or a.object) or "")
      end
      assert(oo.status=="won");M.validate(xx)
      print("WON",node,level,turn,table.concat(path," "));io.flush();return true
     end
     return
    end
    local score,sig=evaluate(x)
    if not best[sig] or score>best[sig].score then best[sig]={s=x,score=score,sig=sig,trace=trace} end
   end
   if take("use",{object=action,choice=choice}) then return end
   take("move",{lane=lane});take("heal");take("smoke");take("cover")
   if v.ammo<=2 then take("reload") end
   for _,slot in ipairs({"defense","rearguard"}) do for _,x in ipairs(b[slot] and b[slot].units or {}) do
    if x.hp>0 and not x.left then
     take("rush",{target=x.id});take("hack",{target=x.id})
     if x.hp<=75 or x.role=="elite_implant_tier" then take("fire",{target=x.id}) end
    end
   end end
  end
  list={};for _,r in pairs(best) do list[#list+1]=r end
  table.sort(list,function(a,b)if a.score==b.score then return a.sig<b.sig end;return a.score>b.score end)
  if #list==0 then break end
  while #list>width do list[#list]=nil end
 end
 print("NO_PATH_IN_SEARCH",node,level,width);io.flush()
end
for _,node in ipairs({"BG01","ML01"}) do search(node,3,18) end
