# План трансформации генератора в полноценный конструктор персонажа F.A.T.A.L. 2e

## Актуализация: полный жизненный цикл персонажа

Цель расширена до приложения для создания и ведения персонажей и игровых сессий Mean System. Этапы 1–6 ниже сохраняются
как исходный план и историческая оценка, а не как свидетельство завершения. Новые требования охватывают здоровье и
повреждения, столкновения, эффекты, игровое время, развитие, кампании, NPC, инструменты Aedile и встроенные справочники.

Правила для взрослых остаются отделены возрастным шлюзом. Автоматизация сексуального насилия и сексуализации
несовершеннолетних исключена; исключения отражаются в [rules_coverage.md](rules_coverage.md). Это ограничение имеет
приоритет над прежними формулировками о полном отсутствии исключений.

Сохранить Ruby/JRuby и JavaFX, существующие JSON версии 1–37, английские идентификаторы, локализацию `en`/`ru`,
исходные броски и явные решения. Случайности возникают только в командах, а не при пересчёте или загрузке. До изменения
дискового формата подготовить миграции и регрессионные фикстуры; ручные переопределения должны быть отслеживаемыми.

Оглавление исходного Corebook содержит расхождение: Warfare начинается на PDF-странице 803, а не 833. Appendix 1
находится на страницах Corebook 820–831, Appendix 2 на 832–846. Отдельный файл листа имеет свою печатную нумерацию
837–847. Нельзя смешивать эти две системы ссылок; границы в реестре до постраничной проверки предварительные.

### Дополнительные этапы и критерии (актуализировано по аудиту кодовой базы)

#### Актуальные метрики кодовой базы (базовая линия)

- **Код и данные**: `126` файлов Ruby в `lib/fatal/`, `32` справочника в `data/*.json`, `3909` строк в `bin/fatal.rb`,
  локализация `locales/en.json` и `locales/ru.json` (`4114` ключей).
- **Тесты**: `83` тестовых файла `test/*_test.rb` + `test/ui_smoke.rb` (`84` `.rb` в `test/`; актуальные результаты
  прогона MRI/JRuby см. в `README.md`).
- **Покрытие первоисточника (`rules_coverage.md`)**: `980` постраничных строк (`NOT_ANALYZED=0`, `VERIFIED=812`,
  `NOT_APPLICABLE=65`, `AMBIGUOUS=59`, `IMPLEMENTED=34`, `OUT_OF_SCOPE=6`, `ANALYZED=3`, `MANUAL_RESOLUTION=1`) и `35`
  сводных строк механик.
- **Проверенные границы PDF (`source/F.A.T.A.L - Corebook Second Edition.pdf`, 980 стр.)**:
    - Введение: `1–8`; Ch. 1 Race and Gender: `9–38`; Ch. 2 Body: `39–67`; Ch. 3 Abilities: `68–100`; Ch. 4 Disposition:
      `101–123`; Ch. 5 Mind: `124–145`; Ch. 6 Sociality: `146–199`; Ch. 7 Occupation: `200–313`; Ch. 8 Skills:
      `314–400`; Ch. 9 Equipment: `401–469`; Ch. 10 Combat: `470–497`; Ch. 11 Magic: `498–509`; Ch. 12 Spells:
      `510–704`; Ch. 13 Magical Items: `705–763`; Ch. 14 Treasure: `764–772`; Ch. 15 Conducting the Game: `773–784`; Ch.
      16 Advancement: `785–788`; Ch. 17 Natural Substances: `789–802`; Ch. 18 Warfare: `803–819`; Appendix 1 Character
      Sheets: `820–831`; Appendix 2 Spell Lists: `832–846`; Appendix 3 Random Magical Effects: `847–886`; Appendix 4
      Phobias: `887–896`; Appendix 5 Ingredients: `897–937`; Appendix 6 Aedile Characters: `938–946`; Appendix 7 Names:
      `947–965`; Index/References/About: `966–980`.

#### Граф зависимостей доменных модулей

```mermaid
flowchart LR
    Core["core / dice-engine"] --> Anatomy["anatomy / body / abilities"]
    Core --> Life["life / disposition / mind / sociality"]
    Anatomy --> Life
    Anatomy --> Skills["skills / occupation"]
    Life --> Skills
    Skills --> Equipment["equipment / inventory / economy"]
    Anatomy --> Equipment
    Equipment --> Combat["combat / health"]
    Skills --> Combat
    Effects["effects (EffectEngine)"] --> Abilities["abilities / anatomy"]
    Effects --> Skills
    Effects --> Combat
    Magic["magic / spells / magical-items"] --> Effects
    Skills --> Magic
    Alchemy["alchemy / crafting / natural-substances"] --> Equipment
    Alchemy --> Effects
    Time["time (WorldClock)"] --> Effects
    Time --> Combat
    Time --> Advancement["advancement"]
    Advancement --> Skills
    Advancement --> Life
    Warfare["warfare"] --> Combat
    Campaign["campaign / aedile"] --> Combat
    Campaign --> Time
    Campaign --> Warfare
    Compendium["compendium (21 categories)"] --> UI["ui (15 JavaFX views)"]
    Persistence["persistence / import-export (PDF/HTML/JSON)"] --> UI
    Campaign --> Persistence
    Combat --> Persistence
```

#### Этапы и критерии завершения (все этапы выполнены)

