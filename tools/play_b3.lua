-- Local synthetic field exercises. Start in the project root. No CET or client.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;"..package.path
local M=require("core")
local U=require("ngd_front_menu")
local P=require("ngd_persistence")
local Road=require("ngd_convoy_menu")
local function input()
 io.write("> ");io.flush()
 local answer=io.read("*l") or "q"
 return (answer:gsub("^\239\187\191",""):match("^%s*(.-)%s*$"))
end
local function choose()
 print("\nNIGHT CITY  /  GANG DOMINION     B4     Автономная симуляция")
 print("1   Ночная улица. Враждебный патруль, охота или ограбление")
 print("2   Стычка Valentinos и 6th Street. Ви решает, вмешаться ли")
 print("3   Реле-9. Штурм штаба Maelstrom с бойцами Valentinos")
 print("4   Реле-9. Укреплённый штаб, Ви действует в одиночку")
 print("5   Реле-9. Ослабленный последний штаб, риск распада Maelstrom")
 print("6   Высота. Штурм штаба BARGHEST, наземный резерв и AV")
 print("7   Высота. Ви командует отрядом и вызывает подкрепление")
 print("8   Реле-9. Ви командует отрядом, резерв прибывает на машинах")
 print("9   Реле-9. Бой за снабжение Maelstrom перед штурмом")
 print("10  Высота. Бой за снабжение BARGHEST перед штурмом")
 print("l   Загрузить учебный бой     q   Выход")
 local k=input()
 if k=="l" then
  local data,why=P.load(M,".local","b3_exercise")
  if not data then print(why) end
  return data
 end
 if k=="q" then return false end
 if k=="9" or k=="10" then
  local id=k=="9" and "ML" or "BG"
  local s=M.new{ai=false,npc_cap=12,tactical_level=3,seed=71}
  local ship=assert(M.logistics.dispatch(s,id,id.."01",16,true))
  print("К штабу идёт фургон с 16 ед. снабжения. 1 — перехватить, 2 — сопроводить, q — вернуться")
  local mode=input()
  if mode~="1" and mode~="2" then return end
  assert(M.enter_convoy(s,ship,mode=="1" and "intercept" or "escort",Road.context(M.convoys.list(s)[1])))
  return s
 end
 if not k:match("^[1-8]$") then return end
 local command=k=="7" or k=="8"
 local air=k=="6" or k=="7"
 local s=M.new({ai=false,seed=os.time()%2147483645+1,threat_level=3,npc_cap=command and 12 or air and 9 or 6,tactical_level=3})
 if k=="1" then
  local c=U.context("TC02")
  -- Each standalone exercise samples a different point in the 3/4-event
  -- rotation. In a campaign the director keeps its own persistent serial.
  s.threats.serial=s.threats.rng%12
  s.player.personal_cash=65;s.player.profiles.TC.rep=-80
  c.implant_value=1;c.street_risk=.95;c.night=true
  for i=1,720 do
   if M.street(s,c,5) then print("До встречи прошло "..i*5 .." с активного времени");return s end
  end
  print("Патруль не заметил Ви.");return
 end
 local o
 if k=="2" then o=assert(M.begin(s,"VA","6S02"))
 else
  print("Подтвердить учебный штурм? В кампании начнётся война. 1 — да")
  if input()~="1" then return end
  if k=="5" then
   print("Разрешить полный разгром Maelstrom в этой симуляции? 1 — да")
   if input()~="1" then return end
   M.fixture_weaken(s,"ML","TC")
  end
  local job=assert(M.career.offer_entry(s,"VA"))
  assert(M.career.accept(s,job) and M.career.resolve(s,job,true))
  if command then
   for i=1,5 do
    local duty=assert(M.career.offer(s,"service"))
    assert(M.career.accept(s,duty) and M.career.resolve(s,duty,true))
   end
  end
  o=assert(M.player_escalate(s,"VA",air and "BG01" or "ML01",{confirm=true,mode=command and "squad" or k=="4" and "solo" or "participate",
   scenario=air and "aerie" or "relay9",allow_extinction=k=="5"}))
 end
 repeat M.step(s) until o.elapsed>0
 assert(M.enter_battle(s,o.id,U.context(o.node)))
 return s
end
local function play(s)
 print("Каждое решение занимает ход. Взлом на ход выводит защитника из борьбы за цель.")
 print("Дым прикрывает следующее действие. Стрельба и рывок выдают позицию.")
 while s.front do
  local lines,buttons=U.draw(M,s)
  print("\n"..table.concat(lines,"\n"))
  for n,b in ipairs(buttons) do print(string.format("%2d   %s",n,b.label)) end
  print("s   Сохранить учебный бой     q   Выход без сохранения")
  local k=input()
  if k=="q" then return false end
  if k=="s" then
   local saved,err=P.save(M,".local","b3_exercise",s)
   print(saved and "Сохранено в .local" or err)
  elseif buttons[tonumber(k)] then
   local c=s.front.kind=="convoy" and Road.resume(s.front) or U.context(s.front.node)
   local report,err=M.battle_turn(s,buttons[tonumber(k)].cmd,c)
   if not report then print(err) end
  end
 end
 local report=s.last_battle
 if report then
  print(U.summary(report))
  if report.kind=="convoy" then
   while s.logistics.in_transit[report.source] do M.step(s) end
   local r=s.logistics.receipts[report.source]
   local level,missing=M.fleet.defense(s,r.faction,r.target)
   print(string.format("В штаб дошло %d. Недостача %d. Уровень дефицита %d/2.",r.received,missing,level))
   print("1 — вступить в Valentinos и объявить войну для учебного штурма. Любая другая клавиша — закончить.")
   if input()~="1" then return true end
   local job=assert(M.career.offer_entry(s,"VA"))
   assert(M.career.accept(s,job) and M.career.resolve(s,job,true))
   local o=assert(M.player_escalate(s,"VA",r.target,{confirm=true,mode="participate",
    scenario=r.faction=="BG" and "aerie" or "relay9"}))
   repeat M.step(s) until o.elapsed>0 or o.status~="active"
   assert(M.enter_battle(s,o.id,U.context(o.node)))
   return play(s)
  end
  local op=s.completed[report.source]
  if op and op.raid then
   print("Волн обороны "..op.waves.defense.."   Расход снабжения на волны "..op.reinforcements.supply)
   for _,t in ipairs(op.raid.transports or {}) do
    print(string.format("%s   %s   %d чел.   %s   Расходы %d / %d",t.faction,t.original,
     t.units,t.state=="landed" and (t.diverted and "дошли пешком" or "прибыли") or "отозваны",t.cash,t.supply))
   end
   if op.status=="won" then
    print("Началась стабилизация. До её окончания доход недоступен.")
    M.step(s,8);print("Владелец после стабилизации "..tostring(s.nodes[op.node].stable_owner))
   end
  end
 end
 return true
end
while true do
 local s=choose()
 if s==false or s and not play(s) then break end
end
