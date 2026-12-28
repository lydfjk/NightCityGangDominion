-- Independent career ledger. Lab tasks and in-world reconnaissance share settlement.
local C={}
local D=require("ngd_assignments")
local function cap(x,a,b) return math.max(a,math.min(b,x)) end
C.ranks={"Recruit","Fighter","Veteran","Commander","Deputy","Leader"}
local threshold={ [2]={20,0},[3]={55,10},[4]={95,25},[5]={145,40} }
local specialties={ML="technology",TC="network_business",VA="community",["6S"]="defense",AN="strength_trial",VB="netrunning",MX="community_protection",SC="cell_coordination",WR="mobility",AL="family_logistics",BG="command"}
local kinds={service={points=20,rep=7,pay=25},defense={points=24,rep=9,pay=30},logistics={points=20,rep=8,pay=25},diplomacy={points=25,rep=10,pay=30},command={points=32,rep=12,pay=40}}
function C.init(s,ids)
 local p={member=nil,rank=0,rank_name="Independent",personal_cash=0,profiles={},tasks={},serial=0,active_task=nil,leader_failures=0,warning=false,suspended=false,command_log={},decisions={}}
 for _,id in ipairs(ids) do p.profiles[id]={rep=0,points=0,archived_rank=0,completed=0} end
 s.player=p
end
local function member_active(s)
 local p=s.player;return p.member and s.factions[p.member].state=="active" and not p.suspended
end
function C.authority(s,n,faction)
 local p=s.player;return member_active(s) and p.member==faction and p.rank>=n
end
local function rank(p,n) p.rank=n;p.rank_name=n==0 and "Independent" or C.ranks[n] end
local function advance(s)
 local p=s.player;if not p.member or p.rank==6 then return end
 local f=p.profiles[p.member]
 while p.rank<5 do
  local req=threshold[p.rank+1];if not req or f.points<req[1] or f.rep<req[2] then break end
  rank(p,p.rank+1)
 end
end
local function task(s,faction,kind)
 local p=s.player;p.serial=p.serial+1;local id="task"..p.serial
 p.tasks[id]={id=id,faction=faction,kind=kind,theme=specialties[faction],state="offered",offered=s.hour,affiliation=p.affiliation}
 return id
end
function C.offer_entry(s,faction)
 local p=s.player
 if not s.factions[faction] or p.member or p.profiles[faction].rep< -35 or s.factions[faction].state~="active" or p.active_task then return nil,"entry unavailable" end
 return task(s,faction,"entry")
end
function C.offer(s,kind)
 local p=s.player;local f=p.member and s.factions[p.member]
 if not f or (not member_active(s) and (kind~="logistics" or (f.state~="reforming" and f.state~="returning"))) or p.active_task or not kinds[kind] then return nil,"assignment unavailable" end
 if kind=="command" and not C.authority(s,4,p.member) then return nil,"commander required" end
 return task(s,p.member,kind)
end
function C.offer_leadership(s,mode)
 local p=s.player;local f=p.member and p.profiles[p.member]
 if not f or not C.authority(s,5,p.member) or p.rank~=5 or p.active_task or f.rep< (mode=="trust" and 58 or 25) or (mode~="trust" and mode~="challenge") then return nil,"not eligible for leadership" end
 return task(s,p.member,"leadership_"..mode)
end
function C.offer_contract(s,faction,node)
 local p=s.player
 if s.networks[faction] then return nil,"camp requires a mobile assignment" end
 if p.member or p.active_task or not s.factions[faction] or not s.nodes[node] or s.nodes[node].owner==faction or p.profiles[faction].rep< -35 or s.factions[faction].state~="active" then return nil,"contract unavailable" end
 local id=task(s,faction,"territory_contract");p.tasks[id].node=node;return id
end
function C.bind_field(s,faction,kind,mission)
 local p=s.player;local f=s.factions[faction];local k=kinds[kind]
 if not f or not k or p.active_task or p.profiles[faction].rep< -35 then return nil,"assignment unavailable" end
 if p.member and p.member~=faction then return nil,"wrong affiliation" end
 if kind=="command" and not C.authority(s,4,faction) then return nil,"commander required" end
 if f.state~="active" and not (p.member==faction and kind=="logistics" and (f.state=="reforming" or f.state=="returning")) then return nil,"faction unavailable" end
 local id=task(s,faction,"field_contract");local t=p.tasks[id]
 t.field_kind=kind;t.mission=mission;t.state="accepted";t.accepted=s.hour;p.active_task=id
 return id,k.pay