1. **[DONE] Инструмент сверки PDF и актуализация плана:** вспомогательный скрипт PDFBox `scratch/pdf_inspect.rb`,
   подтверждённые границы глав, граф зависимостей и критерии этапов.
2. **[DONE] Batch 1 (стр. 1–160, Ch. 1–5, Appendix 4 Phobias):** `anakim_traits`, `racial_abilities`, `racial_hatred`,
   `intoxication`, `diseases`, `ability_details`, `persistent_exercise`, `disposition`, `mental_illnesses`, `phobias`.
3. **[DONE] Batch 2 (стр. 161–400, Ch. 6–8, Appendix 7 Names):** `social_rules`, `occupation_profiles`, `skill_check`,
   `skill_chronology`, `names`, закрытие всех профессий и навыков.
4. **[DONE] Batch 3 (стр. 401–497, Ch. 9–10):** `currency`, `economy`, `weapon_physics`, `combat_rules`,
   `graphic_gore.json` (`36` таблиц), `wounds`, `combat_tracker`.
5. **[DONE] Batch 4 (стр. 498–763, Ch. 11–13, Appendices 2, 3, 5):** `spell_catalog.json` (`468` заклинаний),
   `spell_caster`, `random_magical_effects` (`2000` записей), `magical_items` (`80` категорий, `223` эффекта, `64`
   именных предмета), расширенный `compendium/index.rb`.
6. **[DONE] Batch 5 (стр. 764–980, Ch. 14–18, Appendices 1, 6, 7, Index):** `treasure`, `natural_substances`,
   `advancement`, `warfare`, `aedile_tools`, `campaign`, `workspace_store`, `21` категория в `Compendium::Index`,
   расширенный `PrintableHTML`, `0 NOT_ANALYZED` в `rules_coverage.md`.
7. **[DONE] Модульный интерфейс JavaFX (`lib/fatal/ui/` + `bin/fatal.rb`):** `workspace_tabs.rb`, `play_tabs.rb`,
   `tools_tabs.rb` (`15` рабочих вкладок, сохранение всех `#id`, переключение `en`/`ru`), зелёный `test/ui_smoke.rb`.
8. **[DONE] Исчерпывающая верификация и синхронизация:** `test/integration_chains_test.rb`,
   `test/lifecycle_e2e_test.rb`, `test/corebook_examples_test.rb`, `test/property_and_boundary_test.rb`,
   `test/i18n_test.rb` (`4114` ключей `en`/`ru`, MRI `9 runs, 40576 assertions, 0 failures, 0 errors, 0 skips`),
   PDFBox `3.0.8` в `.tools/pdfbox/` (`commons-logging-1.3.5.jar`, `fontbox-3.0.8.jar`, `pdfbox-3.0.8.jar`,
   `pdfbox-io-3.0.8.jar`, автоподключение в `run.ps1`; `test/pdf_template_overlay_test.rb` на JRuby `10.1.3.0`:
   `34 runs, 350 assertions, 0 failures, 0 errors, 0 skips`),
   `README.md`, `rules_coverage.md` (`0 NOT_ANALYZED`) и `graphify update .`.

Текущий прогресс этапа 5: явный относительный счётчик полных дней запускает естественное восстановление LP и сохраняет
хронологию с возможностью отмены. Календарные даты, старение, BPP и остальные процессы времени ещё не подключены;
неопределённые интервалы не разрешаются автоматически.

Текущий прогресс этапа 4: записанные попадания сохраняют покрывавшие их детали брони; урон одной зоны рассчитывается по
проверенным строкам таблиц с явными решениями о слоях и округлении. Прочность предметов, пропущенные строки и остальные
модификаторы урона остаются незавершёнными.

Карта зависимостей: `раса/возраст/броски -> тело/характеристики -> навыки/профессия -> боевые и магические проверки`;
`инвентарь -> вес/снаряжение -> мобильность/защита -> повреждения -> состояние`; `время -> эффекты/лечение/развитие`;
`кампания -> персонажи/NPC -> столкновения/события -> журнал и сохранение`. Граф кода хранится в `graphify-out/`.

### Актуальный курс: полная реализация Mean System

В соответствии с актуальной задачей временное ограничение на доработку боевого процесса, кампаний и инструментов Aedile
снято. План охватывает полную цифровую реализацию жизненного цикла персонажа и игровых сессий Mean System:

- **Движок правил, случайностей и трассировки (`Fatal::Core::DiceEngine`):** воспроизводимая генерация с `seed`, парсинг
  выражений костей, вложенные таблицы, проверки и полная трасса вычислений (`CalculationTrace`).
- **Движок эффектов (`Fatal::Effects::Effect`, `Fatal::Effects::EffectEngine`):** единая модель временных и постоянных
  модификаторов от расы, возраста, профессии, навыков, снаряжения, ранений, болезней, ядов, магии, среды и решений
  Aedile с приоритетами, правилами стекинга, периодическим уроном/лечением и истечением срока.
- **Игровое время (`Fatal::Time::WorldClock`):** учёт раундов, минут, часов, дней, недель, месяцев и лет, интеграция
  тиков эффектов с естественным восстановлением (`Fatal::GameTime`) и долгосрочными процессами.
- **Боевой трекер (`Fatal::Combat::CombatTracker`):** столкновения нескольких персонажей и NPC, инициатива
  (`Fatal::Initiative`), пошаговые раунды, полный конвейер атаки (`Fatal::AttackCheck` -> `Fatal::ArmorDamage` ->
  `Fatal::Wounds`) и сериализация состояния боя.
