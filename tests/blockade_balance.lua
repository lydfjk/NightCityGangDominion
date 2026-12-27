package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
-- Same decisions, route and supplies. Only V's intervention on the road changes.
local M=require("core")
local scene=require("supply_scene")
local trial=require("assault_scene")
local total=0
for _,id in ipairs({"ML","BG"}) do
 for _,mode in ipairs({"escort","intercept"}) do
  local wins,groups,turns,air,n,cut=0,0,0,0,0,0
  for level=1,3 do
   for _,role in ipairs({"squad","participate"}) do
    for _,cap in ipairs({9,12}) do
     for _,quiet in ipairs({false,true}) do
      for _,style in ipairs({"aim","mix","gun"}) do
       local s,o,c=scene.siege(id,mode,level,role,cap)
       assert(M.battle(s).shortage==(mode=="escort" and 0 or 2))
       while s.front and s.front.turn<80 do
        local k,a=trial.decide(s,quiet,55,style)
        if role=="squad" and o.phase>1 and o.raid.phase_turn==0 and M.battle_option(s,"reinforce",{confirm=true,lane="left"}) then
         k="reinforce";a={confirm=true,lane="left"}
        end
        trial.step(s,c,k,a)
       end
       assert(not s.front and M.validate(s) and M.field.used(s)==0)
       if o.status=="won" then wins=wins+1 end
       for _,t in ipairs(o.raid.transports) do if t.original=="av" then air=air+1 end end
       groups=groups+o.waves.defense_units;turns=turns+s.last_battle.turns
       cut=cut+(s.last_battle.actions.cutoff or 0)
       n=n+1
      end
     end
    end
   end
  end
  assert(n==72 and (mode=="escort" or air==0))
  print(string.format("BLOCKADE %s %s runs=%d won=%d defenders=%d AV=%d turns=%d cutoff=%d",id,mode,n,wins,groups,air,turns,cut))
  total=total+n
 end
end
assert(total==288)
