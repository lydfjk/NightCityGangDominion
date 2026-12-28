local D=require("ngd_district")
local W=require("ngd_live_world")
local M=require("core")
local ioWorld,controller,overlay,travel,elapsed,trial,errLast
local guide,checkpoint,profiles,profileError
local owners={ML="Мальстрём",TC="Тигриные когти"}
local ranks={"новобранец","боец","ветеран","командир","заместитель","лидер"}
local function log(msg)
 -- TEST_TRACE
 print("[NGD 0.15.0] "..msg)
end
local function fail(msg)
 guide=nil
 if controller then controller.enabled=false;controller:stop("fault") end
 if errLast~=tostring(msg) then errLast=tostring(msg);log("ERROR "..errLast) end
end
registerForEvent("onTweak",function()
 local ok,rows=pcall(D.profiles,TweakDB)
 if ok then profiles=rows else profileError=tostring(rows) end
end)
registerForEvent("onInit",function()
 ioWorld=W.new({Game=Game,GetSingleton=GetSingleton,IsDefined=IsDefined,NewObject=NewObject,
  TweakDB=TweakDB,TweakDBID=TweakDBID,CName=CName,Vector4=Vector4,EAIAttitude=EAIAttitude,
  gamedataNPCHighLevelState=gamedataNPCHighLevelState,GameTime=GameTime,
  gamemappinsMappinTargetType=gamemappinsMappinTargetType})
 controller=D.new(ioWorld,log)
 controller.profiles=profiles
 log(profiles and "sentries ML TC SC Street weaponDrop=false" or "profiles unavailable "..tostring(profileError))
 elapsed=0
 local ok,err=pcall(function()
  Observe("FastTravelSystem","OnPerformFastTravelRequest",function()
   travel=true;controller:reset(true)
   if checkpoint then checkpoint:reset(true,false) end
  end)
  local function changingArea()
   return travel==true or (trial~=nil and trial.transfer~=nil)
  end
  Observe("LoadingScreenProgressBarController","SetProgress",function(_,v)
   if type(v)~="number" then return end
   if v<1 and not ioWorld.d.loading then
    local moving=changingArea()
    controller:reset(moving)
    if checkpoint then checkpoint:reset(moving,true) end
   end
   ioWorld.d.loading=v<1
   if v>=1 then travel=false end
  end)
  Observe("LoadingScreenProgressBarController","OnUninitialize",function() ioWorld.d.loading=false;travel=false end)
  Observe("PlayerPuppet","OnDetach",function()
   local moving=changingArea()
   controller:reset(moving)
   if checkpoint then checkpoint:reset(moving,false) end
  end)
  Observe("NPCPuppet","OnHit",function(actor,e)
   local seen,why=pcall(controller.hit,controller,actor,e)
   if not seen then fail(why) end
  end)
  -- TEST_HOOK
  checkpoint=require("ngd_checkpoint").new(controller,log,trial~=nil)
  checkpoint:connect(Observe,function()return Game.GetPlayer()end)
 end)
 ioWorld.d.observers=ok
 if not ok then fail(err) end
 log("init schema="..M.VERSION.." observers="..tostring(ok).." test="..tostring(trial~=nil))
end)
registerForEvent("onOverlayOpen",function() overlay=true end)
registerForEvent("onOverlayClose",function() overlay=false end)
local function update(dt)
 if trial then trial:frame(dt) end
 elapsed=elapsed+math.min(dt,1)
 if elapsed<.23 then return end
 local delta=elapsed;elapsed=0
 guide=nil
 if controller.group and controller.group.closing then controller:drain();return end
 local c,why=ioWorld:frame()
 if checkpoint then checkpoint:attach(c,delta,trial and checkpoint.loading and trial:verified(c),why) end
 if trial then
  trial:step(c,why,delta,checkpoint)
  if controller.background and (not trial.bound or trial.expired or trial.transfer) then return end
 end
 controller:update(c,why,delta,overlay==true)
 if not overlay then guide=controller:guidance(c) end
