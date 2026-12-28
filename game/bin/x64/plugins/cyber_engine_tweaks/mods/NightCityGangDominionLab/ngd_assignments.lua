-- Original lab assignments. These are mod objectives, never vanilla quest facts.
local D={}
local H=require("ngd_threats")
local F=require("ngd_field")
-- Each profile has an entry objective, a second field test and a repeatable specialty.
local paths={
 ML={"trace_components","repair_relay","calibrate_workshop","stock"},
 TC={"identify_broker","recover_goods","reopen_market","stock"},
 VA={"meet_merchants","protect_stalls","mediate_dispute","morale"},
 ["6S"]={"inspect_manifest","secure_delivery","rotate_watch","stock"},
 AN={"endurance_trial","guard_client","secure_contract","morale"},
 VB={"verify_sender","restore_link","archive_signals","supply"},
 MX={"check_meeting","escort_guests","assist_survivor","morale"},
 SC={"count_supplies","locate_shortfall","reconnect_cell","supply"},
 WR={"survey_route","locate_patrol","guide_return","supply"},
 AL={"load_caravan","deliver_to_camp","assist_convoy","supply"},
 BG={"inspect_post","coordinate_relief","verify_roster","stock"}
}
local variants={
 service={"report_in","specialty","debrief"},defense={"patrol","protect_site","relieve_guard"},
 logistics={"inspect_cargo","escort_goods","verify_delivery"},
 diplomacy={"hear_accounts","specialty","ratify_terms"},
 command={"assemble_squad","coordinate_patrol","return_squad"},
 leadership_trust={"collect_endorsements","settle_dispute","accept_mandate"},
 leadership_challenge={"present_challenge","win_trial","secure_vote"}
}
-- A second, distinct observation is required before debrief. A repeated pickup,
-- for instance, cannot stand in for delivery.
local proofs={
 ML={"parts_matched","relay_online"},TC={"receipt_matched","goods_returned"},
 VA={"traders_present","district_clear"},["6S"]={"cargo_checked","post_supplied"},
 AN={"client_located","client_safe"},VB={"signature_matched","link_online"},
 MX={"guest_located","guest_safe"},SC={"inventory_checked","shortage_resolved"},
 WR={"patrol_located","patrol_home"},AL={"caravan_met","cargo_delivered"},
 BG={"post_staffed","shift_relieved"},defense={"perimeter_checked","site_secure"},
 logistics={"cargo_collected","cargo_delivered"},command={"patrol_assembled","patrol_returned"},
 leadership_trust={"delegates_heard","dispute_resolved"},leadership_challenge={"trial_entered","trial_won"}
}
local function proof(t)
 if t.parcel and t.stage==2 then return t.samples==0 and "first_guard" or "second_guard" end
 if t.stage==2 then return (proofs[t.kind] or proofs[t.faction])[t.samples+1] end
end
local function stages(t)
 if t.parcel then return {"check_approach","identify_patrol","pledge"} end
 local profile=paths[t.faction]
 if t.kind=="entry" then return {profile[1],profile[2],"pledge"} end
 return variants[t.kind]
end
local function objective(t)
 local name=stages(t)[t.stage]
 return name=="specialty" and paths[t.faction][3] or name
end
local function location(s,fid)
 local f=s.factions[fid]
 local h=s.networks[fid]
 if h then return h.anchor end
 if f.headquarters then return f.headquarters end
 local best
 for node,n in pairs(s.nodes) do
  if n.owner==fid and n.state=="stable" and (not best or node<best) then best=node end
 end
 return best
end
function D.attach(s,t)
 if s.district then t.node=s.district.node;t.parcel=s.district.area
 else t.node=location(s,t.faction) end
 t.chain=true;t.stage=1;t.samples=0;t.cursor=0;t.affiliation=s.player.affiliation
end
function D.describe(t)
 if not t or not t.chain or t.state~="accepted" and t.state~="offered" then return nil end
 return {id=t.id,faction=t.faction,node=t.node,stage=t.stage,objective=objective(t),proof=proof(t),samples=t.samples,
  required=t.stage==2 and 2 or 1,deadline=t.deadline,tick=t.cursor+1,synthetic=not t.parcel,live_allowed=t.parcel~=nil}
end
function D.valid(s,t)
 local p=s.player
 if s.district then
  if t.parcel~=s.district.area or t.node~=s.district.node or t.faction~="TC" or t.kind~="entry"
   or s.nodes[t.node].owner~="ML" or s.nodes[t.node].state~="stable" then return false end
 elseif t.parcel or t.node~=location(s,t.faction) then return false end
 if s.factions[t.faction].state~="active" or t.affiliation~=p.affiliation or not t.node
  or s.nodes[t.node].protected or p.profiles[t.faction].rep< -35 then return false end
 if t.kind=="entry" then return not p.member end
 if p.member~=t.faction or p.suspended then return false end
 if t.kind=="command" then return p.rank>=4 end
 if t.kind:match("^leadership_") then
  return p.rank==5 and p.profiles[t.faction].rep>=(t.kind=="leadership_trust" and 58 or 25)
 end
 return true
