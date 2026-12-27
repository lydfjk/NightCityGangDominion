local M=require("core")
local U=require("ngd_front_menu")
local function start(node,mode,level,cap,weak,seed)
 local s=M.new({ai=false,tactical_level=level or 3,npc_cap=cap or (mode=="squad" and 12 or 9),seed=seed or 71})
 local fid=s.nodes[node].owner
 if weak then M.fixture_weaken(s,fid,"TC") end
 local task=assert(M.career.offer_entry(s,"VA"))
 assert(M.career.accept(s,task) and M.career.resolve(s,task,true))
 if mode=="squad" then
  for i=1,5 do
   local duty=assert(M.career.offer(s,"service"))
   assert(M.career.accept(s,duty) and M.career.resolve(s,duty,true))
  end
 end
 local c=U.context(node)
 local o=assert(M.player_escalate(s,"VA",node,{confirm=true,mode=mode or "participate",scenario=node=="BG01" and "aerie" or "relay9",allow_extinction=weak}))
 repeat M.step(s) until o.elapsed>0
 assert(M.enter_battle(s,o.id,c))
 return s,c,o
end
local function step(s,c,k,args)
 local cmd=assert(M.battle_option(s,k,args),k)
 return assert(M.battle_turn(s,cmd,c))
end
local function decide(s,quiet,threshold,weapon)
 local b=M.battle(s)
 local goal=b.objective
 local lane=goal.lane or (goal.action=="gate" and (quiet and "left" or "center") or (quiet and "center" or "left"))
 if b.v.hp<=(threshold or 55) and b.v.meds>0 then if not b.v.obscured and b.v.smoke>0 then return "smoke" end;return "heal" end
 if b.v.lane~=lane then return "move",{lane=lane} end
 for _,slot in ipairs({"defense","rearguard"}) do for _,u in ipairs(b[slot] and b[slot].units or {}) do
  if u.hp>0 and not u.left and not u.jammed and (u.lane==lane or goal.action=="transfer" and u.role=="command_guard")
    and not (goal.action=="gate" and not quiet) then
   if b.v.hack==0 and weapon~="gun" then return "hack",{target=u.id} end
   if b.v.ammo==0 then return "reload" end
   return weapon=="aim" and "fire" or "rush",{target=u.id}
  end
 end end
 local choice=goal.action=="gate" and (quiet and "bypass" or "force") or goal.action=="generator" and (quiet and "cut" or "salvage") or nil
 return "use",{object=goal.action,choice=choice}
end
return {start=start,step=step,decide=decide}
