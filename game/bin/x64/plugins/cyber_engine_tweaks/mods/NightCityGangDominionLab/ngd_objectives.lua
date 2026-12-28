-- Shared strategic and observed control. No game handles, clock or untrusted "win" event.
local O={}
local C=require("ngd_career")
local R=require("ngd_registry")
local N=require("ngd_network")
local goals={
 [1]={{name="foothold",seconds=10}}, -- recovery and existing schema 7 operations
 [2]={{name="contact",seconds=5,task="secure_access"},{name="control",seconds=10,task="restore_supply"}},
 [4]={{name="entry",seconds=6,task="open_route"},{name="perimeter",seconds=10,task="secure_relay"},
      {name="strongpoint",seconds=14,task="isolate_depot"},{name="command_post",seconds=18,task="transfer_command"}}
}
local ranks={participate=0,solo=0,squad=4,delegate=6}
local function integer(n,lo,hi)
 return type(n)=="number" and n%1==0 and n>=lo and n<=hi
end
function O.init(s)
 s.attempts={}
 s.player.affiliation=0
end
function O.options(s,a,node,opt,existing)
 local mode=opt.mode or "participate"
 if not ranks[mode] or ranks[mode]>0 and not C.authority(s,ranks[mode],a) then return nil,"mode requires authority" end
 if mode=="solo" and existing then return nil,"cannot dismiss an existing clash as solo" end
 local n=s.nodes[node]
 if not n or n.protected or opt.mode==false or opt.allow_extinction~=nil and type(opt.allow_extinction)~="boolean"
  or opt.one_attempt~=nil and type(opt.one_attempt)~="boolean" then return nil,"invalid objective" end
 if opt.one_attempt and (not N.at(s,node) and (not n.owner or s.factions[n.owner].headquarters~=node) or s.attempts[node]) then
  return nil,"challenge unavailable"
 end
 return mode
end
function O.bind(s,o,mode,challenge)
 o.mode=mode
 o.authorization={id=o.id,node=o.node,attacker=o.attacker,defender=o.defender,kind=o.kind,camp=o.camp,
  phases=o.phases,mode=mode,affiliation=s.player.affiliation,task=o.player.task,member=o.player.member,
  extinction=o.allow_extinction,challenge=challenge==true}
 if challenge then s.attempts[o.node]=o.id end
end
local function bound(s,o)
 local a,p=o.authorization,o.player
 return a and p and a.id==o.id and a.node==o.node and a.attacker==o.attacker and a.defender==o.defender
  and a.kind=="territorial" and a.kind==o.kind and a.camp==o.camp and a.phases==o.phases and a.mode==o.mode and ranks[o.mode]
  and a.extinction==o.allow_extinction and type(a.extinction)=="boolean" and a.task==p.task and a.member==p.member
  and p.faction==a.attacker and integer(a.affiliation,0,s.player.affiliation)
  and type(a.challenge)=="boolean" and (not a.challenge or s.attempts[o.node]==o.id)
end
function O.authorized(s,o)
 local n=s.nodes[o.node]
 if not n or n.protected or o.camp~=N.at(s,o.node) or (n.owner or o.camp)~=o.defender or s.node_ops[o.node]~=o.id then return false end
 if o.kind~="territorial" then return true end
 if not bound(s,o) or o.authorization.affiliation~=s.player.affiliation then return false end
 if o.defender and s.relations[R.key(o.attacker,o.defender)].status~="war" then return false end
 if o.player.member then
  return C.authority(s,math.max(1,ranks[o.mode]),o.attacker) or
   (s.player.member==o.attacker and s.factions[o.attacker].state=="reforming" and o.recovery and ranks[o.mode]==0)
 end
 local t=s.player.tasks[o.player.task]
 return ranks[o.mode]==0 and not s.player.member and t and s.player.active_task==t.id and t.operation==o.id
  and t.state=="accepted" and t.kind=="territory_contract" and t.faction==o.attacker and t.node==o.node
end
function O.goal(o)
 return goals[o.phases][o.phase]
