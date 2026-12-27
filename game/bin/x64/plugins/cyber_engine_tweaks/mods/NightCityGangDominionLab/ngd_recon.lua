-- Session-local reconnaissance. A field report is earned only after a
-- continuous camera track AND confirmed cleanup of every assigned entity.
local R={seconds=6}
function R.new()
 return {sequence=0,intel=0,passed={},reports={}}
end
function R.begin(session,keys)
 if session.task or type(keys)~="table" or (#keys~=1 and #keys~=2) or (#keys==2 and not session.passed[1]) then return end
 local members={}
 for _,id in ipairs(keys) do
  if type(id)~="string" or id=="" or members[id] then return end
  members[id]={state="pending"}
 end
 session.sequence=session.sequence+1
 session.task={id=session.sequence,size=#keys,members=members,time=0,tick=0}
 return session.task
end
function R.observe(t,frame)
 if t.outcome or type(frame)~="table" or frame.operation~=t.id or frame.tick~=t.tick+1
  or type(frame.dt)~="number" or not (frame.dt>=0 and frame.dt<=1)
  or type(frame.members)~="table" then return nil,"invalid frame" end
 local track=true
 for key in pairs(frame.members) do if not t.members[key] then return nil,"unassigned actor" end end
 for key in pairs(t.members) do
  local m=frame.members[key]
  if not m or m.owned~=true or m.attached~=true or m.record~=true or type(m.dead)~="boolean" then return nil,"unknown actor" end
  if not (m.in_frame==true and type(m.distance)=="number" and m.distance>=6 and m.distance<=15) then track=false end
 end
 t.tick=frame.tick
 for key,member in pairs(t.members) do
  local m=frame.members[key]
  member.state=m.dead and "dead" or "alive"
  if m.dead or m.hostile~=false then t.outcome="failed" end
 end
 if not t.outcome then
  t.time=track and math.min(R.seconds,t.time+frame.dt) or 0
  if t.time>=R.seconds then t.outcome="identified" end
 end
 return t.outcome or "tracking"
end
function R.finish(session,id,cleared)
 local t=session.task
 if not t or t.id~=id or type(cleared)~="table" then return end
 for key in pairs(t.members) do if cleared[key]~=true then return end end
 local gain=0
 if t.outcome=="identified" and not session.passed[t.size] then
  gain=t.size;session.passed[t.size]=true;session.intel=session.intel+gain
 end
 local report={id=t.id,size=t.size,outcome=t.outcome or "aborted",gain=gain,members=t.members}
 session.reports[t.id]=report;session.task=nil
 return report
end
return R