end
registerForEvent("onUpdate",function(dt)
 if not controller or type(dt)~="number" or dt<=0 then return end
 local ok,err=pcall(update,dt)
 if not ok then fail(err) end
end)
registerForEvent("onShutdown",function()
 if controller then controller:stop("shutdown");pcall(controller.drain,controller) end
end)
local states={
 ["attack repelled"]="Атака отбита. Подходит следующая группа.",
 defeated="Отряд выбыл. Захват провалился.",["no personnel"]="Нет смены. Ждём решения штаба.",
 ["external combat"]="Рядом посторонний бой. Группа отходит.",
 ["off deck"]="Боец покинул площадку. Группа отходит.",
 protected="На участке небезопасно. Группа отходит.",
 ["lost contact"]="Контакт потерян. Отряд отходит.",
 incident="Дозор отвечает на нападение. Покиньте проезд.",
 tracking="Мусорщики следят за вами. Уйдите из поля зрения.",
 demand="Вас грабят. Отойдите или ответьте в CET.",
 intimidation="Вам угрожают. Покиньте проезд.",
 evading="Уходите из поля зрения.",escaped="Вы оторвались.",
 ["scav fight"]="Мусорщики атакуют!",["street fight"]="Грабители открыли огонь!",
 paid="Грабители отступили.",
 relief="Ждём подкрепление и снабжение",hold="Подойдите к позиции обороны и удерживайте её",patrol="Дозор в проезде",warning="Вас узнали. Уходите!",clash="Идёт перестрелка",
 clear="Улица свободна",occupied="Рядом задание или посторонний отряд",attaching="Прибывает группа",
 route="Нужен свободный подход за пределами кадра",mobilizing="Группа в пути",["return"]="Дозор опознан"}
local function territoryStatus(s,node)
 local n=s.nodes[node]
 if n.state=="stabilizing" then
  local r=M.territory.requirements(s,node)
  if r.hours>0 then ImGui.Text("Удержание / "..r.hours.." ч. Гарнизон "..n.garrison)
  else ImGui.Text("Закрепление отложено. Гарнизон "..n.garrison) end
  if r.fighter then ImGui.Text("На посту боец "..r.fighter:match("%d+$")) end
  if r.supplies==0 then ImGui.Text("Припасов достаточно.")
  else ImGui.Text("Не хватает припасов "..r.supplies..(r.inbound and " / в пути" or "")) end
  if not r.fighter then
   ImGui.Text("Нет часового. Доход заморожен.")
   ImGui.Text(r.hours>0 and "Штаб проверит резерв к концу удержания." or "Штаб снова проверит резерв в следующую смену.")
  end
  if r.supplies>0 and not r.inbound then ImGui.Text("Штаб проверит запасы при следующей смене.") end
 else
  ImGui.Text("Контроль закреплён. Гарнизон "..n.garrison)
  if n.watch then ImGui.Text("На посту боец "..n.watch.id:match("%d+$")) end
  ImGui.Text("Припасы "..n.stock.."   Доход за все смены "..(n.income_total or 0))
 end
