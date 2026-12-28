-- Night City: Gang Dominion. Original, engine-independent Lua simulation.
local R=require("ngd_registry")
local T=require("ngd_territory");local Q=require("ngd_missions");local L=require("ngd_logistics");local C=require("ngd_career");L.build(R)
local H=require("ngd_threats")
local F=require("ngd_field");local G=require("ngd_mobile");local A=require("ngd_tactics");local J=require("ngd_interactions")
local I=require("ngd_incidents")
local O=require("ngd_objectives")
local W=require("ngd_waves")
local N=require("ngd_network")
local K=require("ngd_archetypes")
local Personnel=require("ngd_personnel")
local Front=require("ngd_front")
local Relay=require("ngd_relay")
local M={VERSION=15,recon=require("ngd_recon"),archetypes=K,STEP_HOURS=6,network=N,registry=R,career=C,logistics=L,territory=T,missions=Q,threats=H,field=F,mobile=G,tactics=A,interactions=J}
M.sortie=require("ngd_sortie")
M.records=require("ngd_records")
M.fleet=require("ngd_fleet")
M.block_road=require("ngd_routes").block
M.convoys=require("ngd_freight")
M.supply=require("ngd_supply")
M.corporate=require("ngd_corporate")
M.observe_corporate_attack=require("ngd_corp_field").observe
local function clone(t) if type(t)~="table" then return t end;local c={};for k,v in pairs(t) do c[k]=clone(v) end;return c end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function sorted(t) local a={};for k in pairs(t) do a[#a+1]=k end;table.sort(a);return a end
local ids=R.ids
local function finite(n) return type(n)=="number" and n==n and n~=math.huge and n~=-math.huge end
local function tactical_level(level) return finite(level) and level%1==0 and level>=1 and level<=3 end
local function pay(f,c,s) local a,b=math.min(f.cash,c),math.min(f.supply,s);f.cash=f.cash-a;f.supply=f.supply-b;return a,b end
local function event(s,kind,fields)
 local e=fields or {};e.hour=s.hour;e.kind=kind;s.events[#s.events+1]=e
 s.metrics[kind]=(s.metrics[kind] or 0)+1
end
local function rand(s) s.rng=(s.rng*48271)%2147483647;return s.rng/2147483647 end
local function relation(s,a,b) return assert(s.relations[R.key(a,b)],"unknown relation") end
function M.relation(s,a,b) return clone(relation(s,a,b)) end
function M.owned(s,id,stable)
 local n=0;for _,v in pairs(s.nodes) do if v.owner==id and (not stable or v.state=="stable") then n=n+1 end end;return n
end
local function health(f) return .40+.60*clamp((f.cash/120+f.supply/100)/2,0,1) end
local function power_index(s,id)
 local f=s.factions[id];local l=R.factions[id].lab
 return math.max(1,f.units*l.quality*health(f)*(.55+.45*f.morale))
end
function M.protection(s,attacker,defender)
 if not defender or not s.factions[attacker] or not s.factions[defender] then return false end
 local d=s.factions[defender];local owned=M.owned(s,defender,false)
 if owned<=1 then return true,"last holding" end
 if d.state~="active" or d.crisis or d.units<math.max(4,math.floor(R.factions[defender].lab.units*.32)) or power_index(s,defender)<power_index(s,attacker)*.45 then return true,"weak faction" end
 return false
end
local function hostile(r) return r.status=="war" or (r.status=="peace" and r.tension>=26) end
function M.committed(s,id)
 local n=G.reserved(s,id);for _,o in pairs(s.active) do if o.attacker==id then n=n+o.attack_alloc end;if o.defender==id then n=n+o.defense_alloc end end;return n
end
function M.free(s,id) return math.max(0,s.factions[id].units-M.committed(s,id)-T.reserved(s,id)) end
function M.conflict(s,node) return s.node_ops[node] and s.active[s.node_ops[node]] or nil end
local function mobilization(s,id)
 local f=s.factions[id]
 return math.min(M.free(s,id),math.max(1,math.ceil(f.units*(f.state=="reforming" and .85 or .42))))
end
local function attacking(s,id) for _,o in pairs(s.active) do if o.attacker==id then return true end end;return false end
local function check(s)
 assert(s.version==M.VERSION and (s.lab_only==true and s.scenario==R.mode and not s.district
  or s.lab_only==false and s.scenario=="watson-1" and s.district and s.district.area=="NC001"
   and s.district.node=="ML02" and not s.ai and s.npc_cap==2),"unsupported campaign")
 assert(finite(s.hour) and s.hour>=0 and s.hour%6==0 and finite(s.rng) and s.rng>=1 and s.rng<2147483647 and s.rng%1==0,"clock/rng")
 assert(s.intensity>=1 and s.intensity<=3 and s.npc_cap>=1 and s.npc_cap<=64 and tactical_level(s.tactical_level),"settings")
 assert(#sorted(s.factions)==11 and #sorted(s.nodes)==50 and #sorted(s.relations)==55,"registry size")
 local activeNodes,seenAttack={},{};local claims={}
 for id,f in pairs(s.factions) do
  assert(R.factions[id] and finite(f.cash) and f.cash>=0 and finite(f.supply) and f.supply>=0 and finite(f.units) and f.units>=0 and f.units%1==0 and finite(f.morale) and f.morale>=0 and f.morale<=1,"faction "..id)
  assert(f.state=="active" or f.state=="dispersed" or f.state=="reforming" or f.state=="returning","state")
  if f.state=="active" or f.state=="returning" then assert(s.networks[id] or M.owned(s,id,false)>0,"no territory "..id) else assert(M.owned(s,id,false)==0,"exile owns") end
  if f.state=="dispersed" then assert(f.units==0 and f.cash==0 and f.supply==0,"unfunded exile") end
  assert(M.committed(s,id)<=f.units,"double allocation "..id)
 end
 for id,n in pairs(s.nodes) do
  assert(R.nodes[id] and (n.owner==nil or s.factions[n.owner]),"node "..id)
  assert(n.state=="stable" or n.state=="stabilizing" or n.state=="unassigned","node state")
  assert((n.state=="unassigned")== (n.owner==nil),"owner state")
  if n.state=="stabilizing" then assert(finite(n.stable_at) and n.holder==n.owner and (not n.stable_owner or s.factions[n.stable_owner]),"stabilization") else assert(not n.holder,"unexpected holder") end
 end
 for k,r in pairs(s.relations) do
  assert(k==R.key(r.a,r.b) and s.factions[r.a] and s.factions[r.b] and r.a~=r.b,"relation identity")
  assert(finite(r.score) and r.score>=-100 and r.score<=100 and finite(r.tension) and r.tension>=0 and r.tension<=100,"relation score/tension")
  assert(r.status=="peace" or r.status=="war" or r.status=="truce" or r.status=="pact" or r.status=="alliance","relation state")
 end
 for id,o in pairs(s.active) do
  assert(o.id==id and o.status=="active" and s.nodes[o.node] and s.factions[o.attacker] and (not o.defender or s.factions[o.defender]),"operation")
  assert((s.nodes[o.node].owner or N.at(s,o.node))==o.defender and s.node_ops[o.node]==id and not activeNodes[o.node] and not seenAttack[o.attacker],"duplicate/conflicting operation")
  assert(o.kind=="skirmish" or o.kind=="territorial" or o.kind=="recovery","operation kind")
  assert(o.kind~="territorial" or o.player,"territorial operation lacks explicit V authorization")
  assert(o.kind~="recovery" or not o.defender,"AI recovery must use unassigned foothold")
  if o.defender then local r=relation(s,o.attacker,o.defender)
   assert(o.kind=="skirmish" and (r.status=="peace" or r.status=="war") or o.kind=="territorial" and r.status=="war","treaty violation")
  end
  assert(o.attack_alloc>=0 and o.defense_alloc>=0,"allocation")
  W.validate(s,o)
  if o.raid then Relay.validate(o) else assert(not o.authorization or not o.authorization.scenario,"missing scenario") end
  if o.kind~="skirmish" then O.validate(s,o) end
  activeNodes[o.node]=true;seenAttack[o.attacker]=true
 end
 for node,id in pairs(s.node_ops) do assert(s.active[id] and s.active[id].node==node,"stale index") end
 for id,o in pairs(s.completed) do assert(not s.active[id] and o.id==id and (o.status=="won" or o.status=="lost" or o.status=="cancelled"),"completed") end
 for id,c in pairs(s.coalitions) do
  assert(id==c.id and s.factions[c.target] and #sorted(c.members)>=2,"coalition")
  for f in pairs(c.members) do
   assert(f~=c.target and s.factions[f] and hostile(relation(s,f,c.target)),"member")
   for g in pairs(c.members) do if f~=g then assert(relation(s,f,g).status~="war","coalition internal war") end end
  end
 end
 assert(finite(s.runtime_remainder) and s.runtime_remainder>=0 and s.runtime_remainder<21600,"runtime remainder")
 if s.corporate~=nil then M.corporate.validate(s.corporate,s.hour) end
 Personnel.validate(s);N.validate(s,M);O.validate_world(s);L.validate(s);M.convoys.validate(s);M.fleet.validate(s);M.supply.validate(s);C.validate(s);T.validate(s,M);Q.validate(s);H.validate(s);G.validate(s);F.validate(s);Front.validate(s);return true
end
function M.validate(s) return check(s) end
function M.snapshot(s) check(s);return clone(s) end
function M.restore(t)
 local s=clone(t)
 if s.version==3 and s.lab_only and s.scenario==R.mode then
  T.init(s);Q.init(s);s.logistics.receipts={};s.version=4
 end
 if s.version==4 and s.lab_only and s.scenario==R.mode then H.init(s);s.runtime_remainder=0;s.version=5 end
 if s.version==5 and s.lab_only and s.scenario==R.mode then F.init(s);G.init(s);if s.threats.active then local a=s.threats.active;I.init(a);if a.state=="active" then I.ack(a,s.threats.clock)end end;s.version=6 end
 if s.version==6 and s.lab_only and s.scenario==R.mode then
  -- Preserve the previous field level for this campaign. Future settings are independent.
  s.tactical_level=s.intensity;s.version=7
 end
 if s.version==7 and s.lab_only and s.scenario==R.mode then
  O.migrate(s);N.init(s)
  for _,o in pairs(s.active) do W.init(o) end
  for _,n in pairs(s.nodes) do
   if n.state=="stabilizing" then n.holder=n.owner;n.stable_owner=n.previous_owner else n.stable_owner=n.owner end
  end
  s.version=8
 end
 if s.version==8 and s.lab_only and s.scenario==R.mode then
  Personnel.init(s)
  for _,id in ipairs(sorted(s.active)) do
   local o=s.active[id]
   o.defense_reserved=math.min(o.defense_reserved or 0,o.defense_alloc)
   if o.elapsed>0 then Personnel.arrive(s,M,o) end
  end
  for _,l in pairs(s.field.leases) do
   if l.kind=="operation" and l.wave_id and s.active[l.source].kind=="territorial" then
    l.deployment=l.wave_id;l.side=l.id:match(":([^:]+)$")
   end
  end
  s.version=9
 end
 if s.version==9 and s.lab_only and s.scenario==R.mode then Front.init(s);s.version=10 end
 if s.version==10 and s.lab_only and s.scenario==R.mode then
  for _,o in pairs(s.active) do if o.raid then o.raid.transports={} end end
  s.version=11
 end
 if s.version==11 and s.lab_only and s.scenario==R.mode then M.convoys.init(s);s.version=12 end
 if s.version==12 and s.lab_only and s.scenario==R.mode then M.fleet.init(s);s.version=13 end
 if s.version==13 and s.lab_only and s.scenario==R.mode then M.supply.init(s,false);s.version=14 end
 if s.version==14 and s.lab_only and s.scenario==R.mode then
  -- Older unbound offers cannot establish a current membership.
  for _,t in pairs(s.player.tasks) do
   if t.state=="offered" and t.affiliation==nil then t.state="cancelled" end
  end
  for _,l in pairs(s.field.leases) do
   if l.kind=="operation" and l.id:match(":attack$") then l.tactical.objective="raid" end
  end
  s.version=15
 end
 for _,o in pairs(s.active) do W.restore(o) end
 check(s);return s
end
function M.new(opt)
 opt=opt or {}
 local level=opt.tactical_level
 if level==nil then level=2 end
 assert(tactical_level(level),"invalid tactical level")
 local s={version=M.VERSION,lab_only=true,scenario=R.mode,hour=0,runtime_remainder=0,serial=0,coalition_serial=0,
  intensity=math.floor(clamp(opt.intensity or 2,1,3)),npc_cap=math.floor(clamp(opt.npc_cap or 16,1,64)),tactical_level=level,
  ai=opt.ai~=false,recovery=opt.recovery~=false,rng=math.floor(clamp(opt.seed or 71,1,2147483646)),
  factions={},nodes={},relations={},active={},completed={},node_ops={},coalitions={},coalition_cooldown={},events={},metrics={},ownership_history={}}
 for _,id in ipairs(ids) do
  local p=R.factions[id];local l=p.lab
  s.factions[id]={id=id,name=p.name,cash=l.cash,supply=l.supply,units=l.units,morale=.92,state="active",
   crisis=false,headquarters=id.."01",cooldown=0,recoveries=0,peak=l.slots}
 end
 for _,node in ipairs(sorted(R.nodes)) do
  local n=R.nodes[node];s.nodes[node]={id=node,owner=n.lab_owner,stable_owner=n.lab_owner,previous_owner=nil,state=n.lab_owner and "stable" or "unassigned"}
  s.ownership_history[node]={}
  if n.lab_owner then s.ownership_history[node][n.lab_owner]=true end
 end
 for i=1,#ids-1 do for j=i+1,#ids do
  local a,b=ids[i],ids[j];local k=R.key(a,b);local e=R.relations[k]
  s.relations[k]={a=a,b=b,score=e and e.score or 0,evidence=e and e.evidence or "unverified",source=e and e.source or nil,status="peace",changed=0,cooldown=0,tension=e and math.max(0,-e.score) or 0}
 end end
 if opt.corporate==true then M.corporate.enable(s) end
 Front.init(s);Personnel.init(s);N.init(s,opt.mobile_hq);T.init(s);Q.init(s);L.init(s,R);M.convoys.init(s);M.fleet.init(s);C.init(s,ids);O.init(s);F.init(s);G.init(s,opt);Q.scan(s,M);H.init(s,opt);M.supply.init(s,opt.supply_war);check(s);return s
end
-- The surveyed parcel occupies one ordinary economic slot. Other strategic
-- slots have no geometry and are never eligible for physical operations.
function M.watson()
 local s=M.new{ai=false,npc_cap=2,corporate=true}
 s.lab_only=false;s.scenario="watson-1"
 s.district={area="NC001",node="ML02",serial=0,receipts={}}
 local r=relation(s,"ML","TC")
 r.evidence="Watson turf conflict";r.source="https://forums.cdprojektred.com/index.php?threads%2Fdistrict-feature-watson.11033693%2F="
 r.tension=26
 check(s);return s
end
local function set_relation(s,a,b,status,reason)
 local r=relation(s,a,b);local prev=r.status
 if prev==status then return false end
 r.status=status;r.changed=s.hour;r.cooldown=s.hour+48;r.reason=reason
 r.expires=status=="truce" and s.hour+168 or nil
 if status=="war" then r.score=math.max(-100,r.score-12);r.tension=math.max(50,r.tension)
 elseif status=="truce" then r.score=clamp(r.score+24,-20,100);r.tension=math.max(0,r.tension-40)
 elseif status=="pact" or status=="alliance" then r.score=clamp(r.score+8,-100,100);r.tension=0 end
 event(s,"diplomacy",{a=a,b=b,from=prev,to=status,reason=reason})
 -- A shared objective cannot survive a contradictory treaty or internal war.
 for _,cid in ipairs(sorted(s.coalitions)) do
  local c=s.coalitions[cid]
  if not hostile(r) then
   if c.target==a then c.members[b]=nil elseif c.target==b then c.members[a]=nil end
  elseif c.members[a] and c.members[b] then c.members[a]=nil end
  if #sorted(c.members)<2 then
   s.coalitions[cid]=nil;s.coalition_cooldown[c.target]=s.hour+168
   event(s,"coalition_ended",{id=cid,target=c.target,reason="treaty or internal war"})
  end
 end
 return true
end
local function finalize(s,o,status,reason)
 if not s.active[o.id] then return end
 if s.district and s.district.engaged==o.id then s.district.engaged=nil end
 if s.front and s.front.source==o.id then Front.end_scene(s,reason) end
 F.release_source(s,"operation",o.id)
 Personnel.close(s,o,status)
 W.close(o,s.hour,status)
 if o.kind=="skirmish" then o.reinforcements=nil end
 o.status=status;o.finished=s.hour;o.reason=reason;s.active[o.id]=nil;s.node_ops[o.node]=nil;s.completed[o.id]=o;T.return_defense(s,o)
 s.factions[o.attacker].cooldown=math.max(s.factions[o.attacker].cooldown,s.hour+(o.kind=="skirmish" and 48 or 72))
 event(s,"operation_"..status,{op=o.id,attacker=o.attacker,defender=o.defender,node=o.node,reason=reason,operation_kind=o.kind});C.on_result(s,o)
end
local function cease(s,a,b,reason)
 for _,id in ipairs(sorted(s.active)) do local o=s.active[id];if (o.attacker==a and o.defender==b) or (o.attacker==b and o.defender==a) then finalize(s,o,"cancelled",reason) end end
end
local function treaty(s,a,b,status,reason,player)
 if a==b or not s.factions[a] or not s.factions[b] then return nil,"invalid pair" end
 if status~="war" and status~="truce" and status~="pact" and status~="alliance" and status~="peace" then return nil,"invalid treaty" end
 local r=relation(s,a,b)
 if status=="war" and not player then return nil,"formal war requires V" end
 if not player and (C.authority(s,6,a) or C.authority(s,6,b)) then return nil,"leader V must authorize strategy" end
 if s.factions[a].state=="dispersed" or s.factions[b].state=="dispersed" then return nil,"dispersed faction" end
 if r.status==status then return true end
 if (r.status=="truce" or r.status=="pact" or r.status=="alliance") and status=="war" then return nil,"treaty first has to be terminated" end
 if (status=="pact" or status=="alliance" or status=="peace") and r.status=="war" then return nil,"negotiate truce first" end
 if r.status=="truce" and r.expires>s.hour and status=="peace" then return nil,"truce still binding" end
 if status=="truce" and r.status~="war" then return nil,"not at war" end
 set_relation(s,a,b,status,reason or "explicit lab AI decision")
 if status~="war" then cease(s,a,b,"diplomatic agreement") end
 return true
end
function M.diplomacy(s,a,b,status,reason) return treaty(s,a,b,status,reason,false) end
function M.player_diplomacy(s,other,status,reason,confirm)
 local a=s.player.member
 if not a or confirm~=true or not C.authority(s,6,a) then return nil,"leader authorization required" end
 return treaty(s,a,other,status,reason or "V strategic decision",true)
end
function M.threat(s,node,phase)
 local n,p=assert(s.nodes[node]),assert(R.nodes[node])
 local owner=n.owner or N.at(s,node)
 if not owner then return 9 end
 local f,l=s.factions[owner],R.factions[owner].lab
 local count=math.max(1,M.owned(s,owner,false));local support=math.max(0,M.owned(s,owner,true)-1)
 local organization=health(f)*(.55+.45*f.morale)*(f.crisis and .72 or 1)
 local base=12+2.45*f.units/count
 local network=(f.headquarters==node) and (1+.22*math.min(8,support)) or 1
 return base*p.fort*T.fort(n)*organization*network*l.quality*(1+.23*(clamp(phase or 1,1,4)-1))
end
function M.set_tactical_level(s,level)
 if not tactical_level(level) then return nil,"invalid tactical level" end
 s.tactical_level=level
 return true
end
function M.roles(s,id,node,phase)
 local f,l=s.factions[id],R.factions[id].lab;local h=health(f);local p=R.nodes[node]
 local roles=K.roles(id,phase,f.supply,h)
 local transport=l.road and p.road and "ground_candidate" or "foot"
 if l.air and p.air_candidate and phase>=3 and h>=.82 and f.supply>=48 then transport="av_candidate" end
 return roles,transport
end
function M.unit_plan(s,faction,node,phase)
 local roles,arrival=M.roles(s,faction,node,phase)
 local plans={}
 for _,role in ipairs(roles) do
  plans[#plans+1]=K.profile(faction,role)
 end
 return {faction=faction,node=node,phase=phase,arrival_candidate=arrival,units=plans,physical_spawn_allowed=false}
end
local function ready(s,a,node,kind,token,allow_extinction,existing)
 local f,n=s.factions[a],s.nodes[node]
 if not f or not n or n.protected or n.owner==a then return nil,"invalid target" end
 if s.district and (node~=s.district.node or kind=="recovery" or a~="TC" and a~="ML"
  or kind=="territorial" and not s.district.surveyed) then return nil,"unverified area" end
 local camp=N.at(s,node)
 if s.networks[a] and kind~="skirmish" then return nil,"mobile headquarters cannot acquire territory" end
 if camp and (camp==a or kind~="territorial" or not token or token.camp~=camp or not allow_extinction) then
  return nil,"mobile headquarters requires a confirmed raid"
 end
 if f.state~="active" and f.state~="reforming" then return nil,"not operational" end
 if kind=="skirmish" then
  if not n.owner or f.state~="active" then return nil,"no eligible skirmish" end
  local blocked,why=M.protection(s,a,n.owner);if blocked then return nil,why end
  if s.factions[n.owner].headquarters==node then return nil,"AI avoids bastions" end
  local r=relation(s,a,n.owner)
  if (r.status~="peace" and r.status~="war") or (r.status=="peace" and r.tension<18) then return nil,"no local hostility" end
  if not existing and C.authority(s,6,a) then return nil,"V controls strategic stance" end
 elseif kind=="recovery" then
  if n.owner or f.state~="reforming" then return nil,"AI restoration requires unassigned foothold" end
 elseif kind=="territorial" then
  if not token then return nil,"V authorization missing" end
  if n.owner and M.owned(s,n.owner,false)==1 and not allow_extinction then return nil,"last territory: explicit extinction confirmation required" end
  if n.owner or camp then local r=relation(s,a,n.owner or camp)
   if r.status~="war" and r.status~="peace" then return nil,"binding treaty: negotiate before escalation" end
  end
 end
 if f.state=="reforming" then
  if f.units<16 or s.hour<f.ready_at then return nil,"reform needs readiness" end
  if s.ownership_history[node][a] then
   for k,v in pairs(s.nodes) do if v.owner~=a and not s.ownership_history[k][a] and (kind~="recovery" or not v.owner) then return nil,"new foothold preferred" end end
  end
 end
 if existing then
  if existing.kind~="skirmish" or existing.attacker~=a or existing.node~=node then return nil,"not your skirmish" end
 else if M.conflict(s,node) or attacking(s,a) then return nil,"conflict or attacker busy" end end
 local route=L.route(s,a,node)
 local cost=kind=="skirmish" and 4 or 12
 local supply=kind=="skirmish" and 3 or 8+math.floor(route.cost/3)
 if (not existing and s.hour<f.cooldown) or (not existing and M.free(s,a)<1 and not (token and token.mode=="solo")) or f.cash<cost or f.supply<supply then return nil,"not ready" end
 return route,cost,supply
end
local function launch(s,a,node,kind,token,allow_extinction,existing)
 local route,cost,supply=ready(s,a,node,kind,token,allow_extinction,existing)
 if not route then return nil,cost end
 local f,n=s.factions[a],s.nodes[node]
 local camp=N.at(s,node)
 local d=n.owner or camp
 local alloc=token and token.mode=="solo" and 0 or mobilization(s,a);if kind=="skirmish" then alloc=math.min(alloc,s.district and 1 or 6) end
 if token and token.units then alloc=token.units end
 local defensive,from_garrison,watch=0,0,nil
 if d then
  local g=s.factions[d];defensive=math.min(M.free(s,d)+n.garrison,math.max(1,math.ceil(g.units/math.max(1,M.owned(s,d,false))*(g.headquarters==node and 1.8 or 1))))
  if kind=="skirmish" then defensive=math.min(defensive,s.district and 1 or 6) end
  if s.district and defensive==0 then return nil,"no local defense" end
  from_garrison,watch=T.take(s,node,defensive)
 end
 if kind=="territorial" and d and relation(s,a,d).status~="war" then set_relation(s,a,d,"war","confirmed V escalation") end
 pay(f,cost,supply)
 local o=existing
 if o then
  F.release_source(s,"operation",o.id)
  W.close(o,s.hour,"escalated");o.last={}
  o.kind=kind;o.attack_alloc=o.attack_alloc+alloc;o.defense_alloc=o.defense_alloc+defensive;o.defense_reserved=(o.defense_reserved or 0)+from_garrison
  -- mobilization above used free forces after the old allocation; capped by actual free stock.
  o.phase=1;o.progress=0;o.best=0;o.stalled=0;o.elapsed=0;o.escalated_at=s.hour
  event(s,"escalated",{op=o.id,attacker=a,node=node})
 else
  s.serial=s.serial+1;local id=string.format("op%06d",s.serial)
  o={id=id,kind=kind,node=node,attacker=a,defender=d,status="active",started=s.hour,phase=1,progress=0,best=0,stalled=0,elapsed=0,
   attack_alloc=alloc,defense_alloc=defensive,defense_reserved=from_garrison,recovery=f.state=="reforming",counterattack=n.state=="stabilizing",
   waves={attack=0,defense=0,attack_units=0,defense_units=0},last={}}
  s.active[id]=o;s.node_ops[node]=id
  event(s,"operation_started",{op=id,operation_kind=kind,attacker=a,defender=d,node=node})
 end
 o.watch=watch or o.watch
 if s.district then o.parcel=s.district.area end
 o.route=route;o.arrives=s.hour+route.hours;o.camp=camp;o.phases=(kind=="territorial" and d and (camp or s.factions[d].headquarters==node)) and 4 or kind=="territorial" and 2 or 1
 W.init(o)
 o.allow_extinction=allow_extinction==true
 if token then C.bind_operation(s,o,token);O.bind(s,o,token.mode,token.challenge);event(s,"v_authorized",{op=o.id,attacker=a,node=node,extinction=o.allow_extinction}) end
 return o
end
function M.begin(s,a,node)
 local f=s.factions[a];if not f then return nil,"bad faction" end
 return launch(s,a,node,f.state=="reforming" and "recovery" or "skirmish")
end
function M.player_escalate(s,a,node,opt)
 opt=opt or {};if type(opt)~="table" or opt.confirm~=true then return nil,"explicit V confirmation required" end
 local token,err=C.authorize(s,a,node);if not token then return nil,err end
 local o=M.conflict(s,node)
 if o and (o.kind~="skirmish" or o.attacker~=a) then return nil,"node already engaged by other operation" end
 local mode,why=O.options(s,a,node,opt,o)
 if not mode then return nil,why end
 if o and s.district and s.district.engaged==o.id then return nil,"physical clash in progress" end
 if s.front and o and s.front.source==o.id then return nil,"leave the local clash first" end
 if opt.scenario~=nil and not Relay.allowed(s,node,mode,opt.scenario) then return nil,"invalid bastion" end
 if opt.units~=nil and mode~="squad" then return nil,"select squad command first" end
 if mode=="squad" then
  local units=opt.units or math.min(8,M.free(s,a))
  if not finite(units) or units%1~=0 or units<1 or units>math.min(8,M.free(s,a)) then return nil,"invalid squad allocation" end
  token.units=units
 end
 if opt.camp~=N.at(s,node) then return nil,"camp target mismatch" end
 token.mode,token.challenge,token.camp=mode,opt.one_attempt,opt.camp
 local op,err=launch(s,a,node,"territorial",token,opt.allow_extinction,o)
 if op and opt.scenario then op.raid=Relay.new(opt.scenario);op.authorization.scenario=opt.scenario end
 return op,err
end
function M.player_command(s,id,action)
 local ok,err=C.command(s,id,action);if not ok then return nil,err end
 if action=="retreat" then finalize(s,s.active[id],"lost","V commanded retreat") end
 return true
end
local function dispersed(s,fid)
 local f=s.factions[fid]
 if M.owned(s,fid,false)>0 or f.state=="dispersed" or f.state=="reforming" then return end
 for _,id in ipairs(sorted(s.active)) do local o=s.active[id];if o.attacker==fid or o.defender==fid then finalize(s,o,"cancelled","faction dispersed") end end
 G.cancel_faction(s,fid)
 s.personnel[fid].standby={}
 if s.networks[fid] then s.networks[fid].anchor=nil end
 -- No permanent resources magically survive destruction in the laboratory.
 f.state="dispersed";f.cash=0;f.supply=0;f.units=0;f.morale=.35;f.headquarters=nil;f.crisis=true
 f.reform_at=s.hour+120;f.ready_at=nil;f.cooldown=f.reform_at
 for _,other in ipairs(ids) do if other~=fid then
  local r=relation(s,fid,other)
  if r.status~="peace" then set_relation(s,fid,other,"peace","organization dispersed") end
 end end
 C.dispersed(s,fid);event(s,"dispersed",{faction=fid})
end
local function capture(s,o)
 local n=s.nodes[o.node];local prev=n.owner;local f=s.factions[o.attacker]
 if o.kind=="skirmish" then error("skirmish cannot capture") end
 if not O.authorized(s,o) then finalize(s,o,"cancelled","operation authority changed");return end
 if o.camp then
  if not o.allow_extinction or N.at(s,o.node)~=o.camp then finalize(s,o,"cancelled","camp changed");return end
  finalize(s,o,"won","mobile command disbanded")
  dispersed(s,o.camp)
  event(s,"camp_lost",{node=o.node,faction=o.camp})
  return
 end
 if prev and (not o.player or (M.owned(s,prev,false)<=1 and not o.allow_extinction)) then
  finalize(s,o,"cancelled","extinction not authorized");return
 end
 finalize(s,o,"won","goal control")
 T.capture(s,o.node);n.previous_owner=prev;n.holder=o.attacker;n.owner=o.attacker;n.state="stabilizing";n.stable_at=s.hour+48;n.stock=0
 s.ownership_history[o.node][o.attacker]=true
 if o.parcel then
  -- The garrison and its freight are paid by the faction, never commanded by a recruit.
  T.adjust(s,o.attacker,o.node,1,M.committed(s,o.attacker))
  L.dispatch(s,o.attacker,o.node,6)
 end
 f.peak=math.max(f.peak,M.owned(s,o.attacker,false))
 if prev then
  local d=s.factions[prev];local r=relation(s,o.attacker,prev);r.score=clamp(r.score-8,-100,100)
  d.morale=math.max(.25,d.morale-.045)
  if d.headquarters==o.node then d.headquarters=nil;d.crisis=true;d.morale=math.max(.2,d.morale-.15);event(s,"bastion_lost",{faction=prev,node=o.node}) end
  dispersed(s,prev)
 end
 if o.recovery then f.state="returning";f.headquarters=o.node;f.crisis=true;event(s,"recovery_capture",{faction=o.attacker,node=o.node}) end
 event(s,"capture",{node=o.node,faction=o.attacker,previous=prev})
end
local function progress(s,o,delta)
 local result=O.apply(o,delta)
 if result=="complete" then
  if o.phase==o.phases then capture(s,o)
  else
   W.close(o,s.hour,"phase completed");O.next_phase(o);F.reconcile(s)
   event(s,"phase",{op=o.id,phase=o.phase,goal=O.goal(o).name})
  end
 elseif result=="lost" then
  local a=s.factions[o.attacker];a.morale=math.max(.25,a.morale-.035)
  finalize(s,o,"lost","defended")
 end
end
function M.objective(s,id)
 local o=s.active[id]
 if o and o.kind=="territorial" and O.authorized(s,o) then
  local desc=O.describe(o)
  if o.raid then desc.relay=Relay.describe(o) end
  return desc
 end
end
function M.operation_allowed(s,o)
 if not O.authorized(s,o) then return false end
 if o.raid then return o.authorization.scenario==o.raid.id and Relay.allowed(s,o.node,o.mode,o.raid.id) end
 if o.kind=="skirmish" then
  return s.factions[o.defender].headquarters~=o.node and not M.protection(s,o.attacker,o.defender)
 end
 return true
end
function M.observe_operation(s,id,e,c)
 local l=s.field.leases[id]
 -- A solo foothold with no opposition has no NPC to reserve. This observer can
 -- only report control to its named, unoccupied operation, never a contested one.
 local site=type(id)=="string" and id:match("^site:(op%d+)$")
 if site then
  local o=s.active[site]
  if o and o.mode=="solo" and not o.defender and not o.camp then
   l={kind="operation",source=site,phase=o.phase,status="reserved",wave=0}
  end
 end
 local o=l and l.kind=="operation" and s.active[l.source]
 if o and o.raid then return nil,"relay requires field actions" end
 if not o or o.kind~="territorial" or l.phase~=o.phase or l.status~="reserved" or s.hour<o.arrives
  or not H.gate(c) or not F.at(c,o.node) or not O.authorized(s,o) then return nil,"inactive or unsafe operation" end
 local phase=o.phase
 local signal,err=O.observe(s,o,l,e)
 if not signal then return nil,err end
 if signal.lost then finalize(s,o,"lost","confirmed withdrawal")
 else progress(s,o,signal.delta) end
 return {phase=phase,goal=e.goal,progress=o.progress,advanced=o.phase~=phase,status=o.status,synthetic=true,live_allowed=false}
end
function M.cancel_operation(s,id,confirm)
 local o=s.active[id]
 if confirm~=true or not o or o.kind~="territorial" or not O.authorized(s,o) then return nil,"invalid cancellation" end
 finalize(s,o,"cancelled","V revoked operation")
 return true
end

local function observe_loss(s,id,e,c)
 local l=s.field.leases[id]
 local o=l and (l.kind=="operation" or l.kind=="detachment") and s.active[l.source]
 if not o or o.kind~="territorial" or not o.people or l.phase~=o.phase or l.status~="reserved" or l.transit
  or not H.gate(c) or not F.at(c,o.node) or not O.authorized(s,o) then return nil,"inactive or unsafe operation" end
 local entry,err=Personnel.observe(s,o,l,e)
 if not entry then return nil,err end
 event(s,entry.wave and "wave_casualty" or "personnel_casualty",{op=o.id,faction=l.faction,unit=entry.id})
 return clone(entry)
end
function M.observe_casualty(s,id,e,c)
 local l=s.field.leases[id]
 if s.front and l and l.source==s.front.source then return nil,"battle owns these units" end
 return observe_loss(s,id,e,c)
end
local function finish_clash(s,o,won,report)
 local r=relation(s,o.attacker,o.defender);r.tension=clamp(r.tension+4,0,100);r.score=clamp(r.score-1,-100,100)
 local a,d=s.factions[o.attacker],s.factions[o.defender]
 a.morale=clamp(a.morale+(won and .008 or -.006),.4,1)
 d.morale=clamp(d.morale+(won and -.006 or .005),.4,1)
 if report then
  o.local_result=clone(report)
  event(s,"local_clash",{op=o.id,winner=won and o.attacker or o.defender,helped=report.helped})
 end
 s.metrics.skirmish_resolved=(s.metrics.skirmish_resolved or 0)+1
 finalize(s,o,won and "won" or "lost","local clash ended without territorial change")
end
-- Physical combat uses attached personnel. The observer cannot submit an
-- outcome, a synthetic frame, a formal war or a territory transfer.
function M.district_report(s,report)
 local d=s.district
 local o=d and s.active[d.engaged]
 if type(report)~="table" or not o or not o.people or not M.operation_allowed(s,o) or o.parcel~=d.area
  or d.serial<1 or not finite(report.tick) or report.tick%1~=0 or report.tick<1 or report.tick>1e9
  or type(report.dead)~="boolean" or type(report.incapacitated)~="boolean"
  or report.id~=o.id or report.phase~=o.phase or report.serial~=d.serial or report.synthetic~=nil then return end
 local side=report.side
 if side~="attack" and side~="defense" then return end
 local u=Personnel.find(o,side,report.unit)
 if not u or not Personnel.deployable(u) or report.contact~=true then return end
 if report.dead==true then
  local e=Personnel.physical_loss(s,o,side,u,report.tick)
  if not e then return end
  event(s,"personnel_casualty",{op=o.id,unit=e.id,faction=e.faction})
 elseif report.incapacitated==true then u.down=true
 else return end
 o.disabled=o.disabled or {};o.disabled[side]=true
 return true
end
function M.district_control(s,id,phase,dt)
 local d=s.district
 local o=d and s.active[d.engaged]
 if not o or o.id~=id or phase~=o.phase or not o.disabled or not M.operation_allowed(s,o)
  or not finite(dt) or dt<=0 or dt>1 then return end
 if o.kind=="skirmish" then
  if o.disabled.attack and o.disabled.defense then finalize(s,o,"cancelled","both teams down")
  else finish_clash(s,o,o.disabled.defense==true,{area=d.area}) end
 elseif o.kind=="territorial" and o.disabled.attack then
  -- Incapacitation is not a death, but that fighter cannot be sent back
  -- into the same assault. A simultaneous loss cannot advance control.
  o.disabled=nil
  for _,u in ipairs(o.people.attack) do
   if Personnel.deployable(u) then return o.status end
  end
  finalize(s,o,"lost","assault force incapacitated")
 elseif o.kind=="territorial" and o.disabled.defense then
  o.observed_at=s.hour
  progress(s,o,100*dt/O.describe(o).seconds)
 else return end
 return o.status
end
local field_ops={
 casualty=observe_loss,
 clash=function(s,o,winner,report)finish_clash(s,o,winner=="attack",report) end,
 fail=function(s,o,reason)finalize(s,o,"lost",reason) end,
 advance=function(s,o)progress(s,o,100) end,
 wave=function(s,o,side,trip)return W.emit(s,M,o,side or "defense",health,true,trip) end
}
function M.street(s,c,dt)return Front.street(s,M,c,dt) end
function M.enter_depot(s,id,mode,c,confirm)return Front.depot(s,M,id,mode,c,confirm) end
function M.enter_convoy(s,id,mode,c)return Front.convoy(s,M,id,mode,c) end
function M.reroute_convoy(s,id,confirm)
 local sh=M.convoys.find(s,id)
 if s.front or not sh or confirm~=true or not M.convoys.can_route(s,sh) then return nil,"route authority required" end
 return M.convoys.reroute(s,sh)
end
function M.supply_bastion(s,amount,confirm)
 local id=s.player.member
 if s.front or confirm~=true or not C.authority(s,4,id) then return nil,"commander required" end
 return L.dispatch(s,id,s.factions[id].headquarters,amount,true)
end
function M.assign_escort(s,id,units,confirm)return M.convoys.assign(s,M,id,units,confirm) end
function M.enter_battle(s,id,c)return Front.enter(s,M,id,c) end
function M.battle(s)return Front.view(s) end
function M.battle_option(s,k,args)return Front.option(s,k,args) end
function M.battle_turn(s,cmd,c)return Front.turn(s,M,cmd,c,field_ops) end
function M.leave_scene(s,reason)return Front.end_scene(s,reason or "interrupted") end
function M.check_scene(s,c)return Front.check_scene(s,M,c) end
local function resolve(s,o)
 if not M.operation_allowed(s,o) then finalize(s,o,"cancelled",o.kind=="skirmish" and "protection triggered" or "authority changed");return end
 if s.hour<o.arrives then return end
 Personnel.arrive(s,M,o)
 o.elapsed=o.elapsed+1
 if o.parcel and s.district and s.district.engaged==o.id then return end
 local a=s.factions[o.attacker];local d=o.defender and s.factions[o.defender]
 local la=R.factions[o.attacker].lab
 local wa,wd=0,0
 if not o.raid then wa=W.emit(s,M,o,"attack",health) end
 wd=W.emit(s,M,o,"defense",health)
 if o.command=="request_wave" then
  wa=wa+W.emit(s,M,o,"attack",health,true)
  o.command=nil
 end
 o.active_suggestion=math.min(s.npc_cap,(o.last.attack and o.last.attack.units or 0)+(o.last.defense and o.last.defense.units or 0))
 local power=((10+2.0*o.attack_alloc)*health(a)*(.55+.45*a.morale)*la.quality+wa*1.9)*(.65+.35*o.route.efficiency)
 local p=R.nodes[o.node]
 local def=9
 if d then
  local ld=R.factions[o.defender].lab
  local network=(d.headquarters==o.node) and (1+.22*math.min(8,math.max(0,M.owned(s,o.defender,true)-1))) or 1
  def=(12+2.45*o.defense_alloc)*p.fort*T.fort(s.nodes[o.node])*health(d)*(.55+.45*d.morale)*(d.crisis and .72 or 1)*network*ld.quality*(1+.23*(o.phase-1))*(.82+.18*clamp(s.nodes[o.node].stock/12,0,1))+wd*1.9
 end
 if o.mode=="solo" then power=power*.65
 elseif o.attack_alloc==0 and wa==0 then power=0 end
 if o.command=="assist" then power=power*1.10 elseif o.command=="hold" then power=power*.92 elseif o.command=="regroup" then power=power*.95 end
 o.last.attack_power=power;o.last.defense_power=def
 local delta=clamp(23*(power/math.max(1,def)-.72),-23,34)
 if o.kind=="skirmish" then
  pay(a,1,1);if d then pay(d,1,1);s.nodes[o.node].stock=math.max(0,s.nodes[o.node].stock-1) end
  o.progress=o.progress+delta
  if o.elapsed>=3 then finish_clash(s,o,o.progress>0) end
  return
 end
 if o.raid then
  -- This named assault requires field evidence at all four sites.
  if o.elapsed>=12 then finalize(s,o,"lost","relay response window expired") end
  return
 end
 local field_controlled=o.observed_at==s.hour-M.STEP_HOURS
 if d then s.nodes[o.node].stock=math.max(0,s.nodes[o.node].stock-2) end
 if not field_controlled and o.elapsed%4==0 then
  local function attrition(side)
   local entry=Personnel.attrition(s,o,side,s.hour-M.STEP_HOURS)
   if entry then event(s,"personnel_casualty",{op=o.id,faction=entry.faction,unit=entry.id}) end
  end
  if delta<9 then attrition("attack") end
  if delta>0 then attrition("defense") end
 end
 local phase=o.phase
 if not field_controlled then progress(s,o,delta) end
 if o.status~="active" or phase~=o.phase then return end
 if o.progress>o.best+.5 then o.best=o.progress;o.stalled=0 else o.stalled=o.stalled+1 end
 if o.stalled>=12 then
  a.morale=math.max(.25,a.morale-.035);finalize(s,o,"lost","defended or stalled")
 end
end
local function restore_headquarters(s,id,node)
 local f=s.factions[id];f.headquarters=node;f.crisis=false;event(s,"headquarters_restored",{faction=id,node=node})
end
local function stabilize(s,node,n)
 n.state="stable";n.stable_at=nil;n.stable_owner=n.owner;n.holder=nil
 local f=s.factions[n.owner]
 if f.state=="returning" then
  f.state="active";f.recoveries=f.recoveries+1;restore_headquarters(s,n.owner,node);C.revived(s,n.owner);event(s,"revived",{faction=n.owner,node=node})
 elseif f.crisis and (not f.headquarters or f.headquarters==node) then restore_headquarters(s,n.owner,node) end
 event(s,"stabilized",{node=node,faction=n.owner})
end
local function economy(s)
 for _,node in ipairs(sorted(s.nodes)) do local n=s.nodes[node]
  if n.state=="stable" and not L.offline(s,node) then
   local f=s.factions[n.owner];local p=R.nodes[node]
   local earned=math.min(p.income+n.levels.economy,math.max(0,800-f.cash));local stocked=math.min(1,math.max(0,600-f.supply))
   f.cash=f.cash+earned;f.supply=f.supply+stocked;n.stock=math.min(T.capacity(n),n.stock+1+n.levels.depot)
   n.income_total=(n.income_total or 0)+earned
  elseif n.state=="stabilizing" then
   if M.conflict(s,node) then n.stable_at=n.stable_at+6
   elseif T.secure(s,M,node) then stabilize(s,node,n) end
  end
 end
end
local function daily(s)
 for _,node in ipairs(sorted(s.nodes)) do local n=s.nodes[node];if n.state=="stable" then n.stock=math.max(0,n.stock-(R.nodes[node].bastion and 6 or 5)-n.levels.fort);local f=s.factions[n.owner];f.cash=math.max(0,f.cash-n.levels.economy-n.levels.depot) end end
 for _,id in ipairs(ids) do local f=s.factions[id];local l=R.factions[id].lab
  if f.state=="dispersed" and s.recovery and s.hour>=f.reform_at then
   f.state="reforming";f.ready_at=s.hour+72;f.morale=.52;event(s,"reforming",{faction=id})
  end
  N.daily(s,M,id)
  if f.state=="reforming" and s.recovery then
   -- Explicit new abstract cells/contract income, not old territory and not free instant army.
   f.cash=math.min(170,f.cash+17);f.supply=math.min(125,f.supply+14)
   if f.cash>=16 and f.supply>=10 and f.units<math.max(22,math.min(40,math.ceil(l.units*.55))) then pay(f,12,7);f.units=f.units+2;event(s,"recovery_recruit",{faction=id,units=2}) end
  elseif f.state=="active" or f.state=="returning" then
   pay(f,math.ceil(f.units*.19),math.ceil(f.units*.12)+M.owned(s,id,false))
   local count=M.owned(s,id,false)
   local capacity=s.networks[id] and l.units or math.ceil(l.units*.35+count*12)
   if f.cash>=35 and f.supply>=20 and f.units+2<=capacity then pay(f,16,10);f.units=f.units+2;event(s,"recruit",{faction=id,units=2}) end
   f.morale=clamp(f.morale+(f.cash>20 and .008 or -.012),.4,1)
   if f.crisis and not f.headquarters then
    -- New HQ paid and restricted to stable owned node; never instant on losing original.
    if f.cash>=45 and f.supply>=25 then
     for _,node in ipairs(sorted(s.nodes)) do local n=s.nodes[node];if n.owner==id and n.state=="stable" and not M.conflict(s,node) then
      pay(f,35,20);restore_headquarters(s,id,node);break end end
    end
   end
  end
 end
end
local function clan_active(s,id) return s.factions[id].state=="active" end
local function coalitions(s)
 -- Preserve separate institutions: coalition is joint objective only, not merged resources.
 for _,cid in ipairs(sorted(s.coalitions)) do local c=s.coalitions[cid]
  local count=0
  for member in pairs(c.members) do
   if not clan_active(s,member) or not hostile(relation(s,member,c.target)) then c.members[member]=nil else count=count+1 end
  end
  if count<2 or M.owned(s,c.target,false)<9 or s.hour>=c.expires then s.coalitions[cid]=nil;s.coalition_cooldown[c.target]=s.hour+168;event(s,"coalition_ended",{id=cid,target=c.target}) end
 end
 for _,target in ipairs(ids) do
  local exists=false;for _,c in pairs(s.coalitions) do if c.target==target then exists=true end end
  if not exists and (s.coalition_cooldown[target] or 0)<=s.hour and clan_active(s,target) and M.owned(s,target,false)>=11 then
   local members={}
   for _,m in ipairs(ids) do if m~=target and clan_active(s,m) and not C.authority(s,6,m) then
    local r=relation(s,m,target)
    if hostile(r) then
     local compatible=true
     for ally in pairs(members) do local am=relation(s,m,ally);if am.status=="war" then compatible=false end end
     if compatible then members[m]=true end
    end
   end end
   if #sorted(members)>=2 then
    s.coalition_serial=s.coalition_serial+1;local cid="coal"..s.coalition_serial
    s.coalitions[cid]={id=cid,target=target,members=members,formed=s.hour,expires=s.hour+336}
    event(s,"coalition_formed",{id=cid,target=target,members=sorted(members)})
   end
  end
 end
end
function M.trade(s,seller,buyer,supply,cash)
 if seller==buyer or not s.factions[seller] or not s.factions[buyer] or not finite(supply) or not finite(cash) or supply<=0 or cash<=0 then return nil,"invalid trade" end
 local r=relation(s,seller,buyer);local a,b=s.factions[seller],s.factions[buyer]
 if (r.status~="pact" and r.status~="alliance") or not clan_active(s,seller) or not clan_active(s,buyer) then return nil,"treaty or active status required" end
 if a.supply<supply or b.cash<cash or a.cash+cash>800 or b.supply+supply>600 then return nil,"insufficient stock or storage" end
 a.supply=a.supply-supply;b.supply=b.supply+supply;b.cash=b.cash-cash;a.cash=a.cash+cash
 event(s,"trade",{seller=seller,buyer=buyer,supply=supply,cash=cash});return true
end
local function diplomatic_ai(s)
 for _,k in ipairs(sorted(s.relations)) do local r=s.relations[k];local a,b=s.factions[r.a],s.factions[r.b]
  if r.status=="truce" and s.hour>=r.expires then set_relation(s,r.a,r.b,"peace","truce expired") end
  if clan_active(s,r.a) and clan_active(s,r.b) and s.hour>=r.cooldown and not C.authority(s,6,r.a) and not C.authority(s,6,r.b) then
   if r.status=="war" and s.hour-r.changed>=168 then
    local injured=math.min(a.morale,b.morale)<.55 or math.min(a.cash,b.cash)<14
    if injured or s.hour-r.changed>=504 or rand(s)<.06 then M.diplomacy(s,r.a,r.b,"truce",injured and "exhaustion" or "negotiated ceasefire") end
   elseif r.status=="peace" then
    local l1,l2=R.factions[r.a].lab,R.factions[r.b].lab
    local common=false
    for _,e in ipairs(ids) do if e~=r.a and e~=r.b and hostile(relation(s,r.a,e)) and hostile(relation(s,r.b,e)) then common=true;break end end
    -- Local simulated interest and shared pressure change tension without declaring war.
    local probable=(l1.aggression+l2.aggression)/2
    if r.evidence=="historical rivalry" then r.tension=clamp(r.tension+1,0,100)
    elseif rand(s)<.05+.14*probable then r.tension=clamp(r.tension+4,0,100) else r.tension=clamp(r.tension-1,0,100) end
    if common then r.score=clamp(r.score+3,-100,100) else
     if r.score<0 then r.score=math.min(0,r.score+1) elseif r.score>0 then r.score=math.max(0,r.score-1) end
    end
    if common and r.score>=16 and r.tension<40 and rand(s)<.18 then M.diplomacy(s,r.a,r.b,"pact","shared threat") end
   elseif r.status=="pact" and r.score>=23 and rand(s)<.14 then M.diplomacy(s,r.a,r.b,"alliance","cooperation and trust")
   elseif r.status=="pact" or r.status=="alliance" then
    r.score=math.min(100,r.score+1);r.tension=0
    if s.hour-r.changed>=336 and rand(s)<.04 then M.diplomacy(s,r.a,r.b,"peace","agreement concluded") end
   end
  end
 end
 coalitions(s)
 for _,k in ipairs(sorted(s.relations)) do
  local r=s.relations[k]
  if (r.status=="pact" or r.status=="alliance") and clan_active(s,r.a) and clan_active(s,r.b) then
   local a,b=s.factions[r.a],s.factions[r.b];local donor,receiver
   if a.supply>=95 and b.supply<45 and b.cash>=6 then donor,receiver=a,b
   elseif b.supply>=95 and a.supply<45 and a.cash>=6 then donor,receiver=b,a end
   if donor then M.trade(s,donor.id,receiver.id,8,6) end
  end
 end
end
local function coalition_bonus(s,a,b)
 for _,c in pairs(s.coalitions) do if c.target==b and c.members[a] then return 1.5 end end;return 1
end
local function decide(s)
 for _,a in ipairs(ids) do
  local f,l=s.factions[a],R.factions[a].lab;local reform=f.state=="reforming"
  if (f.state=="active" or reform) and not attacking(s,a) and s.hour>=f.cooldown and M.free(s,a)>0 then
   local best,bestScore
   if reform then
    if not s.networks[a] and s.hour>=f.ready_at and f.units>=16 and f.cash>=38 and f.supply>=30 then
     for _,node in ipairs(sorted(s.nodes)) do
      local n=s.nodes[node]
      if not n.owner and not n.protected and not N.at(s,node) and not M.conflict(s,node) then
       local v=R.nodes[node].income+(not s.ownership_history[node][a] and 100 or 0)
       if not bestScore or v>bestScore then best,bestScore=node,v end
      end
     end
     if best then M.begin(s,a,best) end
    end
   elseif not C.authority(s,6,a) and f.cash>=18 and f.supply>=10 then
    for _,node in ipairs(sorted(s.nodes)) do local n=s.nodes[node]
     if n.owner and n.owner~=a and not M.conflict(s,node) and s.factions[n.owner].headquarters~=node and not M.protection(s,a,n.owner) then
      local r=relation(s,a,n.owner)
      if (r.status=="peace" and r.tension>=18) or r.status=="war" then
       local route=L.route(s,a,node)
       local ratio=power_index(s,a)/power_index(s,n.owner)
       -- Prefer nearby, roughly comparable clashes, low adversary stock, coalition target.
       local v=(r.tension+12)*route.efficiency/(1+route.distance)*clamp(math.min(ratio,1/ratio)*1.5,.3,1.5)*coalition_bonus(s,a,n.owner)
       if n.previous_owner==a then v=v*1.15 end
       if not bestScore or v>bestScore then best,bestScore=node,v end
      end
     end
    end
    if best and bestScore>2 and rand(s)<(.10+.30*l.aggression) then M.begin(s,a,best) end
   end
  end
 end
end
function M.player_build(s,node,kind,confirm)
 local fid=s.player.member
 if confirm~=true or not fid or not C.authority(s,5,fid) then return nil,"deputy or leader confirmation required" end
 return T.start(s,fid,node,kind,s.player.rank)
end
function M.player_garrison(s,node,count,confirm)
 local fid=s.player.member
 if confirm~=true or not fid or not C.authority(s,4,fid) then return nil,"commander confirmation required" end
 return T.adjust(s,fid,node,count,M.committed(s,fid))
end
function M.player_mobile(s,node,task,units,confirm)
 local fid=s.player.member
 if confirm~=true or not fid or not C.authority(s,4,fid) then return nil,"commander confirmation required"end
 return G.dispatch(s,M,fid,node,task,units)
end
M.player_recall=G.recall
function M.set_mobile_ai(s,enabled)
 if type(enabled)~="boolean" then return nil,"invalid flag"end;s.mobile.enabled=enabled;return true
end
function M.accept_mission(s,id)return Q.accept(s,id,M)end
M.observe_assignment=C.observe
function M.observe_mission(s,id,kind)return Q.observe(s,id,kind,M)end
function M.withdraw_mission(s,id)return Q.withdraw(s,id,M)end
function M.step(s,n)
 n=n or 1;assert(finite(n) and n>=0 and n<=120 and n%1==0,"step range")
 for _=1,n do
  if s.front then Front.end_scene(s,"returned to strategy") end
  s.hour=s.hour+6;M.fleet.tick(s);L.tick(s,M);economy(s);T.tick(s)
  if s.corporate then M.corporate.step(s.corporate,s.ai,M.convoys.income(s));M.convoys.settle(s,M) end
  for _,id in ipairs(sorted(s.active)) do if s.active[id] then resolve(s,s.active[id]) end end
  G.tick(s);M.supply.tick(s,M);if s.hour%24==6 then G.auto(s,M)end
  if s.hour%24==0 then daily(s);if s.ai then diplomatic_ai(s);L.auto(s,ids);M.convoys.auto(s,M);T.auto(s,ids,M) end end
  if s.ai and s.hour%(6*2^(3-s.intensity))==0 then decide(s) end
  for _,id in ipairs(sorted(s.active)) do local o=s.active[id];if not M.operation_allowed(s,o) then finalize(s,o,"cancelled","protection triggered") end end
  F.reconcile(s);C.tick(s);Q.tick(s,M);Q.scan(s,M);if #s.events>12000 then local recent={};for i=#s.events-9999,#s.events do recent[#recent+1]=s.events[i]end;s.events=recent end;check(s)
 end
 return s
end
-- Test-only fixture: never used to change the canonical production start.
function M.fixture_disperse(s,id,recipient)
 assert(s.hour==0 and s.serial==0 and id~=recipient)
 for node,n in pairs(s.nodes) do if n.owner==id then T.capture(s,node);n.owner=recipient;n.stable_owner=recipient;s.ownership_history[node][recipient]=true end end
 dispersed(s,id);check(s);return s
end
function M.fixture_weaken(s,id,recipient)
 assert(s.hour==0 and s.serial==0 and id~=recipient)
 local f=s.factions[id]
 for node,n in pairs(s.nodes) do if n.owner==id and node~=f.headquarters then T.capture(s,node);n.owner=recipient;n.stable_owner=recipient;s.ownership_history[node][recipient]=true end end
 s.personnel[id].standby={}
 f.cash=32;f.supply=18;f.units=6;f.morale=.55;check(s);return s
end
function M.summary(s)
 local r={hour=s.hour,operations=s.serial,metrics=clone(s.metrics),factions={},statuses={},coalitions=#sorted(s.coalitions),career={member=s.player.member,rank=s.player.rank,personal_cash=s.player.personal_cash}}
 for _,id in ipairs(ids) do local f=s.factions[id];r.factions[id]={name=f.name,territories=M.owned(s,id,false),state=f.state,units=f.units,cash=f.cash,recoveries=f.recoveries} end
 for _,v in pairs(s.relations) do r.statuses[v.status]=(r.statuses[v.status] or 0)+1 end
 return r
end
return M
