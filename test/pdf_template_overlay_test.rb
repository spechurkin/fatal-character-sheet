# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/export/pdf_template_overlay'

class PdfTemplateOverlayTest < Minitest::Test
  def character
    Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Тест', race: 'Human', gender: 'Female', age_years: 25)
  end

  def spell_character
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Test', race: 'Human', gender: 'Male', age_years: 25)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    spells = Array.new(5) { |index| { 'name' => "Spell #{index}", 'discipline' => 'air', 'level' => 1 } }
    Fatal::SpellBook.replace(raw, entries: spells)
  end

  def test_projection_uses_current_values_and_keeps_legacy_data_unresolved
    raw = character
    original = JSON.generate(raw)
    entries = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru)
    assert_operator entries.length, :>=, 112
    by_key = entries.to_h { |entry| [entry.fetch('key'), entry.fetch('value')] }
    assert_equal 'Тест', by_key['name']
    assert_equal 'Женский', by_key['gender']
    assert_equal Fatal::Rules.domain_for(raw).abilities.score('Physique', 'Health').to_s, by_key['ability.Health']
    domain = Fatal::Rules.domain_for(raw)
    assert_equal domain.anatomy.life_points.to_s, by_key['life_points']
    assert_equal domain.combat.base_armor.to_s, by_key['base_current_armor']
    assert_equal Fatal::I18n.t(:ru, "appearance.eyes.#{domain.anatomy.eye_color}"), by_key['eyes']
    assert_equal Fatal::I18n.t(:ru, 'sheet.vision_short.near', distance: 500, modifier: -9), by_key['vision']
    assert_equal Fatal::I18n.t(:ru, 'appearance.length_short.shoulder'), by_key['hair_length']
    assert_equal Fatal::I18n.t(:ru, 'marital_status.unhappily_married'), by_key['marital_status']
    assert_equal domain.life_path.birthday_year_ky.to_s, by_key['birth_year']
    assert_equal domain.abilities.lifting.fetch('dead_lift').to_s, by_key['dead_lift']
    assert_equal domain.abilities.finger_precision.to_s, by_key['finger_precision']
    assert_equal domain.life_path.language_profile.fetch('language_limit').to_s, by_key['language_limit']
    assert_equal domain.abilities.adjusted_disposition.fetch('Ethicality').to_s, by_key['ethical_points']
    assert_equal Fatal::I18n.t(:ru, "disposition.ethicality.#{domain.abilities.disposition_profile.ethicality}"), by_key['disposition']
    assert_equal "/ #{Fatal::I18n.t(:ru, "disposition.morality.#{domain.abilities.disposition_profile.morality}")}", by_key['disposition_morality']
    assert_equal domain.abilities.adjusted_temperament.fetch('Choleric').to_s, by_key['choleric']
    assert_equal Fatal::I18n.name(:ru, domain.abilities.temperament_ranking.fetch('dominant').first), by_key['primary_temperament']
    assert_equal format('%.2f', domain.anatomy.current_body.fetch('head_inches')).tr('.', ','), by_key['head_circumference']
    assert_equal format('%.2f', domain.anatomy.sexual_measurements.fetch('depth_inches')).tr('.', ','), by_key['vaginal_depth']
    refute by_key.key?('manhood_length')
    legacy = raw.merge('version' => 1)
    by_key = Fatal::Export::PdfTemplateOverlay.entries(legacy, locale: :en).to_h { |entry| [entry.fetch('key'), entry.fetch('value')] }
    assert_equal '?', by_key['age']
    assert_equal '?', by_key['height']
    refute by_key.key?('sexuality')
    refute by_key.key?('debauchery')
    assert_equal original, JSON.generate(raw)
  end

  def test_encumbrance_table_uses_exact_lifting_ranges_and_current_body
    raw = character
    original = JSON.generate(raw)
    domain = Fatal::Rules.domain_for(raw)
    lifting = domain.abilities.lifting
    dead = lifting.fetch('dead_lift')
    number = ->(value) { format('%.2f', value).tr('.', ',') }
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal "<#{number.call(Rational(dead * 25, 100))} фунт.", values.fetch('encumbrance.unencumbered')
    assert_equal "#{number.call(Rational(dead * 26, 100))}-#{number.call(Rational(dead * 50, 100))} фунт.", values.fetch('encumbrance.light')
    assert_equal "#{number.call(Rational(dead * 76, 100))}-<#{number.call(Rational(dead * 95, 100))} фунт.", values.fetch('encumbrance.heavy')
    body = domain.anatomy.current_body.fetch('weight_pounds')
    assert_equal "#{number.call(dead + body)} / #{number.call(lifting.fetch('bench_press') + body)} фунт.", values.fetch('encumbrance.pull_push')
    assert_equal original, JSON.generate(raw)
    legacy = raw.merge('version' => 1)
    values = Fatal::Export::PdfTemplateOverlay.entries(legacy).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('encumbrance.pull_push')
  end

  def test_sensitive_fields_are_absent_for_minors_even_when_old_rolls_remain
    raw = character
    raw['age']['years'] = 17
    raw['skill_point_rolls'] = raw['skill_point_rolls'].first(17)
    raw['occupation_percent_rolls'] = raw['occupation_percent_rolls'].first(17)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    raw['mental_illnesses'] = [{ 'rolls' => [250] }]
    raw['body_features']['attractive_roll'] = 52
    raw['body_features']['repulsive_roll'] = 62
    entries = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en)
    refute_includes entries.map { |entry| entry['key'] }, 'sexuality'
    refute_includes entries.map { |entry| entry['key'] }, 'debauchery'
    refute_includes entries.map { |entry| entry['key'] }, 'vaginal_depth'
    refute entries.any? { |entry| entry['key'].start_with?('health_note.mental.') }
    values = entries.to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('attractive_feature')
    assert_equal '?', values.fetch('repulsive_feature')
    assert_includes entries.map { |entry| entry['key'] }, 'foot_size'
    assert raw.key?('sexuality')
  end

  def test_minor_export_rejects_unrecognized_template
    raw = character
    raw['age']['years'] = 17
    raw['skill_point_rolls'] = raw['skill_point_rolls'].first(17)
    raw['occupation_percent_rolls'] = raw['occupation_percent_rolls'].first(17)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    error = assert_raises(Fatal::Error) { Fatal::Export::PdfTemplateOverlay.render(raw, template: __FILE__, font: '') }
    assert_equal 'errors.pdf_template_unsupported', error.key
  end

  def test_minor_pdf_contains_only_sanitized_original_pages
    skip 'JRuby and PDFBox test classpath required' unless RUBY_ENGINE == 'jruby' && ENV['FATAL_PDFBOX_TEST_FONT']

    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Minor', race: 'Human', gender: 'Female', age_years: 17)
    raw = Fatal::CharacterDetails.update(raw, 'notes' => (1..21).map { |index| "Note #{index}" }.join("\n"))
    template = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
    result = Fatal::Export::PdfTemplateOverlay.render(raw, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    document = Java::OrgApachePdfbox::Loader.loadPDF(result.pdf.to_java_bytes)
    begin
      text = Java::OrgApachePdfboxText::PDFTextStripper.new.get_text(document)
      refute_match(/sexuality|debauchery|sexual adeptness|seduction|manhood|vaginal|hymen|areola/i, text)
      assert_includes text, 'Foot length / fist circumference'
      assert_includes text, 'Minor'
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 12
      stripper.end_page = 12
      assert_includes stripper.get_text(document), 'Note 21'
      original = Java::OrgApachePdfbox::Loader.loadPDF(java.io.File.new(template))
      original_image = Java::OrgApachePdfboxRendering::PDFRenderer.new(original).renderImageWithDPI(3, 144)
      begin
        assert (180..340).step(2).any? { |x| (788..870).step(2).any? { |y| (original_image.getRGB(x, y) & 0xffffff) != 0xffffff } }
      ensure
        original_image.flush
        original.close
      end
      renderer = Java::OrgApachePdfboxRendering::PDFRenderer.new(document)
      [3, 11].each do |page|
        image = renderer.renderImageWithDPI(page, 144)
        begin
          pixels = (180..340).step(2).flat_map do |x|
            (788..870).step(2).map { |y| image.getRGB(x, y) & 0xffffff }
          end
          assert pixels.all? { |pixel| pixel == 0xffffff }, "adult section visible on page #{page + 1}"
        ensure
          image.flush
        end
      end
    ensure
      document.close
    end
  end

  def test_pdf_notes_continue_after_blank_lines_without_losing_text
    skip 'JRuby and PDFBox test classpath required' unless RUBY_ENGINE == 'jruby' && ENV['FATAL_PDFBOX_TEST_FONT']

    raw = Fatal::CharacterDetails.update(character, 'notes' => (['First line'] + Array.new(19, '') + ['After blank lines']).join("\n"))
    original = JSON.generate(raw)
    template = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
    result = Fatal::Export::PdfTemplateOverlay.render(raw, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    document = Java::OrgApachePdfbox::Loader.loadPDF(result.pdf.to_java_bytes)
    begin
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 4
      stripper.end_page = 4
      assert_includes stripper.get_text(document), 'First line'
      stripper.start_page = 12
      stripper.end_page = 12
      assert_includes stripper.get_text(document), 'After blank lines'
      assert_equal original, JSON.generate(raw)
    ensure
      document.close
    end
  end

  def test_unresolved_intelligence_does_not_create_derived_pdf_values
    raw = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male', age_years: 25)
    raw['version'] = 33
    raw['anakim_traits'] = [73]
    raw['anakim_trait_details'] = [nil]
    raw['anakim_physical_traits'] = [nil]
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    %w[ability.Language language_limit vocabulary math_level object_assembly].each { |key| assert_equal '?', values.fetch(key), key }
  end

  def test_male_anatomy_uses_stored_measurements
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    raw = Fatal::SexualMeasurements.choose_crotch_scope(raw, 'both')
    raw = Fatal::SexualMeasurements.choose_size_modifier(raw, 'table')
    original = JSON.generate(raw)
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    measurement = Fatal::Rules.domain_for(raw).anatomy.sexual_measurements
    assert_equal format('%.2f', measurement.fetch('length_inches')), values.fetch('manhood_length')
    assert_equal format('%.2f', measurement.fetch('circumference_inches')), values.fetch('manhood_circumference')
    refute values.key?('vaginal_depth')
    assert_equal original, JSON.generate(raw)
  end

  def test_tied_primary_temperaments_do_not_invent_a_secondary
    raw = character
    raw['temperament'] = { 'Sanguine' => 48, 'Choleric' => 52, 'Melancholic' => 10, 'Phlegmatic' => 10 }
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal 'Sanguine / Choleric', values.fetch('primary_temperament')
    assert_equal '?', values.fetch('secondary_temperament')
  end

  def test_invested_skill_is_placed_on_original_skill_page_without_changing_rolls
    raw = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'climb', specialization: nil, points: 2)
    original = JSON.generate(raw)
    entries = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en)
    fields = entries.select { |entry| entry['key'].start_with?('skill.climb.') }.to_h { |entry| [entry['key'], entry] }
    skill = Fatal::Rules.domain_for(raw).skills.invested_entries.find { |entry| entry.id == 'climb' }
    assert_equal 4, fields.length
    assert_equal 4, fields.fetch('skill.climb.total').fetch('page')
    assert_equal skill.total_modifier.to_s, fields.fetch('skill.climb.total').fetch('value')
    assert_equal skill.definition.base_modifier(raw).to_s, fields.fetch('skill.climb.base').fetch('value')
    assert_equal skill.total_points.to_s, fields.fetch('skill.climb.points').fetch('value')
    assert_equal original, JSON.generate(raw)
  end

  def test_reference_skill_shows_base_and_curve_without_inventing_investment
    raw = character
    definition = Fatal::SkillDefinition.catalog.fetch('agriculture')
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal definition.base_modifier(raw).to_s, values.fetch('skill.agriculture.base')
    assert_equal definition.learning_curve.to_s, values.fetch('skill.agriculture.curve')
    refute values.key?('skill.agriculture.points')
    refute values.key?('skill.agriculture.total')

    legacy = raw.merge('version' => 1)
    values = Fatal::Export::PdfTemplateOverlay.entries(legacy, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    refute values.key?('skill.agriculture.points')
    refute values.key?('skill.agriculture.total')
  end

  def test_skills_missing_from_original_form_are_listed_without_inventing_points
    raw = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'cheesemaking', specialization: nil, points: 2)
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru)
    values = fields.to_h { |entry| [entry['key'], entry['value']] }
    %w[bladesmithing bowyer carving cheesemaking].each do |id|
      assert_equal Fatal::I18n.t(:ru, "skills.#{id}"), values.fetch("skill.supplemental.#{id}.name")
    end
    assert_equal '2', values.fetch('skill.supplemental.cheesemaking.points')
    assert_equal '?', values.fetch('skill.supplemental.carving.base')
    refute values.key?('skill.supplemental.bowyer.points')
    refute values.key?('skill.supplemental.bowyer.total')
    familiarity = fields.find { |field| field['key'] == 'skill.spellcasting_familiarity.base' }
    assert_equal 7, familiarity.fetch('page')
    assert_equal 314.2, familiarity.fetch('y')
    assert_equal original, JSON.generate(raw)
  end

  def test_specializations_use_separate_rows_and_keep_their_points
    raw = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'Sword', points: 1)
    raw = Fatal::SkillLedger.replace(raw, year: 2, skill_id: 'weapon_specific', specialization: 'Spear', points: 2)
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en)
    rows = fields.select { |field| field['key'].match?(/\Askill\.specialization\.\d+\.name\z/) }
    sword = rows.find { |field| field['value'].include?('Sword') }
    spear = rows.find { |field| field['value'].include?('Spear') }
    refute_nil sword
    refute_nil spear
    refute_equal sword['y'], spear['y']
    assert_equal 8, sword['page']
    values = fields.to_h { |field| [field['key'], field['value']] }
    assert_equal '1', values.fetch(sword['key'].sub(/name\z/, 'points'))
    assert_equal '2', values.fetch(spear['key'].sub(/name\z/, 'points'))
    assert_equal original, JSON.generate(raw)
  end

  def test_language_columns_preserve_spoken_and_written_choices
    raw = Fatal::Languages.choose_native(character, 'Sapian')
    raw = Fatal::SkillLedger.replace(raw, year: 1, skill_id: 'language_speak', specialization: 'SAPIAN', points: 1)
    raw = Fatal::SkillLedger.replace(raw, year: 2, skill_id: 'language_read_write', specialization: 'Sapian', points: 1)
    before = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en)
    spoken = fields.select { |field| field['key'].start_with?('language.spoken.') }
    written = fields.select { |field| field['key'].start_with?('language.written.') }
    assert_equal ['Sapian'], spoken.map { |field| field['value'] }
    assert_equal ['Sapian'], written.map { |field| field['value'] }
    assert_equal 2, spoken.first['page']
    assert_equal before, JSON.generate(raw)
  end

  def test_special_abilities_show_saved_traits_and_hide_adult_traits_for_minors
    raw = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    raw['version'] = 31
    raw['age']['years'] = 10
    raw['skill_point_rolls'] = Array.new(10, 1)
    raw['occupation_percent_rolls'] = Array.new(10, 50)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    raw['anakim_traits'] = [1, 21, 71]
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).select { |entry| entry['key'].start_with?('special_ability.') }
    assert_equal 4, fields.length
    assert_equal Fatal::I18n.t(:en, 'sheet.anakim_trait', roll: 21, page: 13).strip, fields.first.fetch('value')
    assert_equal Fatal::I18n.t(:en, 'anakim_trait_effect.electricity_resistance').strip, fields.last.fetch('value')
    assert fields.all? { |entry| entry['page'] == 2 }
    refute fields.any? { |entry| entry['value'] == Fatal::I18n.t(:en, 'sheet.anakim_trait', roll: 1, page: 13).strip }
    assert_equal original, JSON.generate(raw)
  end

  def test_current_body_points_reflect_wounds_without_splitting_shared_head_pool
    raw = Fatal::Vitality.choose_head_face_proportion(character, 8)
    raw = Fatal::Wounds.apply(raw, part: 'upper_torso', damage: 2)
    before = JSON.generate(raw)
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    current = Fatal::Wounds.state(raw).fetch('parts')
    life = Fatal::Wounds.state(raw).fetch('life')
    assert_equal "#{life} / #{Fatal::Vitality.life(raw)}", values.fetch('life_points')
    assert_equal current.fetch('upper_torso').to_s, values.fetch('body_points.current.upper_torso')
    assert_equal current.fetch('upper_torso').to_s, values.fetch('body_diagram.current.upper_torso')
    assert_equal current.fetch('right_hand').to_s, values.fetch('body_diagram.current.right_hand')
    assert_equal '?', values.fetch('body_diagram.current.face')
    assert_equal current.fetch('right_hand').to_s, values.fetch('body_points.current.right_hand')
    assert_equal current.fetch('head_face').to_s, values.fetch('body_points.current.head_face')
    assert_equal '?', values.fetch('body_points.current.head')
    assert_equal '?', values.fetch('body_points.current.face')
    assert_equal before, JSON.generate(raw)
  end

  def test_unarmored_diagram_requires_a_recorded_inventory_and_resolved_defense
    raw = character
    refute Fatal::Rules.domain_for(raw).wealth.has_inventory?
    values = Fatal::Export::PdfTemplateOverlay.entries(raw).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('body_diagram.armor.head.brawling')
    unarmored = Fatal::Inventory.replace(raw, [])
    expected = Fatal::Rules.domain_for(unarmored).combat.unarmored_defense.to_s
    values = Fatal::Export::PdfTemplateOverlay.entries(unarmored).to_h { |entry| [entry['key'], entry['value']] }
    %w[head face upper_torso left_hand right_foot].each do |part|
      %w[brawling hacking pounding stabbing].each { |type| assert_equal expected, values.fetch("body_diagram.armor.#{part}.#{type}") }
    end
    item = { 'name' => 'Gambeson', 'catalog_id' => 'armor_gambeson', 'quantity' => 1, 'weight' => 2, 'equipped' => true }
    armored = Fatal::Inventory.replace(raw, [item])
    values = Fatal::Export::PdfTemplateOverlay.entries(armored).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('body_diagram.armor.upper_torso.brawling')
    assert_equal '?', values.fetch('body_diagram.armor.left_hand.hacking')
  end

  def test_base_armor_is_racial_and_does_not_include_equipped_armor
    raw = character
    item = { 'name' => 'Gambeson', 'catalog_id' => 'armor_gambeson', 'quantity' => 1, 'weight' => 2, 'equipped' => true, 'integrity_damage' => 2 }
    raw = Fatal::Inventory.replace(raw, [item])
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '10', fields.fetch('base_current_armor')
    assert_equal '3/3/2/2', fields.fetch('armor.0.bonus')
    assert_equal '3', fields.fetch('armor.0.integrity')
    assert_equal '-1', fields.fetch('armor.0.silence')
    assert_equal '?', fields.fetch('armor.0.spell_failure')
    assert_operator Fatal::Rules.domain_for(raw).combat.zonal_protection.fetch('upper_torso').fetch('brawling'), :>, 10
  end

  def test_paired_equipped_armor_combines_weight_and_penalties
    item = { 'name' => 'Steel bracer', 'catalog_id' => 'armor_bracers_steel', 'quantity' => 2, 'weight' => 1,
             'equipped' => true, 'equipped_side' => 'both' }
    raw = Fatal::Inventory.replace(character, [item])
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '2.00', fields.fetch('armor.0.weight')
    assert_equal '-4', fields.fetch('armor.0.hide')
    assert_includes fields.fetch('armor.0.properties'), Fatal::I18n.t(:en, 'ui.inventory.side.both')
  end

  def test_armor_entries_continue_on_an_extra_page
    items = Array.new(11) do
      { 'name' => 'Gambeson', 'catalog_id' => 'armor_gambeson', 'quantity' => 1, 'weight' => 2, 'equipped' => true }
    end
    raw = Fatal::Inventory.replace(character, items)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry] }
    assert_equal 1, fields.fetch('armor.9.name').fetch('page')
    assert_equal 11, fields.fetch('armor.10.name').fetch('page')
    assert_equal 1, fields.fetch('armor.10.name').fetch('template_page')
  end

  def test_melee_weapon_rows_preserve_catalog_facts_and_unresolved_choices
    items = [
      { 'name' => 'Axe', 'catalog_id' => 'weapon_axe_battle_foot', 'quantity' => 1, 'weight' => 4 },
      { 'name' => 'Polearm', 'catalog_id' => 'weapon_polearm_bec_de_corbin', 'quantity' => 1, 'weight' => 6 }
    ]
    raw = Fatal::Inventory.replace(character, items)
    name = Fatal::Inventory.display_name(items.first, locale: :en)
    raw = Fatal::SkillLedger.replace(raw, year: 1, skill_id: 'weapon_specific', specialization: name, points: 1)
    raw = Fatal::WeaponTraining.choose_attack_type(raw, name, 'SA')
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal name, fields.fetch('weapon.0.name')
    assert_equal 'SA', fields.fetch('weapon.0.type')
    assert_equal '48', fields.fetch('weapon.0.size')
    assert_equal '3d10+2', fields.fetch('weapon.0.damage')
    assert_equal '?', fields.fetch('weapon.0.attacks')
    assert_equal '?', fields.fetch('weapon.1.damage')
    assert_equal original, JSON.generate(raw)
  end

  def test_missile_weapon_uses_catalog_delivery_and_keeps_ammunition_unresolved
    items = [
      { 'name' => 'Shortbow', 'catalog_id' => 'missile_shortbow', 'quantity' => 1, 'weight' => 2 },
      { 'name' => 'Arrows', 'catalog_id' => 'missile_arrows_12', 'quantity' => 1, 'weight' => 2 },
      { 'name' => 'Bolts', 'catalog_id' => 'missile_bolts_20', 'quantity' => 1, 'weight' => 3 }
    ]
    raw = Fatal::Inventory.replace(character, items)
    raw = Fatal::SkillLedger.replace(raw, year: 1, skill_id: 'aim', specialization: 'Shortbow', points: 1)
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    skill = Fatal::Rules.domain_for(raw).skills.invested_entries.find { |entry| entry.id == 'aim' && entry.specialization == 'Shortbow' }
    assert_equal 'Shortbow', values.fetch('weapon.0.name')
    assert_equal '20', values.fetch('weapon.0.delivery')
    assert_equal '2.00', values.fetch('weapon.0.weight')
    assert_equal '48', values.fetch('weapon.0.size')
    assert_equal '60.00', values.fetch('weapon.0.fulcrum')
    assert_equal 'A', values.fetch('weapon.0.type')
    assert_equal skill.definition.base_modifier(raw).to_s, values.fetch('weapon.0.modifier')
    assert_equal '1d12', values.fetch('weapon.0.damage')
    assert_equal 'Arrows (12 with quiver)', values.fetch('weapon.1.name')
    assert_equal '2.00', values.fetch('weapon.1.weight')
    assert_equal '?', values.fetch('weapon.1.delivery')
    assert_equal '?', values.fetch('weapon.1.damage')
    assert_equal 'Bolts (20 with quiver)', values.fetch('weapon.2.name')
    assert_equal '3.00', values.fetch('weapon.2.weight')
    assert_equal '?', values.fetch('weapon.2.delivery')

    raw = Fatal::SkillLedger.replace(raw, year: 2, skill_id: 'hurl', specialization: 'Shortbow', points: 1)
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('weapon.0.modifier')
    assert_equal '?', values.fetch('weapon.0.check')
  end

  def test_inventory_appendix_preserves_items_and_adds_pages
    items = Array.new(46) { |index| { 'name' => "Item #{index}", 'quantity' => 3, 'weight' => 0.25 } }
    raw = Fatal::Inventory.replace(character, items)
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru).to_h { |entry| [entry['key'], entry] }
    assert_equal '0,25', fields.fetch('inventory.0.unit_weight').fetch('value')
    assert_equal '0,75', fields.fetch('inventory.0.total_weight').fetch('value')
    assert_equal '?', fields.fetch('inventory.0.unit_price').fetch('value')
    assert_equal 11, fields.fetch('inventory.44.item').fetch('page')
    assert_equal 12, fields.fetch('inventory.45.item').fetch('page')
    assert_equal(-1, fields.fetch('inventory.45.item').fetch('template_page'))
    assert_equal original, JSON.generate(raw)
  end

  def test_thrown_weapon_preserves_unclear_range_and_conditional_damage
    items = [
      { 'name' => 'Hatchet', 'catalog_id' => 'missile_hatchet', 'quantity' => 1, 'weight' => 2 },
      { 'name' => 'Oil flask', 'catalog_id' => 'missile_oil_flask', 'quantity' => 1, 'weight' => 1 }
    ]
    raw = Fatal::Inventory.replace(character, items)
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', values.fetch('weapon.0.fulcrum')
    assert_equal 'Strength-/10', Fatal::WeaponTraining.missile_catalog.fetch('missile_hatchet').fetch('range_rule')
    assert_equal '1d10', values.fetch('weapon.0.damage')
    assert_equal '?', values.fetch('weapon.1.damage')
    assert_equal %w[1d8 1d4], Fatal::WeaponTraining.missile_catalog.fetch('missile_oil_flask').fetch('damage_sequence')
  end

  def test_spell_entries_use_saved_data_and_continue_on_extra_page
    raw = spell_character
    original = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry] }
    assert_equal 'Spell 0', fields.fetch('spell.0.name').fetch('value')
    assert_equal '1', fields.fetch('spell.0.level').fetch('value')
    assert_equal 'Spell 4', fields.fetch('spell.4.name').fetch('value')
    assert_equal 10, fields.fetch('spell.0.name').fetch('page')
    assert_equal 11, fields.fetch('spell.4.name').fetch('page')
    assert_equal 10, fields.fetch('spell.4.name').fetch('template_page')
    assert_equal '5', fields.fetch('spell_counts.0.1').fetch('value')
    assert_equal '0', fields.fetch('spell_counts.0.2').fetch('value')
    assert_equal '5', fields.fetch('spell_counts.1.1').fetch('value')
    assert_equal 11, fields.fetch('spell_counts.1.1').fetch('page')
    assert_equal original, JSON.generate(raw)
  end

  def test_spell_counts_remain_unknown_when_spellbook_was_never_recorded
    raw = spell_character.reject { |key, _| key == 'known_spells' }
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', fields.fetch('spell_counts.0.1')
    assert_equal '?', fields.fetch('spell_counts.0.10')
  end

  def test_chaos_spell_components_use_saved_rolls_without_new_randomness
    raw = spell_character
    raw['occupation'] = { 'roll' => 791, 'choice' => nil }
    raw = Fatal::SpellBook.replace(raw, entries: [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 }])
    pending = Fatal::Export::PdfTemplateOverlay.entries(raw).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal '?', pending.fetch('spell.0.chant')
    assert_equal '?', pending.fetch('spell.0.ingredients')
    raw = Fatal::ChaosRequirements.generate(raw, random: Random.new(3))
    original = JSON.generate(raw)
    components = Fatal::ChaosRequirements.for_spell(raw, Fatal::SpellBook.entries(raw).first)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal 'Призыв тумана', fields.fetch('spell.0.name')
    assert_equal components['chant'] || 'нет', fields.fetch('spell.0.chant')
    expected = components['ingredients'].empty? ? 'нет' : components['ingredients'].join(', ')
    assert_equal expected, fields.fetch('spell.0.ingredients')
    assert_equal original, JSON.generate(raw)
  end

  def test_health_notes_preserve_allergy_choices_and_mental_continuations
    raw = character
    raw['abilities']['Physique']['Health'] = 50
    raw['allergy_rolls'][0] = { 'type_roll' => 3, 'mammal_scope_roll' => 90, 'distance_roll' => 12 }
    raw = Fatal::Allergies.choose_species(raw, '0' => 'Cat')
    raw['mental_illnesses'] = [250, 400, 700, 92].map { |roll| { 'rolls' => [roll] } }
    before = JSON.generate(raw)
    fields = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry] }
    assert_includes fields.fetch('health_note.allergy.0').fetch('value'), 'Cat'
    assert_includes fields.fetch('health_note.allergy.0').fetch('value'), '12'
    assert_equal Fatal::I18n.t(:en, 'mental_illness.depression'), fields.fetch('health_note.mental.0').fetch('value')
    assert_equal 11, fields.fetch('health_note.mental.3').fetch('page')
    assert_equal 3, fields.fetch('health_note.mental.3').fetch('template_page')
    assert_equal before, JSON.generate(raw)
  end

  def test_pdf_overlay_retains_template_and_reports_text_that_does_not_fit
    skip 'JRuby and PDFBox test classpath required' unless RUBY_ENGINE == 'jruby' && ENV['FATAL_PDFBOX_TEST_FONT']

    template = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
    raw = character
    raw['character_details'] = { 'homeland' => 'A' * 100, 'player_name' => 'ABCDEFGHIJKLMNOPQRSTUVWXY', 'religion' => "X\u{1f600}" }
    font_document = Java::OrgApachePdfboxPdmodel::PDDocument.new
    begin
      font = Java::OrgApachePdfboxPdmodelFont::PDType0Font.load(font_document, java.io.File.new(ENV.fetch('FATAL_PDFBOX_TEST_FONT')))
      assert_operator font.get_string_width(raw['character_details']['player_name']) * 8 / 1000.0, :>, 123
      assert_operator font.get_string_width(raw['character_details']['player_name']) * 6 / 1000.0, :<=, 123
      text = ('слово ' * 60) + ('W' * 180)
      lines = Fatal::Export::PdfTemplateOverlay.send(:summary_lines, text, font, [])
      assert_equal text, lines.join
      assert lines.first.end_with?(' ')
    ensure
      font_document.close
    end
    result = Fatal::Export::PdfTemplateOverlay.render(raw, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'), locale: :ru)
    assert result.pdf.start_with?('%PDF-')
    assert_includes result.issues, { 'field' => 'homeland', 'reason' => 'overflow' }
    assert_includes result.issues, { 'field' => 'religion', 'reason' => 'unsupported_character' }
    assert_includes result.issues, { 'field' => 'summary.text', 'reason' => 'unsupported_character' }
    refute result.issues.any? { |issue| issue['field'] == 'player_name' }
    weapon = { 'name' => 'Axe', 'catalog_id' => 'weapon_axe_battle_foot', 'quantity' => 1, 'weight' => 4 }
    weapon_pdf = Fatal::Export::PdfTemplateOverlay.render(Fatal::Inventory.replace(character, [weapon]), template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'), locale: :ru)
    refute weapon_pdf.issues.any? { |issue| issue['field'] == 'weapon.0.name' }
    weapon_document = Java::OrgApachePdfbox::Loader.loadPDF(weapon_pdf.pdf.to_java_bytes)
    begin
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 2
      stripper.end_page = 2
      assert_includes stripper.get_text(weapon_document), 'Пехотный'
      assert_includes stripper.get_text(weapon_document), 'боевой топор'
    ensure
      weapon_document.close
    end
    inventory = Array.new(46) { |index| { 'name' => "Item #{index}", 'quantity' => 3, 'weight' => 0.25 } }
    inventory_pdf = Fatal::Export::PdfTemplateOverlay.render(Fatal::Inventory.replace(character, inventory), template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    inventory_document = Java::OrgApachePdfbox::Loader.loadPDF(inventory_pdf.pdf.to_java_bytes)
    begin
      assert_operator inventory_document.number_of_pages, :>, 13
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 13
      stripper.end_page = 13
      assert_includes stripper.get_text(inventory_document), 'Item 45'
    ensure
      inventory_document.close
    end
    many = character
    many['skill_point_rolls'][0, 24] = (1..24).map { |year| Fatal::SkillPoints.rule_for(race: many['race'], age: many['age'], year: year).first }
    many['skill_allocations'] = 71.times.map do |index|
      { 'year' => index / 3 + 1, 'skill_id' => 'weapon_specific', 'specialization' => "item #{index}", 'points' => 1 }
    end
    many['skill_allocations'].concat(9.times.map do |index|
      { 'year' => index + 1, 'skill_id' => 'language_speak', 'specialization' => "language #{index}", 'points' => 1 }
    end)
    overflow = Fatal::Export::PdfTemplateOverlay.render(many, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    refute_includes overflow.issues, { 'field' => 'skill.specializations', 'reason' => 'overflow' }
    expanded = Java::OrgApachePdfbox::Loader.loadPDF(overflow.pdf.to_java_bytes)
    begin
      assert_operator expanded.number_of_pages, :>, 14
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 9
      stripper.end_page = 9
      first_page = stripper.get_text(expanded)
      assert_includes first_page, 'item 0'
      refute_includes first_page, 'item 35'
      stripper.start_page = 12
      stripper.end_page = 12
      assert_includes stripper.get_text(expanded), 'item 35'
      stripper.start_page = 13
      stripper.end_page = 13
      overflow_page = stripper.get_text(expanded)
      assert_includes overflow_page, 'item 70'
      assert_includes overflow_page, 'Cheesemaking'
      stripper.start_page = 14
      stripper.end_page = 14
      assert_includes stripper.get_text(expanded), 'language 8'
    ensure
      expanded.close
    end
    refute_includes overflow.issues, { 'field' => 'language.spoken', 'reason' => 'overflow' }
    health = character
    health['mental_illnesses'] = [250, 400, 700, 92].map { |roll| { 'rolls' => [roll] } }
    health_pdf = Fatal::Export::PdfTemplateOverlay.render(health, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    health_document = Java::OrgApachePdfbox::Loader.loadPDF(health_pdf.pdf.to_java_bytes)
    begin
      assert_operator health_document.number_of_pages, :>, 12
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 12
      stripper.end_page = 12
      assert_includes stripper.get_text(health_document), Fatal::I18n.t(:en, 'mental_illness.bipolar')
    ensure
      health_document.close
    end
    spell_pdf = Fatal::Export::PdfTemplateOverlay.render(spell_character, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'))
    assert_includes spell_pdf.issues, { 'field' => 'spell.0.requirements', 'reason' => 'unresolved' }
    assert_includes spell_pdf.issues, { 'field' => 'spell.0.requirements', 'reason' => 'unmet' }
    spell_document = Java::OrgApachePdfbox::Loader.loadPDF(spell_pdf.pdf.to_java_bytes)
    begin
      assert_operator spell_document.number_of_pages, :>, 12
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 12
      stripper.end_page = 12
      assert_includes stripper.get_text(spell_document), 'Spell 4'
    ensure
      spell_document.close
    end
    document = Java::OrgApachePdfbox::Loader.loadPDF(result.pdf.to_java_bytes)
    begin
      assert_operator document.number_of_pages, :>, 11
      stripper = Java::OrgApachePdfboxText::PDFTextStripper.new
      stripper.start_page = 1
      stripper.end_page = 1
      text = stripper.get_text(document)
      assert_includes text, 'Тест'
      assert_includes text, 'Женский'
      assert_includes text, 'ABCDEFGHIJKLMNOPQRSTUVWXY'
      refute_includes text, 'A' * 100
      stripper.start_page = 12
      stripper.end_page = 12
      summary_text = stripper.get_text(document)
      assert_includes summary_text, Fatal::I18n.t(:ru, 'export.print.details')
      decision = Fatal::Rules.domain_for(raw).pending_decisions.first
      assert_includes summary_text, Fatal::Builder::DecisionGuide.label(decision, locale: :ru)
    ensure
      document.close
    end
    Dir.mktmpdir('fatal-pdf-test-', Dir.pwd) do |directory|
      invalid = Java::OrgApachePdfboxPdmodel::PDDocument.new
      begin
        11.times { invalid.add_page(Java::OrgApachePdfboxPdmodel::PDPage.new(Java::OrgApachePdfboxPdmodelCommon::PDRectangle::A4)) }
        path = File.join(directory, 'wrong-size.pdf')
        invalid.save(path)
      ensure
        invalid.close
      end
      assert_raises(ArgumentError) do
        Fatal::Export::PdfTemplateOverlay.render(raw, template: path, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'), locale: :ru)
      end
    end
  end

  def test_minor_spell_fields_filter_adult_spells_and_preserve_non_caster_empty
    raw = spell_character
    raw['age']['years'] = 17
    raw['skill_point_rolls'] = raw['skill_point_rolls'].first(17)
    raw['occupation_percent_rolls'] = raw['occupation_percent_rolls'].first(17)
    raw = Fatal::SpellBook.replace(raw, entries: [
      { 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 },
      { 'name' => 'Develop Breasts', 'discipline' => 'earth', 'level' => 2 }
    ])
    values = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal 'Call Fog', values.fetch('spell.0.name')
    refute values.key?('spell.1.name')
    assert_equal '1', values.fetch('spell_counts.0.1')
    assert_equal '0', values.fetch('spell_counts.0.2')

    non_caster = Fatal::Export::PdfTemplateOverlay.entries(character, locale: :en)
    refute non_caster.any? { |entry| entry['key'].start_with?('spell.', 'spell_counts.') }
  end

  def test_fist_circumference_matches_foot_size_per_corebook_p55
    values = Fatal::Export::PdfTemplateOverlay.entries(character, locale: :en).to_h { |entry| [entry['key'], entry['value']] }
    assert_equal values.fetch('foot_size'), values.fetch('fist_circumference')
  end

  def test_text_sanitization_replaces_controls_and_unsupported_glyphs_without_dropping_field
    typeface = Object.new
    typeface.define_singleton_method(:get_string_width) do |text|
      raise ArgumentError, 'unsupported glyph' if text.include?("\u{1f600}")

      text.length * 500.0
    end
    written = []
    stream = Object.new
    stream.define_singleton_method(:begin_text) {}
    stream.define_singleton_method(:set_font) { |_f, _s| }
    stream.define_singleton_method(:new_line_at_offset) { |_x, _y| }
    stream.define_singleton_method(:show_text) { |text| written << text }
    stream.define_singleton_method(:end_text) {}
    issues = []
    field = { 'key' => 'religion', 'value' => "Line1\nLine2\tX\u{1f600}Y", 'x' => 10, 'y' => 10, 'width' => 500, 'font_size' => 8 }
    Fatal::Export::PdfTemplateOverlay.send(:write_field, stream, typeface, field, issues)
    assert_equal ['Line1 Line2 X?Y'], written
    assert_equal [{ 'field' => 'religion', 'reason' => 'unsupported_character' }], issues

    no_qmark_font = Object.new
    no_qmark_font.define_singleton_method(:get_string_width) do |text|
      raise ArgumentError, 'missing glyph' if text.include?('?') || text.include?("\u{1f600}")

      text.length * 500.0
    end
    fallback_issues = []
    lines = Fatal::Export::PdfTemplateOverlay.send(:summary_lines, "A\u{1f600}B\tC", no_qmark_font, fallback_issues)
    assert_equal ['AB C'], lines
    assert_equal [{ 'field' => 'summary.text', 'reason' => 'unsupported_character' }], fallback_issues

    wrapped_written = []
    wrapped_stream = Object.new
    wrapped_stream.define_singleton_method(:begin_text) {}
    wrapped_stream.define_singleton_method(:set_font) { |_f, _s| }
    wrapped_stream.define_singleton_method(:new_line_at_offset) { |_x, _y| }
    wrapped_stream.define_singleton_method(:show_text) { |text| wrapped_written << text }
    wrapped_stream.define_singleton_method(:end_text) {}
    wrapped_issues = []
    wrapped_field = { 'key' => 'inventory.0.item', 'value' => "Hi\r\n\u{1f600}there", 'x' => 10, 'y' => 10, 'width' => 500, 'font_size' => 8, 'max_lines' => 2 }
    Fatal::Export::PdfTemplateOverlay.send(:write_field, wrapped_stream, no_qmark_font, wrapped_field, wrapped_issues)
    assert_equal ['Hi there'], wrapped_written
    assert_equal [{ 'field' => 'inventory.0.item', 'reason' => 'unsupported_character' }], wrapped_issues

    emoji_only = []
    Fatal::Export::PdfTemplateOverlay.send(:write_field, wrapped_stream, no_qmark_font, wrapped_field.merge('value' => "\u{1f600}"), emoji_only)
    assert_equal ['Hi there'], wrapped_written
    assert_equal [{ 'field' => 'inventory.0.item', 'reason' => 'unsupported_character' }], emoji_only
  end

  def test_unknown_age_non_caster_spells_and_nil_weight_boundaries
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
      entries = Fatal::Export::PdfTemplateOverlay.entries(legacy, locale: :en)
      keys = entries.map { |entry| entry['key'] }
      refute_includes keys, 'sexuality'
      refute_includes keys, 'debauchery'
      refute_includes keys, 'vaginal_depth'
      refute keys.any? { |key| key.start_with?('spell.') }
    end

    non_caster = character.merge(
      'known_spells' => { 'mage' => [{ 'name' => 'Develop Breasts', 'discipline' => 'earth', 'level' => 2 }] }
    )
    entries = Fatal::Export::PdfTemplateOverlay.entries(non_caster, locale: :en)
    refute entries.any? { |entry| entry['key'].start_with?('spell.', 'spell_counts.') }

    bad_wt = character.merge('inventory' => [{ 'name' => 'Hat', 'quantity' => 1, 'weight' => nil }])
    err = assert_raises(Fatal::Error) { Fatal::Export::PdfTemplateOverlay.entries(bad_wt, locale: :en) }
    assert_equal 'errors.invalid_inventory', err.key
    domain = Fatal::Rules.domain_for(bad_wt, validate: false)
    inv_fields = Fatal::Export::PdfTemplateOverlay.send(:inventory_fields, domain, :en, 11)
    assert_equal '?', inv_fields.find { |f| f['key'] == 'inventory.0.unit_weight' }.fetch('value')
    assert_equal '?', inv_fields.find { |f| f['key'] == 'inventory.0.total_weight' }.fetch('value')

    bad_weapon = character.merge('inventory' => [{ 'name' => 'Shortbow', 'catalog_id' => 'missile_shortbow', 'quantity' => 1, 'weight' => nil }])
    weapon_fields = Fatal::Export::PdfTemplateOverlay.send(:weapon_fields, Fatal::Rules.domain_for(bad_weapon, validate: false), :en, 11)
    assert_equal '?', weapon_fields.find { |f| f['key'] == 'weapon.0.weight' }.fetch('value')

    bad_armor = character.merge('inventory' => [{ 'name' => 'Gambeson', 'catalog_id' => 'armor_gambeson', 'quantity' => 1, 'weight' => nil, 'equipped' => true }])
    armor_fields = Fatal::Export::PdfTemplateOverlay.send(:armor_fields, Fatal::Rules.domain_for(bad_armor, validate: false), :en, 11)
    assert_equal '?', armor_fields.find { |f| f['key'] == 'armor.0.weight' }.fetch('value')
  end

  def test_pdfbox_combined_overflow_sanitization_and_unknown_age_redaction
    skip 'JRuby and PDFBox test classpath required' unless RUBY_ENGINE == 'jruby' && ENV['FATAL_PDFBOX_TEST_FONT']

    template = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
    font_path = ENV.fetch('FATAL_PDFBOX_TEST_FONT')

    raw = spell_character
    raw = Fatal::SpellBook.replace(raw, entries: Array.new(6) { |i| { 'name' => "Spell #{i}", 'discipline' => 'air', 'level' => 1 } })
    raw['skill_point_rolls'][0, 20] = (1..20).map { |year| Fatal::SkillPoints.rule_for(race: raw['race'], age: raw['age'], year: year).first }
    raw['skill_allocations'] = 38.times.map do |i|
      { 'year' => (i / 2) + 1, 'skill_id' => 'weapon_specific', 'specialization' => "Blade #{i}", 'points' => 1 }
    end
    raw['skill_allocations'].concat(9.times.map { |i| { 'year' => i + 1, 'skill_id' => 'language_speak', 'specialization' => "Tongue #{i}", 'points' => 1 } })
    raw['abilities']['Physique']['Health'] = 30
    raw['allergy_rolls'] = Array.new(6) { |i| { 'type_roll' => (i % 8) + 1, 'mammal_scope_roll' => 95, 'distance_roll' => 10 } }
    raw['mental_illnesses'] = [250, 400, 700, 92].map { |roll| { 'rolls' => [roll] } }
    raw['character_details'] = {
      'player_name' => 'Плеер Имя',
      'homeland' => 'Z' * 100,
      'religion' => "X\u{1f600}Y Z",
      'notes' => (1..22).map { |i| "Заметка #{i} X\u{1f600}" }.join("\n")
    }
    result = Fatal::Export::PdfTemplateOverlay.render(raw, template: template, font: font_path, locale: :ru)
    assert result.pdf.start_with?('%PDF-')
    assert_includes result.issues, { 'field' => 'homeland', 'reason' => 'overflow' }
    assert_includes result.issues, { 'field' => 'religion', 'reason' => 'unsupported_character' }
    assert_includes result.issues, { 'field' => 'notes', 'reason' => 'unsupported_character' }

    document = Java::OrgApachePdfbox::Loader.loadPDF(result.pdf.to_java_bytes)
    begin
      assert_operator document.number_of_pages, :>=, 16
      full_text = Java::OrgApachePdfboxText::PDFTextStripper.new.get_text(document)
      assert_includes full_text, 'X?Y Z'
      assert_includes full_text, 'Заметка 22'
      assert_includes full_text, 'Spell 5'
      assert_includes full_text, 'Tongue 8'
      assert_includes full_text, 'Blade 37'
      assert_includes full_text, Fatal::I18n.t(:ru, 'mental_illness.bipolar')
    ensure
      document.close
    end

    unknown_age = {
      'version' => 3,
      'name' => 'UnknownAge',
      'race' => 'Human',
      'gender' => 'Female',
      'abilities' => Fatal::Rules::ABILITIES.transform_values { |subs| subs.to_h { |s| [s, 100] } },
      'temperament' => Fatal::Rules::TEMPERAMENTS.to_h { |t| [t, 50] },
      'disposition' => { 'Ethicality' => 50, 'Morality' => 50 },
      'body' => { 'height_inches' => 65, 'weight_pounds' => 125, 'head_inches' => 21.0, 'foot_inches' => [8, 9], 'handedness' => 'right' }
    }
    unknown_result = Fatal::Export::PdfTemplateOverlay.render(unknown_age, template: template, font: font_path, locale: :en)
    unknown_doc = Java::OrgApachePdfbox::Loader.loadPDF(unknown_result.pdf.to_java_bytes)
    begin
      text = Java::OrgApachePdfboxText::PDFTextStripper.new.get_text(unknown_doc)
      refute_match(/sexuality|debauchery|manhood|vaginal|hymen|areola|develop breasts/i, text)
      renderer = Java::OrgApachePdfboxRendering::PDFRenderer.new(unknown_doc)
      image = renderer.renderImageWithDPI(3, 144)
      begin
        pixels = (180..340).step(4).flat_map { |x| (788..870).step(4).map { |y| image.getRGB(x, y) & 0xffffff } }
        assert pixels.all? { |pixel| pixel == 0xffffff }, 'adult section visible for unknown-age legacy character'
      ensure
        image.flush
      end
    ensure
      unknown_doc.close
    end
  end

  def test_minor_ru_pdf_redacts_adult_sections_on_all_masked_pages
    skip 'JRuby and PDFBox test classpath required' unless RUBY_ENGINE == 'jruby' && ENV['FATAL_PDFBOX_TEST_FONT']

    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Несовершеннолетняя', race: 'Human', gender: 'Female', age_years: 17)
    template = File.expand_path('../source/F.A.T.A.L. - Character Sheet (RU).pdf', __dir__)
    result = Fatal::Export::PdfTemplateOverlay.render(raw, template: template, font: ENV.fetch('FATAL_PDFBOX_TEST_FONT'), locale: :ru)
    assert result.pdf.start_with?('%PDF-')
    assert_equal [], result.issues

    source_doc = Java::OrgApachePdfbox::Loader.loadPDF(java.io.File.new(template))
    sanitized = Fatal::Export::PdfTemplateOverlay.sanitized_template(source_doc)
    begin
      sanitized_renderer = Java::OrgApachePdfboxRendering::PDFRenderer.new(sanitized)
      {
        0 => [[150, 302, 536, 332]],
        1 => [[130, 1298, 1060, 1474]],
        3 => [[114, 788, 1076, 870]],
        7 => [[114, 628, 1076, 675]]
      }.each do |page_index, boxes|
        image = sanitized_renderer.renderImageWithDPI(page_index, 144)
        begin
          boxes.each do |x0, y0, x1, y1|
            non_white = (x0..x1).step(4).any? do |x|
              (y0..y1).step(4).any? { |y| (image.getRGB(x, y) & 0xffffff) != 0xffffff }
            end
            refute non_white, "adult RU template label leaked after sanitization on page #{page_index + 1}"
          end
        ensure
          image.flush
        end
      end
    ensure
      sanitized.close
      source_doc.close
    end

    document = Java::OrgApachePdfbox::Loader.loadPDF(result.pdf.to_java_bytes)
    begin
      text = Java::OrgApachePdfboxText::PDFTextStripper.new.get_text(document)
      refute_match(/сексуальность|распутство|искусство любви|соблазнение|длина гениталий|гимена|ареол/i, text)
      assert_includes text, Fatal::I18n.t(:ru, 'export.print.foot_fist')
      assert_includes text, 'Несовершеннолетняя'
    ensure
      document.close
    end
  end

  def test_template_layout_selects_ru_coordinates_independently_of_locale
    raw = spell_character
    en_on_ru_locale = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :ru, template_layout: 'en').to_h { |f| [f['key'], f] }
    ru_on_en_locale = Fatal::Export::PdfTemplateOverlay.entries(raw, locale: :en, template_layout: 'ru').to_h { |f| [f['key'], f] }

    assert_equal 122, en_on_ru_locale.fetch('sexuality').fetch('x')
    assert_equal 74.2, ru_on_en_locale.fetch('sexuality').fetch('x')
    assert_equal 90.0, ru_on_en_locale.fetch('sexuality').fetch('width')
    assert_equal 110, en_on_ru_locale.fetch('spell.0.name').fetch('x')
    assert_equal 133.2, ru_on_en_locale.fetch('spell.0.name').fetch('x')
    assert_equal 136, en_on_ru_locale.fetch('health_note.allergy.0').fetch('x')
    assert_equal 136.0, ru_on_en_locale.fetch('health_note.allergy.0').fetch('x')
    assert_equal 170, en_on_ru_locale.fetch('health_note.mental.0').fetch('x') if en_on_ru_locale.key?('health_note.mental.0')
    assert_equal 33.0, en_on_ru_locale.fetch('fist_circumference').fetch('width')
    assert_equal 51.0, ru_on_en_locale.fetch('fist_circumference').fetch('width')
    assert_equal 2, en_on_ru_locale.fetch('hair_type').fetch('max_lines')
  end
end
