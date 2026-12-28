-- Personal encounter director. Adapters own entity checks and placement.
local H={INTERVAL=30,MAX_LOG=120,MAX_UNITS=8,REQUEST_TIMEOUT=15,ACTIVE_TIMEOUT=180}
local R=require("ngd_registry")
local F=require("ngd_field");local I=require("ngd_incidents")
local kinds={"territorial_patrol","scavenger_hunt","street_crime"}
local function finite(n)return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function clamp(n,a,b)return math.min(b,math.max(a,n))end
local function rand(t)t.rng=(t.rng*48271)%2147483647;return t.rng/2147483647 end
local function copy(t)local z={};for k,v in pairs(t)do z[k]=v end;return z end
local function log(t,kind,data)
 local e=copy(data or {});e.time=t.clock;e.event=kind;t.log[#t.log+1]=e
 if #t.log>H.MAX_LOG then table.remove(t.log,1) end
 t.metrics[kind]=(t.metrics[kind] or 0)+1
end
function H.init(s,opt)
 s.threats={rng=(s.rng*31+17)%2147483646+1,clock=0,accum=0,serial=0,attention=0,level=(opt and opt.threat_level) or 2,
  cooldown=0,by_kind={},log={},metrics={}}
 for _,k in ipairs(kinds)do s.threats.by_kind[k]=0 end
end
function H.set_level(s,level)
 if not finite(level) or level%1~=0 or level<0 or level>3 then return nil,"invalid threat level" end
 s.threats.level=level;if level==0 then return true,H.suspend(s,"disabled") end;return true
end
-- Required positive and negative booleans. Unknown is NOT false.
H.gate=F.context
local function own_or_treaty(s,f)
 local p=s.player.member;if p==f then return true end
 if p then local r=s.relations[R.key(p,f)]
  return r and (r.status=="alliance" or r.status=="pact" or r.status=="truce")
 end
 return false
end
function H.hostile(s,f)
 if not s.factions[f] or s.factions[f].state~="active" and s.factions[f].state~="returning" or own_or_treaty(s,f) then return false end
 local p=s.player.member;local rep=s.player.profiles[f].rep
 if rep<=-30 then return true end
 if p then local r=s.relations[R.key(p,f)];return r and (r.status=="war" or r.status=="peace" and r.tension>=26) or false end
 return false
end
local function territory(s,c)
 -- An external runtime must resolve observed actual ownership. The lab can use laboratory ownership
 -- only explicitly marked as simulated. Never map the candidate CSV to lab owners.
 if c.geo_verified~=true or c.lab_geometry~=true or type(c.node_id)~="string" then return nil end
 local n=s.nodes[c.node_id];return n and n.owner or nil
end
function H.risk(s,c)
 if not H.gate(c) or s.threats.level==0 then return {territorial_patrol=0,scavenger_hunt=0,street_crime=0} end
 local t=s.threats;local scale=({.60,1,1.50})[t.level]
 local f=territory(s,c);local hostile=f and H.hostile(s,f)
 local value=finite(c.implant_value) and clamp(c.implant_value,0,1) or .3
 local danger=finite(c.street_risk) and clamp(c.street_risk,0,1) or .3
 local night=c.night==true and 1.20 or 1
 -- Per eligible 30 seconds, before cooldowns; bounded probabilities and independent factions.
 local territorial=hostile and (.035+.105*t.attention/100)*scale or 0
 local scav=(.008+.030*value)*night*scale*(own_or_treaty(s,"SC") and 0 or 1)
 local crime=(.006+.024*danger)*night*scale
 return {territorial_patrol=clamp(territorial,0,.30),scavenger_hunt=clamp(scav,0,.10),street_crime=clamp(crime,0,.10)},hostile and f or nil
end
local function finish(s,id,result)
 local t=s.threats;local a=t.active
 if not a or a.id~=id then return nil,"no matching encounter" end
 log(t,result,{id=id,kind=a.kind,faction=a.faction,units=a.units})
 F.close_personal(s,id);t.active=nil;t.cooldown=math.max(t.cooldown,t.clock+90)
 t.by_kind[a.kind]=math.max(t.by_kind[a.kind],t.clock+(a.kind=="territorial_patrol" and 150 or 240))
 return {id=id,cleanup=true,result=result}
end
function H.suspend(s,reason)
 local t=s.threats;t.accum=0;t.attention=0;t.attention_owner=nil
 if t.active then local e=finish(s,t.active.id,"cancelled");e.reason=reason;return e end
end
function H.ack(s,id,ok)
 local t=s.threats;local a=t.active
 if not a or a.id~=id or a.state~="requested" or type(ok)~="boolean" then return nil,"no pending request" end
 if not ok then return finish(s,id,"failed") end
 a.state="active";I.ack(a,t.clock);a.deadline=t.clock+H.ACTIVE_TIMEOUT;log(t,"activated",{id=id,kind=a.kind,faction=a.faction});return true
end
function H.resolve(s,id,outcome)
 if outcome~="escaped" and outcome~="defeated" and outcome~="despawned" then return nil,"invalid outcome" end
 local a=s.threats.active;if not a or a.id~=id or a.state~="active" then return nil,"no active encounter" end
 return finish(s,id,outcome)
end
function H.finish_battle(s,id,outcome)
 local a=s.threats.active
 if not s.front or s.front.source~=id or not a or a.id~=id or a.incident.stage~="combat"
  or outcome~="repelled" and outcome~="v_down" then return end
 return finish(s,id,outcome)
end
function H.pending_allowed(s,id,c)
 local a=s.threats.active
 if not a or a.id~=id or a.state~="requested" or s.threats.level==0 or not H.gate(c) then return false end
 if a.kind=="territorial_patrol" then local owner=territory(s,c);return owner==a.faction and H.hostile(s,owner) end
 if a.kind=="scavenger_hunt" and own_or_treaty(s,"SC") then return false end
 return true
end
function H.active_allowed(s,id,c)
 local t=s.threats;local a=t.active;if not a or a.id~=id or a.state~="active" then return false end
 local ok,why=H.gate(c)
 if not ok and why=="in_combat" and c.in_combat==true and c.owned_encounter_id==id then local q=copy(c);q.in_combat=false;ok=H.gate(q)end
 if not ok or t.level==0 then return false end
 if a.kind=="territorial_patrol" then local owner=territory(s,c);return owner==a.faction and H.hostile(s,owner) end
 if a.kind=="scavenger_hunt" and own_or_treaty(s,"SC") then return false end
 return true
end
function H.observe(s,id,c,obs)
 if not H.active_allowed(s,id,c) then return nil,"protected or invalid encounter"end
 local a=s.threats.active;local old=a.incident.stage
 local ok,err=I.observe(a,obs,s.threats.clock);if not ok then return nil,err end
 if ok=="escaped" then return finish(s,id,"escaped")end
 if old~=a.incident.stage then
  log(s.threats,"incident_stage",{id=id,from=old,to=a.incident.stage,variant=a.incident.variant})
  if a.faction and a.incident.stage=="combat" and obs.response=="fight" and not a.provoked then
   a.provoked=true
   local profile=s.player.profiles[a.faction]
   profile.rep=clamp(profile.rep-3,-100,100)
   log(s.threats,"provoked_fight",{id=id,faction=a.faction,rep=profile.rep})
  end
 end
 return {id=id,stage=a.incident.stage,variant=a.incident.variant,synthetic=a.synthetic,live_allowed=false}
end
function H.pay(s,id,c,amount,confirm)
 if not H.active_allowed(s,id,c) or confirm~=true then return nil,"explicit verified payment required"end
 local a=s.threats.active;local i=a.incident
 if i.stage~="demand" or i.variant~="street_robbery" or amount~=i.quote or s.player.personal_cash<amount then return nil,"no valid demand or insufficient lab credits"end
 s.player.personal_cash=s.player.personal_cash-amount
 log(s.threats,"robbery_paid",{id=id,amount=amount,synthetic=a.synthetic})
 return finish(s,id,"paid")
end
local function request(s,selected,f)
 local t=s.threats
 t.serial=t.serial+1
 local fid=selected=="territorial_patrol" and f or selected=="scavenger_hunt" and "SC" or nil
 local tier=t.level;local role=selected=="territorial_patrol" and "local_patrol" or selected=="scavenger_hunt" and "scavenger_crew" or "unaffiliated_street_criminals"
 local units=math.min(s.npc_cap,H.MAX_UNITS,(selected=="territorial_patrol" and 2 or 1)+tier+(selected=="territorial_patrol" and t.attention>=72 and 1 or 0))
 local a={id="PE"..t.serial,kind=selected,faction=fid,role=role,units=units,state="requested",deadline=t.clock+H.REQUEST_TIMEOUT,created=t.clock,
  synthetic=s.lab_only,live_spawn_allowed=false,remnants=fid=="SC" and s.factions.SC.state=="dispersed" or false}
 I.init(a);t.active=a;log(t,"requested",{id=a.id,kind=a.kind,faction=fid,units=units})
 local intent=copy(a);intent.incident=copy(a.incident);return intent
end
-- Select an eligible personal encounter for a controlled street trial.
-- No actor, threat response or territorial order is issued by this function.
function H.street_request(s,c,kind)
 if not s.district or not c or c.area~=s.district.area or s.lab_only or s.front or s.district.engaged
  or next(s.active) or s.player.active_task or not H.gate(c)
  or kind~="street_crime" and kind~="scavenger_hunt" then return end
 local t=s.threats
 if t.active or t.clock<t.cooldown or t.clock<t.by_kind[kind] or H.risk(s,c)[kind]<=0 then return end
 return request(s,kind)
end
function H.tick(s,c,dt)
 if s.front and s.front.kind=="corporate" then return end
 if s.district and (not c or c.area~=s.district.area or c.lab_geometry or s.district.engaged or next(s.active) or s.player.active_task) then
  return H.suspend(s,"outside personal encounter")
 end
 local t=s.threats
 if not finite(dt) or dt<0 or dt>5 then return H.suspend(s,"invalid active delta") end
 local gate,why=H.gate(c)
 -- Only the acknowledged encounter's own combat may remain live. Native combat always has priority.
 if not gate and why=="in_combat" and c.in_combat==true and t.active and t.active.state=="active" and c.owned_encounter_id==t.active.id then
  local q=copy(c);q.in_combat=false;gate,why=H.gate(q)
 end
 if not gate or t.level==0 then return H.suspend(s,why or "disabled") end
 t.clock=t.clock+dt
 local owner=territory(s,c)
 if t.active then
  if t.active.kind=="territorial_patrol" and (owner~=t.active.faction or not H.hostile(s,owner)) then return finish(s,t.active.id,"cancelled") end
  if t.active.kind=="scavenger_hunt" and own_or_treaty(s,"SC") then return finish(s,t.active.id,"cancelled") end
  local result=I.tick(t.active,t.clock);if result then return finish(s,t.active.id,result)end
  if t.clock>=t.active.deadline then return finish(s,t.active.id,"expired")end
  return nil
 end
 t.accum=t.accum+dt
 if t.accum<H.INTERVAL then return nil end;t.accum=t.accum-H.INTERVAL
 if owner and H.hostile(s,owner) then
  if t.attention_owner~=owner then t.attention=0;t.attention_owner=owner end
  local old=t.attention
  local rep=s.player.profiles[owner].rep
  local rate=12+math.floor(math.max(0,-rep-50)/10)
  if s.player.member and s.relations[R.key(s.player.member,owner)].status=="war" then rate=rate+4 end
  t.attention=clamp(t.attention+rate,0,100)
  if old<48 and t.attention>=48 then log(t,"scrutiny",{faction=owner}) end
 else t.attention=0;t.attention_owner=nil end
 if t.clock<t.cooldown then return nil end
 local risk,f=H.risk(s,c)
 local roll=rand(t);local sum=0;local selected
 for _,k in ipairs(kinds)do if t.clock>=t.by_kind[k] then sum=sum+risk[k];if roll<sum then selected=k;break end end end
 if not selected then return nil end
 return request(s,selected,f)
end
function H.validate(s)
 local t=s.threats;assert(type(t)=="table","missing personal director")
 for _,k in ipairs({"clock","accum","serial","attention","level","cooldown","rng"})do assert(finite(t[k]) and t[k]>=0,"threat "..k)end
 assert(t.rng>=1 and t.rng<2147483647 and t.rng%1==0 and t.serial%1==0 and t.level%1==0 and t.level<=3 and t.accum<H.INTERVAL and t.attention<=100,"threat range")
 assert(not t.attention_owner or s.factions[t.attention_owner],"attention faction")
 assert(type(t.by_kind)=="table" and type(t.log)=="table" and #t.log<=H.MAX_LOG and type(t.metrics)=="table","threat records")
 for _,k in ipairs(kinds)do assert(finite(t.by_kind[k]) and t.by_kind[k]>=0,"threat cooldown")end
 if t.active then local a=t.active
  assert(a.id=="PE"..t.serial and t.by_kind[a.kind] and (a.state=="requested" or a.state=="active") and a.synthetic==s.lab_only and a.live_spawn_allowed==false and finite(a.deadline) and a.deadline>=t.clock and finite(a.created) and a.created<=t.clock,"threat encounter")
  assert(finite(a.units) and a.units%1==0 and a.units>=1 and a.units<=math.min(s.npc_cap,H.MAX_UNITS),"threat unit cap")
  I.validate(a)
  assert(a.incident.last_signal<=t.clock and a.incident.started<=t.clock and (not a.incident.pursuit_started or a.incident.pursuit_started<=t.clock),"incident clocks")
  assert(a.kind=="street_crime" and a.faction==nil or a.kind=="scavenger_hunt" and a.faction=="SC" or a.kind=="territorial_patrol" and s.factions[a.faction],"threat faction")
 end
 return true
end
return H
