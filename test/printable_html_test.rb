# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/export/printable_html'

class PrintableHTMLTest < Minitest::Test
  def test_printed_decisions_match_current_localized_guidance_without_changing_character
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 17)
    original = JSON.generate(character)
    decisions = Fatal::Rules.domain_for(character, validate: true).pending_decisions
    refute_empty decisions

    %i[en ru].each do |locale|
      html = Fatal::Export::PrintableHTML.render(character, locale: locale)
      section = html.match(/<section><h2>(.*?)<\/h2><ul>(.*?)<\/ul><\/section>/m)
      refute_nil section
      assert_equal Fatal::I18n.t(locale, 'ui.creation.title'), CGI.unescapeHTML(section[1])
      labels = section[2].scan(/<li>(.*?)<\/li>/m).flatten.map { |label| CGI.unescapeHTML(label) }
      assert_equal decisions.map { |decision| Fatal::Builder::DecisionGuide.label(decision, locale: locale) }, labels
      refute decisions.any? { |decision| Fatal::Builder::DecisionGuide.route(decision).first == 'sexual_measurements' }
    end
    assert_equal original, JSON.generate(character)
  end

  def test_export_preserves_localized_sheet_and_escapes_character_text
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '<img src=x onerror=alert(1)>', race: 'Human', gender: 'Female', age_years: 17)
    character['character_details'] = { 'notes' => "<script>alert('x')</script>\nТекст & details" }
    html = Fatal::Export::PrintableHTML.render(character, locale: 'ru-RU')
    assert_includes html, '<html lang="ru">'
    assert_includes html, '@media print'
    refute_includes html, '<script>'
    refute_includes html, '<img src='
    assert_includes html, '&lt;script&gt;'
    assert_includes html, 'Текст &amp; details'
    body = html.match(/<pre>(.*?)<\/pre>/m)[1]
    assert_equal Fatal::Sheet.render(character, locale: :ru), CGI.unescapeHTML(body)
    refute_includes CGI.unescapeHTML(body), Fatal::I18n.t(:ru, 'skills.sexual_adeptness')
    assert_includes Fatal::Export::PrintableHTML.render(character, locale: 'zz'), '<html lang="en">'
  end

  def test_tables_grow_and_preserve_every_item_and_spell
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Male', age_years: 10)
    row = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40,
                               'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::Occupation.choose(character, 'mage')
    items = Array.new(7) { |index| { 'name' => "Item <#{index}>", 'quantity' => index + 1, 'weight' => 0.5 } }
    character = Fatal::Inventory.replace(character, items)
    spells = Array.new(7) { |index| { 'name' => "Spell <#{index}>", 'discipline' => 'air', 'level' => 1 } }
    character = Fatal::SpellBook.replace(character, entries: spells)
    character['skill_point_rolls'][0] = 4
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'spellcasting_specific', specialization: 'Spell <0>', points: 2)
    html = Fatal::Export::PrintableHTML.render(character, locale: :ru)
    assert_includes html, '<caption>Характеристики</caption>'
    assert_includes html, '<caption>Снаряжение</caption>'
    assert_includes html, '<caption>Записанные заклинания</caption>'
    assert_equal 7, html.scan(/<th scope="row">Item &lt;\d&gt;<\/th>/).length
    assert_equal 7, html.scan(/<th scope="row">Spell &lt;\d&gt;<\/th>/).length
    assert_match(/<th scope="row">Spell &lt;0&gt;<\/th><td>.*?<\/td><td>1<\/td><td>2<\/td><td>/, html)
    assert_includes html, Fatal::I18n.t(:ru, 'sheet.spell_catalog_status.unknown')
    assert_includes html, '<td>0,50</td>'
    assert_includes html, 'table-header-group'
    assert_equal Fatal::Sheet.render(character, locale: :ru), CGI.unescapeHTML(html.match(/<pre>(.*?)<\/pre>/m)[1])
  end

  def test_inventory_table_shows_item_totals_and_unknown_purchase_balance
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 25)
    armor = { 'name' => 'Helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1,
              'weight' => Fatal::Armor.weight_for('armor_helm_great', race: 'Human'), 'equipped' => true,
              'purchased' => true, 'price_sp' => 2 }
    supplies = { 'name' => 'Supplies <&>', 'quantity' => 3, 'weight' => 0.25, 'purchased' => true }
    character = Fatal::Inventory.replace(character, [armor, supplies])
    character['carried_weight'] = 20
    html = Fatal::Export::PrintableHTML.render(character, locale: :ru)
    assert_includes html, '<th scope="row">Supplies &lt;&amp;&gt;</th><td>3</td><td>0,25</td><td>0,75</td><td>?</td><td>Нет</td><td>Да</td>'
    assert_includes html, '<th scope="row">Используемый переносимый вес (фунты)</th><td>20,00</td>'
    assert_includes html, '<th scope="row">Отмеченные покупки (серебро)</th><td>?</td>'
    assert_includes html, '<th scope="row">Остаток начальных средств (серебро)</th><td>?</td>'
    assert_includes html, '<td>2,00</td><td>Да</td><td>Да</td>'
    assert_equal 20, character['carried_weight']
  end

  def test_identity_and_body_tables_use_current_localized_values
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 25)
    character['character_details'] = { 'player_name' => 'Player <&>', 'homeland' => 'North', 'religion' => 'None' }
    domain = Fatal::Rules.domain_for(character, validate: true)
    html = Fatal::Export::PrintableHTML.render(character, locale: :ru)
    height = format('%.2f', domain.anatomy.current_body.fetch('height_inches')).tr('.', ',')
    weight = format('%.2f', domain.anatomy.current_body.fetch('weight_pounds')).tr('.', ',')
    assert_includes html, '<caption>Личность</caption>'
    assert_includes html, '<caption>Тело и жизненные очки</caption>'
    assert_includes html, '<th scope="row">Игрок</th><td>Player &lt;&amp;&gt;</td>'
    assert_includes html, "<th scope=\"row\">Рост (дюймы)</th><td>#{height}</td>"
    assert_includes html, "<th scope=\"row\">Вес (фунты)</th><td>#{weight}</td>"
    assert_includes html, "<th scope=\"row\">Очки жизни</th><td>#{domain.anatomy.life_points}</td>"
    foot = domain.anatomy.current_body.fetch('foot_inches').map { |value| format('%.2f', value).tr('.', ',') }.join(' - ')
    assert_includes html, "<th scope=\"row\">Длина стопы / окружность кулака (дюймы)</th><td>#{foot}</td>"
    assert_equal Fatal::Sheet.render(character, locale: :ru), CGI.unescapeHTML(html.match(/<pre>(.*?)<\/pre>/m)[1])
    legacy = JSON.parse(JSON.generate(character))
    legacy['version'] = 1
    legacy_html = Fatal::Export::PrintableHTML.render(legacy, locale: :en)
    assert_includes legacy_html, '<th scope="row">Age (years)</th><td>?</td>'
    assert_includes legacy_html, '<th scope="row">Height (in)</th><td>?</td>'
  end

  def test_adult_measurement_table_uses_resolved_values_and_hides_minors
    %w[Male Female].each do |gender|
      character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: gender, age_years: 25)
      domain = Fatal::Rules.domain_for(character, validate: true)
      original = JSON.generate(character)
      html = Fatal::Export::PrintableHTML.render(character, locale: :en)
      assert_includes html, '<caption>Adult anatomical measurements</caption>'
      if gender == 'Male'
        value = domain.anatomy.sexual_measurements['length_inches']
        expected = value ? format('%.2f', value) : '?'
        assert_includes html, "<th scope=\"row\">Genital length (in)</th><td>#{expected}</td>"
        refute_includes html, 'Vaginal depth potential (in)'
      else
        value = domain.anatomy.sexual_measurements['depth_inches']
        assert_includes html, "<th scope=\"row\">Vaginal depth potential (in)</th><td>#{format('%.2f', value)}</td>"
        refute_includes html, 'Genital length (in)'
      end
      assert_equal original, JSON.generate(character)
      character['age']['years'] = 17
      character['skill_point_rolls'] = character['skill_point_rolls'].first(17)
      character['occupation_percent_rolls'] = character['occupation_percent_rolls'].first(17)
      character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
      minor = Fatal::Export::PrintableHTML.render(character, locale: :en)
      refute_includes minor, '<caption>Adult anatomical measurements</caption>'
      refute_includes minor, 'Genital length (in)'
      refute_includes minor, 'Vaginal depth potential (in)'
    end
  end

  def test_body_points_table_preserves_current_damage_and_unknown_head
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 25)
    html = Fatal::Export::PrintableHTML.render(character, locale: :en)
    assert_includes html, '<caption>Body-part points</caption>'
    assert_includes html, '<th scope="row">head and face (shared)</th><td>?</td><td>?</td>'
    character = Fatal::Vitality.choose_head_face_proportion(character, 8)
    character = Fatal::Wounds.apply(character, part: 'left_foot', damage: 1)
    original = JSON.generate(character)
    maximum = Fatal::Vitality.body_parts(character)
    current = Fatal::Wounds.state(character).fetch('parts')
    html = Fatal::Export::PrintableHTML.render(character, locale: :ru)
    label = Fatal::I18n.t(:ru, 'body_parts.left_foot')
    assert_includes html, "<th scope=\"row\">#{label}</th><td>#{maximum['left_foot']}</td><td>#{current['left_foot']}</td>"
    assert_equal original, JSON.generate(character)
    legacy = character.merge('version' => 1, 'head_face_percent' => nil).reject { |key, _| key == 'wounds' }
    html = Fatal::Export::PrintableHTML.render(legacy, locale: :en)
    assert_includes html, '<th scope="row">left foot</th><td>?</td><td>?</td>'
  end

  def test_disposition_and_temperament_tables_follow_current_state
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 25)
    character['mental_illnesses'] = [{ 'rolls' => [52] }]
    domain = Fatal::Rules.domain_for(character, validate: true)
    html = Fatal::Export::PrintableHTML.render(character, locale: :en)
    assert_includes html, '<caption>Disposition</caption>'
    assert_includes html, '<caption>Temperament</caption>'
    assert_includes html, "<th scope=\"row\">Ethicality</th><td>#{domain.abilities.base_disposition['Ethicality']}</td><td>#{domain.abilities.adjusted_disposition['Ethicality']}</td>"
    assert_includes html, "<th scope=\"row\">Sanguine</th><td>#{domain.abilities.base_temperament['Sanguine']}</td><td>?</td>"
    assert_includes html, 'Temperament ranking is unresolved'
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 7 }
    updated = Fatal::MentalIllnesses.roll_temperament(character, random: random)
    adjusted = Fatal::Rules.domain_for(updated, validate: true).abilities.adjusted_temperament.fetch('Sanguine')
    html = Fatal::Export::PrintableHTML.render(updated, locale: :en)
    assert_includes html, "<th scope=\"row\">Sanguine</th><td>#{domain.abilities.base_temperament['Sanguine']}</td><td>#{adjusted}</td>"
    legacy = character.merge('version' => 1)
    html = Fatal::Export::PrintableHTML.render(legacy, locale: :en)
    assert_includes html, '<th scope="row">Ethicality</th><td>?</td><td>?</td><td>?</td>'
    tied = character.reject { |key, _| key == 'mental_illnesses' }
    tied['temperament'] = { 'Sanguine' => 50, 'Choleric' => 54, 'Melancholic' => 10, 'Phlegmatic' => 10 }
    html = Fatal::Export::PrintableHTML.render(tied, locale: :en)
    assert_includes html, 'Dominant and secondary are tied among: Sanguine / Choleric'
  end

  def test_skill_tables_keep_specializations_and_age_gate
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Female', age_years: 17)
    character['skill_point_rolls'][16] = 6
    character = Fatal::SkillLedger.replace(character, year: 17, skill_id: 'musical_instrument', specialization: 'Lute <&>', points: 1)
    character = Fatal::SkillLedger.replace(character, year: 17, skill_id: 'musical_instrument', specialization: 'Flute', points: 1)
    html = Fatal::Export::PrintableHTML.render(character, locale: :en)
    assert_includes html, '<caption>Skills and specializations</caption>'
    assert_includes html, '<caption>Other skills (reference only)</caption>'
    assert_includes html, '<th scope="row">Musical Instrument (Lute &lt;&amp;&gt;)</th>'
    assert_includes html, '<th scope="row">Musical Instrument (Flute)</th>'
    refute_includes html, Fatal::I18n.t(:en, 'skills.sexual_adeptness')
    refute_includes html, Fatal::I18n.t(:en, 'skills.seduction')
    assert_includes html, '<th scope="row">Appraise</th>'
    assert_equal Fatal::Sheet.render(character, locale: :en), CGI.unescapeHTML(html.match(/<pre>(.*?)<\/pre>/m)[1])
  end

  def test_table_keeps_missing_legacy_wisdom_unresolved
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: 'Test', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [82]
    %w[anakim_wisdom_traits anakim_appearance_traits anakim_natural_weapon_traits anakim_skill_traits].each { |key| character.delete(key) }
    html = Fatal::Export::PrintableHTML.render(character, locale: :en)
    assert_match(/<th scope="row">Drive<\/th><td>\d+<\/td><td>\?<\/td><td>\?<\/td>/, html)
    assert_includes html, 'Trait 82: Wisdom rolls are missing'
  end

  def test_export_can_be_saved_without_changing_character
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Male')
    original = JSON.generate(character)
    html = Fatal::Export::PrintableHTML.render(character, locale: :en)
    Dir.mktmpdir('fatal-html-test-', Dir.pwd) do |directory|
      path = File.join(directory, 'sheet.html')
      assert_equal html.bytesize, Fatal::Sheet.write_text(path, html)
      assert_equal html, File.read(path, encoding: 'UTF-8')
      assert_empty Dir.glob(File.join(directory, '.fatal-save-*'))
    end
    assert_equal original, JSON.generate(character)
  end

  def test_extended_summary_localizes_coins_advancement_diseases_and_gates_phobias
    adult = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Male', age_years: 25)
    adult = Fatal::Combat::Treasure.credit_purse(adult, { 'gold' => 3, 'silver' => 2 })
    adult['advancement'] = { 'level' => 2, 'ap' => 15, 'unspent_sp' => 4 }
    adult['diseases'] = [{ 'id' => 'bubonic_plague' }]
    adult_phobia_id, adult_phobia_spec = Fatal::Phobias.catalog.find { |_id, spec| spec['adult'] && !spec['out_of_scope'] }
    oos_phobia_id, oos_phobia_spec = Fatal::Phobias.catalog.find { |_id, spec| spec['out_of_scope'] }
    adult['phobias'] = [
      {
        'primary' => { 'id' => 'polyphobia', 'roll' => 368 },
        'extra_count' => 2,
        'extras' => [
          { 'id' => 'ablutophobia', 'roll' => 1 },
          { 'id' => adult_phobia_id, 'roll' => adult_phobia_spec.fetch('roll') }
        ]
      }
    ]
    adult_en = Fatal::Export::PrintableHTML.render(adult, locale: :en)
    assert_includes adult_en, '3 gp'
    assert_includes adult_en, '2 sp'
    assert_includes adult_en, 'Level 2 | AP 15 | SP 4'
    assert_includes adult_en, 'Polyphobia'
    assert_includes adult_en, 'Ablutophobia'
    assert_includes adult_en, adult_phobia_spec.fetch('name')
    assert_includes adult_en, Fatal::I18n.t(:en, 'diseases.bubonic_plague')

    filtered_oos = Fatal::Export::PrintableHTML.send(
      :format_phobias,
      [{ 'primary' => { 'id' => oos_phobia_id }, 'extras' => [{ 'id' => 'ablutophobia' }] }],
      true,
      :en
    )
    assert_equal ['Ablutophobia'], filtered_oos

    adult_ru = Fatal::Export::PrintableHTML.render(adult, locale: :ru)
    assert_includes adult_ru, '3 зм'
    assert_includes adult_ru, '2 см'
    assert_includes adult_ru, Fatal::I18n.t(:ru, 'export.print.advancement_summary', level: 2, ap: 15, sp: 4)
    assert_includes adult_ru, Fatal::I18n.t(:ru, 'diseases.bubonic_plague')

    minor = JSON.parse(JSON.generate(adult))
    minor['age']['years'] = 17
    minor['skill_point_rolls'] = minor['skill_point_rolls'].first(17)
    minor['occupation_percent_rolls'] = minor['occupation_percent_rolls'].first(17)
    minor['occupation'] = Fatal::Occupation.generate(minor, random: Random.new(1))
    minor_html = Fatal::Export::PrintableHTML.render(minor, locale: :en)
    assert_includes minor_html, 'Ablutophobia'
    refute_includes minor_html, adult_phobia_spec.fetch('name')
    refute_includes minor_html, oos_phobia_spec.fetch('name')
  end

  def test_minor_spell_table_hides_adult_spells
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Caster', race: 'Human', gender: 'Male', age_years: 17)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    raw = Fatal::SpellBook.replace(raw, entries: [
      { 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 },
      { 'name' => 'Develop Breasts', 'discipline' => 'earth', 'level' => 2 }
    ])
    minor_html = Fatal::Export::PrintableHTML.render(raw, locale: :en)
    caption = Regexp.escape(Fatal::I18n.t(:en, 'export.print.spells'))
    spell_table = minor_html[/<table><caption>#{caption}<\/caption>.*?<\/table>/m]
    refute_nil spell_table
    assert_includes spell_table, 'Call Fog'
    refute_includes spell_table, 'Develop Breasts'

    raw['age']['years'] = 25
    raw['skill_point_rolls'] = Array.new(25, 1)
    raw['occupation_percent_rolls'] = Array.new(25, 50)
    adult_html = Fatal::Export::PrintableHTML.render(raw, locale: :en)
    adult_table = adult_html[/<table><caption>#{caption}<\/caption>.*?<\/table>/m]
    assert_includes adult_table, 'Develop Breasts'
  end

  def test_xss_vectors_are_escaped_across_all_user_text_fields
    xss = '"><svg onload=alert(1)><script>alert(2)</script>\'&'
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: xss, race: 'Human', gender: 'Male', age_years: 25)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    raw['character_details'] = { 'player_name' => xss, 'homeland' => xss, 'religion' => xss, 'notes' => xss }
    raw['skill_point_rolls'][0] = 6
    raw = Fatal::SkillLedger.replace(raw, year: 1, skill_id: 'musical_instrument', specialization: '<img src=x onerror=1>', points: 1)
    raw = Fatal::Inventory.replace(raw, [{ 'name' => '<script>inv</script>&"', 'quantity' => 1, 'weight' => 1 }])
    raw = Fatal::SpellBook.replace(raw, entries: [{ 'name' => '<svg/onload=1>&"', 'discipline' => 'air', 'level' => 1 }])
    raw['magical_items'] = [{ 'name' => '"><img src=x onerror=2>' }]

    html = Fatal::Export::PrintableHTML.render(raw, locale: :en)
    refute_includes html, '<script>'
    refute_includes html, '<svg'
    refute_includes html, '<img '
    refute_includes html, '"><svg'
    assert_includes html, '&lt;svg onload=alert(1)&gt;'
    assert_includes html, '&lt;script&gt;alert(2)&lt;/script&gt;'
    assert_includes html, '&lt;img src=x onerror=1&gt;'
    assert_includes html, '&lt;svg/onload=1&gt;&amp;&quot;'
  end

  def test_legacy_versions_and_unknown_age_hide_adult_content_and_render_all_ru_coins
    [1, 2, 3].each do |version|
      legacy = {
        'version' => version,
        'name' => 'Legacy',
        'race' => 'Human',
        'gender' => 'Female',
        'abilities' => Fatal::Rules::ABILITIES.transform_values { |subs| subs.to_h { |s| [s, 100] } },
        'temperament' => Fatal::Rules::TEMPERAMENTS.to_h { |t| [t, 50] }
      }
      legacy['disposition'] = { 'Ethicality' => 50, 'Morality' => 50 } if version >= 2
      if version >= 3
        legacy['body'] = { 'height_inches' => 65, 'weight_pounds' => 125, 'head_inches' => 21.0, 'foot_inches' => [8, 9], 'handedness' => 'right' }
      end
      html = Fatal::Export::PrintableHTML.render(legacy, locale: :en)
      assert_includes html, '<html lang="en">'
      assert_includes html, 'Legacy'
      refute_includes html, '<caption>Adult anatomical measurements</caption>'
      refute_includes html, 'Develop Breasts'
    end

    adult = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Coins', race: 'Human', gender: 'Male', age_years: 25)
    adult['purse'] = { 'gp' => 1, 'ep' => 2, 'sp' => 3, 'cp' => 4, 'bp' => 5 }
    ru_html = Fatal::Export::PrintableHTML.render(adult, locale: :ru)
    ['1 зм', '2 эм', '3 см', '4 мм', '5 бм'].each { |coin| assert_includes ru_html, coin }

    adult_phobia_id, adult_phobia_spec = Fatal::Phobias.catalog.find { |_id, spec| spec['adult'] && !spec['out_of_scope'] }
    unknown_age = JSON.parse(JSON.generate(adult))
    unknown_age['version'] = 3
    unknown_age.delete('age')
    unknown_age['phobias'] = [{ 'primary' => { 'id' => adult_phobia_id, 'roll' => adult_phobia_spec.fetch('roll') }, 'extra_count' => 0, 'extras' => [] }]
    unknown_html = Fatal::Export::PrintableHTML.render(unknown_age, locale: :en)
    refute_includes unknown_html, adult_phobia_spec.fetch('name')
    refute_includes unknown_html, '<caption>Adult anatomical measurements</caption>'

    nil_wt = JSON.parse(JSON.generate(adult))
    nil_wt['inventory'] = [{ 'name' => 'Weightless', 'quantity' => 1, 'weight' => nil }]
    err = assert_raises(Fatal::Error) { Fatal::Export::PrintableHTML.render(nil_wt, locale: :en) }
    assert_equal 'errors.invalid_inventory', err.key
    unvalidated = Fatal::Rules.domain_for(nil_wt, validate: false)
    table_html = Fatal::Export::PrintableHTML.send(:inventory_table, unvalidated, :en)
    assert_includes table_html, '<th scope="row">Weightless</th><td>1</td><td>?</td><td>?</td>'
  end
end