end
local function panel(c)
 local ctrl,s=controller,controller.s
 local p=s.player
 local d=s.district
 local n=s.nodes[d.node]
 local op=M.conflict(s,d.node)
 local patrol=s.mobile.groups[ctrl.patrol]
 local t=p.tasks[p.active_task]
 if checkpoint and checkpoint.current then
  ImGui.Text(checkpoint.status)
  ImGui.Text("NGD сохраняется с новым ручным слотом без отряда.")
 elseif checkpoint and checkpoint.status then ImGui.Text(checkpoint.status)
 else ImGui.Text("Пробная сессия. Загрузка обнуляет прогресс NGD.") end
 if errLast then ImGui.TextWrapped(errLast);return end
 if not ctrl.profiles then
  ImGui.Text("Профили дозора недоступны. Нужен перезапуск игры.")
  return
 end
 if ctrl.background then ImGui.Text("Район живёт без Ви. Встречи выключены.") end
 if not c or not D.inside(c) then
  if ctrl.away and op and op.id==ctrl.away then
   ImGui.Text(ctrl.group and "Бойцы покидают проезд." or "Когти продолжают захват без вас.")
   ImGui.Text("Этап "..op.phase.." из "..op.phases..". Контроль "..math.floor(op.progress).."%")
  elseif n.owner=="TC" and p.member=="TC" and not op then
   ImGui.Text("Промышленный проезд / Тигриные когти")
   territoryStatus(s,d.node)
  elseif ctrl.away and s.completed[ctrl.away] then
   ImGui.Text("Операция завершена. Проезд у Мальстрёма.")
  else
   ImGui.Text("Нужна свободная улица после пролога.")
  end
  ImGui.Text("Нортсайд / грузовая набережная, у крана.")
  return
 end
 if trial and (not trial.bound or trial.expired or trial.transfer or c.player:NGDTestLocked()~=true) then
  ImGui.Text("Испытания приостановлены");return
 end
 ImGui.Text("Промышленный проезд / "..owners[n.owner])
 ImGui.Text(p.member and owners[p.member].." / "..ranks[p.rank] or "Независимый наёмник")
 if p.member then
  local profile=p.profiles[p.member]
  ImGui.Text("Заслуги "..profile.points.."   Репутация "..profile.rep)
 end
 if n.owner~=p.member then
  local danger=(ctrl.group and ctrl.group.incident==n.owner or M.threats.hostile(s,n.owner)) and "Враждебны" or "Соблюдают нейтралитет"
  ImGui.Text(danger.."   Репутация "..p.profiles[n.owner].rep)
 end
 ImGui.Text(states[ctrl.state] or "Нет активной встречи")
 if c.combat or c.slow then return end
 -- TEST_PANEL
 if not ctrl.enabled then
  local returning=ctrl.background and op and op.kind=="territorial" and M.operation_allowed(s,op)
  if returning then ImGui.Text("После выбора закройте CET для участия в бою.") end
  if ImGui.Button(returning and "Вернуться в бой" or "Следить за районом") then
   ctrl.enabled=true;ctrl.ambient=true;ctrl.wait=0
  end
 end
 local danger=s.threats.active
 if danger then
  if ctrl.state=="demand" then
   local cost=danger.incident.quote
   ImGui.Text("Требуют "..cost.." кредитов NGD. У вас "..p.personal_cash)
   if p.personal_cash>=cost and ImGui.Button("Отдать "..cost.." кредитов NGD") then ctrl:answer(c,danger.id,cost) end
   if ImGui.Button("Отказать грабителям") then ctrl:answer(c,danger.id,false) end
  end
  return
 end
 if not p.member and not t and not op and n.owner=="ML" then
  ImGui.Separator()
  ImGui.Text("Тигриные когти / проверка маршрута")
  ImGui.Text("Опознайте двух дозорных Мальстрёма за 72 ч.")
  ImGui.Text("Наблюдайте издали. Стрелять не требуется.")
  if ImGui.Button("Взять задание на вступление") then ctrl:offer(c) end
 elseif t then
  ImGui.Text("До срока "..(t.deadline-s.hour).." ч.")
  if t.stage<3 then
   ImGui.Text("Смотрите на дозор с расстояния до 28 м.")
   ImGui.Text("Опознано "..t.samples.." из 2. Закройте CET.")
   if not ctrl.group and not patrol and ImGui.Button("Возобновить разведку") then
    ctrl.enabled=true;ctrl:request("patrol",c)
   end
  elseif s.hour>t.accepted then
   if ImGui.Button("Передать сведения и вступить в Когти") then ctrl:report(c,{confirm=true}) end
  else ImGui.Text("Вернитесь через 6 игровых часов.") end
 end
 if n.state=="stabilizing" or n.owner=="TC" and not op then
  territoryStatus(s,d.node)
  if not patrol and not ctrl.group and ctrl.enabled and ImGui.Button("Проверить патруль Когтей") then ctrl:request("patrol",c) end
 elseif op then
  if op.kind=="territorial" then
   ImGui.Text(op.phase==1 and "Прорыв. Займите подход." or "Удержание. Прикройте снабжение.")
   ImGui.Text("После боя подойдите к позиции защиты на 12 м.")
   ImGui.Text("Контроль "..math.floor(op.progress).."%")
  else ImGui.Text("Местная стычка. Проезд останется у владельца.") end
 elseif p.member=="TC" and n.owner=="ML" and not ctrl.group then
  if s.factions.TC.cooldown>s.hour then
   ImGui.Text("Когти восстанавливаются. Осталось "..(s.factions.TC.cooldown-s.hour).." ч.")
  elseif not ctrl.confirm then
   if ctrl.denied then ImGui.Text("Нужны свободные бойцы, казна и припасы.") end
   if ImGui.Button("Обсудить захват проезда") then ctrl:assault(c,false) end
  else
   ImGui.Text("Когти против Мальстрёма. Начнётся война.")
   ImGui.Text("Уход не отменит операцию. Удержание 48 ч.")
   if ImGui.Button("Подтверждаю захват. Участвую лично") then ctrl:assault(c,true) end
   if ImGui.Button("Отмена") then ctrl.confirm=nil end
  end
 end
 local eta=op and op.arrives or patrol and patrol.state=="outbound" and patrol.eta
 if eta and eta>s.hour then ImGui.Text("Прибытие через "..(eta-s.hour).." ч. Можно подождать.") end
 if ctrl.enabled then
  ImGui.Separator()
  if not ctrl.group then
   local levels={"отключены","редко","обычно","часто"}
   local level=s.threats.level
   if ImGui.Button("Личные угрозы / "..levels[level+1]) then M.threats.set_level(s,(level+1)%4) end
  end
  if ImGui.Button("Убрать отряд и приостановить встречи") then
   ctrl.ambient=false;ctrl.enabled=false;ctrl:stop("idle")
  end
 end
