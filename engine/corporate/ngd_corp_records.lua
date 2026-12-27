-- Generic candidates from the installed EP1 TweakDB. Never borrow a quest actor.
local D={rows={},groups={}}
local function row(id,group,role,rarity,name)
 local r={id="Character."..name,group="Factions."..group,kind="NPCType.Human",
  rarity="NPCRarity."..rarity,role=role,auto_spawn=false,combat_verified=false}
 D.rows[#D.rows+1]=r
 D.groups[id]=D.groups[id] or {}
 D.groups[id][role]=r
end
row("AR","Arasaka","guard","Weak","arasaka_guard2_ranged1_shingen_ma")
row("AR","Arasaka","agent","Rare","arasaka_agent_franged2_yukimura_wa_rare")
row("MT","Militech","guard","Weak","militech_ranger1_ranged1_saratoga_ma")
row("MT","Militech","agent","Normal","militech_ranger2_ranged2_ajax_ma")
row("KT","KangTao","guard","Normal","cpz_kangtao_ranger1_ranged2_dian_ma")
row("KT","KangTao","agent","Rare","cpz_kangtao_soldier2_shotgun2_zhuo_mah_rare")
row("contract","UnaffiliatedCorpo","guard","Weak","security_guard1_ranged1_nue_wa")
row("contract","UnaffiliatedCorpo","agent","Normal","security_security2_ranged2_saratoga_ma")
row("contract","UnaffiliatedCorpo","merc","Weak","generic_merc_ranged2_ajax_ma")
row("contract","UnaffiliatedCorpo","partner","Weak","generic_merc_ranged2_copperhead_wa")
function D.get(id,team,i)
 local roster=D.groups[id] or D.groups.contract
 if team=="mercs" then return D.groups.contract[i==1 and "merc" or "partner"] end
 if team=="agents" then return roster[i==1 and "agent" or "guard"] end
 if team=="post" then return roster[i==1 and "guard" or "agent"] end
end
return D
