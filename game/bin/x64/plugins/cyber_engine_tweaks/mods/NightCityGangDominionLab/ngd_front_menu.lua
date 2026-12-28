-- The terminal and the lab overlay share one view and the same legal decisions.
local U={}
local lane={left="слева",center="в центре",right="справа"}
local roles={standard="стрелок",heavy="тяжёлый",elite_max_tier="перехватчик",elite_implant_tier="штурмовик с имплантом",
 netrunner="нетраннер",scout="разведчик",support="поддержка",veteran="ветеран",command_guard="охрана штаба"}
local objective={gate="Открыть ворота. Слева тихий обход, в центре прорыв под тревогу",
 isolate="Отсоединить вход реле слева",link="Переключить антенну справа и заглушить связь",
 coolant="Перекрыть охлаждение справа",generator="Остановить генератор в центре или забрать припасы слева",
 key="Забрать ключ слева",antenna="Подключить антенну справа",transfer="Передать управление в центре. Нейтрализуйте охрану штаба"}
local stages={warning="Предупреждение",tracking="За Ви следят",pursuit="Погоня",demand="Вымогательство",combat="Бой"}
local aerie={gate="КПП. Обойти слева или прорваться по центру",
 isolate="Изолировать правый канал радара",link="Подключить помехи слева",
 coolant="Открыть отсек наведения слева",generator="Отключить маяк AV в центре или забрать припасы слева",
 key="Забрать карту доступа справа",antenna="Разблокировать диспетчерскую слева",
 transfer="Отключить командный узел в центре. Нейтрализуйте охрану штаба"}
local transport={av="AV",ground="автомобиль",foot="пешком"}
local orders={pressure="подавление",intercept="перехват",interfere="помехи взлому",engage="огонь",
 cutoff="срыв взаимодействия",guard_lane="смена позиции охраны",secure_cargo="блокировка груза",
 screen_truck="прикрытие фургона",block_route="блокировка дороги",restart="перезапуск двигателя",guard_lock="охрана замка",
 burst_move="рывок с имплантом",reposition="смена позиции",search="поиск",track="слежение",brace="усиление укрытия",
 take_cover="уход в укрытие",regroup="перегруппировка",reload="перезарядка",hold="удержание",support="прикрытие"}
local variants={patrol_challenge="Патруль требует остановиться",district_warning="Группировка требует покинуть район",
 patrol_intercept="Патруль перекрыл улицу",scav_tracking="Мусорщики идут по следу",
 scav_intercept="Мусорщики перехватывают Ви",scav_ambush="Засада Мусорщиков",
 street_robbery="Уличное ограбление",street_intimidation="Бандиты окружили Ви",street_ambush="Уличная засада"}
local function fighter(g,u)
 local order=orders[u.last_action]
 local label=order and ("  /  "..order..(u.aimed_at_v and " против Ви" or u.partner and " "..u.partner or "")) or ""
 return string.format("%s %s %s, %d ОЗ%s%s%s",g.faction or "Улица",roles[u.role],lane[u.lane],u.hp,
  u.cover and ", укрытие" or "",u.jammed and ", помехи" or "",label)
end
function U.context(node)
 local site=node=="ML01" or node=="BG01"
 return {free_roam=true,dialogue=false,cutscene=false,apartment=false,prologue_done=true,player_alive=true,scene_verified=true,
  quest_protected=false,safe_zone=false,native_encounter=false,loading=false,paused=false,
  fast_travel=false,menu_open=false,in_combat=false,geo_verified=true,lab_geometry=true,node_id=node,
  lab_spawn_verified=true,spawn_out_of_view=true,spawn_navmesh_verified=true,spawn_quest_clear=true,
  lab_sector_loaded=true,lab_vehicle_control=site,lab_route_verified=site,lab_drop_verified=site,
  lab_cleanup_verified=site,lab_road_verified=site,lab_air_verified=node=="BG01",lab_landing_verified=node=="BG01"}
