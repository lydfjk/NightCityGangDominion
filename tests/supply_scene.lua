local M=require("core")
local C,V,L=M.career,M.convoys,M.logistics
local Road=require("ngd_convoy_menu")
local U=require("ngd_front_menu")
local trial=require("assault_scene")
local function join(s,id,command)
 local function complete(t)assert(t and C.accept(s,t) and C.resolve(s,t,true)) end
 complete(C.offer_entry(s,id))
 if command then for i=1,5 do complete(C.offer(s,"service")) end end
end
local function fresh(id)
 local s=M.new{ai=false,corporate=true,tactical_level=3}
 if id then join(s,id,true) end
 return s
end
local function fight(s,id,mode)
 local c=Road.context(V.describe(s,V.find(s,id)))
 assert(M.enter_convoy(s,id,mode,c))
 while s.front do
  local b=s.front
  local k=b.v.lane~=b.road.lane and "move" or mode=="escort" and "drive" or
   M.battle_option(s,"stall") and "stall" or M.battle_option(s,"seize") and "seize" or
   M.battle_option(s,"unseal") and "unseal" or "cover"
  trial.step(s,c,k,{lane=b.road.lane})
 end
 assert(M.validate(s));return s.last_battle
end
local function siege(fid,mode,level,style,cap)
 local s=fresh();local node=fid.."01";local id=assert(L.dispatch(s,fid,node,16,true))
 local row=V.list(s)[1]
 assert(row.node~=node and row.relief and not M.registry.nodes[row.node].bastion)
 assert(fight(s,id,mode).result==(mode=="intercept" and "intercepted" or "escorted"))
 M.step(s);local r=s.logistics.receipts[id]
 s.tactical_level=level or 3;s.npc_cap=cap or 16
 join(s,"VA",true)
 local o=assert(M.player_escalate(s,"VA",node,{confirm=true,mode=style or "squad",scenario=fid=="ML" and "relay9" or "aerie"}))
 repeat M.step(s) until o.elapsed>0
 local c=U.context(node);assert(M.enter_battle(s,o.id,c))
 return s,o,c,r
end

return {fight=fight,siege=siege,join=join,fresh=fresh}
