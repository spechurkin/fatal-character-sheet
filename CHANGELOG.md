# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0]

### Added

- Offline F.A.T.A.L. Second Edition (Mean System) desktop application on JRuby 10.1.3.0, JDK 25, JavaFX 25, and PDFBox
  3.0.8.
- Complete Corebook page coverage across all 18 chapters and 7 appendices (`980` pages audited in `rules_coverage.md`,
  `0 NOT_ANALYZED`).
- 6 character generation modes (`random`, `guided`, `manual`, `hybrid`, `npc`, `batch`) with deterministic seeding,
  formula tracing, `Undo`/`Redo`, and `PendingDecisions` tracking.
- Full subsystems: 20 sub-abilities, anatomy and `18+` adult-gated tables, Anakim traits (`1..100`), 163 occupations,
  220 skills with year-by-year chronology, melee/missile weapons, layered armor and wounds, combat tracker, 468 spells,
  2000 ingredients, 2000 random magical effects, magical items, natural substances, warfare, world clock, effect engine,
  campaigns, Aedile tools, and a 21-category compendium.
- 15-tab JavaFX workspace with Light/Dark book theme, command palette (`Ctrl+K`), persistent dice tray, Player/Aedile
  role modes, and live `en`/`ru` switching (`4115` synchronized locale keys).
- Language-neutral JSON persistence (`v1..v37+` compatible) with atomic writes, rolling `.bak` backups, standalone
  printable HTML export, and partial overlay export onto both English and Russian 11-page PDF character sheets (with
  mandatory minor redaction).
- Native packaging and CI workflow (`.github/workflows/native-builds.yml`) for Windows bilingual WiX 7 MSI (`en-US`/
  `ru-RU`) and portable ZIP, macOS DMG (`arm64`/`x64`), and Linux `.deb`/`.rpm` (`x64`/`arm64`) with SHA-256 checksums.