- **Справочник и поиск (`Fatal::Compendium::Index`):** сквозной поиск, фильтрация, сортировка и перекрёстные ссылки по
  расам, профессиям, навыкам, оружию, броне, снаряжению, заклинаниям и ингредиентам с привязкой к страницам Corebook.
- **Фабрика создания персонажа (`Fatal::Builder::CharacterFactory`):** все 6 режимов создания (`:random`, `:guided`,
  `:manual`, `:hybrid`, `:npc`, `:batch`) с соблюдением зависимостей и воспроизводимостью по `seed`.
- **Кампании, инструменты Aedile, полный UI и аудит всех 980 страниц:** дальнейшее расширение до полного покрытия таблиц
  Corebook в [rules_coverage.md](rules_coverage.md), интерактивного рабочего пространства JavaFX и обязательного
  наложения на оригинальный PDF-бланк.

Промежуточный HTML-экспорт содержит список незавершённых решений, адаптивные таблицы личности, размеров (включая
взрослые измерения с возрастным ограничением), очков частей тела, характеристик, характера и темперамента,
навыков, снаряжения и заклинаний и полную текстовую
сводку. Он ещё не заменяет оригинальный PDF-бланк и полную компоновку остальных разделов, предусмотренные ниже.
Начат внутренний `PdfTemplateOverlay`: частичная карта первой страницы (основные поля, часть внешности, зрение, часть
происхождения, характеристики, текущие и максимальные LP после ранения и часть производных), характер, темперамент,
размеры тела, надетая броня и часть данных оружия на второй странице, изученные и справочные навыки на страницах 841–845
и проверка переполнений. У справочных навыков вложенные очки и итог не предполагаются. Специализации и отсутствующие в
бланке навыки выводятся в свободные строки страницы 845 и её дополнительные копии в конце PDF. Для несовершеннолетних и
персонажей с неизвестным возрастом взрослые подписи удаляются при преобразовании проверенного оригинала в изображения
страниц. Остальные поля,
страницы, переносы и включение PDFBox в поставку остаются незавершёнными. Частичный экспорт вызывается из интерфейса при
наличии PDFBox в classpath, оригинального бланка и Unicode TTF; ошибки заполнения показываются пользователю. На странице
839 и её дополнительных копиях выводятся выбранные устные и письменные языки; распределение остатка по номиналам монет
не предполагается. Для всех предметов добавляется отдельная многостраничная ведомость без предположений об их
расположении; полная текстовая сводка и незавершённые решения добавляются на отдельные страницы. На странице 840 и её
копиях отображаются аллергии и записанные психические особенности. На странице 846 показаны базовая расовая защита,
текущие BPP с учётом ранений и общий запас головы и лица; итоговая защита по зонам ещё не выведена. Страница 847 и её
копии содержат количество записанных заклинаний по уровням, названия, дисциплины, уровни и очки заклинаний; остальные
поля заклинаний не заполнены.
Каталог дальнобойного оружия дополнен параметрами таблицы стр. 440–441; запись метательной дальности `Strength-/…`
сохраняется без вычисления до разрешения неоднозначного дефиса. Урон в два этапа хранится отдельно от одиночного броска.

## 1. Исходный аудит кодовой базы (`version` 37)

Разделы 1–2 сохраняют исходный снимок для истории плана; перечисленные в них пробелы могли быть закрыты.
Актуальный статус отдельных механик и ограничений см. в `README.md` и `rules_coverage.md`.

