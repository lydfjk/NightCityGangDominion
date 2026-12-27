-- In-memory encounter lifecycle for tests. No game API, NPC IDs or engine handles.
local E={}
local F=require("ngd_field")
function E.new()return setmetatable({handles={},serial=0},{__index=E})end
function E:apply(s,H,intent,context)
 if type(intent)~="table" or type(intent.id)~="string" or not intent.id:match("^PE%d+$") then return nil,"no intent" end
 if intent.cleanup then
  local id="personal:"..intent.id
  local lease=s.field.leases[id]
  if lease and lease.status~="closing" then return nil,"encounter still active" end
  self.handles[intent.id]=nil
  F.release(s,id)
  return true
 end
 if not s.threats.active or s.threats.active.id~=intent.id or intent.synthetic~=true or intent.live_spawn_allowed~=false then return nil,"not a lab request" end
 local allowed=H.pending_allowed(s,intent.id,context)
 if not allowed or context.lab_spawn_verified~=true or context.spawn_out_of_view~=true or context.spawn_navmesh_verified~=true
  or context.spawn_quest_clear~=true or next(self.handles) or not s.threats.active or intent.units~=s.threats.active.units then
  local cleanup=H.ack(s,intent.id,false);return nil,"mock position/cap gate",cleanup
 end
 local lease,why=F.personal(s,intent,context)
 if not lease then local cleanup=H.ack(s,intent.id,false);return nil,why,cleanup end
 local handles={}
 for i=1,lease.units do self.serial=self.serial+1;handles[i]="mock:"..self.serial end
 local ok=H.ack(s,intent.id,true);if not ok then F.release(s,lease.id);return nil,"ack refused" end
 self.handles[intent.id]=handles;return true
end
function E:cleanup_all(s)if s then for id in pairs(self.handles)do F.release(s,"personal:"..id)end end;self.handles={}end
return E
