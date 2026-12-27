-- Shared Russian controls for the standalone campaign and the synthetic overlay.
local R=require("ngd_corp_registry")
local U={}
function U.context(c,story)
 c.player_in_vehicle=false;c.corp_clear=true
 if R.sites[c.node_id] then c.corp_story=story or "before";c.existing_guards=0 end
 return c
end
function U.site(w,key)
 local a,p=w.sites[key],R.sites[key]
 return string.format("%s  ·  %s  ·  охрана %d/%d%s%s",R.companies[a.operator].name,p.name,a.guards,p.capacity,
  a.contract>0 and "  ·  контракт ещё "..(a.contract-w.hour).." ч" or "",
  a.offline>0 and "  ·  простой ещё "..(a.offline-w.hour).." ч" or "")
end
function U.wanted(w,text)
 local count=0
 for _,id in ipairs(R.ids) do
  local f=w.companies[id]
  if f.heat>0 then
   count=count+1
   text(string.format("%s  ·  розыск %d/5  ·  %s через %d ч  ·  дело закроют через %d ч  ·  запас %d",
    R.companies[id].name,f.heat,f.waves%2==0 and "агенты" or "наёмники",
    math.max(0,math.max(f.due,w.cooldown)-w.hour),f.expires-w.hour,f.supply))
  end
 end
 if count==0 then text("Активных заказов на Ви нет.") end
end
function U.draw(w,b,text,button)
 local p=R.companies[b.company]
 if b.mode=="hunt" then
  text(string.format("%s  ·  охота №%d  ·  %s",p.name,b.wave,b.team=="agents" and "агенты" or "наёмники"))
  text("Отбейте нападение или используйте дым и скройтесь на следующем ходу.")
  button("Оторваться от преследования","escape")
  return
 end
 text(U.site(w,b.node))
 local function decision(label,action,sponsor)
  button(label,action,{company=b.company,site=b.node,sponsor=sponsor,confirm=true})
 end
 if b.mode=="post" then
  text("Охрана на дежурстве. Первый выстрел запустит охоту на Ви.")
  decision("Открыть огонь по "..p.name.." в одиночку","strike")
  decision("Атаковать "..p.name.." вместе с "..R.companies[p.rival].name,"strike",p.rival)
 elseif b.mode=="raid" then
  text("Справа подключитесь к терминалу. Слева можно сначала отключить вызов резерва.")
  button("Отключить связь охраны","cut")
  button("Подключиться к терминалу","link")
 else
  text("В центре выберите результат налёта. Для передачи поста нужны живые союзники и полная зачистка.")
  decision("Стереть досье Ви у "..p.name,"erase")
  decision("Остановить поставки на сутки","sabotage")
  if b.sponsor then decision("Передать охрану "..R.companies[b.sponsor].name,"transfer",b.sponsor) end
 end
 if b.cut then text("Резерв не придёт.") elseif b.backup then text("Резерв уже прибыл.") end
end
return U
