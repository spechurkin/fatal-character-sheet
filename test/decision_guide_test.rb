# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class DecisionGuideTest < Minitest::Test
  def test_generated_character_decisions_have_localized_guidance_without_changing_rolls
    %w[Human Elf,\ Light Ogre,\ Cliff].each do |race|
      raw = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: race, gender: 'Female')
      before = JSON.generate(raw)
      decisions = Fatal::Rules.domain_for(raw, validate: true).pending_decisions
      refute_empty decisions
      decisions.each do |decision|
        %w[en ru].each do |locale|
          label = Fatal::Builder::DecisionGuide.label(decision, locale: locale)
          refute_includes label, 'ui.creation.'
          assert_includes label, decision.source_page.to_s
        end
        refute_equal 'other', Fatal::Builder::DecisionGuide.route(decision).first
      end
      assert_equal before, JSON.generate(raw)
    end
  end

  def test_minor_characters_do_not_receive_adult_guidance
    raw = Fatal::Rules::Generator.new(random: Random.new(19)).generate(name: '', race: 'Elf, Light', gender: 'Female')
    raw['age'] = { 'years' => 25, 'lifespan_extension_percent' => 5, 'elf_forest_roll' => 8 }
    raw['skill_point_rolls'] = Array.new(25, 2)
    raw['occupation_percent_rolls'] = Array.new(25, 50)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    domain = Fatal::Domain::Character.from(raw)
    refute domain.adult?
    groups = domain.pending_decisions.map { |decision| Fatal::Builder::DecisionGuide.route(decision).first }
    assert_empty groups & %w[sexuality debauchery cup_size sexual_measurements vaginal_measurements anal_measurements hymen chest mental alternative]
  end

  def test_read_only_conflict_and_actionable_decision_routes
    decision = Fatal::Builder::PendingDecision.new(id: :facial_feature_conflict, category: :book_conflict,
                                                   severity: :warning, source_page: 48, metadata: {})
    assert_nil Fatal::Builder::DecisionGuide.route(decision).last
    assert_includes Fatal::Builder::DecisionGuide.label(decision, locale: :ru), 'Противоречие книги'
    decision = Fatal::Builder::PendingDecision.new(id: :native_language_pending, category: :player_choice,
                                                   severity: :info, source_page: 89, metadata: {})
    assert_equal :open_native_language, Fatal::Builder::DecisionGuide.route(decision).last
  end

  def test_nonpositive_life_points_open_ability_constructor_and_show_value
    raw = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: 'Human', gender: 'Female', age_years: 25)
    raw['abilities']['Physique']['Strength'] = 1
    raw['abilities']['Physique']['Health'] = 1
    raw['abilities']['Wisdom']['Drive'] = 2
    before = JSON.generate(raw['abilities'])
    decision = Fatal::Rules.domain_for(raw, validate: true).pending_decisions.find { |item| item.id == :nonpositive_life_points }
    refute_nil decision
    assert_equal :open_ability_constructor, Fatal::Builder::DecisionGuide.route(decision).last
    %i[en ru].each do |locale|
      assert_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale), decision.metadata.fetch(:life_points).to_s
    end
    session = Fatal::Builder::CharacterSession.new(raw, mode: :constructor)
    session.override_subability('Physique', 'Health', 199)
    refute session.pending_decisions.any? { |item| item.id == :nonpositive_life_points }
    assert_equal before, JSON.generate(session.to_h.fetch('abilities'))
  end

  def test_missing_spellbook_requires_explicit_choice_without_backfilling
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    before = JSON.generate(raw)
    decision = Fatal::Rules.domain_for(raw, validate: true).pending_decisions.find { |item| item.id == :spell_book_pending }
    refute_nil decision
    assert_equal :open_spell_book, Fatal::Builder::DecisionGuide.route(decision).last
    %i[en ru].each { |locale| refute_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale), 'ui.creation.' }
    assert_equal before, JSON.generate(raw)
    recorded = Fatal::SpellBook.replace(raw, entries: [])
    refute Fatal::Rules.domain_for(recorded).pending_decisions.any? { |item| item.id == :spell_book_pending }
    raw['known_spells'] = { 'sorcerer' => [] }
    assert Fatal::Rules.domain_for(raw, validate: true).pending_decisions.any? { |item| item.id == :spell_book_pending }
  end

  def test_incomplete_spellbook_is_reported_without_rejecting_additional_spells
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    raw = Fatal::MagicPoints.set_level(raw, level: 1, random: Random.new(3))
    raw = Fatal::MageMagic.configure(raw, specialty: nil)
    expected = Fatal::MageMagic.result(raw).fetch('known_spells')
    raw = Fatal::SpellBook.replace(raw, entries: [])
    before = JSON.generate(raw)
    decision = Fatal::Rules.domain_for(raw, validate: true).pending_decisions.find { |item| item.id == :spell_count_shortfall }
    assert_equal({ recorded: 0, expected: expected }, decision.metadata)
    assert_equal :open_spell_book, Fatal::Builder::DecisionGuide.route(decision).last
    %i[en ru].each do |locale|
      label = Fatal::Builder::DecisionGuide.label(decision, locale: locale)
      assert_includes label, expected.to_s
      assert_includes label, '0'
    end
    assert_equal before, JSON.generate(raw)
    spells = Array.new(expected + 1) { |index| { 'name' => "Spell #{index}", 'discipline' => 'air', 'level' => 1 } }
    filled = Fatal::SpellBook.replace(raw, entries: spells)
    refute Fatal::Rules.domain_for(filled).pending_decisions.any? { |item| item.id == :spell_count_shortfall }
  end

  def test_unmet_spell_requirements_are_visible_without_changing_the_spellbook
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = { 'roll' => 406, 'choice' => nil }
    raw = Fatal::MagicPoints.set_level(raw, level: 1, random: Random.new(3))
    raw = Fatal::MageMagic.configure(raw, specialty: 'air')
    raw = Fatal::SpellBook.replace(raw, entries: [{ 'name' => 'Call Fog', 'discipline' => 'water', 'level' => 1 }])
    before = JSON.generate(raw)
    decisions = Fatal::Rules.domain_for(raw, validate: true).pending_decisions
    %i[spell_catalog_unmet spell_discipline_unmet].each do |id|
      decision = decisions.find { |item| item.id == id }
      refute_nil decision
      assert_equal :open_spell_book, Fatal::Builder::DecisionGuide.route(decision).last
      %i[en ru].each do |locale|
        assert_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale),
                        Fatal::SpellBook.display_name('Call Fog', locale: locale)
      end
    end
    assert_equal before, JSON.generate(raw)
  end

  def test_missing_inventory_is_actionable_without_implicitly_creating_one
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female', age_years: 25)
    before = JSON.generate(raw)
    decision = Fatal::Rules.domain_for(raw, validate: true).pending_decisions.find { |item| item.id == :inventory_pending }
    refute_nil decision
    assert_equal :open_inventory, Fatal::Builder::DecisionGuide.route(decision).last
    %i[en ru].each { |locale| refute_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale), 'ui.creation.' }
    assert_equal before, JSON.generate(raw)
    recorded = Fatal::Inventory.replace(raw, [])
    refute Fatal::Rules.domain_for(recorded).pending_decisions.any? { |item| item.id == :inventory_pending }
    legacy = raw.merge('version' => 1)
    assert Fatal::Rules.domain_for(legacy, validate: true).pending_decisions.any? { |item| item.id == :inventory_pending }
    refute legacy.key?('inventory')
  end

  def test_uncovered_hair_rolls_are_reported_without_changing_them
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female', age_years: 1)
    raw['hair_details']['length_roll'] = 1
    raw['hair_details']['type_roll'] = 1
    before = JSON.generate(raw)
    domain = Fatal::Rules.domain_for(raw, validate: true)
    decisions = domain.pending_decisions
    { hair_length_unresolved: 45, hair_type_unresolved: 46 }.each do |id, page|
      decision = decisions.find { |item| item.id == id }
      refute_nil decision
      assert_equal page, decision.source_page
      if id == :hair_type_unresolved
        assert_equal :open_hair_resolution, Fatal::Builder::DecisionGuide.route(decision).last
      else
        assert_nil Fatal::Builder::DecisionGuide.route(decision).last
      end
      %i[en ru].each { |locale| refute_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale), 'ui.creation.' }
    end
    refute domain.abilities.ability_resolved?('Facial')
    refute domain.abilities.ability_resolved?('Charisma')
    assert_nil Fatal::SkillDefinition.catalog.fetch('acting_drama').base_modifier(raw)
    assert_equal before, JSON.generate(raw)
  end

  def test_specialization_is_included_in_decision_guide_label
    decision = Fatal::Builder::PendingDecision.new(
      id: :occupation_bonus_unresolved,
      category: :referee_ruling,
      severity: :info,
      source_page: 237,
      metadata: { skill_id: 'musical_instrument', specialization: 'lute' }
    )
    %i[en ru].each do |locale|
      label = Fatal::Builder::DecisionGuide.label(decision, locale: locale)
      assert_includes label, 'lute'
      refute_includes label, 'ui.creation.'
    end
  end

  def test_legacy_versions_underage_courtesan_and_multi_conflict_decisions
    base = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: 'Human', gender: 'Female', age_years: 20)
    [1, 3, 5, 10, 20, 37].each do |ver|
      legacy = JSON.parse(JSON.generate(base))
      legacy['version'] = ver
      legacy.delete('inventory') if ver < 10
      legacy.delete('body') if ver < 3
      legacy.delete('age') if ver < 4
      legacy.delete('skill_point_rolls') if ver < 5
      legacy.delete('occupation_percent_rolls') if ver < 20
      legacy.delete('sense_rolls') if ver < 37
      decisions = Fatal::Builder::PendingDecisions.collect(legacy)
      decisions.each do |d|
        %i[en ru].each { |loc| refute_includes Fatal::Builder::DecisionGuide.label(d, locale: loc), 'ui.creation.' }
      end
    end

    minor_courtesan = JSON.parse(JSON.generate(base))
    minor_courtesan['age']['years'] = 17
    minor_courtesan['skill_point_rolls'] = Array.new(17, 1)
    minor_courtesan['occupation_percent_rolls'] = Array.new(17, 50)
    minor_courtesan['occupation_override'] = 'courtesan'
    minor_ids = Fatal::Builder::PendingDecisions.collect(Fatal::Domain::Character.from(minor_courtesan, validate: false)).map(&:id)
    refute_includes minor_ids, :courtesan_music_unresolved

    multi = JSON.parse(JSON.generate(base))
    multi['abilities']['Physique']['Strength'] = 1
    multi['abilities']['Physique']['Health'] = 1
    multi['abilities']['Wisdom']['Drive'] = 2
    multi.delete('inventory')
    multi.delete('sense_rolls')
    multi['name_roll_history'] = [{ 'race' => 'Elf, Light', 'roll' => 100, 'candidates' => %w[A B] }]
    multi_ids = Fatal::Builder::PendingDecisions.collect(Fatal::Domain::Character.from(multi, validate: false)).map(&:id)
    %i[nonpositive_life_points inventory_pending sense_rolls_missing elf_name_conflict].each do |expected|
      assert_includes multi_ids, expected
    end

    nil_lists = JSON.parse(JSON.generate(base))
    nil_lists['version'] = 4
    nil_lists.delete('skill_allocations')
    nil_lists['occupation_bonus_rulings'] = nil
    assert_kind_of Array, Fatal::Builder::PendingDecisions.collect(Fatal::Domain::Character.from(nil_lists, validate: false))
  end
end
