-- Named in-lab solo assaults. Isolate removing peripheral nodes vs also draining reserves.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local A,U=require("assault_scene"),require("ngd_front_menu")
local function run(node,level,condition,quiet,style,healAt,cap)
 local s=M.new{ai=false,tactical_level=level,npc_cap=cap,seed=71}
 local id=s.nodes[node].owner
 if condition=="weakened" then M.fixture_weaken(s,id,"TC")
 elseif condition=="isolated" then
  for k,v in pairs(s.nodes) do
   if v.owner==id and k~=node then
    M.territory.capture(s,k); v.owner="TC"; v.stable_owner="TC"; s.ownership_history[k].TC=true
   end
  end
 end
 M.validate(s)
 local t=assert(M.career.offer_entry(s,"VA"))
 assert(M.career.accept(s,t) and M.career.resolve(s,t,true))
 local c=U.context(node)
 local o=assert(M.player_escalate(s,"VA",node,{confirm=true,mode="solo",scenario=node=="BG01" and "aerie" or "relay9",allow_extinction=condition~="intact"}))
 repeat M.step(s) until o.elapsed>0
 assert(M.enter_battle(s,o.id,c))
 while s.front and s.front.turn<80 do
  local cmd,args=A.decide(s,quiet,healAt,style)
  A.step(s,c,cmd,args)
 end
 M.validate(s)
 return o.status,o.phase,s.front~=nil
end
print("node level condition n won failed_phase_1 2 3 4 unresolved")
for _,node in ipairs({"ML01","BG01"}) do
 for level=1,3 do
  for _,condition in ipairs({"intact","isolated","weakened"}) do
   local w,f,u,n=0,{0,0,0,0},0,0
   for _,quiet in ipairs({false,true}) do
    for _,style in ipairs({"mix","aim","gun"}) do
     for threshold=35,65,10 do
      for _,cap in ipairs({8,12}) do
       local state,ph,unresolved=run(node,level,condition,quiet,style,threshold,cap)
       if unresolved then u=u+1 elseif state=="won" then w=w+1 else f[ph]=f[ph]+1 end
       n=n+1
      end
     end
    end
   end
   print(node,level,condition,n,w,table.concat(f," "),u);io.flush()
  end
 end
end
