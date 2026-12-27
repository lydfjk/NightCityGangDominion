-- Structural evidence gate only: no claim that a row is true; human in-game audit is still required.
-- Neutral audit slots are intentionally NOT coupled to lab allocation/starting ownership.
local A={COUNT=50}
local function text(x)return type(x)=="string" and x:match("%S")~=nil end
function A.template()
 local rows={}
 for i=1,A.COUNT do rows[i]={audit_id=string.format("NC%03d",i),status="pending",owner_status="unknown",free_for_recovery=false,spawn_verified=false,presence={}}end
 return rows
end
function A.check(rows,R)
 local errors,seen,anchors={}, {}, {};local confirmed=0
 if type(rows)~="table" or #rows~=A.COUNT then return {ready=false,confirmed=0,pending=A.COUNT,errors={"exactly 50 audit rows required"},physical_spawn_allowed=false} end
 for i,r in ipairs(rows)do
  local ok=true
  if type(r)~="table" then r={};ok=false end
  local function need(condition,reason)if not condition then errors[#errors+1]={row=i,reason=reason};ok=false end end
  need(type(r.audit_id)=="string" and r.audit_id==string.format("NC%03d",i) and not seen[r.audit_id],"unique audit ID")
  if type(r.audit_id)=="string" then seen[r.audit_id]=true end
  need(r.status=="verified","human verification pending")
  need(text(r.region) and text(r.subdistrict) and text(r.anchor_id) and text(r.geometry_ref),"district/anchor/boundaries")
  if text(r.anchor_id) then need(not anchors[r.anchor_id],"duplicate game anchor");anchors[r.anchor_id]=true end
  need(text(r.game_build) and text(r.epoch) and text(r.quest_condition),"game build/epoch/quest condition")
  need((r.evidence_kind=="in_game" or r.evidence_kind=="official") and text(r.evidence_ref) and text(r.evidence_note) and text(r.audit_date),"primary evidence and audit date")
  need(r.owner_status=="confirmed" and R.factions[r.owner_id]~=nil or
   (r.owner_status=="outside_11" or r.owner_status=="confirmed_unassigned") and not r.owner_id,"explicit verified ownership classification")
  need(type(r.presence)=="table","presence separate from ownership")
  if type(r.presence)=="table" then for _,fid in ipairs(r.presence)do need(R.factions[fid]~=nil,"unknown presence faction")end end
  need(type(r.free_for_recovery)=="boolean" and (not r.free_for_recovery or r.owner_status=="confirmed_unassigned" and text(r.recovery_evidence)),"free recovery needs separate proof")
  need(type(r.spawn_verified)=="boolean" and (not r.spawn_verified or text(r.spawn_evidence)),"spawn safety needs separate proof")
  if ok then confirmed=confirmed+1 end
 end
 -- Even a structurally complete audit is not a game adapter or authorization to spawn.
 return {ready=confirmed==A.COUNT,confirmed=confirmed,pending=A.COUNT-confirmed,errors=errors,physical_spawn_allowed=false}
end
return A