end
local function duration(o)
 local seconds=O.goal(o).seconds
 if o.phases~=4 then return seconds end
 -- Resistance affects the amount of uncontested control, never enemy hit points.
 local resistance=o.last.defense_power or 0
 return math.ceil(seconds*(.85+math.min(.95,resistance/350)))
end
function O.describe(o)
 local g=O.goal(o)
 return {operation=o.id,node=o.node,phase=o.phase,goal=g.name,task=g.task,seconds=duration(o),
  progress=o.progress,task_done=o.task_done==true,mode=o.mode,synthetic=not o.parcel,live_allowed=o.parcel~=nil}
end
-- A single operation clock per phase, shared even by opposing projections.
-- A released lease cannot erase progress or allow a second roll in the same interval.
function O.observe(s,o,lease,e)
 local g=O.goal(o)
 if not s.lab_only or type(e)~="table" or e.synthetic~=true or e.verified~=true or e.operation~=o.id or e.node~=o.node
  or e.hour~=s.hour or e.phase~=o.phase or e.wave~=lease.wave or e.goal~=g.name
  or not integer(e.tick,(o.objective_tick or 0)+1,1e9) then return nil,"stale or mismatched objective" end
 local delta=0
 if e.kind=="zone" then
  if type(e.held)~="boolean" or type(e.contested)~="boolean" or type(e.dt)~="number" or not (e.dt>0 and e.dt<=1) then
   return nil,"invalid control sample"
  end
  if e.held and not e.contested then delta=100*e.dt/duration(o) end
 elseif e.kind=="task" then
  if not g.task or e.task~=g.task or e.completed~=true or o.task_done then return nil,"invalid task evidence" end
  o.task_done=true
  delta=30
 elseif e.kind=="withdraw" then
  if e.confirmed~=true or e.side~="attack" then return nil,"invalid withdrawal" end
  return {lost=true}
 else return nil,"unknown objective event" end
 o.objective_tick=e.tick
 o.observed_at=s.hour
 return {delta=delta}
end
function O.apply(o,delta)
 o.progress=math.max(-60,math.min(100,o.progress+delta))
 if o.progress>=100-1e-8 then return "complete" end
 if o.progress<=-60 then return "lost" end
 return "active"
end
function O.next_phase(o)
 o.phase=o.phase+1
 o.progress,o.stalled,o.best=0,0,0
 o.objective_tick,o.task_done=nil,nil
 o.disabled=nil -- A downed opponent only clears the position in the current phase.
end
function O.validate(s,o)
 assert(goals[o.phases] and integer(o.phase,1,o.phases) and type(o.progress)=="number" and o.progress> -60 and o.progress<100,"phase progress")
 if o.kind=="territorial" then
  assert(bound(s,o) and (o.mode~="solo" or o.attack_alloc==0),"mismatched authorization")
  assert(not o.camp or o.camp==o.defender and o.allow_extinction and o.phases==4,"invalid camp raid")
 end
 assert(o.objective_tick==nil or integer(o.objective_tick,1,1e9),"objective cursor")
 assert(o.observed_at==nil or integer(o.observed_at,0,s.hour) and o.observed_at%6==0,"observation time")
 assert(o.task_done==nil or o.task_done==true and o.objective_tick and O.goal(o).task,"objective task")
end
function O.validate_world(s)
 assert(type(s.attempts)=="table" and integer(s.player.affiliation,0,1e9),"challenge registry")
 for node,id in pairs(s.attempts) do
  local o=s.active[id] or s.completed[id]
  assert(o and o.node==node and o.phases==4 and o.authorization.challenge,"orphan attempt")
 end
end
function O.migrate(s)
 O.init(s)
 for _,o in pairs(s.active) do
  if o.kind=="territorial" then O.bind(s,o,"participate") end
  if o.field_control then o.observed_at=o.field_control.hour;o.field_control=nil end
 end
 for _,l in pairs(s.field.leases) do
  if l.goal_tick then
   local o=s.active[l.source]
   o.objective_tick=math.max(l.goal_tick,o.objective_tick or 0)
   l.goal_tick=nil
  end
 end
end
return O
