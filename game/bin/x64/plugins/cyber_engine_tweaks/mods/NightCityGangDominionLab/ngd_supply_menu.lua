-- UI for a synthetic loading yard. No CET spawn or world coordinates.
local U={}
local C=require("ngd_career")
local function yard(node,id,site)
 local c=require("ngd_front_menu").context(node)
 c.order=id;c.session_id="lab_depots";c.player_in_vehicle=false
 c.lab_depot_verified=true;c.lab_cleanup_verified=true
 if site then c.corp_clear=true;c.corp_story="before";c.existing_guards=0 end
 return c
end
function U.context(row)return yard(row.node,row.id,row.site) end
function U.resume(b)
 local c=yard(b.node,b.source,b.storage.site)
 c.corp_story=b.story
 return c
end
local names={mobilize="сбор ремонтной группы",repair="подготовка",waiting="ожидание машины или снабжения",
 in_transit="в пути",restored="доставлено",cancelled="отменено",disrupted="доставка сорвана",expired="время вышло",
 superseded="дефицит уже закрыт",saturated="запас полон, груз не принят",reopened="маршрут открыт",replacement="выслан резерв",
 departed="рейс отправлен",loot="похищен груз",wreck="груз уничтожен"}
-- Give the convoy time to reach the fort while V's force travels.
-- Membership and a declaration of war require separate player choices.
local function fronts(M,s,text,button)
 local member=s.player.member
 local can_join=false
 for _,fid in ipairs({"BG","ML"}) do
  local node=fid.."01"
  local level,missing=M.fleet.defense(s,fid,node)
  local title=fid=="BG" and "Высота" or "Реле-9"
  local o=M.conflict(s,node)
  if (missing>0 or o and o.raid) and s.nodes[node].owner==fid then
   text(string.format("%s   Дефицит %d/2   Не хватает %d ед.",title,level,missing))
   if o and o.raid and o.attacker==member then
    if o.elapsed>0 then
     button("Войти в бой за бастион "..title,function()
      return M.enter_battle(s,o.id,require("ngd_front_menu").context(node))
     end)
    else
     text("Прибытие сил Ви в "..o.arrives.." ч.")
     text(M.protection(s,member,fid) and "Защита слабой фракции исключает перехват её конвоя." or "Проверьте резерв на экране конвоев до боя.")
    end
   elseif not o and member and member~=fid then
    button("Подтвердить войну и штурм "..title.." на стороне "..member,function()
     return M.player_escalate(s,member,node,{confirm=true,mode="participate",scenario=fid=="BG" and "aerie" or "relay9"})
    end)
   elseif not member and not o then can_join=true end
  end
 end
 if can_join and not s.player.active_task then
  button("Учебное вступление в Valentinos для штурма",function()
   local id,err=M.career.offer_entry(s,"VA")
   if not id then return nil,err end
   if not M.career.accept(s,id) then return nil,"Задание недоступно" end
   return M.career.resolve(s,id,true)
  end)
 end
end
function U.board(M,s,text,button)
 local S,q=M.supply,s.supply_ops
 if not q.enabled then
  button("Включить графики поставок, налёты и ответные операции",function()return S.enable(s,true) end);return
 end
 text(string.format("СКЛАДЫ   %d ч   Следующая смена в %d ч   Разведано %d   Налётов %d   Доставок резерва %d",
  s.hour,q.next,q.scouted,q.raided,q.restored))
 fronts(M,s,text,button)
 local ids={}
 for key in pairs(q.responses) do ids[#ids+1]=key end
 table.sort(ids)
 for _,key in ipairs(ids) do
  local r=q.responses[key]
  local label=r.owner.." / "..r.node.." → "..r.target
  text(label.."   "..names[r.stage]..(r.shipment and "   "..r.shipment or not r.finished and "   до "..r.deadline.." ч" or "")
   ..(r.escort and "   Эскорт "..r.escort or ""))
  if not r.site and not r.approved and not r.finished and C.authority(s,4,r.owner) then
   button("Одобрить восстановление "..label.." за 5 и 3 снабжения плюс груз",function()return S.authorize(s,r.id,true) end)
  end
 end
 for i=math.max(1,#q.history-7),#q.history do
  local e=q.history[i]
  text(e.hour.." ч   "..e.owner.." / "..e.node.."   "..names[e.event]..(e.shipment and "   "..e.shipment or ""))
 end
 text("Слежка раскрывает рейс и ослабляет запоры. Налёт возможен до отправки. Нападение повышает розыск компании или снижает репутацию у банды.")
 for _,row in ipairs(S.board(s,M)) do
  local label=row.owner.." / "..row.node
  if row.depart then text(label.."   "..row.depart.." ч   "..row.amount.." ед. → "..row.target) end
  if row.watch then button("Разведать график "..label,function()return M.enter_depot(s,row.id,"watch",U.context(row),true) end) end
  if row.raid then button("Начать налёт "..label..(row.depart and " с обходом ворот" or " через ворота"),
   function()return M.enter_depot(s,row.id,"raid",U.context(row),true) end) end
 end
end
function U.draw(b,text,button,lane)
 local r=b.storage
 text("Склад "..r.owner.." / "..b.node)
 if r.mode=="watch" then
  local next=r.next
  text(string.format("График %d/3   Тревога %d/2   Лимит 10 ходов",r.progress,r.alarm))
  text("Сканируйте "..lane[next]..". Патруль смотрит "..lane[r.patrol].." и смещается "..(r.direction==1 and "вправо" or "влево")..". Под его взглядом растёт тревога.")
  button("Сканировать "..lane[next],"scan");button("Переждать патруль","wait")
 else
  local objective=({gate="Вскрыть ворота слева",cargo="Добраться до груза справа",exit="Выйти через центр"})[r.goal]
  text(objective.." за 18 ходов. Очистите сектор, взломайте охрану или примените дым. Итог засчитывается при выходе.")
  button("Вскрыть ворота","unlock")
  if r.locked then
   text(r.locked.." заблокировал груз. Справа можно взломать замок или сбить его выстрелом.")
   button("Взломать замок","override");button("Сбить замок за 1 патрон","break_lock")
  end
  button("Забрать до 4 ед. в тайник и отойти","loot",{confirm=true})
  button("Подготовить уничтожение до 8 ед. и отойти","wreck",{confirm=true})
  button("Выйти со склада и завершить налёт","extract")
 end
end
return U
