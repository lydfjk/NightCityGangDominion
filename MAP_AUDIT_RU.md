# Аудит канонического старта — 50 кандидатов (27.12.2026)

Целевая версия 2.51 + Phantom Liberty, состояние после пролога и с учётом доступности DLC. **50 исследованных кандидатов, 0/50 подтверждённых непересекающихся игровых территорий.** Это не окончательная раскладка владений. Ни одна строка не разрешает спавн или восстановление. CSV UTF-8+BOM; map_audit_template.csv остаётся отдельным шаблоном для фактических измерений. ID NC001–NC050 не являются игровыми ID и не связаны с условными ML01 и т.п. Кандидаты могут быть вложенными (район и точка внутри), частично совпадающими и требовать объединения/разделения с последующей заменой слота. Нельзя одновременно считать район и вложенное здание независимыми владениями; число кандидатов не является оценкой территории или силы.

## Источники и критерии

Использованы транскрипции/пересказы внутриигровой базы [RaidDex](https://raiddex.com/en/cyberpunk-2077/codex/), описания конкретных объектов и квестов [Cyberpunk Wiki ESO-UI](https://wiki.eso-ui.com/index.php/Cyberpunk2077:Maelstrom), специализированные руководства. Это независимые сайты, не подтверждение актуального сейва или официальной картографической разметки. Общая сфера влияния не доказывает собственность каждого здания. Каждая строка снабжена ссылками и замечанием для аудита. Игровые ресурсы не извлекали.

- regional_context: широкое влияние, необходимо разделение по границам.
- local_control: сильная привязка объекта, ещё не верифицированный владелец.
- presence: присутствие/защита/место деятельности, не контроль.
- contested: неоднозначный регион, разграничить локальные силы.
- state_dependent: объект может меняться после задания; проверить конкретный сейв.
- outside_11: корпоративные/официальные зоны; не объявлять свободными.

## Выводы по всем 11 фракциям

| Фракция | Пересмотр стартовой карты |
|---|---|
| Maelstrom | Northside — основное направление; другие силы имеют отдельные точки. [База](https://raiddex.com/en/cyberpunk-2077/codex/maelstrom) |
| Tyger Claws | Japantown, Kabuki, Little China, Charter Hill — влияние различной степени; не все кварталы и не все точки TC. [Фракция](https://raiddex.com/en/cyberpunk-2077/factions/tyger-claws), [Kabuki](https://raiddex.com/en/cyberpunk-2077/codex/kabuki) |
| Valentinos | Heywood — сильное региональное влияние; Vista del Rey и отдельные объекты 6th Street разграничить. [База](https://raiddex.com/en/cyberpunk-2077/codex/valentinos), [Vista del Rey](https://wiki.eso-ui.com/index.php/Cyberpunk2077:Vista_del_Rey) |
| 6th Street | Главная опора — Arroyo; Rancho Coronado и Heywood не считать сплошным владением. [Arroyo](https://raiddex.com/en/cyberpunk-2077/codex/arroyo), [база](https://raiddex.com/en/cyberpunk-2077/codex/6th-street) |
| Animals | Нет определённого постоянного района; действуют группами, GIM — сюжетно-зависимый объект. Вместо выдуманного владения нужны локальные ячейки. [База](https://raiddex.com/en/cyberpunk-2077/codex/animals) |
| Voodoo Boys | Сильны у рынка/отеля/церкви Coastview; слабее у GIM, лагерей и колеса; West Wind Estate — смешанная зона; ветка Dogtown отдельно в условиях квестов. [Coastview](https://raiddex.com/en/cyberpunk-2077/codex/coastview), [West Wind Estate](https://raiddex.com/en/cyberpunk-2077/codex/west-wind-estate) |
| The Mox | Lizzie's Bar — сильная локальная связь, но не весь Kabuki. [База](https://raiddex.com/en/cyberpunk-2077/codex/the-mox) |
| Scavengers | Разрозненные убежища в разных районах, в т.ч. Pacifica и Dogtown. Охота за имплантами согласуется с лором; особая цена Ви — параметр мода, не каноническая награда. [База](https://raiddex.com/en/cyberpunk-2077/codex/scavengers) |
| Wraiths | Локальные базы/убежища Badlands, а не целые пустоши. [Места](https://wiki.eso-ui.com/index.php/Cyberpunk2077:Wraiths) |
| Aldecaldos | Лагерь Bright Family подвижен в сюжете: один логический лагерь, не два одновременно. [Лагерь](https://wiki.eso-ui.com/index.php/Cyberpunk2077:Aldecaldo_Camp), [база](https://raiddex.com/en/cyberpunk-2077/codex/aldecaldos) |
| BARGHEST | Военная власть Dogtown, но есть вложенные точки Scavengers и Voodoo Boys. Black Sapphire, Stadium, Kress — прежде всего сюжетные/военные объекты, не проверенные бастионы. [База](https://raiddex.com/en/cyberpunk-2077/codex/barghest), [Black Sapphire](https://raiddex.com/en/cyberpunk-2077/codex/black-sapphire), [локальные активности](https://reyn.gg/cyberpunk/achievements/judgement-day) |

[Arasaka Waterfront](https://raiddex.com/en/cyberpunk-2077/codex/arasaka-waterfront) и [Corpo Plaza](https://raiddex.com/en/cyberpunk-2077/codex/corpo-plaza) — не свободные узлы. D10 не требует превращать в доступный стратегический узел любой сюжетный/корпоративный объект.

## Приёмка каждой реальной зоны (пока не выполнена)

1. Построить 50 непересекающихся крупных зон, ID, координаты, версия и состояние сюжета, доступность DLC. Названия/якоря не равны границам.
2. Проверить контроль после пролога; зафиксировать внутриигровой источник, влияние квестов/веток. Неизвестное НЕ свободно.
3. Если нет подтверждённого стационарного владения Animals, Scavengers либо кочевников, применить локальные/мобильные ячейки, не выдумывать район. Нужна адаптация ядра: лабораторно активная фракция обязана иметь условный узел.
4. Отдельно доказать безопасность спавна, защиту гражданских, сюжетных NPC, интерьеров и охраняемых объектов. Не приписывать неподтверждённый NPC record.
5. При конфликте с лором пересмотреть границы или заменить кандидата, а не подгонять под лабораторные квоты. До завершения аудита стартовая раскладка остаётся только лабораторной.
