-- TweakDB 2.51 + Phantom Liberty. References only, no templates or stat edits.
-- Rows are cross-checked by tools/check_b2.py. A matching record is NOT
-- evidence of movement, equipment in hand, battlefield role or safe spawning.
local D={rows={},groups={}}
local function row(fid,group,role,rarity,name)
 local r={faction=fid,group="Factions."..group,role=role,rarity="NPCRarity."..rarity,
  id="Character."..name,kind="NPCType.Human",combat_verified=false,auto_spawn=false}
 D.rows[#D.rows+1]=r
 D.groups[fid]=D.groups[fid] or {}
 assert(not D.groups[fid][role])
 D.groups[fid][role]=r
end
row("AN","Animals","standard","Weak","spr_animals_bouncer1_ranged1_omaha_mb")
row("AN","Animals","heavy","Elite","animals_elite3_gunner3_hmg_mba_elite")
row("AN","Animals","elite_implant_tier","Elite","animals_elite3_hmelee3_fists_mba_elite")
row("ML","Maelstrom","standard","Normal","maelstrom_grunt1_ranged1_lexington_ma")
row("ML","Maelstrom","heavy","Rare","maelstrom_strong_gunner2_defender_mb_rare")
row("ML","Maelstrom","elite_implant_tier","Elite","maelstrom_fast_fmelee3_mantis_wa_elite")
row("TC","TygerClaws","standard","Normal","tyger_claws_gangster1_ranged1_nue_ma")
row("TC","TygerClaws","elite_max_tier","Elite","tyger_claws_biker3_shotgun3_zhuo_ma_elite")
row("VA","Valentinos","standard","Normal","valentinos_grunt1_ranged1_nova_ma")
row("VA","Valentinos","veteran","Elite","valentinos_elite3_ranged3_dual_ma_elite")
row("6S","SixthStreet","standard","Weak","sixthstreet_patrol2_ranged2_ajax_wa")
row("6S","SixthStreet","heavy","Rare","sixthstreet_prepers3_shotgun3_carnage_ma_rare")
row("6S","SixthStreet","elite_max_tier","Elite","sixthstreet_patrol2_shotgun3_satara_ma_elite")
row("VB","VoodooBoys","standard","Normal","voodooboys_grunt1_ranged2_sidewinder_wa")
row("VB","VoodooBoys","netrunner","Rare","voodooboys_netrunner2_netrunner2_lexington_ma_rare")
row("VB","VoodooBoys","elite_max_tier","Elite","voodooboys_grunt3coat_shotgun3_zhuo_ma_elite")
row("MX","TheMox","standard","Normal","the_mox_1_ranged1_lexington_wa")
row("MX","TheMox","veteran","Rare","the_mox_elite2_fmelee2_knife_wa_rare")
row("SC","Scavengers","standard","Normal","scavenger_grunt1_ranged1_pulsar_ma")
row("SC","Scavengers","scout","Normal","scavenger_elite3_sniper2_grad_ma")
row("WR","Wraiths","standard","Weak","wraiths_grunt1_ranged1_nova_ma")
row("WR","Wraiths","heavy","Elite","wraiths_strong_gunner3_hmg_mb_elite")
row("AL","Aldecaldos","standard","Normal","aldecaldos_grunt2_melee2__ma")
row("AL","Aldecaldos","veteran","Elite","aldecaldos_grunt2_sniper2_sor22_wa_elite")
row("BG","Barghest","standard","Normal","kurtz_grunt1_ranged1_handgun_ma")
row("BG","Barghest","heavy","Elite","kurtz_elite3_gunner3_HMG_mb_elite")
row("BG","Barghest","elite_max_tier","Elite","kurtz_elite3_gunner3_LMG_mb_elite")
function D.get(fid,role)
 return D.groups[fid] and D.groups[fid][role]
end
return D