end
function D.start(s,t,reward)
 local f=s.factions[t.faction]
 if not D.valid(s,t) or f.cash<reward then return nil,"assignment or funding unavailable" end
 f.cash=f.cash-reward
 t.escrow=reward;t.deadline=s.hour+72
 return true
end
function D.settle(s,t,success)
 local f=s.factions[t.faction]
 if success then
  if t.kind~="entry" and not t.kind:match("^leadership_") then
   local benefit=paths[t.faction][4]
   if benefit=="morale" then f.morale=math.min(1,f.morale+.025)
   elseif benefit=="stock" and not s.networks[t.faction] then
    local n=s.nodes[t.node];n.stock=math.min(40+10*n.levels.depot,n.stock+3)
   else f.supply=math.min(600,f.supply+3) end
  end
 elseif f.state=="active" then f.cash=math.min(800,f.cash+t.escrow) end
 t.escrow=0;t.finished=s.hour
end
local function advance(t,success)
 t.cursor=t.cursor+1
 if not success then return "failed" end
 t.samples=t.samples+1
 if t.stage==2 and t.samples<2 then return "progress" end
 if t.stage==3 then t.samples=0;return "success" end
 t.stage=t.stage+1;t.samples=0
 return "progress"
end
-- TC contact. Check a traversable approach, identify each member of
-- one funded ML patrol in person, then report back after time has passed.
function D.recon(s,t,e)
 local d=s.district
 if not d or s.lab_only or not t or not t.chain or t.state~="accepted" or s.player.active_task~=t.id
  or not D.valid(s,t) or s.hour>=t.deadline or type(e)~="table" or e.synthetic~=nil
  or e.task~=t.id or e.cursor~=t.cursor or e.area~=t.parcel or e.hour~=s.hour or e.clear~=true
  or e.affiliation~=t.affiliation or e.owner~="ML" then return nil,"stale field report" end
 if t.stage==1 then
  if e.approach~=true then return nil,"no suitable approach" end
 elseif t.stage==2 then
  local g=s.mobile.groups[e.patrol]
  if not g or g.synthetic or g.faction~="ML" or g.target~=t.node or g.task~="patrol" or g.state~="on_site"
   or g.units<2 or e.serial~=d.serial or e.serial<1 or type(e.actor)~="string" or #e.actor==0 or e.sighted~=true
   or t.samples==1 and (t.patrol~=e.patrol or t.serial~=e.serial or t.first==e.actor) then return nil,"invalid patrol" end
  if t.samples==0 then t.patrol=e.patrol;t.serial=e.serial;t.first=e.actor end
 elseif e.confirm~=true or s.hour<=t.accepted or not t.first then return nil,"return for debrief" end
 return advance(t,true)
end
function D.observe(s,t,e,c)
 if not s.lab_only or not t or not H.gate(c) or not F.at(c,t.node) then return nil,"unverified assignment scene" end
 if not t or not t.chain or t.state~="accepted" or t.id~=s.player.active_task or not D.valid(s,t)
  or s.hour>=t.deadline or type(e)~="table" or e.synthetic~=true or e.verified~=true or e.task~=t.id or
  e.hour~=s.hour or e.faction~=t.faction or e.stage~=t.stage or e.objective~=objective(t)
  or e.tick~=t.cursor+1 or type(e.success)~="boolean" then return nil,"invalid assignment observation" end
 if e.success and t.stage==2 and (e.proof~=proof(t) or e.secured~=true or e.contested~=false) then return nil,"unsecured objective" end
 if e.success and t.stage==3 and (e.confirm~=true or s.hour<=t.accepted) then return nil,"return for debrief" end
 return advance(t,e.success)
end
function D.validate(s,t,reward)
 assert(paths[t.faction] and stages(t) and s.nodes[t.node] and (t.stage==1 or t.stage==2 or t.stage==3)
  and (t.samples==0 or t.samples==1 and t.stage==2),"assignment steps")
 if t.state=="accepted" then
  local expected=({0,1,3})[t.stage]+t.samples
  assert(s.player.active_task==t.id and t.deadline==t.accepted+72 and t.cursor==expected and t.escrow==reward,"assignment link")
 else assert(not t.escrow or t.escrow==0,"assignment escrow") end
end
return D
