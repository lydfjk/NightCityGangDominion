-- Canonical profile references are separate from synthetic combat values.
-- All allocations, budgets and capabilities below "lab" are scenario choices, NOT canon.
local R = {version=2,mode="synthetic-lore-informed",factions={},nodes={},relations={}}
local function add(id,name,zone,source,countMin,countMax,evidence,lab)
 R.factions[id]={id=id,name=name,lore={zone=zone,source=source,count_min=countMin,count_max=countMax,count_evidence=evidence},
   lab=lab}
end
-- lab = slots, units, treasury, supply, quality, aggression, defense,
-- heavy, elite, implant, runner, road, air_candidate. AV provision remains synthetic.
add("ML","Maelstrom","Watson / Northside","https://raiddex.com/en/cyberpunk-2077/codex/maelstrom",1300,1300,"secondary estimate",
 {slots=5,units=38,cash=145,supply=125,quality=1.22,aggression=.78,defense=.62,heavy=true,elite=true,implant=true,runner=false,road=true,air=false})
add("TC","Tyger Claws","Japantown / Little China / Kabuki / Charter Hill","https://raiddex.com/en/cyberpunk-2077/factions/tyger-claws",5500,5500,"secondary estimate",
 {slots=7,units=94,cash=215,supply=165,quality=1.06,aggression=.74,defense=.55,heavy=false,elite=true,implant=false,runner=false,road=true,air=false})
add("VA","Valentinos","Heywood","https://raiddex.com/en/cyberpunk-2077/codex/valentinos",6000,6000,"secondary estimate",
 {slots=7,units=105,cash=195,supply=156,quality=1.0,aggression=.60,defense=.72,heavy=false,elite=false,implant=false,runner=false,road=true,air=false})
add("6S","6th Street","Arroyo / Santo Domingo / Vista del Rey presence","https://raiddex.com/en/cyberpunk-2077/codex/6th-street",2300,2300,"secondary estimate",
 {slots=6,units=61,cash=170,supply=168,quality=1.12,aggression=.72,defense=.72,heavy=true,elite=true,implant=false,runner=false,road=true,air=false})
add("AN","Animals","Mobile groups / local locations, no exclusive district","https://raiddex.com/en/cyberpunk-2077/codex/animals",2500,3000,"secondary range",
 {slots=2,units=56,cash=96,supply=82,quality=1.24,aggression=.76,defense=.47,heavy=true,elite=false,implant=true,runner=false,road=true,air=false,cell=true})
add("VB","Voodoo Boys","Pacifica / Coastview; Dogtown branch","https://raiddex.com/en/cyberpunk-2077/factions/voodoo-boys",50,250,"conflicting secondary ranges",
 {slots=3,units=15,cash=110,supply=90,quality=1.18,aggression=.40,defense=.84,heavy=false,elite=true,implant=false,runner=true,road=true,air=false})
add("MX","The Mox","Kabuki / Lizzie's Bar local presence","https://raiddex.com/en/cyberpunk-2077/codex/the-mox",200,250,"secondary range",
 {slots=1,units=14,cash=72,supply=58,quality=1.03,aggression=.22,defense=.94,heavy=false,elite=false,implant=false,runner=false,road=true,air=false,cell=true})
add("SC","Scavengers","Dispersed hideouts, Pacifica / southern Heywood / Dogtown","https://eip.gg/cyberpunk-2077/guides/scavengers-cyberpunk-2077-gang/",nil,nil,"unknown",
 {slots=3,units=35,cash=91,supply=78,quality=.92,aggression=.79,defense=.40,heavy=false,elite=false,implant=false,runner=false,road=true,air=false,cell=true})
add("WR","Wraiths","Badlands / individual camps","https://raiddex.com/en/cyberpunk-2077/codex/wraiths",nil,nil,"unknown; published clan-range not reliable census",
 {slots=4,units=29,cash=85,supply=112,quality=.98,aggression=.75,defense=.51,heavy=true,elite=false,implant=false,runner=false,road=true,air=false})
add("AL","Aldecaldos","Local Bright Family / camps and transport routes","https://wiki.eso-ui.com/index.php/Cyberpunk2077%3ABright_Family",nil,nil,"unknown local force",
 {slots=3,units=25,cash=100,supply=130,quality=1.04,aggression=.25,defense=.86,heavy=false,elite=false,implant=false,runner=false,road=true,air=false})
add("BG","BARGHEST","Dogtown / military infrastructure","https://raiddex.com/en/cyberpunk-2077/codex/kurt-hansen",nil,nil,"unknown",
 {slots=6,units=78,cash=220,supply=220,quality=1.32,aggression=.61,defense=.85,heavy=true,elite=true,implant=false,runner=false,road=true,air=true})
-- Deterministic laboratory allocations. No real street boundaries, coordinates, or claims.
local ids={};for id in pairs(R.factions) do ids[#ids+1]=id end;table.sort(ids)
R.ids=ids
for _,id in ipairs(ids) do
 local f=R.factions[id]
 for j=1,f.lab.slots do
  local node=id..string.format("%02d",j)
  R.nodes[node]={id=node,label=f.name.." LAB "..j,lab_owner=id,
   lore_owner_status="unverified",zone_reference=f.lore.zone,
   scope=f.lab.cell and "local-cell" or "abstract-area",bastion=j==1,home=j==1 and id or nil,
   income=j==1 and 7 or 4+(j%3),fort=j==1 and (1.45+.25*f.lab.defense) or 0.95+.2*f.lab.defense,
   road=f.lab.road,air_candidate=f.lab.air and j==1}
 end
end
for j=1,3 do
 local id="U"..j
 R.nodes[id]={id=id,label="Unassigned LAB "..j,lore_owner_status="unknown",scope="synthetic-unassigned",
  income=4,fort=.7,road=true,air_candidate=false}
end
local function key(a,b) if a>b then a,b=b,a end;return a.."|"..b end
local function relationship(a,b,kind,score,source)
 R.relations[key(a,b)]={evidence=kind,score=score,source=source}
end
relationship("TC","MX","historical rivalry",-52,"https://www.gamesatlas.com/cyberpunk-2077/gangs/the-moxes")
relationship("VA","6S","historical rivalry",-50,"https://raiddex.com/en/cyberpunk-2077/dialogue/tv-and-radio?page=3")
relationship("WR","AL","historical rivalry",-55,"https://raiddex.com/en/cyberpunk-2077/quests/gig-trevors-last-ride")
relationship("AN","VB","local conflict",-18,"https://www.gamesatlas.com/cyberpunk-2077/gangs/the-animals")
relationship("BG","SC","local contact only",0,"https://raiddex.com/en/cyberpunk-2077/shards/death-to-john-blum")
R.key=key
return R
