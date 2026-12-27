-- Local corporate events use the normal battle planner, field cap and turn receipts.
local F=require("ngd_field")
local B=require("ngd_battle")
local W=require("ngd_corporate")
local R=W.registry
local C={}
local function street(s,c)
 local n=s.nodes[c.node_id]
 return n and not n.protected and not s.node_ops[c.node_id]
end
local function clear(s,c)
 if not F.gate(c) or not F.at(c,c.node_id) or c.corp_clear~=true or c.player_in_vehicle~=false
  or s.threats.active then return false end
 if R.sites[c.node_id] then
  return c.existing_guards==0 and (c.corp_story=="before" or c.corp_story=="after" or c.corp_story=="clear")
 end
 return street(s,c)
end
-- An external synthetic attack report is useful for patrols away from a base.
-- The source must identify the victim company, never infer it from the district.
function C.observe(s,c,e)
 local w=s.corporate
 if not w or s.front or not clear(s,c) or not s.nodes[c.node_id] or type(e)~="table"
  or e.synthetic~=true or e.verified~=true or e.player_hit~=true or e.quest_npc~=false
  or e.node~=c.node_id or type(c.session_id)~="string" or c.session_id=="" or e.session~=c.session_id
  or e.hour~=s.hour or e.serial~=w.receipt+1
  or not w.companies[e.company] then return nil,"unverified corporate attack" end
 w.receipt=e.serial
 return W.attack(w,e.company)
end
local function roles(id,kind,n)
 local p=R.companies[id]
 local list
 if kind=="mercs" then list={"veteran","scout","heavy","support","netrunner"}
 elseif kind=="agents" then list={p.specialist,p.guard,"standard","support","veteran"}
 elseif kind=="backup" then list={p.specialist,"veteran"}
 else list={"standard",p.guard,"veteran"} end
 local team={}
 for i=1,n do team[i]={id=kind..i,role=list[i]} end
 return team
end
local function deploy(s,b,side,id,kind,n,c)
 local l,err=F.corporate(s,b,side,id,roles(id,kind,n),c)
 if not l then return nil,err end
 b[side]=B.group(l)
 return true
end
function C.enter(s,c,start)
 if not s.corporate or s.front or not clear(s,c) then return nil,"corporate site unavailable" end
 local w=s.corporate
 local a=w.sites[c.node_id]
 local id,team,n
 if a then
  id,team,n=a.operator,"post",math.min(3,a.guards,F.available(s))
  if n<1 then return nil,"awaiting replacements or NPC slots" end
 else
  if s.threats.level==0 or s.threats.clock<s.threats.cooldown then return end
  id,team,n=W.due(w)
  if not id then return end
  n=math.min(n,s.npc_cap)
  if F.available(s)<n then return nil,"hunt deferred" end
 end
 local b=start(s,"corporate","corp_"..(s.front_serial+1),c)
 b.company=id;b.team=team;b.story=c.corp_story
 b.mode=a and "post" or "hunt"
 local ok,err=deploy(s,b,"defense",id,team,n,c)
 if not ok then s.front=nil;return nil,err end
 if a then
  b.remaining=a.guards-n
 else
  assert(W.dispatch(w,id,team,n))
  b.wave=w.companies[id].waves
  s.threats.cooldown=s.threats.clock+90
 end
 return b.id
end
function C.scene(s,b,c)
 if type(c)~="table" or b.session~=c.session_id or b.hour~=s.hour or b.node~=c.node_id
  or b.affiliation~=s.player.affiliation or not s.corporate or b.story~=c.corp_story then return end
 if c.in_combat==true and b.mode~="post" and c.owned_field_lease_id==b.defense.lease then
  local t={};for k,v in pairs(c) do t[k]=v end;t.in_combat=false;c=t
 end
 if not clear(s,c) then return end
 for _,g in pairs({b.defense,b.attack}) do
  local l=s.field.leases[g.lease]
  if not l or l.source~=b.source or l.kind~="corporate" then return end
 end
 local a=s.corporate.sites[b.node]
 if a and a.operator~=b.company or not a and s.threats.level==0 then return end
 return c
end