end
local function hud(h)
 local flags=ImGuiWindowFlags.AlwaysAutoResize + ImGuiWindowFlags.NoTitleBar +
  ImGuiWindowFlags.NoInputs + ImGuiWindowFlags.NoSavedSettings
 ImGui.SetNextWindowPos(30,108,ImGuiCond.Always)
 if ImGui.Begin("##NGDStreetGuide",true,flags) then
  ImGui.Text("НОРТСАЙД   /   "..owners[h.owner])
  if h.phase then
   ImGui.Text((h.phase==1 and "Прорыв" or "Удержание").."   "..h.progress.."%")
   if h.bearing then ImGui.Text(h.bearing.."   /   "..h.meters.." м") end
  elseif not h.stable then
   if h.left>0 then ImGui.Text("Удержать ещё "..h.left.." ч.   Гарнизон "..h.watch)
   elseif h.watch==0 then ImGui.Text("Нет часового. Доход заморожен.")
   else ImGui.Text("Закрепление отложено. Проверьте снабжение.") end
  elseif h.samples then ImGui.Text("Дозорные в поле зрения   "..h.samples.." / 2")
  elseif h.owner=="TC" then ImGui.Text("Проезд под контролем   /   Гарнизон "..h.watch) end
  if states[h.status] then ImGui.Text(states[h.status]) end
 end
 ImGui.End()
end
registerForEvent("onDraw",function()
 if not controller then return end
 if not overlay then
  if guide and controller.enabled then
   local ok,err=pcall(hud,guide)
   if not ok then fail(err) end
  end
  return
 end
 if ImGui.Begin("Война банд  |  Нортсайд##NGD015",true,ImGuiWindowFlags.AlwaysAutoResize) then
  local ok,err=pcall(function() panel(ioWorld:frame()) end)
  if not ok then fail(err) end
 end
 ImGui.End()
end)
return {busy=function() return controller and controller.group~=nil end,
 yieldField=function() if controller then controller:stop("external");controller.wait=30 end end}
