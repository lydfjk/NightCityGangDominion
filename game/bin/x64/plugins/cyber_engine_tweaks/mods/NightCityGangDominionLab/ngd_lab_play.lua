-- Optional synthetic controls for the existing laboratory overlay only.
local Play={}
local Menu=require("ngd_front_menu")
local Corps=require("ngd_corp_menu")
local Road=require("ngd_convoy_menu")
local Depots=require("ngd_supply_menu")
local modes={"participate","solo","squad","delegate"}
local duties={"service","defense","logistics","diplomacy","command","trust","challenge"}
function Play.new(M)
 local nodes={}
 for node in pairs(M.registry.nodes) do nodes[#nodes+1]=node end
 table.sort(nodes)
 return {faction=1,mode=1,node=1,duty=1,nodes=nodes}
end
local context=Menu.context
local function cycle(ui,k,list)
 if ImGui.Button("Cycle "..k.." | "..list[ui[k]]) then
  ui[k]=ui[k]%#list+1;ui.review=nil;ui.extinction=nil
 end
 return list[ui[k]]
end
local function result(ok,err)
 return ok and "Lab action recorded" or tostring(err)
end
local function contact(ui,M,s)
 local p,C=s.player,M.career
 local t=p.tasks[p.active_task or ui.offer]
 if t and t.chain and t.state=="offered" then
  ImGui.Text("Offer: "..t.faction.." / "..t.kind.." / "..t.node)
  if ImGui.Button("Accept contact task") then return result(C.accept(s,t.id)) end
  if ImGui.Button("Decline contact task") then return result(C.decline(s,t.id)) end
 elseif t and t.chain and t.state=="accepted" then
  local g=C.objective(s,t.id)
  ImGui.Text(g.node.." | "..g.objective.." | "..g.stage.."/3 | due "..g.deadline)
  if ImGui.Button("Simulate "..(g.proof or g.objective)) then
   return result(M.observe_assignment(s,{synthetic=true,verified=true,task=g.id,hour=s.hour,
    faction=g.faction,objective=g.objective,proof=g.proof,tick=g.tick,stage=g.stage,
    success=true,secured=true,contested=false,confirm=true},context(g.node)))
  end
  if ImGui.Button("Cancel contact task") then return result(C.cancel(s,t.id)) end
 elseif not p.active_task then
  local fid=p.member or cycle(ui,"faction",M.registry.ids)
  local kind=p.member and cycle(ui,"duty",duties) or "entry"
  ImGui.Text(s.factions[fid].name.." | reputation "..p.profiles[fid].rep.." | points "..p.profiles[fid].points)
  if ImGui.Button("Request "..kind) then
   local id,err=M.interactions.request(s,M,fid,kind)
   ui.offer=id;return result(id,err)
  end
  if p.member and ImGui.Button("Leave "..p.member.." (lose authority)") then return result(C.leave(s)) end
 end
end
local function operation(M,s,o)
 local g=M.objective(s,o.id)
 if not g then return "Authorization expired" end
 ImGui.Text(o.node.." | "..g.goal.." | "..math.floor(g.progress).."% | "..g.seconds.."s")
 if ImGui.Button("Cancel "..o.id) then return result(M.cancel_operation(s,o.id,true)) end
 if s.hour<o.arrives then ImGui.Text("Arrives at hour "..o.arrives);return end
 local c=context(o.node)
 if o.raid then
  if ImGui.Button((o.raid.id=="aerie" and "Высота" or "Реле-9")..". Войти на поле") then return result(M.enter_battle(s,o.id,c)) end
  return
 end
 if o.people then
  local regular,temporary=0,0
  for _,entry in pairs(o.casualties) do
   if entry.wave then temporary=temporary+1 else regular=regular+1 end
  end
  ImGui.Text(string.format("Troops %d vs %d | lost %d permanent / %d temporary",o.attack_alloc,o.defense_alloc,regular,temporary))
  for _,side in ipairs({"attack","defense"}) do
   local group=s.field.leases["detachment:"..o.id..":"..side]
   if group then
    for _,u in ipairs(group.tactical.roster) do
     if o.casualties[u.id] then ImGui.Text(u.id.." | fallen")
     elseif ImGui.Button("Simulate loss "..u.id.." / "..u.role) then
      return result(M.observe_casualty(s,group.id,{synthetic=true,verified=true,confirmed_dead=true,
       operation=o.id,node=o.node,hour=s.hour,phase=o.phase,faction=group.faction,side=side,
       unit=u.id,deployment=group.deployment,tick=math.max(group.tactical.last_tick,(group.loss_tick or 0)+1)},c))
     end
    end
    if ImGui.Button("Recall "..side) then return result(M.field.release(s,group.id)) end
   elseif o[side.."_alloc"]>0 and ImGui.Button("Deploy "..side.." detachment") then
    return result(M.field.detachment(s,M,o.id,side,3,c))
   end
  end
 end
 local side=o.defender and "defense" or "attack"
 local l=s.field.leases["operation:"..o.id..":"..side]
 if o.mode=="solo" and not o.defender then l={id="site:"..o.id,wave=0} end
 if not l then
  if ImGui.Button("Project current wave") then return result(M.field.operation(s,M,o.id,side,4,c)) end
  return
 end
 local e={synthetic=true,verified=true,operation=o.id,node=o.node,hour=s.hour,goal=g.goal,
  phase=o.phase,tick=(o.objective_tick or 0)+1,wave=l.wave}
 if g.task and not g.task_done and ImGui.Button("Simulate "..g.task) then
  e.kind="task";e.task=g.task;e.completed=true
 elseif ImGui.Button("Simulate 1s uncontested") then
  e.kind="zone";e.dt=1;e.held=true;e.contested=false
 elseif l.wave>0 and ImGui.Button("Exit field and continue in strategy") then
  return result(M.field.release(s,l.id))
 else return end
 local report,why=M.observe_operation(s,l.id,e,c)
 return report and o.id.." / "..report.status or why
end
function Play.draw(ui,M,s)
 ImGui.Separator()
 ImGui.Text("Synthetic field controls | no world effects")
 if s.front then
  local lines,buttons=Menu.draw(M,s)
  for _,line in ipairs(lines) do ImGui.Text(line) end
  for _,button in ipairs(buttons) do
   if ImGui.Button(button.label) then
    local c=context(s.front.node)
    if s.front.kind=="corporate" then Corps.context(c,s.front.story) end
    if s.front.kind=="convoy" then c=Road.resume(s.front) end
    if s.front.kind=="depot" then c=Depots.resume(s.front) end
    local value,err=M.battle_turn(s,button.cmd,c)
    if value and value.result then return Menu.summary(value) end
    return result(value,err)
   end
  end
  return
 end
 local picked
 Depots.board(M,s,ImGui.Text,function(label,act)if ImGui.Button(label) then picked=act end end)
 Road.board(M,s,ImGui.Text,function(label,act)if ImGui.Button(label) then picked=act end end)
 Road.management(M,s,ImGui.Text,function(label,act)if ImGui.Button(label) then picked=act end end)
 if picked then return result(picked()) end
 for id,m in pairs(s.missions.board) do
  if m.kind=="escort" and m.state=="offered" and not s.missions.active and (not s.player.member or s.player.member==m.faction)
   and ImGui.Button("Контракт на сопровождение "..m.faction.." → "..m.node) then return result(M.accept_mission(s,id)) end
 end
 if not s.corporate then
  if ImGui.Button("Включить «Войну корпоратов»") then return result(M.corporate.enable(s)) end
 else
  local list=M.corporate.registry.order
  ui.post=ui.post or 1
  if ImGui.Button("Следующий корпоративный объект") then ui.post=ui.post%#list+1 end
  local key=list[ui.post]
  ImGui.Text(Corps.site(s.corporate,key))
  if ImGui.Button("Отправить доход поста конвоем на 24 ч") then return result(M.convoys.company(s,key,true)) end
  Corps.wanted(s.corporate,ImGui.Text)
  if ImGui.Button("Подойти к посту охраны") then return result(M.street(s,Corps.context(context(key)),1)) end
  if ImGui.Button("Пройти по улице (до 2 мин)") then
   for i=1,24 do
    local id,err=M.street(s,Corps.context(context("TC02")),5)
    if id or err then return id or err end
   end
   return "Встреч не было"
  end
 end
 for id,o in pairs(s.active) do
  if o.kind=="skirmish" and o.elapsed>0 and ImGui.Button("Стычка "..o.attacker.." / "..o.defender.." "..o.node) then
   return result(M.enter_battle(s,id,context(o.node)))
  end
 end
 local msg=contact(ui,M,s)
 if msg then return msg end
 local fid=s.player.member
 if not fid then return end
 if s.player.suspended then ImGui.Text("Affiliation suspended during recovery");return end
 for _,o in pairs(s.active) do
  if o.player and o.attacker==fid then return operation(M,s,o) end
 end
 local node=cycle(ui,"node",ui.nodes)
 for id,g in pairs(s.mobile.groups) do
  if g.faction==fid then
   ImGui.Text(id.." | "..g.task.." | "..g.target.." | "..g.state.." | ETA "..g.eta)
   if g.state~="returning" and ImGui.Button("Recall "..id) then return result(M.player_recall(s,id,true)) end
  end
 end
 if s.networks[fid] then
  ImGui.Text("Camp "..s.networks[fid].anchor.." | destination "..node)
  if ImGui.Button("Dispatch escort") then return result(M.player_mobile(s,node,"escort",2,true)) end
  if ImGui.Button("Move camp") then return result(M.player_mobile(s,node,"relocate",2,true)) end
  return
 end
 local mode=cycle(ui,"mode",modes)
 local camp=M.network.at(s,node)
 local owner=camp or s.nodes[node].owner
 local last=camp or owner and M.owned(s,owner,false)==1
 local summary=fid.." -> "..node.." | "..(owner or "vacant").." | "..mode
 ImGui.Text(summary.." | "..s.nodes[node].state)
 if fid==owner then return end
 local key=summary..tostring(last)..s.player.affiliation
 if ui.review~=key then
  if ImGui.Button("Review operation") then ui.review=key end
  return
 end
 ImGui.Text(owner and "Risk: war, losses and operation expenses" or "Risk: losses and operation expenses")
 if last then
  ImGui.Text("Final holding or camp: faction may disband")
  if ui.extinction~=key then
   if ImGui.Button("Authorize disbandment") then ui.extinction=key end
   return
  end
 end
 local site=node=="ML01" and owner=="ML" and "relay9" or node=="BG01" and owner=="BG" and "aerie"
 if site and s.factions[owner].headquarters==node and mode~="delegate"
  and ImGui.Button((site=="relay9" and "Реле-9" or "Высота")..". Подтвердить штурм "..summary) then
  ui.review=nil;ui.extinction=nil
  return result(M.player_escalate(s,fid,node,{confirm=true,mode=mode,scenario=site,allow_extinction=last==true}))
 end
 if ImGui.Button("Confirm "..summary) then
  ui.review=nil;ui.extinction=nil
  return result(M.player_escalate(s,fid,node,{confirm=true,mode=mode,camp=camp,allow_extinction=last and true or false}))
 end
end
return Play