-- Return nil only for ordinary tactical decisions handled by the shared front.
function C.legal(s,b,cmd)
 local k=cmd.action
 if k=="leave" then return b.mode~="hunt" and cmd.confirm==true end
 if b.mode=="post" then
  if k~="strike" or cmd.confirm~=true or cmd.company~=b.company or cmd.site~=b.node then return false end
  if cmd.sponsor==nil then return true end
  return cmd.sponsor==R.companies[b.company].rival and s.corporate.companies[cmd.sponsor].supply>=6 and F.available(s)>=1
 end
 if k=="escape" then return b.mode=="hunt" and b.v.obscured==true end
 if k=="cut" then return b.mode=="raid" and not b.cut and not b.backup and b.v.lane=="left" end
 if k=="link" then return b.mode=="raid" and b.v.lane=="right" end
 if k=="sabotage" or k=="erase" or k=="transfer" then
  if b.mode~="terminal" or b.v.lane~="center" or cmd.confirm~=true or cmd.company~=b.company
   or cmd.site~=b.node then return false end
  if k=="transfer" then
   return b.sponsor~=nil and cmd.sponsor==b.sponsor and B.live(b.attack)>0 and B.live(b.defense)==0 and s.corporate.sites[b.node].guards==0
  end
  return true
 end
end

function C.turn(s,b,c,cmd)
 local w,k=s.corporate,cmd.action
 local f,a=w.companies[b.company],w.sites[b.node]
 if k=="strike" then
  if cmd.sponsor then
   local n=math.min(2,F.available(s))
   assert(deploy(s,b,"attack",cmd.sponsor,"ally",n,c))
   local ally=w.companies[cmd.sponsor]
   ally.supply=ally.supply-6;b.sponsor=cmd.sponsor
  end
  W.attack(w,b.company,b.node)
  b.mode="raid"
  cmd={action="fire"}
 elseif k=="escape" then return "escaped" end
 b.evaded=nil;b.interrupted=nil;b.screened=nil
 local fallen=B.round(s,b,cmd)
 for _,loss in ipairs(fallen) do
  local company=w.companies[s.field.leases[loss.lease].faction]
  company.losses=company.losses+1
  if a and loss.side=="defense" and not b.backup then a.guards=a.guards-1 end
 end
 if b.v.hp<=0 then return "v_down" end
 if b.mode=="hunt" then
  if B.live(b.defense)==0 then return "repelled" end
  return
 end
 if k=="cut" then b.cut=true end
 if k=="link" then b.mode="terminal" end
 -- Clear the remaining shift in batches, even on a low NPC cap. The terminal
 -- cannot be seized by killing the first projected pair or just waiting.
 if B.live(b.defense)==0 then
  if not b.backup then
   -- Retreats leave the perimeter until the next shift.
   a.guards=b.remaining
  end
  if b.remaining>0 then
   F.release(s,b.defense.lease)
   local n=math.min(b.remaining,3,F.available(s))
   assert(deploy(s,b,"defense",b.company,"post",n,c))
   b.remaining=b.remaining-n
  elseif not b.cut and not b.backup and f.supply>=4 and a.offline==0 then
   F.release(s,b.defense.lease)
   local n=math.min(2,F.available(s))
   assert(deploy(s,b,"defense",b.company,"backup",n,c))
   f.supply=f.supply-2*n;b.backup=true
  end
 end
 if k=="erase" or k=="transfer" or k=="sabotage" then
  W.finish(w,b.node,k,b.sponsor)
  return k
 end
end

function C.validate(s,b)
 local w=s.corporate
 assert(w and w.companies[b.company] and b.defense and b.defense.faction==b.company and not s.threats.active
  and not b.phase and not b.assist and not b.support and not b.rearguard and not b.inbound
  and b.source=="corp_"..s.front_serial,"corporate scene")
 local a=w.sites[b.node]
 if a then
  assert(a.operator==b.company and b.team=="post" and (b.story=="before" or b.story=="after" or b.story=="clear")
   and (b.mode=="post" and b.turn==0 and not b.sponsor or (b.mode=="raid" or b.mode=="terminal") and b.turn>0
    and w.companies[b.company].heat>0),"corporate post")
  local n=b.remaining
  if not b.backup then for _,u in ipairs(b.defense.units) do if u.hp>0 then n=n+1 end end end
  assert(b.remaining>=0 and b.remaining%1==0 and a.guards==n and not (b.cut and b.backup),"garrison accounting")
  assert(not b.attack and not b.sponsor or b.sponsor==R.companies[b.company].rival and b.attack.faction==b.sponsor,"invalid sponsor")
 else
  local f=w.companies[b.company]
  assert(s.nodes[b.node] and b.mode=="hunt" and not b.sponsor and not b.attack and not b.backup and not b.cut and f.heat>0
   and f.waves==b.wave and b.wave>0 and b.team==(b.wave%2==0 and "mercs" or "agents"),"invalid hunt")
 end
 for _,g in pairs({b.defense,b.attack}) do
  local team=roles(g.faction,g==b.attack and "ally" or b.backup and "backup" or b.team,#g.units)
  for i,u in ipairs(g.units) do assert(u.id==team[i].id and u.role==team[i].role,"corporate roster") end
 end
end
return C
