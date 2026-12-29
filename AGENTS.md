# AGENTS.md

## Workflow

Run these steps in order for every codebase task:

1. **Orient via knowledge graph**: Query `graphify-out/graph.json` (`graphify query`, `graphify path`,
   `graphify explain`) before running broad searches or reading full source files. Read only the targeted line ranges
   surfaced by the graph.
    - *Done when*: every touched module, caller, data catalog, and test file is identified with file and line locations.
2. **Establish source truth**: Verify every game formula, table range, prerequisite, and sheet field against
   `source/F.A.T.A.L - Corebook Second Edition.pdf` and `source/F.A.T.A.L. - Character Sheet.pdf`. Render PDF pages to
   images whenever text extraction scrambles columns, minus signs, or multi-column ranges.
    - *Done when*: every implemented constant or rule traces to a verified Corebook page (`pp. X-Y`), and every book
      contradiction or missing table entry is isolated as `unresolved` rather than guessed.
3. **Implement within domain invariants**: Apply minimal changes across `lib/fatal/`, `data/`, `locales/`,
   `bin/fatal.rb`, and `test/` while preserving `roll-preserving`, `unresolved`, `legacy-safe`, and `locale-parity`
   invariants below.
    - *Done when*: new logic uses existing patterns, stores only language-neutral raw rolls and choices, and keeps older
      saved JSON versions valid and readable.
4. **Verify and synchronize**: Run the affected unit tests on MRI Ruby (and JRuby when available), run
   `test/i18n_test.rb` whenever strings or catalog keys change, run `test/ui_smoke.rb` whenever `bin/fatal.rb` changes,
   document new rule assumptions or book conflicts in `README.md`, and run `graphify update .`.
    - *Done when*: all executed checks pass with zero failures, `README.md` reflects any newly surfaced rule ambiguity,
      and `graphify-out/` matches the working tree.

## Domain & Persistence Invariants

- **`source-verified` rules**: Cite Corebook page numbers in module comments or `"source_page"` catalog fields. When a
  summary table disagrees with a skill, spell, or occupation description (or with Appendix 1 Character Sheet pages
  837-847), preserve the conflict metadata or expose an explicit Referee/player choice.
- **`uncensored` & `adult-gated` mechanics**: Implement every Corebook character-sheet subsystem without skipping adult,
  anatomical, bodily, or criminal entries (`Sexuality`, `Debauchery`, `SEXUAL AND RARE FEATURES` on p. 838 including
  genital/chest/orifice measurements wired to `BodyFeature` `crotch`/`chest` modifiers, adult occupations such as
  `whore`, `brotheler`, `courtesan`, `wench`, adult/bodily/gore skills, `Anakim` traits `1..100`, `ChaosRequirements`
  ingredients, and `Mental Illnesses`). Express all mechanics strictly as clinical numbers, formulas, neutral
  identifiers, and concise rulebook translations (no narrative erotica or graphic prose). Enforce the repository
  adulthood gate (`years >= 18 && !%w[infant child puberty].include?(category)`, see `lib/fatal/skill_ledger.rb` and
  `lib/fatal/sheet.rb`) on all sexual anatomy, sexual orientation/debauchery, adult skills, and adult occupations so
  underage characters never roll, allocate, or display them.
- **`unresolved` over fabrication**: Represent missing racial tables, out-of-range modified rolls, unimplemented
  occupation/skill rules, and contradictory formulas explicitly (`nil`, `'?'`, or a pending-choice status). Returning
  `0` or picking an arbitrary default corrupts downstream modifiers.
- **`roll-preserving` state**: Persist raw dice rolls (`abilities`, `body`, `age`, `skill_point_rolls`,
  `occupation_percent_rolls`, trait rolls) and explicit user choices in the character JSON. Compute adjusted
  sub-abilities, age-scaled measurements, encumbrance penalties, and skill modifiers dynamically so reloading or
  changing one choice never mutates base rolls.
- **`legacy-safe` compatibility**: Keep `Fatal::Rules.validate!` and `Fatal::Sheet.render` compatible with all prior
  schema versions (`1..current`). Never silently roll or backfill missing dice into loaded legacy characters; offer an
  explicit user action when backfill is needed (as done for missing `occupation_percent_rolls`).
