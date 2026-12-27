-- No connection to game saves. The campaign uses its own A/B journal.
package.path="game/bin/x64/plugins/cyber_engine_tweaks/mods/NightCityGangDominionLab/?.lua;"..package.path
local M=require("core")
local P=require("ngd_persistence")
local U=require("ngd_front_menu")
local C=require("ngd_corp_menu")
local R=M.corporate.registry
local Road=require("ngd_convoy_menu")
local Depot=require("ngd_supply_menu")
local depots=arg and arg[1]=="depots"
local dedicated=depots or arg and arg[1]=="convoys"
local routes=dedicated
local journal_id=depots and "depot_campaign" or dedicated and "road_campaign" or "corporate_wars"
local s=M.new{corporate=true,supply_war=depots,npc_cap=dedicated and 16 or 8,tactical_level=dedicated and 3 or 2,mobile_ai=dedicated==true}
local function input()
 io.write("> ");io.flush()
 local a=io.read("*l") or "q"
 return (a:gsub("^\239\187\191",""):match("^%s*(.-)%s*$"))
end
local function context(node,story)
 if s.front and s.front.kind=="convoy" then return Road.resume(s.front) end
 if s.front and s.front.kind=="depot" then return Depot.resume(s.front) end
 if s.front and s.front.phase then return U.context(node) end
 return C.context(U.context(node),story)
end
local function walk()
 for _=1,24 do
  local id,why=M.street(s,context("TC02"),5)
  if id then return end
  if why then print(why);return end
 end
 print("На улице спокойно.")
end
local function map()
 print("\nВОЙНА КОРПОРАТОВ   /   автономная кампания   /   "..s.hour.." ч")
 C.wanted(s.corporate,print)
 for i,key in ipairs(R.order) do print(string.format("%2d   %s",i,C.site(s.corporate,key))) end
 print("Число — посетить объект. Осмотр безопасен до первого выстрела.")
 print("c   Дорожные конвои и снабжение     d   Склады и графики")
 print("t   6 игровых часов и выход на улицу     w   Улица сейчас     j   Журнал")
end
local function board()
 local buttons={}
 local function button(label,run)
  buttons[#buttons+1]=run;print(string.format("%2d   %s",#buttons,label))
 end
 if depots then
  Depot.board(M,s,print,button)
  print("t   Пропустить 6 ч     d   Конвои     c   Посты и розыск")
  return buttons
 end
 print("\nКОНВОИ   /   автономная кампания   /   "..(s.player.member or "Ви работает самостоятельно"))
 print("d   Склады и графики")
 Road.board(M,s,print,button)
 Road.management(M,s,print,button)
 if not s.missions.active then
  for _,fid in ipairs(M.registry.ids) do
   for id,m in pairs(s.missions.board) do
    if m.kind=="escort" and m.state=="offered" and fid==m.faction and (not s.player.member or s.player.member==fid) then
     button("Контракт "..fid.." → "..m.node.."   Доставить минимум 6 из 12, награда 25",function()return M.accept_mission(s,id) end)
    end
   end
  end
 end
 for _,key in ipairs(R.order) do
  if not s.logistics.freight[key] then
   button("Отправить доход за 24 ч   "..C.site(s.corporate,key),function()return M.convoys.company(s,key,true) end)
  end
 end
 if dedicated and s.hour==0 and not s.player.member and not s.player.active_task then
  button("Учебная карьера командира Aldecaldos (вступление и 5 заданий службы)",function()
   local function complete(id)
    if not id or not M.career.accept(s,id) then return end
    return M.career.resolve(s,id,true)
   end
   if not complete(M.career.offer_entry(s,"AL")) then return nil,"Нет допуска" end
   for i=1,5 do if not complete(M.career.offer(s,"service")) then return nil,"Служба прервана" end end
   return true
  end)
 end
 print("t   Пропустить 6 ч. Новые рейсы группировок появляются каждые сутки.   c   Посты и розыск")
 return buttons
end
local function journal()
 local h=s.corporate.history
 local names={attack="нападение Ви",agents="высланы агенты",mercs="высланы наёмники",expired="заказ закрыт",
  clash="стычка",transfer="смена охраны",returned="возврат поста",sabotage="срыв поставок",erase="досье удалено"}
 for i=math.max(1,#h-11),#h do
  local e=h[i]
  print(e.hour.." ч   "..R.companies[e.company].name.."   "..names[e.kind]..
   (e.other and " / "..R.companies[e.other].name or "")..(e.site and "   "..R.sites[e.site].name or ""))
 end
end
while true do
 local buttons
 if s.front then
  local lines
  lines,buttons=U.draw(M,s)
  print("\n"..table.concat(lines,"\n"))
  for i,b in ipairs(buttons) do print(string.format("%2d   %s",i,b.label)) end
 elseif routes then buttons=board()
 else map() end
 print("s   Сохранить     l   Загрузить     q   Выйти без сохранения")
 local k=input()
 local i=tonumber(k)
 if k=="q" then break
 elseif k=="s" then
  local saved,why=P.save(M,".local",journal_id,s)
  print(saved and "Сохранено в .local" or why)
 elseif k=="l" then
  local saved=P.load(M,".local",journal_id)
  if saved and saved.corporate then
   s=saved
   if s.front then depots=s.front.kind=="depot" or s.front.phase~=nil;routes=depots or s.front.kind=="convoy" end
  else print("Нет сохранённой кампании.") end
 elseif s.front then
  if buttons[i] then
   local r,why=M.battle_turn(s,buttons[i].cmd,context(s.front.node,s.front.story))
   if not r then print(why) elseif r.result then print(U.summary(r)) end
  end
 elseif k=="d" then depots=not routes or not depots;routes=true
 elseif k=="c" then routes=not routes;depots=false
 elseif routes then
  if k=="t" then M.step(s)
  elseif buttons[i] then
   local ok,why=buttons[i]()
   if not ok then print(why or "Рейс недоступен") end
  end
 elseif k=="j" then journal()
 elseif k=="w" then walk()
 elseif k=="t" then M.step(s);walk()
 elseif R.order[i] then
  local id,why=M.street(s,context(R.order[i]),1)
  if not id then print(why or "Нет доступной смены охраны.") end
 end
end
