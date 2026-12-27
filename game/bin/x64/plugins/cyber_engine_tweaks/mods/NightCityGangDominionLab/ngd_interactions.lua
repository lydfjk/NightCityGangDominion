-- Short original Russian prototypes for 11 faction interaction branches. No canonical dialogue.
local J={}
local rows={
 ML={"Пойми, что здесь ценят навыки, а не обещания.","Проверь цепочку поставок компонентов.", "Держи свою ячейку на связи."},
 TC={"Репутация здесь строится на выполненной работе.","Верни потерянный товар через посредника.", "Не подводи тех, кто отвечает за квартал."},
 VA={"Слово весит столько, сколько дела за ним.","Помоги защитить местных торговцев.", "Помни, кому ты дал обещание."},
 ["6S"]={"Нам нужны люди, которые держат порядок в группе.","Проверь, дошла ли партия снабжения.", "Действуй по согласованной задаче."},
 AN={"Покажи, что выдержишь нагрузку и не сорвёшь работу.","Пройди испытание на выносливость в симуляции.", "Распределяй силу, а не трать её зря."},
 VB={"Не всякая информация должна стать общим достоянием.","Подтверди подлинность сообщения.", "Соблюдай правила связи группы."},
 MX={"Здесь никто не должен оставаться без поддержки.","Помоги обеспечить безопасность встречи.", "Не превращай защиту людей в личную войну."},
 SC={"У сделки есть цена. Работа сначала, доля после.","Разбери список условных запасов и найди недостачу.", "Считать ресурсы важнее громких слов."},
 WR={"Дорога сама проверяет, кто способен держать слово.","Проверь возвращение группы с маршрута.", "Не рискуй всей колонной ради одного груза."},
 AL={"Своих не бросают, даже если меняется стоянка.","Помоги организовать доставку в лагерь.", "Следи, чтобы никто не отстал."},
 BG={"Доступ зависит от дисциплины и выполненной задачи.","Проверь состояние поста снабжения.", "Докладывай об изменениях, не отдавай самовольных приказов."}
}
function J.offer(s,M,fid)
 local f=s.factions[fid];local r=rows[fid];if not f or not r then return nil,"unknown faction"end
 local p=s.player;local own=p.member==fid;local hostile=M.threats.hostile(s,fid);local choices={}
 local state=f.state
 if hostile then choices={"withdraw"}
 elseif state~="active" then choices={"ask_recovery","withdraw"}
 elseif own then choices={"ask_assignment","withdraw"};if M.career.authority(s,4,fid) then choices[#choices+1]="ask_command"end;if M.career.authority(s,6,fid) then choices[#choices+1]="ask_diplomacy"end
 elseif not p.member then choices={"ask_entry","ask_contract","withdraw"}
 else choices={"ask_contact","withdraw"}end
 return {faction=fid,greeting=r[1],entry_hook=r[2],member_hook=r[3],state=state,choices=choices,synthetic=true,live_allowed=false}
end
function J.request(s,M,fid,kind)
 local offer=J.offer(s,M,fid)
 if not offer or offer.state~="active" or offer.choices[1]=="withdraw" then return nil,"contact unavailable" end
 return M.career.assignment(s,fid,kind)
end
return J
