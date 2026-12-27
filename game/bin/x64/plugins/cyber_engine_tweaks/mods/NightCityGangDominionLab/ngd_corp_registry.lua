-- Lore anchors only. No world coordinates or implicit permission to spawn.
-- Rivals, tactics and budgets are tunable campaign rules (CORPORATE_WARS_RU.md).
local R={ids={},companies={},sites={},order={}}
local function company(id,name,rival,budget,bias,nerve,guard,specialist)
 R.ids[#R.ids+1]=id
 R.companies[id]={name=name,rival=rival,budget=budget,guard=guard,specialist=specialist,
  tactics={style="corporate_"..id,bias=bias,nerve=nerve}}
end
company("AR","Arasaka","MT",36,"advance",.21,"netrunner","elite_implant_tier")
company("MT","Militech","AR",36,"hold",.20,"heavy","elite_max_tier")
company("KT","Kang Tao","MT",30,"reposition",.26,"scout","elite_max_tier")
company("BT","Biotechnica","PC",22,"support",.34,"support","netrunner")
company("PC","Petrochem","SO",28,"hold",.28,"heavy","veteran")
company("SO","SovOil","PC",26,"advance",.28,"veteran","heavy")
company("NC","Night Corp","OA",24,"interfere",.32,"netrunner","scout")
company("OA","Orbital Air","NC",26,"hold",.28,"veteran","netrunner")
company("ZT","Zetatech","KI",24,"interfere",.30,"netrunner","support")
company("KI","Kiroshi","ZT",22,"reposition",.30,"scout","netrunner")

local function site(key,home,name,capacity,anchor)
 R.order[#R.order+1]=key
 R.sites[key]={id=key,home=home,name=name,capacity=capacity,anchor=anchor,spawn_verified=false}
end
site("park","AR","Промпарк, Арройо",5)
site("sunshine","MT","Мотель Sunshine, Пустоши",4)
site("waterfront","AR","Доки, набережная Арасаки",4,"NC015")
site("flats","BT","Теплицы, равнины Биотехники",3)
site("petro_rig","PC","Северные промыслы, участок Petrochem",4)
site("sov_rig","SO","Северные промыслы, участок SovOil",4)
site("maglev","NC","Стройка маглева, Пустоши",3)
site("ncx","OA","Космопорт NCX, внешний периметр",4)
site("berkeley","ZT","Беркли-авеню, внешняя охрана",3)
site("campus","KI","Кампус, Чартер-Хилл",3)
site("kang_tao","KT","Корпо-плаза, здание Kang Tao",4,"NC016")
site("arasaka","AR","Корпо-плаза, башня Арасака",5,"NC016")
site("militech","MT","Корпо-плаза, офисы Militech",5,"NC016")
site("biotechnica","BT","Корпо-плаза, здание Biotechnica",3,"NC016")
site("petrochem","PC","Корпо-плаза, башня Petrochem",4,"NC016")
return R
