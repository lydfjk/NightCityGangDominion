-- Personal encounters. Keep field observations separate from laboratory events.
local I={PURSUIT_LIMIT=60,LOST_CONTACT=20}
local variants={
 territorial_patrol={"patrol_challenge","district_warning","patrol_intercept"},
 scavenger_hunt={"scav_tracking","scav_intercept","scav_ambush"},
 street_crime={"street_robbery","street_intimidation","street_robbery","street_ambush"}
}
local stages={pending=true,warning=true,demand=true,tracking=true,pursuit=true,combat=true}
function I.init(a)
 local list=assert(variants[a.kind]);local n=tonumber(a.id:match("%d+")) or 1
 a.incident={variant=list[(n-1)%#list+1],stage="pending",last_signal=a.created,started=a.created}
 if a.incident.variant=="street_robbery" then a.incident.quote=10+5*a.units end
end
function I.ack(a,clock)
 local i=a.incident;i.started=clock;i.last_signal=clock
 i.stage=a.kind=="territorial_patrol" and "warning" or i.variant=="street_robbery" and "demand" or a.kind=="scavenger_hunt" and "tracking" or "warning"
end
function I.observe(a,o,clock)
 if type(o)~="table" or o.verified~=true or type(o.visible)~="boolean" or type(o.departing)~="boolean" then return nil,"unverified incident observation" end
 if a.synthetic==false then
  if o.synthetic~=nil or o.encounter~=a.id or not a.serial or o.serial~=a.serial then return nil,"wrong street encounter" end
 elseif o.synthetic~=true then return nil,"unverified incident observation" end
 local i=a.incident
 if i.stage=="pending" then return nil,"pending encounter" end
 if o.response~=nil and o.response~="none" and o.response~="refuse" and o.response~="flee" and o.response~="fight" and o.response~="withdraw" then return nil,"invalid response"end
 if i.stage=="tracking" then i.observed=true end
 if o.visible then i.last_signal=clock end
 if i.stage=="combat" then return true end
 if o.response=="fight" or o.response=="refuse" and i.stage=="demand" then i.stage="combat";return true end
 if o.response=="withdraw" and i.stage=="warning" then return "escaped"end
 if (o.departing or o.response=="flee") and i.stage~="pursuit" then
  i.stage="pursuit";i.pursuit_started=clock
  -- Last observed target only; no hidden location is recorded.
 end
 if a.synthetic==false and (i.stage=="warning" or i.stage=="demand") then
  if o.visible then
   i.sighted=i.sighted or clock
   if clock-i.sighted>=(i.stage=="demand" and 30 or 12) then i.stage="combat" end
  else i.sighted=nil end
 end
 if i.stage=="tracking" then
  if not o.visible then i.sighted=nil
  else
   i.sighted=i.sighted or clock
   if o.response=="refuse" or clock-i.sighted>=10 then i.stage="combat" end
  end
 end
 return true
end
function I.tick(a,clock)
 local i=a.incident
 if a.synthetic==false and i.stage~="pending" and i.stage~="combat" and clock-i.last_signal>=I.LOST_CONTACT then return "escaped" end
 if i.stage=="tracking" and i.observed and clock-i.last_signal>=I.LOST_CONTACT then return "escaped" end
 if i.stage=="pursuit" and (clock-i.pursuit_started>=I.PURSUIT_LIMIT or clock-i.last_signal>=I.LOST_CONTACT) then return "escaped"end
end
function I.validate(a)
 local i=a.incident;assert(type(i)=="table" and stages[i.stage] and type(i.started)=="number" and type(i.last_signal)=="number" and i.started>=a.created and i.last_signal>=a.created,"incident state")
 local found=false;for _,v in ipairs(variants[a.kind])do if v==i.variant then found=true end end;assert(found,"incident variant")
 assert((a.state=="requested")==(i.stage=="pending"),"incident acknowledgement")
 if i.variant=="street_robbery" then assert(i.quote==10+5*a.units,"robbery quote")else assert(i.quote==nil,"unexpected demand")end
 if i.stage=="pursuit" then assert(type(i.pursuit_started)=="number" and i.pursuit_started>=i.started,"pursuit clock")end
end
return I
