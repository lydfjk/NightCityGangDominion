-- Synthetic controls only. Route evidence must come from the caller outside this lab.
local U={}
function U.context(row)
 local c=require("ngd_front_menu").context(row.node)
 c.shipment=row.id;c.from=row.from;c.session_id="lab_convoys";c.player_in_vehicle=false
 c.lab_vehicle_control=true;c.lab_route_verified=true;c.lab_drop_verified=true
 c.lab_road_verified=true;c.lab_cleanup_verified=true
 if row.site then
  c.corp_clear=true;c.existing_guards=0;c.corp_story="before"
 end
 return c
end
function U.resume(b)
 return U.context({node=b.node,id=b.source,from=b.road.from,site=b.road.site})
end
function U.draw(b,text,button,lane)
 local r=b.road;local escort=r.mode=="escort"
 if r.tagged and not escort then text("Код из разведсводки снял одну пломбу до перехвата.") end
 text(string.format("%s   %s   Груз %d   Участок %d/3   Фургон %s   До конца боя %d ходов",
  escort and "Сопровождение" or "Перехват",r.faction,r.amount,r.step,lane[r.lane],19-b.turn))
 if escort then
  text("Прочность "..r.hp.."/5. Двигайтесь по полосе фургона. На чётных ходах возможен удар. Дым прикрывает проезд.")
  if r.hit then text("Фургон получил урон "..r.hit) end
  if r.block_route and not r.screen_truck then text("Дорогу перекрыли. Попробуйте проехать под дымом.") end
  button("Провести фургон дальше","drive")
  button("Ремонт +2 (один раз)","repair")
 else
  text("Остановите фургон взломом на его полосе, снимите пломбы и заберите половину груза.")
  text("Пломб "..r.locks.."   "..(r.stop>0 and "До перезапуска "..r.stop or "До смены участка "..(3-r.pace)))
  if r.restart then text("Охрана ускорила запуск. Снятые пломбы не восстановятся.") end
  if r.guard_lock then text("Перехватчик прикрыл замок. Подавите его или дождитесь перезарядки.") end
  button("Заглушить двигатель","stall")
  button("Снять пломбу","unseal")
  button("Забрать груз","seize")
 end
end
function U.board(M,s,text,button)
 local q=s.logistics
 text(string.format("Рейсы   %d ч   В тайнике Ви %d   Перехвачено на маршрутах группировок %d",s.hour,q.cache,q.intercepted))
 text(string.format("Деньги Ви %d   За контракты выплачено %d   Передано своей группировке %d ед.",
  s.player.personal_cash,s.missions.paid,q.unloaded))
 if s.player.member and q.cache>0 then
  local n=math.min(q.cache,math.floor(600-s.factions[s.player.member].supply))
  if n>0 then button("Передать "..n.." ед. в резерв "..s.player.member,function()return M.convoys.unload(s,n,true) end) end
 end
 for _,row in ipairs(M.convoys.list(s)) do
  local sh=M.convoys.find(s,row.id)
  if row.tagged then text("Рейс опознан по разведсводке. Известен код первой пломбы.") end
  if row.recovery then text("Восстановительная колонна "..row.recovery) end
  text(string.format("%s   %s   %s → %s   Груз %d   Прибытие %d ч   Риск %d/3   Эскорт %d%s",
   row.id,row.faction,row.from,row.target,row.amount,row.eta,row.risk,row.guard,row.engaged and "   Бой завершён" or ""))
  if row.blocked then text("Дорога перекрыта. Маршрут будет пересчитан при следующем шаге.") end
  if not row.engaged and not row.blocked then
   for _,mode in ipairs({"escort","intercept"}) do
    if M.convoys.allowed(s,M,sh,mode) then
     button((mode=="escort" and "Сопровождать " or "Перехватить ")..row.id,function()
      return M.enter_convoy(s,row.id,mode,U.context(row))
     end)
    end
   end
   if not row.site and not sh.escort and M.career.authority(s,4,row.faction) then
    button("Назначить 3 бойцов на "..row.id,function()return M.assign_escort(s,row.id,3,true) end)
   end
  end
 end
 for _,ledger in ipairs({q.receipts,q.company_receipts}) do
  local ids={}
  for id,r in pairs(ledger) do if r.hour==s.hour and (r.road or r.site or r.detour or r.relief or r.stranded) then ids[#ids+1]=id end end
  table.sort(ids)
  for _,id in ipairs(ids) do
   local r=ledger[id];local n=r.diverted or r.seized
   text(string.format("%s   %s   Получено %d   Изъято или выдано %d   Потери %d%s",id,r.faction,r.received,n,
    r.amount-r.received-n,r.cancelled and "   Рейс отменён" or r.stranded and "   Дорога закрыта" or ""))
  end
 end
end
function U.management(M,s,text,button)
 local member=s.player.member
 local function status(id)
  local f=M.fleet.status(s,id)
  text(string.format("%s   Машины %d/%d   AV %d/%d   В пути %d   На базе в обслуживании %d%s",id,
   f.ground,f.capacity.ground,f.av,f.capacity.av,f.on_road,f.returning,f.next_ready and "   Готовность в "..f.next_ready.." ч" or ""))
  return f
 end
 for _,id in ipairs(M.registry.ids) do
  local node=s.factions[id].headquarters
  local grade,missing=M.fleet.defense(s,id,node)
  if grade>0 then text(string.format("%s   Снабжение штаба нарушено   Дефицит %d/2   Не хватает %d ед.",id,grade,missing)) end
 end
 if member then
  local f=status(member)
  if M.career.authority(s,4,member) then
   if f.purchase_due then text("Новая машина ожидается в "..f.purchase_due.." ч")
   elseif not f.expanded then
    button("Заказать машину через 24 ч за 45 денег и 15 ед. снабжения",function()return M.fleet.purchase(s,true) end)
   end
   button(f.hold==0 and "Оставить машину для подкреплений" or "Вернуть резервную машину в снабжение",
    function()return M.fleet.reserve(s,1-f.hold,true) end)
   if f.repairable then button("Срочный ремонт за 5 денег и 2 ед. снабжения",function()return M.fleet.repair(s,f.repairable,true) end) end
   if f.freight>0 and not s.networks[member] then
    button("Доставить 12 ед. в штаб "..member,function()return M.supply_bastion(s,12,true) end)
   end
  end
 end
 for _,row in ipairs(M.convoys.list(s)) do
  local plan=M.convoys.preview(s,row.id)
  if row.site then status(row.faction) end
  if row.relief then text(row.id.."   Снабжение бастиона "..row.target) end
  if row.detour then text(row.id.."   Объезд"..(row.detour=="blocked" and " из-за перекрытия" or row.detour=="precaution" and " по решению диспетчера" or "")) end
  if plan then
   button(string.format("Объезд %s   %s   Прибытие %d ч%s",row.id,table.concat(plan.path," → "),plan.eta,
    row.site and "   Цена 2 ед. оператора" or ""),function()return M.reroute_convoy(s,row.id,true) end)
  end
 end
end
return U