end
function C.field_pay(kind) local k=kinds[kind];return k and k.pay end
function C.field_outcome(s,id,mission,status)
 local p=s.player;local t=p.tasks[id]
 if not t or t.kind~="field_contract" or t.mission~=mission or t.state~="accepted" or p.active_task~=id then return nil,"wrong mission task" end
 if status~="success" and status~="failed" and status~="cancelled" then return nil,"bad status" end
 t.state=status;p.active_task=nil;local f=p.profiles[t.faction];local k=kinds[t.field_kind]
 if status=="success" then
  p.personal_cash=p.personal_cash+k.pay;f.rep=cap(f.rep+k.rep,-100,100);f.completed=f.completed+1
  if p.member==t.faction then f.points=f.points+k.points;if not p.suspended then advance(s)end end
 elseif status=="failed" then f.rep=cap(f.rep-5,-100,100) end
 return true
end
function C.accept(s,id)
 local p=s.player;local t=p.tasks[id]
 if not t or t.state~="offered" or p.active_task or t.affiliation~=p.affiliation then return nil,"not offered or busy" end
 if not s.lab_only and not t.chain then return nil,"field assignment required" end
 if (t.kind=="entry" or t.kind=="territory_contract") and p.member then return nil,"already affiliated" end
 if t.kind~="entry" and t.kind~="territory_contract" and p.member~=t.faction then return nil,"wrong affiliation" end
 if t.kind=="entry" and s.factions[t.faction].state~="active" then return nil,"faction unavailable" end
 if t.kind:match("^leadership_") and (not C.authority(s,5,t.faction) or p.rank~=5) then return nil,"not deputy" end
 if t.chain then
  local ok,err=D.start(s,t,C.field_pay(t.kind) or 0)
  if not ok then return nil,err end
 end
 t.state="accepted";t.accepted=s.hour;p.active_task=id;return true
end
local function finish_task(p,t,success)
 t.state=success and "success" or "failed";p.active_task=nil
