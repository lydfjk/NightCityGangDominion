package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
-- Optional matched matrix, separate from the short regression suites.
local M=require("core")
local trial=require("assault_scene")
local start,step,decide=trial.start,trial.step,trial.decide
print("site level wins runs silent mixed aimed rush participation command turns unfinished")
for _,node in ipairs({"ML01","BG01"}) do
 for level=1,3 do
 local totals,n,turns,quietwins,co,by,modewins=0,0,0,0,0,{},{}
 for _,mode in ipairs({"participate","squad"}) do
  for _,quiet in ipairs({false,true}) do
   for _,style in ipairs({"mix","aim","gun"}) do
    for healAt=35,70,5 do
     for _,cap in ipairs({8,10,12}) do
      local s,c,o=start(node,mode,level,cap,false)
      while s.front and s.front.turn<80 do
       local k,a=decide(s,quiet,healAt,style)
       if mode=="squad" and o.phase>1 and o.raid.phase_turn==0 and M.battle_option(s,"reinforce",{confirm=true,lane="left"}) then
        k="reinforce";a={confirm=true,lane="left"}
       end
       step(s,c,k,a)
      end
      n=n+1;M.validate(s)
      if not s.front then turns=turns+s.last_battle.turns else co=co+1 end
      if o.status=="won" then
       totals=totals+1
       by[style]=(by[style] or 0)+1
       modewins[mode]=(modewins[mode] or 0)+1
       if quiet then quietwins=quietwins+1 end
      end
     end
    end
   end
  end
 end
 print(node,level,totals,n,quietwins,by.mix or 0,by.aim or 0,by.gun or 0,modewins.participate or 0,modewins.squad or 0,turns,co)
 end
end
