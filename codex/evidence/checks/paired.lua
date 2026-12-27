-- Paired synthetic comparison with phase and opponent skill varied independently.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local A,S=M.tactics,require("arena")
local sim=M.new()
local groups,keys={},{}
local function observe(k,b,c)
 if not groups[k] then groups[k]={0,0,0,0,0,0,0};keys[#keys+1]=k end
 local t=groups[k];t[1]=t[1]+1
 local x,y=b.outcome=="squad_win",c.outcome=="squad_win"
 for i,v in ipairs({x,y,not x and y,x and not y,b.outcome=="timeout",c.outcome=="timeout"})do if v then t[i+1]=t[i+1]+1 end end
end
for _,policy in ipairs({"open","cover","rush","hack","relocate","heal"}) do
 for _,fid in ipairs(M.registry.ids) do
  for ph=1,4 do
   for count=3,5 do
    local team=A.roster(M.roles(sim,fid,fid.."01",ph),count,ph)
    for _,skill in ipairs({1.20,1.75,2.30,2.85}) do
     for _,seed in ipairs({701,811,947}) do
      local opt={seed=seed*913+1,policy=policy,skill=skill,phase=ph,level=2,faction=fid}
      local lo=S.run(team,opt);opt.level=3; local hi=S.run(team,opt)
      for _,k in ipairs({"all","style_"..policy,"phase_"..ph,"size_"..count,"skill_"..skill,"faction_"..fid}) do observe(k,lo,hi) end
     end
    end
   end
  end
 end
end
print("slice n level2_wins level3_wins flips_up flips_down timeout2 timeout3 delta_pp")
for _,k in ipairs(keys) do local t=groups[k]
 print(k,table.concat(t," "),string.format("%+.2f",100*(t[3]-t[2])/t[1]))
end
