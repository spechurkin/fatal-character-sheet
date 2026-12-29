# F.A.T.A.L. Character Sheet

[![](https://github.com/spechurkin/fatal-character-sheet/actions/workflows/native-builds.yml/badge.svg?branch=master)](https://github.com/spechurkin/fatal-character-sheet/actions/workflows/native-builds.yml)
[![](https://img.shields.io/github/v/tag/spechurkin/fatal-character-sheet?sort=semver&label=version)](https://github.com/spechurkin/fatal-character-sheet/tags)

An offline desktop app for creating characters and running campaigns in F.A.T.A.L. Second Edition (Mean System). It
covers all 18 chapters and 7 appendices of the 980-page Corebook, works without an account or internet connection, and
switches live between English and Russian.

Adult tables stay locked behind an 18+ age check. Non-consensual violence, slave trading, and torture are excluded.

## Download

Get the package for your system on [GitHub Releases](https://github.com/spechurkin/fatal-character-sheet/releases).
Each download bundles Java 25, JRuby, JavaFX, PDFBox, and both the English and Russian character sheet PDFs.

| Platform                       | Package                                           | Install                                                                           |
|--------------------------------|---------------------------------------------------|-----------------------------------------------------------------------------------|
| Windows (64-bit)               | `FATAL.Character.Sheet-<version>.msi`             | Run the installer (`en-US`/`ru-RU`); installs for your user with no admin rights. |
| Windows (portable)             | `FATAL.Character.Sheet-<version>-windows.zip`     | Unzip and launch `FATAL Character Sheet\FATAL Character Sheet.exe`.               |
| macOS (Apple Silicon)          | `FATAL.Character.Sheet-<version>-macos-arm64.dmg` | Open the DMG and drag the app to `Applications`.                                  |
| macOS (Intel)                  | `FATAL.Character.Sheet-<version>-macos-x64.dmg`   | Open the DMG and drag the app to `Applications`.                                  |
| Linux (Debian, Ubuntu, Mint)   | `.deb` (`amd64` / `arm64`)                        | Open in your software manager or run `sudo apt install ./<file>.deb`.             |
| Linux (Fedora, RHEL, openSUSE) | `.rpm` (`x86_64` / `aarch64`)                     | Open in your package manager or run `sudo dnf install ./<file>.rpm`.              |

Every package includes a `.sha256` checksum file. Because releases are not signed with paid certificates, Windows or
macOS may warn about an unknown publisher on first launch. On Windows, open "More info" and choose "Run anyway". On
macOS, allow the app in System Settings under Privacy & Security.

## What it covers

You can roll characters randomly, follow guided creation, build manually in Constructor mode, mix rolled and chosen
values, or generate NPCs in batches with reproducible seeds and Undo/Redo. Original dice rolls stay intact when you
change a choice later, and open player or Referee decisions stay collected in one list.

The rules engine handles all 20 sub-abilities, race/gender/age modifiers, anatomy and appearance, Anakim traits
(`1..100`), `163` occupations, `220` skills with year-by-year chronology, melee and missile weapons, layered armor,
wounds and natural healing, `468` spells, `2,000` ingredients, `2,000` random magical effects, magical items, herbs and
poisons, treasure, and mass warfare.

At the table, the workspace splits into 15 tabs in a monochrome book theme with light and dark modes, a command palette
(`Ctrl+K`), a dice tray, a searchable compendium, an encounter tracker, a game clock, and separate Player and Referee
(Aedile) views. You can save language-neutral JSON files, print standalone HTML sheets, export plain-text summaries, or
fill the official 11-page English or Russian PDF sheet directly (underage sheets automatically redact adult sections).

## Save files

Installed builds keep characters, campaigns, and settings outside the application folder so app updates never touch your
data:

- Windows: `%LOCALAPPDATA%\fatal-character-sheet\workspace`
- macOS: `~/Library/Application Support/fatal-character-sheet/workspace`
- Linux: `~/.local/share/fatal-character-sheet/workspace` (or `$XDG_DATA_HOME/fatal-character-sheet/workspace`)

The app writes saves atomically and keeps up to `20` automatic `.bak` backups per character. For portable storage,
create a `workspace` folder next to the executable or set `FATAL_WORKSPACE_DIR`. Running directly from a source checkout
saves to `./workspace/` by default.

## Limitations

The PDF exporter currently fills the main header, 20 abilities, skills, languages, armor, weapons, spells, notes, an
inventory schedule, and an appended text summary; remaining fields are not mapped yet.

Where the Corebook has misprints, missing rows, or conflicting tables, the app leaves values unresolved (`?`), asks the
Referee, or puts a toggle in Settings instead of guessing. The full page-by-page audit lives in
[rules_coverage.md](rules_coverage.md).

<details>
<summary>Corebook discrepancies and catalog gaps</summary>

- Catalog gaps: `20/59` melee weapons lack `general_type` and `59/59` lack penetration columns; `8` footwear/glove items
  have no armor-damage row on pp. `479-480`; `15/220` skills have no tied ability; `15/468` spells lack `magic_points`,
  `317/468` short descriptions end at `320` characters, and `pages_in_spellbook` is unfilled. Lunar month lengths,
  aging, BPP healing, timed coma recovery, and multi-layer armor damage require manual tracking.
- Page numbering: `Warfare` begins on PDF page `803` (the TOC lists `833`); Appendix 1 spans `820-831` and Appendix 2
  spans `832-846`, separate from the standalone sheet's printed numbers (`837-847`).
- Ch. 1-3: Anakim trait `73` (shared head/face BPP pool) and rounding need a Referee ruling; trait `92` doubles `LP`
  healing only; trait `95` blocks non-magical weapons. Alternative abilities use `1d1000` (fixing the `d100` misprint on
  p. `100`); a stabilization roll of `14` succeeds.
- Ch. 2 and 6: Cup size `100` (`>D`) maps to `'dd'` (`+4`) in Sexuality (p. `155`); the `451-499` gap in Intoxication
  stays unresolved; overlapping name ranges (`120`, `301-350` Human; `271-272` Elf) and rerolls (`217-218`, `97-100`)
  require explicit selection.
- Ch. 7-8: Racial occupation tables (pp. `28-33`) override Chapter 7 race bans while keeping ability and disposition
  prerequisites. `Silence` lets you pick between the summary table (p. `321`) and description (p. `378`);
  `Dismemberment`, `Impaling`, and `Mangling` have no separate check (pp. `343, 357, 361`); Townsperson roll `476`
  offers both printed rows.
- Ch. 9-10: Coin weight (`240/lb` vs `128/lb`, p. `402`) and falling damage (`8d8` table vs `8d20` example, p. `482`)
  are configurable in Settings; encumbrance gaps (`25-26/50-51/75-76/95`, p. `469`) stay open; morale checks treat
  `roll <= target` as staying.
- Ch. 11-18: `Demokritos' Table Gimmicks` (`16` vs `8` MP, pp. `558`/`506`) is configurable; `Green Tourmaline` (`1000`
  vs `100000` sp, pp. `768`/`770`); `MagicalItems` keeps the p. `706` (`1d1000`/`3d10`) and p. `714` (`990` gap)
  discrepancies; `Aedile Elf` (p. `942`) is empty.
- Excluded content: non-consensual sexual content (p. `193`), minor-directed adult entries, slave trading (p. `420`),
  torture (p. `431`), and `13` out-of-scope ingredients are excluded completely.

</details>

## Build from source

Source builds require JDK 25, JRuby 10.1.3.0, JavaFX SDK 25, `jrubyfx 2.0.0`, and PDFBox 3.0.8 (`pdfbox`, `fontbox`,
`pdfbox-io`, `commons-logging 1.3.5`).

<details>
<summary>Commands for running, testing, packaging, and translations</summary>

### Run

```powershell
# Install jrubyfx
& 'C:\path\to\jruby\bin\jruby.bat' -S gem install jrubyfx -v 2.0.0

# Launch (or configure JAVA_HOME, JRUBY_HOME, JAVAFX_HOME in .env using .env.example)
.\run.ps1 -JavaHome 'C:\path\to\jdk-25' -JRubyHome 'C:\path\to\jruby' -JavaFxHome 'C:\path\to\javafx-sdk-25'
```

### Tests

```powershell
# MRI Ruby (engine + i18n parity; 5 PDFBox tests skipped)
$env:TMPDIR = (Get-Location).Path
ruby -Itest test\i18n_test.rb
ruby -Itest -e "Dir['test/*_test.rb'].sort.each { |file| require File.expand_path(file) }"

# JRuby + PDFBox (full suite)
$env:JAVA_HOME = 'C:\path\to\jdk-25'
$env:FATAL_PDFBOX_TEST_FONT = 'C:\Windows\Fonts\arial.ttf'
$env:CLASSPATH = ((Get-ChildItem -LiteralPath '.tools\pdfbox' -Filter '*.jar' -File).FullName -join [IO.Path]::PathSeparator)
& 'C:\path\to\jruby\bin\jruby.bat' -Itest -e "Dir['test/*_test.rb'].sort.each { |file| require File.expand_path(file) }"

# Interactive JavaFX smoke test
$env:GEM_HOME = Join-Path (Get-Location).Path '.tools\gems'
$env:GEM_PATH = $env:GEM_HOME
$env:CLASSPATH = ((Get-ChildItem -LiteralPath '.tools\javafx' -Filter '*.jar' -File).FullName -join [IO.Path]::PathSeparator)
& 'C:\path\to\jruby\bin\jruby.bat' test\ui_smoke.rb
```

### Installers

- Windows (needs WiX Toolset v7 with `WixToolset.UI.wixext` and `WixToolset.Util.wixext`, `wix eula accept wix7`, and
  Windows SDK `MsiTran.exe`):
  ```powershell
  powershell -ExecutionPolicy Bypass -File packaging\build-windows-installer.ps1
  # Portable ZIP and app-image only:
  powershell -ExecutionPolicy Bypass -File packaging\build-windows-installer.ps1 -SkipInstaller
  ```
- Linux and macOS: `packaging/build-unix-package.sh <deb|rpm|dmg> <x64|arm64> [version]`
- Automated releases: pushing a `vMAJOR.MINOR.PATCH` tag matching [VERSION](VERSION) on `main`/`master` triggers
  [.github/workflows/native-builds.yml](.github/workflows/native-builds.yml) and publishes all packages to GitHub
  Releases.

### Translations

Copy [locales/en.json](locales/en.json) to `locales/<code>.json`, translate the values (including `meta.display_name`),
and keep every key and `%{...}` placeholder intact. Check parity with `ruby -Itest test/i18n_test.rb`.

</details>

## License

Application source code, build scripts, and interface translations use the [BSD-3-Clause](LICENSE) license. Original PDF
character sheets in `source/` belong to their respective copyright holders and are not covered by the code license.