Текущий проект представляет собой работающее ядро правил на Ruby/JRuby (48 файлов в `lib/fatal`, 12 справочников в
`data/`, 255 автотестов / 15 176 проверок без ошибок) и настольную оболочку JavaFX
в [fatal.rb](file:///p:/java/fatal-character-sheet/bin/fatal.rb).

### Сильные стороны, которые необходимо сохранить

- **Неизменность первичных бросков (`roll-preserving`):** сохраняются исходные кубы, а поправки расы, пола, тела,
  возраста и нагрузки вычисляются динамически.
- **Честная обработка коллизий книги (`unresolved`):** опечатки, пропуски таблиц и расхождения между текстом и таблицами
  не затираются произвольными числами, а выводятся как `?` или передаются на решение ведущего (`Referee`).
- **Обратная совместимость (`legacy-safe`):** сохранения версий `1..37` открываются и валидируются без фабрикации
  отсутствующих бросков.
- **Двуязычность (`en` / `ru`):** строгая синхронность ключей и плейсхолдеров
  в [en.json](file:///p:/java/fatal-character-sheet/locales/en.json)
  и [ru.json](file:///p:/java/fatal-character-sheet/locales/ru.json), проверяемая
  в [i18n_test.rb](file:///p:/java/fatal-character-sheet/test/i18n_test.rb), при языково-нейтральном формате сохранений.

### Архитектурные узкие места, блокирующие переход к конструктору

1. **Анемичная строковая модель состояния:** персонаж передаётся между модулями как «сырой» `Hash` (~40 ключей верхнего
   уровня), а большинство классов в `lib/fatal`
   ([body.rb](file:///p:/java/fatal-character-sheet/lib/fatal/body.rb), [age.rb](file:///p:/java/fatal-character-sheet/lib/fatal/age.rb), [social.rb](file:///p:/java/fatal-character-sheet/lib/fatal/social.rb), [occupation.rb](file:///p:/java/fatal-character-sheet/lib/fatal/occupation.rb), [vitality.rb](file:///p:/java/fatal-character-sheet/lib/fatal/vitality.rb), [combat_profile.rb](file:///p:/java/fatal-character-sheet/lib/fatal/combat_profile.rb))
   реализованы как процедурные пространства имён (`self.generate`, `self.valid?`, `self.result`), а не доменные объекты.
2. **Размытая версионность:** ветвления `if character['version'] >= N` (вплоть до `37`) разбросаны
   по [rules.rb](file:///p:/java/fatal-character-sheet/lib/fatal/rules.rb)
   и [sheet.rb](file:///p:/java/fatal-character-sheet/lib/fatal/sheet.rb). Каждое новое поле раздувает центральный
   валидатор и рендерер.
3. **Отсутствие графа мемоизации:** `Rules.adjusted_abilities(character)` многократно пересчитывается при рендеринге
   одного листа и проверке требований.
4. **Монолитный UI и пакетная генерация:** [fatal.rb](file:///p:/java/fatal-character-sheet/bin/fatal.rb) (1170 строк)
   бросает всего персонажа за один клик, а донастройка разбросана по **14 отдельным модальным окнам** в `FlowPane`.
   Игрок не видит единого маршрута создания персонажа и списка незакрытых решений.
5. **Текстовая простыня вместо бланка:** [sheet.rb](file:///p:/java/fatal-character-sheet/lib/fatal/sheet.rb) (879
   строк) собирает линейный моноширинный текст (включая ~200 неизученных навыков), не соответствующий компоновке
   11-страничного бланка из `Appendix 1` (стр. 837-847).

---

## 2. Сводка функциональных пробелов относительно книги и бланка (стр. 837-847)

| Раздел бланка / книги                                    | Уже реализовано                                                                                                                                                                                                                                                                                  | Что осталось сделать для полного конструктора                                                                                                                                                                                                                                                                                                                                                                                                                              |
|----------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **Стр. 837: Шапка и 20 подхарактеристик**                | Имя, раса, пол, возраст, 20 базовых и модифицированных характеристик, рост/вес/размах/ИМТ, основные табличные производные ([ability_details.rb](file:///p:/java/fatal-character-sheet/lib/fatal/ability_details.rb), [strength.rb](file:///p:/java/fatal-character-sheet/lib/fatal/strength.rb)) | Поля `Player Name`, `Homeland`, `Religion`, `Marital Status`, `Sexuality`, `Debauchery`, `Hair Thickness`, `Appearance`; производные `Vomiting`, словесные диапазоны `Facial/Vocal/Kinetic Description`, сводка `Dodge/Parry`, `Vocabulary`, `Unconsciousness` (Drive) и порог `Unconscious at 20% L.P.`, `Common Sense: Likely to`                                                                                                                                        |
| **Стр. 838: Характер, инициатива, бой, анатомия**        | Броски `Disposition` и `Temperament`, базовая защита и реакция, тренировка оружия/доспехов, длина языка, стопа/кулак/голова/рука                                                                                                                                                                 | Итоговое название `Disposition`; полная формула `Initiative = Reaction Mod + Breadth + Stabbing Reach - Delivery Penalty`; таблицы экипированного оружия (`WEAPONS`) и брони (`ARMOR`); раздел `Sexual and Rare Features` с применением модификаторов из [body_feature.rb](file:///p:/java/fatal-character-sheet/lib/fatal/body_feature.rb); полное закрытие всех 100 черт анакимов в [anakim_traits.rb](file:///p:/java/fatal-character-sheet/lib/fatal/anakim_traits.rb) |
| **Стр. 839-840: Языки, экипировка, богатство, спутники** | Языковой профиль, плоский инвентарь ([inventory.rb](file:///p:/java/fatal-character-sheet/lib/fatal/inventory.rb)), вес стартового серебра по двум правилам ([currency.rb](file:///p:/java/fatal-character-sheet/lib/fatal/currency.rb)), аллергии                                               | Раскладка вещей по зонам (`Left Side`, `Front/Back`, `Right Side`) и контейнерам; кошелёк всех монет (`Bronze..Gold`, камни, украшения, добыча); таблица порогов `Encumbrance` (`100%/75%/50%/25%`); `Advancement Points`; `Mental Illnesses`; сводный блок `Special Abilities`; таблица `Henchmen / Familiars / Slaves`                                                                                                                                                   |
| **Стр. 841-845: Навыки и профессии**                     | 217 навыков в [skills.json](file:///p:/java/fatal-character-sheet/data/skills.json), годовые броски и квоты, `135/163` профессий в `POINTS`, `154/163` в требованиях                                                                                                                             | Сверка расхождений бланка и таблиц (например, навык `Dodge` на стр. 842 бланка отсутствует в `skills.json`); расчёт 13 навыков с `abilities: nil` (`smell`, `sound`, `taste`, `touch`, `dismemberment`, `impaling`, `mangling` и др.); закрытие **28 непроверенных** и **15 частичных** профессий, **9 отсутствующих** и **5 незавершённых** требований профессий; хронологическая проверка требований на год обучения `Y`                                                 |
| **Стр. 846: Части тела и броня**                         | Очки жизни `LP` и `BPP` по частям тела ([vitality.rb](file:///p:/java/fatal-character-sheet/lib/fatal/vitality.rb))                                                                                                                                                                              | Каталог доспехов и щитов `data/armor.json`; расчёт `CAB / CAH / CAP / CAS`, `IP`, потери ловкости, скрытности и шанса срыва заклинаний отдельно по 17 зонам тела и слоям брони                                                                                                                                                                                                                                                                                             |
| **Стр. 847: Гримуар и магия**                            | Очки магии, дисциплины и изучение заклинаний мага/друида/чародея/иерофанта, 468 заклинаний в [spell_catalog.json](file:///p:/java/fatal-character-sheet/data/spell_catalog.json), 2000 ингредиентов                                                                                              | Полные параметры карточек заклинаний (`Range`, `Duration`, `Area`, `Effect`, `Chant`, страницы в гримуаре, место хранения ингредиентов), списки заклинаний божеств для `Hierophant`, печатные карточки гримуара                                                                                                                                                                                                                                                            |

---

## 3. Целевая ООП-архитектура конструктора

> [!IMPORTANT]
> Переход к ООП-модели выполняется эволюционно (через фасад совместимости), чтобы существующие 255 тестов оставались
зелёными на каждом коммите, а процедурные модули поэтапно инкапсулировались внутрь доменных объектов.

```mermaid
flowchart TD
    subgraph UI["JavaFX Constructor UI (lib/fatal/ui/)"]
        Wizard["CreationWizard (Пошаговый мастер)"]
        Tabs["Workspace Tabs (7 разделов бланка)"]
        IssuesPane["PendingDecisions Pane (Выборы игрока и ведущего)"]
    end

    subgraph App["Application Layer (lib/fatal/builder/)"]
        Session["CharacterSession (Undo/Redo, Commands)"]
        Modes["CreationPolicy (Strict Book / Referee Override / Reroll Lethal)"]
        Audit["DecisionCollector (Незавершённые выборы и коллизии)"]
    end

    subgraph Domain["OOP Domain Model (lib/fatal/domain/)"]
        Char["Character (Aggregate Root)"]
        Abilities["AbilitySet & SubAbility"]
        Anatomy["Anatomy, VitalityProfile & RareFeatures"]
        Timeline["LifePath, SocialBackground & YearRecord"]
        Occ["OccupationProfile & Advancement"]
        Skills["SkillPortfolio & SkillEntry"]
        Combat["CombatLoadout, ZonalArmor & WeaponRow"]
        Gear["WealthPurse & PositionedInventory"]
        Magic["Grimoire & CasterProfile"]
    end

    subgraph Infra["Persistence, Catalogs & Export"]
        Migrator["SnapshotAdapter (v1..v37+ Flat JSON <-> Domain)"]
        Catalogs["Repositories (data/*.json)"]
        Exporters["Exporters (Mandatory Original PDF Overlay + HTML/Text)"]
    end

    Wizard --> Session
    Tabs --> Session
    IssuesPane --> Session
    Session --> Modes
    Session --> Audit
    Session --> Char
    Audit --> Char
    Char --> Abilities
    Char --> Anatomy
    Char --> Timeline
    Char --> Occ
    Char --> Skills
    Char --> Combat
    Char --> Gear
    Char --> Magic
    Migrator <--> Char
    Catalogs --> Domain
    Char --> Exporters
```

### Ключевые проектные решения (согласовано)

1. **Хранение в памяти через ООП при сохранении текущего JSON на диске (пересмотр формата JSON отложен):**
    - `SnapshotAdapter` читает любой JSON версий `1..37+` в типизированную ООП-модель `Fatal::Domain::Character`, убирая
      проверки `character['version'] >= N` из доменных расчётов и рендерера.
    - На диске пока сохраняется совместимый плоский формат `version` (`37` / `38+`); вопрос перехода на новую
      иерархическую схему JSON откладывается до стабилизации всех подсистем конструктора.
2. **Полное покрытие нецензурных и табуированных механик книги (`Uncensored Mechanical Fidelity` + шлюз `18+`):**
    - Все анатомические, сексуальные, физиологические и криминальные таблицы книги реализуются **без цензурных
      пропусков** (в предыдущих скриптах намеренно пропускались профессии `whore`, `brotheler`, `courtesan`, `wench` и
      не рассчитывались размеры со стр. 838).
    - Данные и тексты оформляются строго сухим таблично-механическим языком правил (числа, формулы, идентификаторы,
      точные термины локализации в `en`/`ru` без художественных описаний).
    - Ко всем сексуальным параметрам, взрослым навыкам и взрослым профессиям централизованно применяется уже заложенный
      в коде предикат совершеннолетия (`years >= 18 && !%w[infant child puberty].include?(category)`
      из [skill_ledger.rb](file:///p:/java/fatal-character-sheet/lib/fatal/skill_ledger.rb)
      и [sheet.rb](file:///p:/java/fatal-character-sheet/lib/fatal/sheet.rb)): для несовершеннолетних персонажей такие
      расчёты, навыки и профессии строго заблокированы и помечаются как неприменимые по возрасту.
3. **Единый реестр незавершённых решений (`PendingDecision`):**
    - Вместо пассивных предупреждений внизу текста каждый доменный модуль публикует типизированные задачи выбора:
      `ambiguous_occupation_476`, `head_face_split`, `racial_vs_social_occupation`, `missing_weapon_category`,
      `unallocated_annual_points`, `spell_source_conflict`, `referee_ruling_required`.
    - Конструктор показывает счётчик незакрытых решений и открывает нужный контрол в один клик.
4. **Два режима работы конструктора:**
    - `Strict Rules Mode`: строгое следование броскам и ограничениям книги (с подсветкой невыполненных предпосылок).
    - `Constructor / Referee Mode`: возможность зафиксировать или отредактировать любой первичный бросок, выбрать
      расу/профессию/черту вручную, перебросить нежизнеспособные комбинации (вес <= 0, `LP` <= 0) с прозрачным журналом
      правок.

---

## 4. Поэтапная дорожная карта разработки

### Этап 1. ООП-ядро, адаптер снимков и граф пересчёта

**Цель:** заменить передачу «сырого» `Hash` на доменную ООП-модель без смены дискового формата JSON и без поломки
существующих тестов.

- Создать `lib/fatal/persistence/snapshot_adapter.rb`, изолировав чтение/валидацию `version` `1..37+` на границе
  ввода-вывода и сохранив обратную запись в совместимый плоский JSON (решение о новом формате JSON отложено на будущее).
- Реализовать корневой агрегат `Fatal::Domain::Character` и неизменяемые подсборки `AbilitySet`, `Anatomy`, `LifePath`,
  `OccupationProfile`, `SkillPortfolio`, `CombatLoadout`, `WealthAndInventory`, `Grimoire` с ленивой мемоизацией
  производных значений.
- Ввести `Fatal::Builder::CharacterSession` (неизменяемые команды обновления + стек `Undo/Redo`) и сервис
  `PendingDecisions`.
- Оставить адаптер совместимости в `Fatal::Rules` и `Fatal::Sheet` до завершения миграции всех модулей.
- **Критерий готовности:** все 255 существующих тестов проходят, `Rules.adjusted_abilities` вычисляется не более одного
  раза на неизменённый снимок персонажа, в доменных классах нет проверок `version >= N`.

### Этап 2. Полная модель анатомии, нецензурных параметров, психологии и подхарактеристик (стр. 837-838, 840)

**Цель:** закрыть 100% полей первой страницы бланка, все нецензурные/анатомические таблицы главы 2, психологические
расстройства и расовые особенности главы 1.

- Расширить [ability_details.rb](file:///p:/java/fatal-character-sheet/lib/fatal/ability_details.rb): добавить порог
  рвоты (`Vomiting` рядом с `Intoxication`), словесные описания `Facial / Vocal / Kinetic`, `Vocabulary`,
  `Unconsciousness` от `Drive`, `Common Sense: Likely to` и порог потери сознания `20% L.P.`.
- Дополнить `Disposition` вычислением итогового мировоззрения по сетке `Ethicality` / `Morality`.
- Реализовать обязательные нецензурные и анкетные модули стр. 837 (со строгим возрастным шлюзом `adult?`):
    - `Sexuality`: бросок и модификаторы сексуальной ориентации по таблицам книги.
    - `Debauchery`: генерация, накопление и проверки развращённости (`Debauchery`), связь с этикой/моралью и
      профессиями.
    - `Religion` (выбор/пантеон, связь с `Piety`), `Homeland`, `MaritalStatus`, `HairThickness`, итоговый `Appearance`.
- Реализовать обязательный расчётный модуль `SexualAndRareFeatures` (полный блок `SEXUAL AND RARE FEATURES` на стр. 838
  бланка, главы 2 книги, строго для взрослых персонажей `adult?`):
    - Мужская анатомия: `Manhood Length` и `Manhood Circumference` по расовым формулам, росту/размеру тела и уже
      сохранённому модификатору `crotch` (`attractive_extra` / `-repulsive_extra`)
      из [body_feature.rb](file:///p:/java/fatal-character-sheet/lib/fatal/body_feature.rb).
    - Женская анатомия и грудь: `Cup Size`, `Areola Diameter`, `Areola Hue`, `Nipple Length` (по расе, весу/ИМТ и
      модификатору `chest` из [body_feature.rb](file:///p:/java/fatal-character-sheet/lib/fatal/body_feature.rb)),
      `Vaginal Circumference Potential`, `Vaginal Depth Potential`, `Hymen Resistance`.
    - Общая анатомия: `Anal Circumference Potential` по таблицам расы и телосложения (вместе с уже готовыми
      `Tongue Size`, `Foot Size`, `Fist Circumference`, `Head Circumference`, `Handedness`).
- Реализовать систему `MentalIllnesses` / девиаций (стр. 840) и все сопутствующие броски/триггеры книги.
- Довести [anakim_traits.rb](file:///p:/java/fatal-character-sheet/lib/fatal/anakim_traits.rb) до полного покрытия
  диапазона `1..100` (стр. 12-16), включая гротескные и табуированные телесные мутации, с разделением на численные
  модификаторы, пассивные свойства и решения ведущего.
- **Критерий готовности:** все поля `Sexuality`, `Debauchery`, `SEXUAL AND RARE FEATURES` (стр. 838) и
  `Mental Illnesses` (стр. 840) генерируются из первичных бросков (`roll-preserving`), корректно блокируются для
  несовершеннолетних (`< 18` или детские категории), редактируются в конструкторе, покрыты модульными тестами и
  переведены в `en`/`ru`.

### Этап 3. Завершение профессий (включая табуированные), хронологии навыков и прогрессии (стр. 839, 841-845)

**Цель:** превратить распределение очков в полноценный хронологический конструктор жизненного пути и уровней без
цензурных изъятий.

- Провести тройную сверку навыков (`сводная таблица стр. 318-321` vs `описания стр. 322-400` vs `бланк стр. 841-845`):
    - Добавить пропущенный `Dodge` (стр. 842).
    - Реализовать полные правила и модификаторы для взрослых, физиологических и жестоких боевых навыков: `seduction`,
      `sexual_adeptness`, `urinating`, `spitting`, `divination_scatomancy`, `divination_urimancy`, `dismemberment`,
      `impaling`, `mangling`, а также чувств (`smell`, `sound`, `taste`, `touch`) и оружейных/доспешных/заклинательных
      специализаций.
- Убрать прошлые исключения при парсинге книги и полностью реализовать взрослые профессии `whore`, `brotheler`,
  `courtesan`, `wench` наравне с остальными **28 непроверенными** и **15 частичными** профессиями
  в [occupation_skills.rb](file:///p:/java/fatal-character-sheet/lib/fatal/occupation_skills.rb), закрыть **9
  отсутствующих** (`brotheler`, `whore`, `assassin`, `gladiator` и др.) и **5 незавершённых** записей
  в [occupation_requirements.json](file:///p:/java/fatal-character-sheet/data/occupation_requirements.json) (с
  возрастным шлюзом `adult?` для взрослых профессий), а также вывести спецспособности профессий в `Special Abilities`
  (стр. 839).
- Перевести [skill_ledger.rb](file:///p:/java/fatal-character-sheet/lib/fatal/skill_ledger.rb)
  и [skill_requirements.rb](file:///p:/java/fatal-character-sheet/lib/fatal/skill_requirements.rb) на пошаговую проверку
  по годам `Year 1..Age`: контроль доступности навыка, грамотности, обязательной доли профессиональных очков и практики
  предыдущего года именно на момент года `Y`.
- Реализовать модуль прогрессии `Advancement` (`Advancement Points`, `Needed for Next Level`, смена/повышение уровня
  профессии вместо одной оценки `Integer.sqrt(years)`).
- **Критерий готовности:** все 163 профессии имеют верифицированные требования, навыки и выборы; хронологический
  валидатор корректно проверяет цепочку лет от рождения до текущего возраста.

### Этап 4. Боевая сводка, зональная броня, снаряжение и финансы (стр. 838-840, 846)

**Цель:** автоматизировать самые трудоёмкие расчётные таблицы настольной игры (бой, слои брони по частям тела и
нагрузку).

- Сформировать верифицированный каталог `data/armor.json` (доспехи, щиты, шлемы по главе экипировки): тип,
  `Armor Bonus`, `IP`, `Agility Loss`, вес, штрафы `Hide` и `Silence`, `Spell Failure`, поглощение урона
  `CAB / CAH / CAP / CAS` и покрываемые зоны тела.
- Реализовать `ZonalArmorProfile` (стр. 846): надевание комплектов и отдельных элементов с расчётом суммарного
  модификатора защиты и `CAB/CAH/CAP/CAS` для каждой из 17 стандартных зон тела (плюс крылья и хвост при наличии), с
  учётом навыков [armor_training.rb](file:///p:/java/fatal-character-sheet/lib/fatal/armor_training.rb).
- Дополнить [weapons_melee.json](file:///p:/java/fatal-character-sheet/data/weapons_melee.json)
  и [equipment_missile.json](file:///p:/java/fatal-character-sheet/data/equipment_missile.json): закрыть `general_type`
  для оставшихся `20/59` видов оружия ближнего боя, добавить недостающие боевые колонки стр. 838 (`Size`,
  `Weight Dist.`, `Fulc./Range`, `Delivery Penalty`, `Damage`, `Strength Da. Mod.`, `DP Da. Mod.`),
  естественные/безоружные атаки и полный расчёт `Initiative Total`.
- Расширить [inventory.rb](file:///p:/java/fatal-character-sheet/lib/fatal/inventory.rb)
  и [currency.rb](file:///p:/java/fatal-character-sheet/lib/fatal/currency.rb): стартовые пакеты снаряжения профессий,
  магазин с покупкой/продажей, размещение по колонкам `Left Side / Front-Back / Right Side`, мультивалютный кошелёк
  (`Bronze`, `Copper`, `Silver`, `Electrum`, `Gold`, `Gems`, `Jewelry`, `Plunder`), вывод полной таблицы порогов
  `Encumbrance` (стр. 840) и учёт спутников (`Henchmen / Familiars / Slaves`).
- **Критерий готовности:** экипировка оружия и доспехов автоматически пересчитывает вес, нагрузку, эффективную ловкость,
  инициативу, строки `WEAPONS`/`ARMOR` и карту частей тела стр. 846.

### Этап 5. Полный гримуар и магические дисциплины (стр. 847)

**Цель:** завершить справочник заклинаний и генерацию листа гримуара.

- Дообогатить [spell_catalog.json](file:///p:/java/fatal-character-sheet/data/spell_catalog.json) полями карточки стр.
  847 (`Range`, `Duration`, `Area`, краткий `Effect`, `Pages in Spellbook`) с постраничной проверкой по книге.
- Добавить привязку заклинаний к сферам/божествам для `Hierophant` и пользовательское разрешение расхождений
  из [spell_conflicts.json](file:///p:/java/fatal-character-sheet/data/spell_conflicts.json).
- Связать ингредиенты заклинаний
  из [chaos_requirements.rb](file:///p:/java/fatal-character-sheet/lib/fatal/chaos_requirements.rb) с инвентарём
  (`Ingredients stored where`).
- **Критерий готовности:** любой заклинатель (`Mage`, `Sorcerer`, `Druid`, `Hierophant`, `Chancellor`) формирует полный
  раздел стр. 847 со счётчиком `Spells Known` по уровням `1st..10th` и заполненными карточками заклинаний.

### Этап 6. Новый интерфейс конструктора, печатный бланк и дистрибуция

**Цель:** заменить 14 модальных окон на удобное рабочее пространство конструктора и обеспечить автономную поставку
приложения.

- Разделить [fatal.rb](file:///p:/java/fatal-character-sheet/bin/fatal.rb) на модульные компоненты в `lib/fatal/ui/`:
    - **Мастер создания (`CreationWizard`):** пошаговый сценарий
      `Концепция и режим -> Характеристики и тело -> Возраст и происхождение -> Профессия -> Годы и навыки -> Магия -> Снаряжение и бой -> Итоговый лист`.
    - **Вкладочное рабочее окно (`TabPane`):** 7 тематических вкладок с живым предпросмотром изменений, фильтрацией и
      поиском по 217 навыкам, 163 профессиям, 468 заклинаниям и экипировке, кнопками `Undo / Redo` и боковой панелью
      `Незавершённые решения`.
    - Проставить стабильные `id` всем интерактивным элементам JavaFX и
      перевести [ui_smoke.rb](file:///p:/java/fatal-character-sheet/test/ui_smoke.rb) с хрупких индексов
      `children.get(...)` на поиск `scene.lookup('#...')`.
- Реализовать модуль экспорта `Fatal::Export` (оба варианта, второй обязателен):
    - **Обязательный экспорт в оригинальный бланк (`PdfTemplateOverlay`):** координатное наложение всех вычисленных
      полей и таблиц поверх 11
      страниц [F.A.T.A.L. - Character Sheet.pdf](file:///p:/java/fatal-character-sheet/source/F.A.T.A.L.%20-%20Character%20Sheet.pdf)
      (стр. 837-847) по карте `data/sheet_coordinates.json` через JVM PDF-библиотеку (например, Apache PDFBox под JRuby)
      со встраиванием Unicode TTF-шрифта (поддержка латиницы и кириллицы) и автоматическим добавлением дополнительных
      листов стр. 847 при числе заклинаний больше 4.
    - **Дополнительный адаптивный макет (`LocalizedSheetExporter`):** собственный многостраничный печатный HTML/PDF-лист
      с локализованными заголовками (`en`/`ru`) и растягиваемыми таблицами снаряжения/заклинаний без жёстких рамок
      ячеек, наряду с сохранением JSON и текстовой сводки.
- Настроить автономную сборку вместо неподдерживаемого для JRuby `Tebako`: реализованы кроссплатформенный workflow
  `.github/workflows/native-builds.yml`, `VERSION`, `packaging/launcher/FatalLauncher.java`,
  `packaging/build-windows-installer.ps1`, `packaging/build-unix-package.sh` и брендированные ресурсы
  `packaging/installer/{windows,linux,macos}/` (по образцу `spechurkin/cyberpunk-red-companion-desktop`: Windows EXE +
  portable ZIP, Linux `.deb`/`.rpm` x64/arm64, macOS `.dmg` arm64/x64, JDK 25 `jlink` + `jpackage`). Локально проверены
  `app-image`, `--smoke-check` и portable ZIP (`-SkipInstaller`); нативные `.exe`/`.deb`/`.rpm`/`.dmg` собираются в
  `native-builds.yml` (локально WiX отсутствует).
- **Критерий готовности:** полный цикл создания и редактирования персонажа выполняется без ручной правки текста и без
  потери состояния при смене языка `en`/`ru`; смоук-тесты UI и экспорт бланка проходят автоматически; собранный
  дистрибутив запускается на чистой системе без предустановленного Ruby/JDK.

---

## 5. Ключевые риски и правила верификации

> [!WARNING]
> Извлечение текста из `source/F.A.T.A.L - Corebook Second Edition.pdf` через стандартные текстовые парсеры искажает
порядок колонок, знаки минуса и диапазоны бросков. Любая новая таблица или спорная формула перед переносом в `data` или
`lib/fatal/` должна проверяться по отрендеренному изображению страницы PDF.

1. **Противоречия внутри книги правил:** при расхождении текста главы, сводной таблицы и бланка персонажа запрещено
   молча выбирать произвольный вариант; расхождение фиксируется в данных (по аналогии
   с [spell_conflicts.json](file:///p:/java/fatal-character-sheet/data/spell_conflicts.json)), выводится через
   `PendingDecisions` для выбора ведущим и документируется
   в [README.md](file:///p:/java/fatal-character-sheet/README.md).
2. **Производительность JRuby + JavaFX при росте справочников:** загрузка `data/*.json` остаётся ленивой и кэшируемой на
   уровне репозиториев, а таблицы на 200-2000 записей (навыки, заклинания, ингредиенты) в UI отображаются через
   виртуализированные контролы (`TableView` / `ListView` с фильтрацией), а не через пересоздание сотен узлов сцены.
3. **Сохранность старых файлов:** чтение в `SnapshotAdapter` покрывается регрессионными фикстурами ранних версий
   (`v1..v37`), гарантируя совместимость ранее созданных персонажей.
