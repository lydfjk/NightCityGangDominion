-- Original laboratory assaults. Locations are fictional nodes on the strategic graph.
local R={id="relay9",node="ML01"}
local Fleet=require("ngd_fleet")
local sites={relay9={node="ML01",owner="ML"},aerie={node="BG01",owner="BG"}}
local stages={
 {name="freight_gate",steps={"gate"},interval=9},
 {name="split_relay",steps={"isolate","link"},interval=8},
 {name="induction_hall",steps={"coolant","generator"},interval=7},
 {name="control_ring",steps={"key","antenna","transfer"},interval=6}
}
local function point(id,action)
 local left,right="left","right"
 if id=="aerie" then left,right=right,left end
 return ({isolate=left,link=right,coolant=right,key=left,antenna=right,transfer="center"})[action]
end
function R.allowed(s,node,mode,id)
 local site=sites[id]
 return site and node==site.node and s.nodes[node].owner==site.owner and s.factions[site.owner].headquarters==node
  and mode~="delegate" and not s.nodes[node].protected
end
function R.new(id)
 return {id=id,done=0,alarm=0,visits=0,log={},phase_turn=0,relief=0,transports={}}
end
function R.describe(o)
 local r=o.raid
 local stage=stages[o.phase]
 local action=stage.steps[r.done+1]
 return {stage=stage.name,action=action,lane=point(r.id,action),index=r.done+1,total=#stage.steps,
  alarm=r.alarm,next_wave=r.next_wave,choice=action=="gate" and "bypass / force" or action=="generator" and "cut / salvage" or nil}
end
function R.interval(s,o)
 local r=o.raid
 local f=s.factions[o.defender]
 local weak=f.supply<30 or f.cash<35 or f.morale<.6
 return math.max(4,stages[o.phase].interval-r.alarm+(r.jammer and 1 or 0)+(r.cut and 3 or 0)+(weak and 3 or 0))
  +Fleet.delay(s,o)
end
function R.ready(o,b,cmd)
 local goal=R.describe(o)
 if cmd.object~=goal.action then return false,"wrong objective" end
 local lane=goal.lane
 if goal.action=="gate" then
  if cmd.choice~="bypass" and cmd.choice~="force" then return false,"choose gate approach" end
  lane=cmd.choice=="bypass" and "left" or "center"
 elseif goal.action=="generator" then
  if cmd.choice~="cut" and cmd.choice~="salvage" then return false,"choose depot outcome" end
  lane=cmd.choice=="cut" and "center" or "left"
 elseif cmd.choice then return false,"unexpected option" end
 if b.v.lane~=lane then return false,"wrong lane" end
 for _,side in ipairs({"defense","rearguard"}) do
  if b[side] then for _,u in ipairs(b[side].units) do
   if not u.left and u.hp>0 and not u.jammed and (u.lane==lane or goal.action=="transfer" and u.role=="command_guard")
    and cmd.choice~="force" then return false,"objective contested" end
  end end
 end
 return true
end
function R.use(o,b,cmd)
 local r=o.raid
 local goal=R.describe(o)
 r.log[#r.log+1]={phase=o.phase,object=goal.action,lane=b.v.lane,choice=cmd.choice,turn=b.turn}
 if cmd.choice=="force" then r.alarm=2
 elseif goal.action=="link" then r.jammer=true
 elseif cmd.choice=="cut" then
  r.cut=true
  -- Cutting the network resets the deck. A silent breach also leaves
  -- the control ring blind until the backup sensors initialize.
  b.v.hack=0
  if r.alarm==0 then b.v.blackout=3 end
 elseif cmd.choice=="salvage" then b.v.meds=b.v.meds+1;b.v.smoke=b.v.smoke+1 end
 r.done=r.done+1
 if r.done==goal.total then
  r.done=0;r.phase_turn=0;r.next_wave=nil
  return true
 end
 o.progress=100*r.done/goal.total
 return false
end
function R.validate(o)
 local r=o.raid
 local site=sites[r.id]
 assert(site and o.node==site.node and o.defender==site.owner and o.phases==4 and o.kind=="territorial"
  and o.authorization.scenario==r.id and o.mode~="delegate","invalid relay operation")
 local function nat(n)return type(n)=="number" and n>=0 and n%1==0 end
 assert(nat(r.done) and r.done<#stages[o.phase].steps and nat(r.phase_turn) and nat(r.visits)
  and nat(r.relief) and (not r.next_wave or nat(r.next_wave)),"relay counters")
 local n,alarm,jam,cut=0,0,nil,nil
 for phase=1,o.phase do
  for i=1,(phase==o.phase and r.done or #stages[phase].steps) do
   n=n+1;local e=r.log[n]
   assert(e and e.phase==phase and e.object==stages[phase].steps[i] and nat(e.turn),"objective history")
   local lane=point(r.id,e.object)
   if lane then assert(e.choice==nil and e.lane==lane,"invalid objective lane") end
   if e.object=="gate" then
    assert(e.choice=="force" or e.choice=="bypass","gate approach")
    assert(e.lane==(e.choice=="force" and "center" or "left"),"gate position")
    if e.choice=="force" then alarm=2 end
   elseif e.object=="link" then jam=true
   elseif e.object=="generator" then
    assert(e.choice=="cut" or e.choice=="salvage","depot option")
    assert(e.lane==(e.choice=="cut" and "center" or "left"),"depot position")
    if e.choice=="cut" then cut=true end
   end
  end
 end
 assert(#r.log==n and alarm==r.alarm and jam==r.jammer and cut==r.cut and
  math.abs(o.progress-100*r.done/#stages[o.phase].steps)<1e-6,"relay progress mismatch")
end
return R