end
local function resolve(s,id,success)
 local p=s.player;local t=p.tasks[id]
 if not t or t.state~="accepted" or p.active_task~=id or type(success)~="boolean" or t.kind=="territory_contract" or t.kind=="field_contract" then return nil,"invalid or already resolved outcome" end
 local f=p.profiles[t.faction]
 if t.kind=="entry" then
  if p.member or s.factions[t.faction].state~="active" then return nil,"entry invalidated" end
  finish_task(p,t,success)
 if success then p.affiliation=p.affiliation+1;p.member=t.faction;rank(p,1);p.suspended=false;p.leader_failures=0;p.warning=false;f.rep=cap(f.rep+6,-100,100)
   f.points=0;f.completed=f.completed+1
   -- A former faction remembers joining a rival; this is personal reputation, not a new war.
   for _,r in pairs(s.relations) do local other=r.a==t.faction and r.b or r.b==t.faction and r.a or nil
    if other and p.profiles[other].archived_rank>0 and (r.status=="war" or r.tension>=26) then
     p.profiles[other].rep=cap(p.profiles[other].rep-8,-100,100)
    end
   end
  else f.rep=cap(f.rep-3,-100,100) end
  return true
 end
 if p.member~=t.faction then return nil,"wrong affiliation" end
 if t.kind:match("^leadership_") then
  if not C.authority(s,5,t.faction) or p.rank~=5 then return nil,"authority changed" end
  finish_task(p,t,success)
  if success then rank(p,6);p.leader_failures=0;p.warning=false;p.decisions[#p.decisions+1]={kind=t.kind,hour=s.hour,faction=t.faction}
  else f.rep=cap(f.rep-10,-100,100) end
  return true
 end
 local k=kinds[t.kind];if not k then return nil,"not a career assignment" end
 finish_task(p,t,success)
 if success then f.points=f.points+k.points;f.rep=cap(f.rep+k.rep,-100,100);f.completed=f.completed+1;p.personal_cash=p.personal_cash+k.pay
  local faction=s.factions[t.faction]
  if t.kind=="logistics" and p.suspended and (faction.state=="reforming" or faction.state=="returning") then
   faction.cash=math.min(170,faction.cash+10);faction.supply=math.min(125,faction.supply+8)
   t.recovery_aid=true
  end
  if not p.suspended then advance(s) end
 else f.rep=cap(f.rep-5,-100,100) end
 return true
end
-- Retain the original explicit outcome fixture for old simulations. A contact
-- assignment always needs its own stage observations, including after restore.
function C.resolve(s,id,success)
 if not s.lab_only then return nil,"objective evidence required" end
 local t=s.player.tasks[id]
 if t and t.chain then return nil,"objective evidence required" end
 return resolve(s,id,success)
end
function C.assignment(s,fid,kind)
 if not s.lab_only and (fid~="TC" or kind~="entry") then return nil,"contact unavailable" end
 local f=s.factions[fid]
 if not f or f.state~="active" or s.player.member and s.player.member~=fid then return nil,"wrong contact" end
 local id,err
 if kind=="entry" then id,err=C.offer_entry(s,fid)
 elseif kind=="trust" or kind=="challenge" then id,err=C.offer_leadership(s,kind)
 else id,err=C.offer(s,kind) end
 if not id then return nil,err end
 local t=s.player.tasks[id]
 D.attach(s,t)
 if not D.valid(s,t) then s.player.tasks[id]=nil;return nil,"no eligible contact" end
 return id
end
function C.objective(s,id) return D.describe(s.player.tasks[id]) end
function C.decline(s,id)
 local t=s.player.tasks[id]
 if not t or not t.chain or t.state~="offered" then return nil,"no offer" end
 t.state="declined";t.finished=s.hour
 return true
end
function C.observe(s,e,c)
 local p=s.player;local t=p.tasks[p.active_task]
 local result,err
 if s.lab_only then result,err=D.observe(s,t,e,c)
 else result,err=D.recon(s,t,e) end
 if not result then return nil,err end
 if result=="progress" then return D.describe(t) end
 local success=result=="success"
 assert(resolve(s,t.id,success))
 D.settle(s,t,success)
 return {id=t.id,state=t.state,rank=p.rank}
end
function C.tick(s)
 local p=s.player;local t=p.tasks[p.active_task]
 if not t or not t.chain then return end
 if not D.valid(s,t) then
  t.state="cancelled";p.active_task=nil;D.settle(s,t,false)
 elseif s.hour>=t.deadline then
  assert(resolve(s,t.id,false));D.settle(s,t,false)
 end
end
function C.cancel(s,id)
 local p=s.player;local t=p.tasks[id]
 if not t or t.state~="accepted" or p.active_task~=id or t.operation or t.kind=="field_contract" then return nil,"cannot withdraw active or terminal assignment" end
 if t.chain then
  D.settle(s,t,false)
  local f=p.profiles[t.faction];f.rep=cap(f.rep-2,-100,100)
 end
 t.state="cancelled";p.active_task=nil;return true
end
function C.leave(s)
 local p=s.player;local old=p.member
 if not old then return nil,"independent" end
 if p.active_task and p.tasks[p.active_task].kind=="field_contract" then return nil,"withdraw field mission first" end
 local f=p.profiles[old];f.archived_rank=math.max(f.archived_rank,p.rank);f.rep=cap(f.rep-12,-100,100)
 if p.active_task then C.cancel(s,p.active_task) end
 p.affiliation=p.affiliation+1;p.member=nil;rank(p,0);p.suspended=false;p.leader_failures=0;p.warning=false
 return true
end
function C.authorize(s,attacker,node)
 local p=s.player
 if p.member then
  if p.member~=attacker then return nil,"wrong affiliation" end
  if not member_active(s) and s.factions[attacker].state~="reforming" then return nil,"affiliation suspended" end
  return {faction=attacker,member=true,rank=p.rank}
 end
 local t=p.active_task and p.tasks[p.active_task]
 if not t or t.kind~="territory_contract" or t.state~="accepted" or t.faction~=attacker or t.node~=node or t.operation then return nil,"player contract needed" end
 return {faction=attacker,member=false,task=t.id,rank=0}
end
function C.bind_operation(s,o,token)
 o.player={faction=token.faction,rank=token.rank,task=token.task,member=token.member}
 if token.task then s.player.tasks[token.task].operation=o.id end
end
function C.on_result(s,o)
 local p=s.player;if not o.player or o.player_accounted then return end;o.player_accounted=true
 local success=o.status=="won";local f=p.profiles[o.attacker]
 if o.player.task then
  local t=p.tasks[o.player.task]
  if t and t.state=="accepted" and t.operation==o.id then
   finish_task(p,t,success);if success then p.personal_cash=p.personal_cash+70;f.rep=cap(f.rep+10,-100,100) else f.rep=cap(f.rep-4,-100,100) end
  end
 elseif p.member==o.attacker and o.status~="cancelled" then
  if success then f.points=f.points+34;f.rep=cap(f.rep+12,-100,100);f.completed=f.completed+1;p.personal_cash=p.personal_cash+60;advance(s)
  else f.rep=cap(f.rep-8,-100,100) end
  if o.player.rank==6 and p.rank==6 and o.kind=="territorial" then
   if success then p.leader_failures=math.max(0,p.leader_failures-1) else p.leader_failures=p.leader_failures+1 end
   p.warning=p.leader_failures>=2
   if p.leader_failures>=3 then
    rank(p,5);p.warning=false;p.leader_failures=0
    p.decisions[#p.decisions+1]={kind="removed_after_serious_failures",hour=s.hour,faction=p.member}
   end
  end
 end
end
function C.dispersed(s,id)
 local p=s.player;if p.member==id then p.suspended=true end
end
function C.revived(s,id)
 local p=s.player;if p.member==id then p.suspended=false end
end
function C.command(s,op,action)
 local p=s.player;local o=s.active[op]
 local allowed={follow=true,hold=true,assist=true,retreat=true,regroup=true,request_wave=true}
 if not o or not allowed[action] or not o.player or o.mode=="solo" or not C.authority(s,4,o.attacker)
  or o.player.faction~=p.member or o.authorization.affiliation~=p.affiliation then return nil,"command not authorized" end
 for i=#p.command_log,1,-1 do local last=p.command_log[i];if last.hour~=s.hour then break end;if last.op==op and last.action==action then return nil,"duplicate command" end end
 p.command_log[#p.command_log+1]={op=op,action=action,hour=s.hour}
 o.command=action
 return true
end
function C.spend(s,amount,purpose)
 local p=s.player;local f=p.member and s.factions[p.member]
 if not f or not C.authority(s,5,p.member) or type(amount)~="number" or amount~=amount or amount<=0 or amount%1~=0 or amount>f.cash or (p.rank==5 and amount>25) or (purpose~="supply" and purpose~="defense") then return nil,"not authorized" end
 if purpose=="supply" and f.supply+amount>600 then return nil,"warehouse full" end
 f.cash=f.cash-amount
 if purpose=="supply" then f.supply=f.supply+amount else f.morale=cap(f.morale+amount/200,0,1) end
 p.decisions[#p.decisions+1]={kind="budget",purpose=purpose,amount=amount,hour=s.hour,faction=p.member}
 return true
end
function C.validate(s)
 local p=s.player
 assert(p.rank>=0 and p.rank<=6 and p.rank%1==0 and (p.member~=nil)==(p.rank>0),"membership")
 assert(p.rank_name==(p.rank==0 and "Independent" or C.ranks[p.rank]) and p.personal_cash>=0,"career")
 assert(not p.member or s.factions[p.member],"member faction")
 if p.active_task then assert(p.tasks[p.active_task] and p.tasks[p.active_task].state=="accepted","active assignment") end
 for id,t in pairs(p.tasks) do
  assert(t.id==id and s.factions[t.faction] and (t.state~="accepted" or id==p.active_task),"task identity")
  if t.chain then D.validate(s,t,C.field_pay(t.kind) or 0) end
 end
 local n=0;for id,f in pairs(p.profiles) do n=n+1;assert(s.factions[id] and f.rep>=-100 and f.rep<=100 and f.points>=0,"player profile") end;assert(n==11)
 return true
end
return C