- **`locale-parity` & neutral saves**: Store English identifiers and keys in character JSON files. Put all user-facing
  labels, sheet templates, catalog item names, and error messages in both `locales/en.json` and `locales/ru.json` with
  identical key sets and `%{...}` placeholder names. Use `meta.decimal_separator` when formatting floating-point sheet
  values.

## Code Style

- **Headers & FCIS boundary**: Start every `.rb` file with `# frozen_string_literal: true`. On line 2 of every `.rb`
  file containing runtime behavior, declare `# pattern: Functional Core`, `# pattern: Imperative Shell`, or
  `# pattern: Mixed (unavoidable)` followed by `# Reason: <one-line justification>` (omit `# pattern:` on constant-only
  files, pure re-exports, and `test/*.rb`). Keep domain models and rule calculators pure (`Functional Core`, passing
  `random: Random.new` into generators); isolate file I/O, `ENV`, and JavaFX widgets in `Imperative Shell` entrypoints.
- **Formatting & typography**:
    - **Ruby (`.rb`)**: UTF-8, LF, 2-space indent, trailing `\n`. Use single quotes `'...'` for static strings and
      `"..."` only for interpolation or escapes. Deep-freeze all constants (`TABLE = [...].freeze`).
    - **JSON (`data/*.json`, `locales/*.json`)**: UTF-8 without BOM, 2-space indent (`JSON.pretty_generate`),
      lexicographically sorted top-level keys, trailing `\n`.
    - **PowerShell (`*.ps1`)**: UTF-8, 4-space indent, Allman braces, `$ErrorActionPreference = 'Stop'`, `PascalCase`
      parameters, `camelCase` locals, `-LiteralPath` on file cmdlets.
    - **Punctuation**: Replace em dashes with colons, commas, semicolons, or parentheses across code, comments, and
      locale strings.
- **Naming & data keys**: Align paths and constants (`lib/fatal/<group>/<snake_case>.rb` ->
  `Fatal::<Group>::<CamelCase>` or `Fatal::<CamelCase>`). End predicates with `?` (`adult?`, `complete?`) and raising
  validators with `!` (`validate!`). Use `'snake_case'` string keys in persisted character hashes and `data/*.json`
  (preserving canonical Corebook proper names like `'Physical Fitness'` and `'Elf, Light'` in ability/race maps), and
  dot-namespaced keys (`sheet.*`, `ui.*`, `errors.*`, `skills.*`, `occupations.*`) in `locales/*.json`.
- **Ruby 4.0 / JRuby 10.1 idioms**:
    - Define immutable value objects with `Data.define(:field, ...)` and return new instances (`merge`, `with`,
      `apply_transition`) rather than mutating inputs.
    - Memoize nullable or boolean derivations with `return @x if defined?(@x)` (reserve `@x ||= ...` for strictly truthy
      values so `nil` `unresolved` results never recompute).
    - Compute currency, weights, and ratios with `Integer` or `Rational` arithmetic (`truncate` where the Corebook drops
      fractions) before formatting floats.
    - Raise `Fatal::Error.new('errors.<key>', **details)` for domain/validation failures and rescue `StandardError`
      (never `Exception`, except on the JavaFX latch boundary in `test/ui_smoke.rb`). Keep dependencies pure-Ruby or JVM
      jars compatible with JRuby 10.1 on JDK 25 (no CRuby C extensions).
- **Comments & tests**: Restrict comments to 1-2 sentence-case lines citing Corebook pages (`# ... (pp. 45, 838).`),
  non-obvious constraints, or `# shortcut: <reason>`; omit banners, emoji, signature echoes, and step-by-step narration.
  Write Minitest cases in `test/*_test.rb` as `def test_<behavior>` using `assert_equal expected, actual`, `assert_nil`,
  `assert_raises(Fatal::Error)` checking `.key`, seeded `Random.new(seed)` fixtures, and `#id` (`scene.lookup('#...')`)
  selectors in JavaFX tests.