end
function U.draw(M,s)
 local b=M.battle(s)
 if not b then return {},{} end
 local lines,choices={},{}
 local function text(str)lines[#lines+1]=str end
 local function button(label,k,arg)
  local cmd=M.battle_option(s,k,arg)
  if cmd then choices[#choices+1]={label=label,cmd=cmd} end
 end
 local v=b.v
 text(string.format("Ход %d   Ви %s   ОЗ %d   Патроны %d/6   Аптечки %d   Дым %d",b.turn+1,lane[v.lane],v.hp,v.ammo,v.meds,v.smoke))
 text((v.cover and "В укрытии" or "На открытом месте")..(v.pinned and "   Под подавлением. Урон Ви снижен." or ""))
 if b.kind~="ambush" or b.stage=="combat" then
  if b.received and b.received>0 then text("Получено урона за ход "..b.received) end
  if b.interrupted then text("Огонь сорвал лечение. Аптечка сохранена.") end
  if v.counter then text("Нетраннер заблокировал взлом.") end
 end
 if v.hack>0 then text("До восстановления взлома осталось ходов "..v.hack) end
 if b.cutoff then text(b.cutoff.." сорвал действие Ви на открытом месте. Займите укрытие или используйте дым.") end
 if b.evaded then text(b.evaded.." ушёл с линии атаки. Имплант перезаряжается.") end
 if b.screened then text(b.screened.." прикрыл раненого и принял выстрел на себя.") end
 if v.obscured then text("Ви скрыт. Осталось действий "..(v.blackout or 1)..". Выстрел или рывок выдаст позицию.") end
 if b.phase then
  text(string.format("Оборона   Дефицит %d/2   Не хватает %d ед.   Готово машин %d   AV в парке %d   У атакующих машин %d",
   b.shortage,b.missing,b.reserve.ground,b.reserve.av,b.vehicles.ground))
  if b.shortage>0 then text("Дополнительное ожидание резерва, ходов "..b.supply_delay..(b.shortage==2 and ". Недоступны AV и вторая элитная специализация." or "")) end
  local g=b.objective
  local air=b.kind=="aerie"
  text(string.format((air and "Высота" or "Реле-9").."   Фаза %d/4   Цель %d/%d   Тревога %d   Проверка резерва через %d ходов",
   b.phase,g.index,g.total,g.alarm,math.max(0,g.next_wave-s.active[b.source].raid.phase_turn)))
  text((air and aerie or objective)[g.action])
  if g.alarm==0 and b.phase==3 then text("Без тревоги отключение даст три скрытых действия в штабе.") end
  for n=b.transport_count,math.max(1,b.transport_count-3),-1 do
   local t=s.active[b.source].raid.transports[n]
   if t.finished==b.turn and t.scene==b.id then
    text(t.faction.."   "..transport[t.mode]..(t.state=="landed" and "   Подкрепление на позиции" or "   Вызов отменён"))
   end
  end
  if b.cut then text(air and "Маяк отключён. Высадка AV невозможна." or "Подача питания отключена. Резерв задерживается.") end
  for _,side in ipairs({"defense","attack"}) do
   local t=b.arrivals[side]
   if t then
    text(string.format("%s   %s   %d бойцов %s   %s   До прибытия %d",
     side=="defense" and "Враг" or "Свои",transport[t.mode],t.units,lane[t.lane],
     t.state=="unloading" and "высадка" or t.diverted and "обход" or t.delayed and "задержка" or "в пути",t.eta))
    if side=="defense" then button("Задержать транспорт на два хода взломом","disrupt",{trip=t.id}) end
   end
  end
  for _,to in ipairs({"left","right"}) do
   button("Вызвать подкрепление "..lane[to].." за счёт фракции","reinforce",{lane=to,confirm=true})
  end
  button("Обойти ворота","use",{object="gate",choice="bypass"})
  button("Прорваться и поднять тревогу","use",{object="gate",choice="force"})
  button((air and "Отключить маяк AV" or "Отключить питание резервов").." и восстановить взлом","use",{object="generator",choice="cut"})
  button("Пополнить аптечки и дым","use",{object="generator",choice="salvage"})
  if not g.choice then button("Выполнить цель","use",{object=g.action}) end
 elseif b.kind=="depot" then
  require("ngd_supply_menu").draw(b,text,button,lane)
 elseif b.kind=="convoy" then
  require("ngd_convoy_menu").draw(b,text,button,lane)
 elseif b.kind=="corporate" then
  require("ngd_corp_menu").draw(s.corporate,b,text,button)
 elseif b.kind=="clash" then
  text("Стычка "..b.attack.faction.." и "..b.defense.faction.."   "..(b.assist and "Ви помогает "..b[b.assist].faction or "Ви наблюдает"))
  button("Наблюдать","watch")
  for _,side in ipairs({"attack","defense"}) do
   button("Помочь "..b[side].faction.." (−3 к репутации у противника)","assist",{side=side,confirm=true})
  end
 else
  text(stages[b.stage].."   "..variants[b.variant]..(b.stage~="combat" and "   До атаки при бездействии "..b.warning or ""))
  if b.stage=="pursuit" then text("Оставайтесь вне поля зрения. Скрытность "..b.unseen.."/4") end
  button("Переждать","wait")
  button("Уйти по требованию","withdraw")
  button("Скрыться из виду","hide")
  button("Бежать","flee")
  button("Спровоцировать бой","fight")
  if b.quote then button("Заплатить "..b.quote,"pay",{amount=b.quote,confirm=true}) end
  button("Отказать","refuse")
 end
 for _,side in ipairs({"attack","support","defense","rearguard"}) do
  local g=b[side]
  if g then
   for _,u in ipairs(g.units) do
    if u.hp>0 and not u.left then
     local name=u.id.." "..fighter(g,u)
     text(name)
     if (side=="attack" or side=="support")==(b.assist=="defense") then
      local label=(g.faction or "").." "..u.id
      button("Огонь по "..label,"fire",{target=u.id})
      button("Рывок к "..label,"rush",{target=u.id})
      button("Взломать "..label,"hack",{target=u.id})
     end
    end
   end
  end
 end
 for _,to in ipairs({"left","center","right"}) do
  if to~=v.lane then button("Занять позицию "..lane[to],"move",{lane=to}) end
 end
 button("Укрыться","cover");button("Перезарядить","reload")
 button("Поставить дымовую завесу","smoke");button("Лечиться","heal")
 button(b.phase and "Отступить и проиграть штурм" or "Выйти из сцены","leave",{confirm=true})
 return lines,choices
end
function U.summary(r)
 local names={v_down="Ви выведен из боя",repelled="Нападение отбито",escaped="Ви ушёл от преследования",
  spotted="Разведка сорвана",schedule="График раскрыт",looted="Груз в тайнике",wrecked="Груз уничтожен",
  escorted="Дорога пройдена",breached="Охрана прорвана",intercepted="Груз перехвачен",convoy_escaped="Конвой ушёл",
  transfer="Охрана перешла к союзнику",erase="Досье Ви стёрто",sabotage="Поставки остановлены на сутки",
  expired="Встреча закончилась",cancelled="Операция отменена",interrupted="Сцена прервана",
  paid="Требование оплачено",secured="Бастион захвачен",withdrawn="Отход",attack="Победа атакующих",defense="Победа защитников"}
 local info=r.road and string.format("   Изъято %d. Расчёт на %d ч",r.road.seized,r.road.eta) or ""
 if r.storage and r.storage.depart then
  info=string.format("   Отправка в %d ч   %d ед. → %s",r.storage.depart,r.storage.amount,r.storage.target)
 elseif r.storage and r.storage.lost then info="   "..r.storage.lost.." ед." end
 return string.format("%s   Ходов %d   Потери %d / %d   ОЗ Ви %d",names[r.result] or r.result,r.turns,r.losses.attack,r.losses.defense,r.hp)..info
end
return U
