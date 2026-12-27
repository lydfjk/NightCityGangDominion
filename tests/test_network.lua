package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;"..package.path
local M=require("core")
local C,G,P=M.career,M.mobile,require("ngd_persistence")
local function reload(s) return assert(P.decode(M,assert(P.encode(M,s,"mobile",1)),"mobile")) end
local function wait(s,id)
 for i=1,30 do
  if not s.mobile.groups[id] then return end
  M.step(s)
 end
 error("group did not return")
end
local s=M.new({mobile_hq={"AL"},ai=false})
local t=C.offer_entry(s,"AL")
assert(C.accept(s,t) and C.resolve(s,t,true))
local id
for k,m in pairs(s.missions.board) do if m.faction=="AL" and m.kind=="circuit" then id=k end end
assert(id and M.accept_mission(s,id))
local g=s.missions.board[id].group
assert(not M.observe_mission(s,id,"circuit") and M.committed(s,"AL")==2)
repeat M.step(s) until s.mobile.groups[g].state=="on_site"
assert(M.observe_mission(s,id,"circuit") and not M.observe_mission(s,id,"circuit"))
s=reload(s);wait(s,g)
assert(s.player.personal_cash==25 and s.player.rank==2 and M.free(s,"AL")==s.factions.AL.units)
assert(s.networks.AL.deliveries==1 and s.missions.board[id].state=="success" and not M.observe_mission(s,id,"circuit"))
assert(not M.player_mobile(s,"U2","relocate",2,true))
for i=1,4 do
 t=C.offer(s,"diplomacy")
 assert(C.accept(s,t) and C.resolve(s,t,true))
end
M.step(s,4)
assert(not M.player_escalate(s,"AL","U1",{confirm=true}))
assert(not M.player_mobile(s,"VA02","relocate",2,true))
local r=assert(M.player_mobile(s,"U2","relocate",2,true))
s=reload(s);wait(s,r)
assert(s.networks.AL.anchor=="U2" and s.networks.AL.relocations==1 and M.owned(s,"AL")==0)
assert(M.logistics.route(s,"AL","U3").source=="U2")
assert(M.diplomacy(s,"AL","VA","pact"))
M.step(s,4)
local before=s.networks.AL.deliveries
local route=assert(M.player_mobile(s,"VA02","escort",2,true))
assert(M.diplomacy(s,"AL","VA","peace"));wait(s,route)
assert(s.mobile.cancelled==1 and s.networks.AL.deliveries==before and not s.metrics.capture)
print("PASS camp contract, relocation, rank, diplomacy and aborted trade")
M.step(s,4)
local squad=assert(M.player_mobile(s,"U3","escort",2,true))
local stock=s.factions.AL.supply
assert(not M.player_recall(s,squad,false))
assert(M.player_recall(s,squad,true) and not M.player_recall(s,squad,true))
assert(M.committed(s,"AL")==2 and s.factions.AL.supply==stock)
s=reload(s);wait(s,squad)
assert(M.committed(s,"AL")==0 and s.networks.AL.deliveries==before and s.mobile.cancelled==2)
print("PASS delayed squad recall without duplicated delivery or refund")

local networks={"AN","SC","MX","AL","WR","VB"}
s=M.new({mobile_hq=networks,mobile_ai=true,seed=901})
for i=1,12 do
 M.step(s,120)
 for fid,h in pairs(s.networks) do
  assert(M.owned(s,fid)==0 and h.anchor and not s.nodes[h.anchor].owner)
  assert(s.factions[fid].state=="active" and h.contracts>0 and h.deliveries>0)
 end
end
M.step(s,20)
assert(not s.metrics.capture and not s.metrics.dispersed and s.metrics.skirmish_resolved>0)
for _,r in pairs(s.relations) do assert(r.status~="war") end
print("PASS 365 days, six mobile headquarters, zero captures or collapses")
print("TOTAL NETWORK 3 PASS")
