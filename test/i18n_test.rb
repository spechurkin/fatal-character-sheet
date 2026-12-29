# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class I18nTest < Minitest::Test
  def test_catalogs_have_the_same_keys_and_placeholders
    files = Dir.glob(File.join(Fatal::I18n::LOCALES_DIR, '*.json'))
    catalogs = files.to_h do |file|
      [File.basename(file, '.json'), JSON.parse(File.read(file, encoding: 'UTF-8'))]
    end
    assert_includes catalogs.keys, 'en'
    assert_includes catalogs.keys, 'ru'
    catalogs.each do |locale, catalog|
      assert_equal catalogs['en'].keys.sort, catalog.keys.sort, locale
      catalogs['en'].each do |key, english|
        assert_equal english.scan(/%\{([a-zA-Z_]\w*)\}/).flatten.sort,
                     catalog.fetch(key).scan(/%\{([a-zA-Z_]\w*)\}/).flatten.sort, "#{locale}: #{key}"
      end
    end
  end

  def test_all_domain_identifiers_have_translations
    names = ['Random', 'Male', 'Female'] + Fatal::Rules::RACES.map(&:first) +
            Fatal::Rules::ABILITIES.keys + Fatal::Rules::ABILITIES.values.flatten + Fatal::Rules::TEMPERAMENTS
    %w[en ru].each do |locale|
      names.uniq.each { |name| refute_match(/\Aentities\./, Fatal::I18n.name(locale, name), "#{locale}: #{name}") }
    end
  end

  def test_all_skill_names_have_translations
    %w[en ru].each do |locale|
      Fatal::SkillDefinition.catalog.each_key do |id|
        refute_equal "skills.#{id}", Fatal::I18n.t(locale, "skills.#{id}"), "#{locale}: #{id}"
      end
    end
  end

  def test_all_occupation_names_have_translations
    %w[en ru].each do |locale|
      (Fatal::Occupation.data.fetch('names').keys + ['slave']).each do |id|
        refute_equal "occupations.#{id}", Fatal::I18n.t(locale, "occupations.#{id}"), "#{locale}: #{id}"
      end
    end
  end

  def test_all_spell_names_have_translations_and_round_trip
    spells = Fatal::SpellBook.catalog + Fatal::SpellBook.conflicts
    %w[en ru].each do |locale|
      seen = {}
      spells.each do |spell|
        canonical = spell.fetch('name')
        key = Fatal::SpellBook.key_for(canonical)
        translated = Fatal::I18n.t(locale, "spells.#{key}")
        refute_equal "spells.#{key}", translated, "#{locale}: #{canonical}"
        assert_equal translated, Fatal::SpellBook.display_name(canonical, locale: locale)
        assert_equal canonical, Fatal::SpellBook.canonical_name(translated, locale: locale)
        assert_equal canonical, Fatal::SpellBook.canonical_name(translated.downcase, locale: locale)
        refute seen.key?(translated.downcase), "duplicate #{locale} spell translation: #{translated}"
        seen[translated.downcase] = canonical
      end
    end
    assert_equal 'Custom Spell', Fatal::SpellBook.display_name('Custom Spell', locale: :ru)
    assert_equal 'Custom Spell', Fatal::SpellBook.canonical_name('Custom Spell', locale: :ru)

    Fatal::SpellBook.catalog.each do |spell|
      %w[en ru].each do |locale|
        if spell['range']
          range_key = Fatal::SpellBook.key_for(spell['range'])
          refute_equal "spell_ranges.#{range_key}", Fatal::I18n.t(locale, "spell_ranges.#{range_key}"), "#{locale}: #{spell['range']}"
        end
        if spell['duration']
          duration_key = Fatal::SpellBook.key_for(spell['duration'])
          refute_equal "spell_durations.#{duration_key}", Fatal::I18n.t(locale, "spell_durations.#{duration_key}"), "#{locale}: #{spell['duration']}"
        end
      end
    end
    assert_equal 'Прикосновение', Fatal::SpellBook.display_range('Touch', locale: :ru)
    assert_equal 'Мгновенная', Fatal::SpellBook.display_duration('Instantaneous', locale: :ru)
    assert_equal 'Custom Range', Fatal::SpellBook.display_range('Custom Range', locale: :ru)
    assert_equal 'Custom Duration', Fatal::SpellBook.display_duration('Custom Duration', locale: :ru)
  end

  def test_region_fallbacks_interpolation_and_unknown_keys
    assert_equal 'Сохранено: A', Fatal::I18n.t('ru-RU', 'ui.status.saved', path: 'A')
    assert_equal 'Saved: A', Fatal::I18n.t('fr-CA', 'ui.status.saved', path: 'A')
    assert_equal 'en', Fatal::I18n.resolve(nil)
    assert_equal 'missing.key', Fatal::I18n.t('ru', 'missing.key')
    assert_equal 'Saved: %{path}', Fatal::I18n.t('en', 'ui.status.saved')
    assert_equal 'Сохранено: A', Fatal::I18n.t('ru_RU.UTF-8', 'ui.status.saved', path: 'A')
    assert_equal 'en', Fatal::I18n.resolve('fr-CA')
    assert_equal 'en', Fatal::I18n.resolve('')
    assert_equal 'en', Fatal::I18n.resolve('../ru')
    assert_equal 'ru', Fatal::I18n.resolve('ru@posix')
    assert_equal 'missing.key', Fatal::I18n.t('en', 'missing.key')
    assert_equal 'missing.key', Fatal::I18n.t('fr-CA', 'missing.key')
    assert_equal 'missing.key', Fatal::I18n.t(nil, 'missing.key')
    assert_equal 'missing.key', Fatal::I18n.t('', 'missing.key')
    assert_equal 'Saved: %{other}', Fatal::I18n.t('en', 'ui.status.saved', path: '%{other}', other: 'X')
  end

  def test_catalogs_format_and_value_hygiene
    files = Dir.glob(File.join(Fatal::I18n::LOCALES_DIR, '*.json')).sort
    refute_empty files
    files.each do |file|
      raw = File.binread(file)
      refute raw.start_with?("\xEF\xBB\xBF".b), "#{file}: unexpected UTF-8 BOM"
      refute raw.include?("\r\n".b), "#{file}: unexpected CRLF"
      assert raw.end_with?("\n".b), "#{file}: missing trailing LF"
      data = JSON.parse(raw.dup.force_encoding('UTF-8'))
      assert_equal data.keys.sort, data.keys, "#{file}: keys must be sorted"
      data.each do |key, value|
        assert_kind_of String, value, "#{file}: #{key}"
        refute value.strip.empty?, "#{file}: empty value for #{key}"
        refute value.include?("\u2014"), "#{file}: em dash in #{key}"
      end
    end
  end

  def test_placeholder_parity_helper_detects_mismatches
    placeholders = ->(text) { text.scan(/%\{([a-zA-Z_][a-zA-Z0-9_]*)\}/).flatten.sort }
    assert_equal %w[a b], placeholders.call('First %{b}, second %{a}')
    refute_equal placeholders.call('Hello %{name}'), placeholders.call('Привет %{user}')
    refute_equal placeholders.call('Count %{count}'), placeholders.call('Количество')
  end

  def test_new_locale_is_discovered_and_falls_back_for_missing_values
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'en.json'), JSON.generate('meta.display_name' => 'English', 'greeting' => 'Hello %{name}', 'only_en' => 'EN fallback', 'only_ru' => 'EN base'))
      File.write(File.join(dir, 'ru.json'), JSON.generate('meta.display_name' => 'Русский', 'only_ru' => 'RU fallback'))
      File.write(File.join(dir, 'ru-ru.json'), JSON.generate('greeting' => 'Привет %{name}'))
      File.write(File.join(dir, 'fr.json'), JSON.generate('meta.display_name' => 'Français'))
      File.write(File.join(dir, 'fr-ca.json'), JSON.generate('greeting' => 'Salut %{name}'))
      File.write(File.join(dir, 'broken.json'), '{')
      File.write(File.join(dir, 'array.json'), '[]')
      File.write(File.join(dir, 'bad_type.json'), JSON.generate('k' => 123))
      File.write(File.join(dir, 'bad!code.json'), JSON.generate('k' => 'v'))
      catalog = Fatal::I18n::Catalog.new(dir)

      assert_equal %w[en fr fr-ca ru ru-ru], catalog.locales
      assert_equal 'fr', catalog.resolve('fr-FR')
      assert_equal 'ru-ru', catalog.resolve('ru-RU')
      assert_equal 'en', catalog.resolve('de-DE')
      assert_equal 'Salut Ana', catalog.t('fr-CA', 'greeting', name: 'Ana')
      assert_equal 'Hello Ana', catalog.t('fr', 'greeting', name: 'Ana')
      assert_equal 'Français', catalog.t('fr-CA', 'meta.display_name')
      assert_equal 'EN fallback', catalog.t('fr-CA', 'only_en')
      assert_equal 'Привет Ана', catalog.t('ru-RU', 'greeting', name: 'Ана')
      assert_equal 'RU fallback', catalog.t('ru-RU', 'only_ru')
      assert_equal 'EN fallback', catalog.t('ru-RU', 'only_en')
      assert_equal 'no.such.key', catalog.t('ru-RU', 'no.such.key')
    end
  end
end
