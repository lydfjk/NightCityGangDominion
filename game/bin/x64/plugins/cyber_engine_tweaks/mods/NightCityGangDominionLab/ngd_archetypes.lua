-- Original abstract loadouts. Prices are additional to the dispatch cost.
-- No physical template or change to any vanilla character is implied.
local R=require("ngd_registry")
local records=require("ngd_records")
local K={}
local types={
 standard={name="Line",kit="rifle",ability="engage",phase=1},
 veteran={name="Relay",kit="carbine",ability="support",phase=1},
 heavy={name="Anchor",kit="support_machine_gun",ability="brace",phase=1,supply=1,gate="heavy",stock=20,health=.57},
 netrunner={name="Signal",kit="deck",ability="interfere",phase=1,supply=1,gate="runner",stock=15,health=.54},
 elite_max_tier={name="Sentinel",kit="smart_carbine",ability="intercept",phase=2,cash=3,supply=2,gate="elite",stock=28,health=.72},
 elite_implant_tier={name="Surge",kit="reflex_implant",ability="burst_move",phase=3,cash=4,supply=3,gate="implant",stock=35,health=.78},
 command_guard={name="Custodian",kit="command_link",ability="support",phase=4,cash=2,supply=1},
 support={name="Link",kit="radio",ability="support",phase=1},
 scout={name="Seeker",kit="sensor",ability="reposition",phase=1}
}
function K.valid(role) return types[role]~=nil end
function K.profile(fid,role)
 local p=types[role];local f=R.factions[fid]
 if not p or not f or p.gate and not f.lab[p.gate] then return nil end
 return {logical_id="NGD."..fid.."."..role,role=role,name=f.name.." / "..p.name,display_faction=f.name,
  ability=p.ability,kit=p.kit,phase=p.phase,cash=p.cash or 0,supply=p.supply or 0,
  candidate=records.get(fid,role) and records.get(fid,role).id,
  template_status="requires audited game record",physical_spawn_allowed=false}
end
function K.roles(fid,phase,stock,health)
 local out={"standard"}
 for _,role in ipairs({"heavy","netrunner","elite_max_tier","elite_implant_tier"}) do
  local p=types[role]
  if R.factions[fid].lab[p.gate] and phase>=p.phase and stock>=p.stock and health>=p.health then out[#out+1]=role end
 end
 return out
end
function K.price(team)
 local cash,supply=0,0
 for _,u in ipairs(team) do
  local p=types[u.role]
  cash=cash+(p.cash or 0);supply=supply+(p.supply or 0)
 end
 return cash,supply
end
return K