## Environment & Verification Commands

- **Windows `tmpdir` quirk**: Set `$env:TMPDIR = (Get-Location).Path` in PowerShell before running Minitest suites so
  `Dir.mktmpdir` in `test/i18n_test.rb` resolves cleanly on Windows.
- **Engine unit suite (headless, MRI Ruby)**:
  ```powershell
  $env:TMPDIR = (Get-Location).Path
  ruby -Itest -e "Dir['test/*_test.rb'].sort.each { |file| require File.expand_path(file) }"
  ```
- **Single test file**:
  ```powershell
  $env:TMPDIR = (Get-Location).Path
  ruby -Itest test/<name>_test.rb
  ```
- **JRuby engine suite & JavaFX UI smoke test** (requires JDK 25, JRuby, JavaFX 25 SDK jars, `jrubyfx 2.0.0`, and an
  active graphical session; paths configured via `.env` or `.tools/`. Keep JRuby's default gem path when running
  Minitest, and add `.tools\gems` for `jrubyfx`):
  ```powershell
  $env:JAVA_HOME = '<path-to-jdk-25>'
  $env:TMPDIR = (Get-Location).Path
  & '<path-to-jruby>\bin\jruby.bat' -Itest -e "Dir['test/*_test.rb'].sort.each { |file| require File.expand_path(file) }"

  $env:GEM_HOME = Join-Path (Get-Location).Path '.tools\gems'
  $env:GEM_PATH = $env:GEM_HOME
  $env:CLASSPATH = ((Get-ChildItem -LiteralPath '.tools\javafx' -Filter '*.jar' -File).FullName -join [IO.Path]::PathSeparator)
  & '<path-to-jruby>\bin\jruby.bat' test\ui_smoke.rb
  ```
- **Knowledge graph sync** (run after modifying repository files):
  ```powershell
  graphify update .
  ```

## Context Pointers

- **`source/F.A.T.A.L - Corebook Second Edition.pdf` & `source/F.A.T.A.L. - Character Sheet.pdf`**: Read when
  implementing or auditing races, anatomy, sub-abilities, occupations, skills, combat, equipment, magic, or the 11-page
  official sheet layout (pp. 837-847).
- **`README.md`**: Read when checking the modifier application order, implemented rule boundaries, or established
  resolutions for Corebook errata and table overlaps.
- **`lib/fatal/rules.rb` & `lib/fatal/sheet.rb`**: Read when adding persisted character fields, schema version checks,
  ability modifier stages, or rendered sheet sections.
- **`lib/fatal/` layout**: `core/` (errors, i18n, race tables, skill modifier, dice engine), `anatomy/` (age, body,
  appearance,
  vision, abilities, movement), `life/` (social, occupation, languages, piety, game_time), `skills/` (skill catalog,
  ledger,
  requirements), `combat/` (weapons, armor, inventory, currency, wounds, combat tracker), `magic/` (points, spells,
  advancement), `effects/` (effects, effect engine), `time/` (world clock), `compendium/` (searchable catalog index),
  `domain/` (OOP aggregates), `builder/` (session, factory, pending decisions), `persistence/` (snapshot adapter),
  `export/` (PDF overlay, printable HTML). Place new modules in the matching folder; data files stay in `data/`
  (use `File.expand_path('../../../data/...', __dir__)`).
- **`data/*.json`**: Read when extending static catalogs (`skills.json`, `occupations.json`,
  `occupation_requirements.json`, `weapons_melee.json`, `equipment_missile.json`, `equipment_common.json`,
  `spell_catalog.json`, `spell_conflicts.json`, `ingredients.json`, `strength_lifting.json`, `sprint.json`,
  `vitality_reference.json`).
- **`locales/en.json`, `locales/ru.json`, & `test/i18n_test.rb`**: Read when adding or changing any UI text, sheet line,
  error code, skill, occupation, weapon, equipment, or discipline label.
- **`bin/fatal.rb` & `test/ui_smoke.rb`**: Read when adding or modifying JavaFX dialogs, controls, language-switching
  state preservation, or interactive smoke assertions.
