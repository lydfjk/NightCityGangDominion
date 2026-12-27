-- Read-only scenario matrix for 0.14.0, baseline comparable to 0.6. Run from project root.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;tests/?.lua;"..package.path
local M=require("core")
local C=M.career
local ids=M.registry.ids
local function trial(att,def,node,mode)
  local s=M.new{ai=false,seed=71}
  if mode=="weakened" then M.fixture_weaken(s,def,att) end
  if mode=="concentrated" then
    -- Isolate loss of controlled land. Leave troop counts and starting reserves intact.
    for id,t in pairs(s.nodes) do
      if t.owner==def and id~=node then
        t.owner=nil; t.state="unassigned"; t.stock=0
      end
    end
    M.validate(s)
  end
  local t=assert(C.offer_contract(s,att,node))
  assert(C.accept(s,t))
  local op=assert(M.player_escalate(s,att,node,{confirm=true,allow_extinction=(M.owned(s,def)==1)}))
  for step=1,120 do
    M.step(s,1)
    if s.completed[op.id] then
      local out=s.completed[op.id]
      return out.status,out.phase,out.elapsed,s.hour
    end
  end
  local phase,elapsed,hour=op.phase,op.elapsed,s.hour
  print("UNFINISHED",mode,att,def,node,phase,elapsed,hour,"progress",op.progress)
  for i=121,500 do
    M.step(s,1)
    if s.completed[op.id] then print("EXTENDED",i,op.status,op.phase,op.elapsed,s.hour);break end
    if i%100==0 then print("EXTENDED",i,op.status,op.phase,s.hour,op.progress) end
  end
  return "timeout",phase,elapsed,hour
end
local totals={}
for _,mode in ipairs({"initial","ordinary","concentrated","weakened"}) do
  local aggregate={n=0,w=0,l=0,c=0,t=0,phase={0,0,0,0}}
  for _,def in ipairs(ids) do
    local win,loss,n,highest=0,0,0,0
    for _,att in ipairs(ids) do
      if att~=def then
        local first,last=1,1
        if mode=="ordinary" then first=2; last=M.registry.factions[def].lab.slots end
        for j=first,last do
          local status,phase=trial(att,def,def..string.format("%02d",j),mode)
          highest=math.max(highest,phase)
          if status=="won" then win=win+1; aggregate.w=aggregate.w+1
          elseif status=="lost" then loss=loss+1; aggregate.l=aggregate.l+1
          elseif status=="cancelled" then aggregate.c=aggregate.c+1
          else aggregate.t=aggregate.t+1 end
          n=n+1;aggregate.n=aggregate.n+1
          aggregate.phase[phase]=aggregate.phase[phase]+1
        end
      end
    end
    print(string.format("GROUP %s %s attempts=%d attacker_wins=%d attacker_losses=%d max_phase=%d",mode,def,n,win,loss,highest))
  end
  print(string.format("MATRIX %s n=%d wins=%d losses=%d cancelled=%d unfinished=%d terminal_phase=%s",mode,aggregate.n,aggregate.w,aggregate.l,aggregate.c,aggregate.t,table.concat(aggregate.phase,",")))
  totals[mode]=aggregate
end
