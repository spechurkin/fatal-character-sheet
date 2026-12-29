# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class SkillTest < Minitest::Test
  def test_sheet_lists_unselected_skills_as_reference_without_claiming_training
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character.delete('sense_rolls')
    sheet = Fatal::Sheet.render(character, locale: :en)
    reference = sheet.split("OTHER SKILLS (reference only; not assumed learned)\n", 2).last.split("\n\n", 2).first
    assert_equal Fatal::SkillDefinition.catalog.size - Fatal::SkillLedger::ADULT_SKILLS.size, reference.lines.count { |line| line.include?(' | related: ') }
    assert_includes reference, 'Aim (specialization required)'
    assert_includes reference, 'related: Hand-Eye Coordination, Vision'
    refute_includes reference, 'entities.vision'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'ОСТАЛЬНЫЕ НАВЫКИ (справочно; изучение не предполагается)'
  end

  def test_anakim_social_trait_reacts_to_current_abilities
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['anakim_traits'] = [62]
    %w[anakim_trait_details anakim_physical_traits anakim_misc_traits anakim_eye_traits].each { |key| character[key] = [nil] }
    character['anakim_social_traits'] = [8]
    character['abilities']['Charisma']['Rhetorical'] = 100
    character['abilities']['Dexterity']['Enunciation'] = 100
    character['abilities']['Intelligence']['Language'] = 100
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_equal 8, Fatal::AnakimTraits.social_skill_modifier(character, 'persuasion')
    skill = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('trickery'))
    with_trait = skill.total_modifier(character)
    character['version'] = 35
    assert_nil skill.total_modifier(character)
    assert_nil Fatal::AnakimTraits.social_skill_modifier(character, 'trickery')
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :anakim_social_traits_missing
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 8 }
    filled = Fatal::AnakimTraits.roll_missing_social(character, random: random)
    assert_nil character['anakim_social_backfill']
    assert_equal [8], filled['anakim_social_backfill']
    assert_equal with_trait, skill.total_modifier(JSON.parse(JSON.generate(filled)))
    assert Fatal::Rules.validate!(filled)
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(filled.merge('anakim_social_backfill' => [11])) }
    character['version'] = 36
    character['abilities']['Dexterity']['Enunciation'] = 90
    assert_equal(-8, Fatal::AnakimTraits.social_skill_modifier(character, 'trickery'))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Current Persuasion and Trickery modifier: -8'
    character['anakim_social_traits'] = [11]
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_missing_social_trait_rolls_are_backfilled_individually
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 35
    character['anakim_traits'] = [62, 62, 21]
    %w[anakim_trait_details anakim_physical_traits anakim_misc_traits anakim_eye_traits].each { |key| character[key] = [nil, nil, nil] }
    character['anakim_social_backfill'] = [4, nil, nil]
    assert Fatal::Rules.validate!(character)
    assert_nil Fatal::AnakimTraits.social_skill_modifier(character, 'persuasion')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Trait skill adjustment die is missing'
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 7 }
    filled = Fatal::AnakimTraits.roll_missing_social(character, random: random)
    assert_equal [4, 7, nil], filled['anakim_social_backfill']
    assert_equal [4, nil, nil], character['anakim_social_backfill']
    refute Fatal::AnakimTraits.missing_social?(filled)
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_social(filled, random: random) }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(filled.merge('anakim_social_backfill' => [4, 7, 1])) }
  end

  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(32))
                                        .generate(name: '', race: 'Human', gender: 'Male')
    @character['version'] = 2
    @character['abilities'].each_value { |scores| scores.each_key { |name| scores[name] = 100 } }
    @character['abilities']['Intelligence']['Math'] = 98
    @character['abilities']['Intelligence']['Spatial'] = 98
  end

  def skill(id, **options)
    Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch(id), **options)
  end

  def test_sense_dice_are_preserved_and_provide_innate_skill_points
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['sense_rolls']['smell'] = { 'initial_rolls' => [4, 5, 6], 'investment_limit_roll' => 2 }
    assert_equal 15, skill('smell').total_modifier(character)
    assert_equal 16, skill('smell', initial_points: 1).total_modifier(character)
    entry = Fatal::Domain::Character.from(character).skills.invested_entries.find { |item| item.id == 'smell' }
    assert_equal 15, entry.total_points
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Sense: 15 initial points; up to 2 additional allocated points.'
    assert_equal character['sense_rolls'], JSON.parse(JSON.generate(character))['sense_rolls']
    assert_raises(Fatal::Error) { Fatal::SkillLedger.replace(character, year: 1, skill_id: 'smell', specialization: nil, points: 3) }
    legacy = character.reject { |key, _| key == 'sense_rolls' }
    assert_nil skill('smell').total_modifier(legacy)
    assert_includes Fatal::Domain::Character.from(legacy).pending_decisions.map(&:id), :sense_rolls_missing
    backfilled = Fatal::Senses.roll_missing(legacy, random: Random.new(12))
    refute legacy.key?('sense_rolls')
    assert Fatal::Rules.validate!(backfilled)
    assert_raises(Fatal::Error) { Fatal::Senses.roll_missing(backfilled) }
    character['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'smell', 'specialization' => nil, 'points' => 3 }]
    character['skill_point_rolls'][0] = 10
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :sense_investment_exceeded
  end

  def test_catalog_covers_overview_and_animal_handling_description
    catalog = Fatal::SkillDefinition.catalog
    assert_equal 220, catalog.size
    assert_equal ['Intuition'], catalog.fetch('animal_handling').abilities
    assert_equal 324, catalog.fetch('animal_handling').source_page
    assert_equal 'Blacksmithing + 8', catalog.fetch('armorsmithing').prerequisite
  end

  def test_silence_requires_an_explicit_book_interpretation
    definition = Fatal::SkillDefinition.catalog.fetch('silence')
    modifiers = { 'Agility' => 8, 'Common Sense' => -3, 'Health' => -5 }
    assert_nil definition.base_modifier(@character, related_modifiers: modifiers)
    overview = Fatal::SkillLedger.set_silence_rule(@character, 'overview')
    stationary = Fatal::SkillLedger.set_silence_rule(@character, 'stationary')
    moving = Fatal::SkillLedger.set_silence_rule(@character, 'moving')
    assert_equal 2, definition.base_modifier(overview, related_modifiers: modifiers)
    assert_equal(-5, definition.base_modifier(stationary, related_modifiers: modifiers))
    assert_equal(-4, definition.base_modifier(moving, related_modifiers: modifiers))
    assert_equal 1, skill('silence', initial_points: 5).total_modifier(moving, related_modifiers: modifiers)
    refute @character.key?('silence_rule')
    assert_equal moving, JSON.parse(JSON.generate(moving))
    assert Fatal::Rules.validate!(moving)
    assert_raises(Fatal::Error) { Fatal::SkillLedger.set_silence_rule(@character, 'invalid') }
    assert_nil definition.base_modifier(Fatal::SkillLedger.set_silence_rule(moving, nil), related_modifiers: modifiers)
    assert_includes Fatal::Sheet.render(moving, locale: :en), 'Description: moving'
    ogre = Fatal::Rules::Generator.new(random: Random.new(32)).generate(name: '', race: 'Ogre, Kinder-fresser', gender: 'Male')
    assert_includes Fatal::Domain::Character.from(ogre).pending_decisions.map(&:id), :silence_rule_pending
  end

  def test_juggling_uses_description_and_mounted_archery_has_no_separate_check
    @character['abilities']['Dexterity']['Hand-Eye Coordination'] = 121
    @character['abilities']['Dexterity']['Agility'] = 49
    juggling = Fatal::SkillDefinition.catalog.fetch('juggling')
    assert_equal ['Hand-Eye Coordination'], juggling.abilities
    assert_equal 12, juggling.base_modifier(@character)
    mounted = Fatal::SkillDefinition.catalog.fetch('mounted_archery')
    refute mounted.check?
    assert_nil mounted.base_modifier(@character)
    assert_nil Fatal::Skill.new(definition: mounted, initial_points: 5).total_modifier(@character)
    sheet = Fatal::Sheet.render(@character, locale: :en)
    assert_includes sheet, 'overview lists Agility too'
    assert_includes sheet, 'base penalties are -20 on the ground and -30 in the air'
  end

  def test_damage_severity_skills_have_no_separate_check
    { 'dismemberment' => 343, 'impaling' => 357, 'mangling' => 361 }.each do |id, page|
      definition = Fatal::SkillDefinition.catalog.fetch(id)
      refute definition.check?
      assert_equal page, definition.source_page
      assert_nil skill(id, initial_points: 5).total_modifier(@character)
    end
    sheet = Fatal::Sheet.render(@character, locale: :en)
    assert_includes sheet, 'Points affect hacking damage severity (p. 343)'
    assert_includes sheet, 'Points affect stabbing damage severity (p. 357)'
    assert_includes sheet, 'Points affect pounding damage severity (p. 361)'
    assert_includes sheet, 'combat summary on p. 475 is ambiguous'
  end

  def test_specific_spell_investment_has_separate_effects_per_spell
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0, 2] = [10, 10]
    character['occupation_percent_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'spellcasting_specific', specialization: 'Fire', points: 3)
    character = Fatal::SkillLedger.replace(character, year: 2, skill_id: 'spellcasting_specific', specialization: 'Fire', points: 2)
    character = Fatal::SkillLedger.replace(character, year: 2, skill_id: 'spellcasting_specific', specialization: 'Frost', points: 1)
    assert_equal({ 'parameter_percent' => 5, 'casting_time_percent' => -5 }, Fatal::SpellTraining.effect(specialty: 'Fire', points: 5))
    assert_nil Fatal::SpellTraining.effect(specialty: nil, points: 5)
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Spell parameters: +5%; casting time: -5%.'
    assert_includes sheet, 'Spell parameters: +1%; casting time: -1%.'
    assert_includes sheet, 'no separate skill check'
    assert_includes sheet, 'limits this skill to priests and wizards'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_catalog_references_known_characteristics_or_pending_vision
    known = Fatal::Rules::ABILITIES.keys + Fatal::Rules::ABILITIES.values.flatten + ['Vision']
    Fatal::SkillDefinition.catalog.each_value do |definition|
      next unless definition.abilities

      assert_empty definition.abilities - known, definition.id
    end
  end

  def test_multi_ability_skill_averages_modifiers_then_adds_points
    @character['abilities']['Dexterity']['Hand-Eye Coordination'] = 92
    @character['abilities']['Dexterity']['Reaction Speed'] = 121
    @character['abilities']['Wisdom']['Intuition'] = 108
    assert_equal 8, skill('blindfighting', initial_points: 5).total_modifier(@character)
  end

  def test_negative_average_is_truncated_towards_zero
    @character['abilities']['Dexterity']['Hand-Eye Coordination'] = 92
    assert_equal(-1, skill('disarm').total_modifier(@character))
  end

  def test_learning_curve_only_waived_by_five_creation_points
    assert_equal(-17, skill('architecture', initial_points: 4).total_modifier(@character))
    assert_equal 5, skill('architecture', initial_points: 5).total_modifier(@character)
    assert_equal(-16, skill('architecture', advancement_points: 5).total_modifier(@character))
  end

  def test_weaving_curve_depends_on_method_and_attempts
    assert_nil skill('weaving').total_modifier(@character)
    assert_equal(-16, skill('weaving', learning_curve_variant: 'hand').total_modifier(@character))
    assert_equal(-10, skill('weaving', learning_curve_variant: 'hand', learning_attempts: 3).total_modifier(@character))
    assert_equal(-13, skill('weaving', learning_curve_variant: 'loom').total_modifier(@character))
    assert_equal 5, skill('weaving', initial_points: 5).total_modifier(@character)
  end

  def test_chemistry_checks_each_required_skill_from_the_description
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    required = { 'research_library' => 10, 'herbalism' => 5, 'toxicology' => 5, 'nature_plants' => 5, 'nature_minerals' => 5 }
    initial = Fatal::SkillRequirements.evaluate(character, id: 'chemistry')
    assert_equal required, initial.to_h { |entry| [entry['skill_id'], entry['minimum']] }
    assert initial.all? { |entry| entry['status'] == 'unknown' }
    required.each_key do |id|
      character = Fatal::SkillLedger.replace(character, year: 1, skill_id: id, specialization: nil, points: 1)
    end
    evaluated = Fatal::SkillRequirements.evaluate(character, id: 'chemistry')
    assert evaluated.all? { |entry| %w[met unmet].include?(entry['status']) }
  end

  def test_practice_reduces_book_learning_curves_without_going_below_zero
    { 'architecture' => [21, 2], 'gemcutting' => [14, 2], 'glassblowing' => [14, 2],
      'language_read_write' => [24, 6], 'language_speak' => [21, 5], 'musical_instrument' => [21, 2],
      'painting' => [13, 1], 'sailing' => [13, 1], 'sculpture' => [13, 1], 'tanning' => [13, 2] }.each do |id, (initial, reduction)|
      definition = Fatal::SkillDefinition.catalog.fetch(id)
      assert_equal initial, definition.learning_curve, id
      assert_equal initial - reduction * 2, definition.learning_curve(attempts: 2), id
      assert_equal 0, definition.learning_curve(attempts: 100), id
      refute_nil definition.learning_practice_unit, id
    end
  end

  def test_shipwright_combines_building_and_repair_practice
    definition = Fatal::SkillDefinition.catalog.fetch('shipwright')
    assert_equal 6, definition.learning_curve(attempts: 2, secondary_attempts: 2)
    assert_equal 0, definition.learning_curve(attempts: 4, secondary_attempts: 3)
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::SkillLedger.set_learning(character, id: 'shipwright', specialization: nil, variant: nil, attempts: 2, secondary_attempts: 2)
    assert_equal 2, Fatal::SkillLedger.learning_for(character, id: 'shipwright')['secondary_attempts']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_raises(Fatal::Error) { Fatal::SkillLedger.set_learning(character, id: 'painting', specialization: nil, variant: nil, attempts: 0, secondary_attempts: 1) }
  end

  def test_formal_courses_and_plane_adventures_add_skill_bonuses
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    %w[cosmos_general_planes history_cultural history_legendary history_local history_military].each do |id|
      definition = Fatal::SkillDefinition.catalog.fetch(id)
      without = Fatal::Skill.new(definition: definition).total_modifier(character)
      with = Fatal::Skill.new(definition: definition, learning_attempts: 2).total_modifier(character)
      assert_equal without + 4, with, id
      assert_equal 0, definition.learning_curve(attempts: 2), id
    end
    definition = Fatal::SkillDefinition.catalog.fetch('cosmos_specific_plane')
    character = Fatal::SkillLedger.set_learning(character, id: 'cosmos_specific_plane', specialization: 'Fire',
                                                variant: nil, attempts: 2, secondary_attempts: 3)
    learning = Fatal::SkillLedger.learning_for(character, id: 'cosmos_specific_plane', specialization: 'fire')
    baseline = Fatal::Skill.new(definition: definition, specialization: 'Fire').total_modifier(character)
    trained = Fatal::Skill.new(definition: definition, specialization: 'Fire', learning_attempts: learning['attempts'],
                               learning_secondary_attempts: learning['secondary_attempts']).total_modifier(character)
    assert_equal baseline + 10, trained
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Cosmos, Specific Plane (Fire)'
  end

  def test_juggling_and_weaponsmithing_keep_practice_by_specialization
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    %w[juggling weaponsmithing].each do |id|
      assert Fatal::SkillLedger.specialized?(id)
      updated = Fatal::SkillLedger.set_learning(character, id: id, specialization: 'First', variant: nil, attempts: 2)
      updated = Fatal::SkillLedger.set_learning(updated, id: id, specialization: 'Second', variant: nil, attempts: 1)
      assert_equal 2, Fatal::SkillLedger.learning_for(updated, id: id, specialization: 'FIRST')['attempts']
      assert_equal 1, Fatal::SkillLedger.learning_for(updated, id: id, specialization: 'second')['attempts']
      definition = Fatal::SkillDefinition.catalog.fetch(id)
      assert_equal definition.learning_curve - 4, definition.learning_curve(attempts: 2)
      assert Fatal::Rules.validate!(JSON.parse(JSON.generate(updated)))
    end
  end

  def test_language_learning_history_is_separate_for_each_language
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::SkillLedger.set_learning(character, id: 'language_speak', specialization: 'Sapian', variant: nil, attempts: 2)
    character = Fatal::SkillLedger.set_learning(character, id: 'language_speak', specialization: 'Elvish', variant: nil, attempts: 1)
    assert_equal 2, Fatal::SkillLedger.learning_for(character, id: 'language_speak', specialization: 'sapian')['attempts']
    assert_equal 1, Fatal::SkillLedger.learning_for(character, id: 'language_speak', specialization: 'elvish')['attempts']
    assert_equal character, JSON.parse(JSON.generate(character))
  end

  def test_learning_history_is_validated_persisted_and_used_on_the_sheet
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weaving', specialization: nil, points: 1)
    character = Fatal::SkillLedger.set_learning(character, id: 'weaving', specialization: '', variant: 'hand', attempts: 3)
    saved = JSON.parse(JSON.generate(character))
    Fatal::Rules.validate!(saved)
    definition = Fatal::SkillDefinition.catalog.fetch('weaving')
    expected = Fatal::Skill.new(definition: definition, initial_points: 1, learning_curve_variant: 'hand', learning_attempts: 3).total_modifier(saved)
    assert_includes Fatal::Sheet.render(saved, locale: :en), format('modifier %+d', expected)
    assert_raises(Fatal::Error) { Fatal::SkillLedger.set_learning(saved, id: 'weaving', specialization: nil, variant: 'invalid', attempts: 0) }
    assert_raises(Fatal::Error) { Fatal::SkillLedger.set_learning(saved, id: 'weaving', specialization: nil, variant: 'hand', attempts: -1) }
    saved['skill_learning'] << saved['skill_learning'].first.dup
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(saved) }
  end

  def test_learning_history_is_separate_per_specialization
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::SkillLedger.set_learning(character, id: 'aim', specialization: 'Bow', variant: nil, attempts: 2)
    assert_equal 2, Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'bow')['attempts']
    assert_nil Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'Sling')
  end

  def test_weapon_learning_history_matches_catalog_translations_without_overwriting_conflicts
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character = Fatal::SkillLedger.set_learning(character, id: 'aim', specialization: 'Shortbow', variant: nil, attempts: 2)
    assert_equal 2, Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'Короткий лук')['attempts']
    character = Fatal::SkillLedger.set_learning(character, id: 'aim', specialization: 'Короткий лук', variant: nil, attempts: 3)
    assert_equal 1, character['skill_learning'].size
    assert_equal 3, Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'Shortbow')['attempts']
    character['skill_learning'] << { 'skill_id' => 'aim', 'specialization' => 'Короткий лук', 'variant' => nil, 'attempts' => 5 }
    assert Fatal::Rules.validate!(character)
    assert_equal 3, Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'Shortbow')['attempts']
    assert_equal 5, Fatal::SkillLedger.learning_for(character, id: 'aim', specialization: 'Короткий лук')['attempts']
  end

  def test_weapon_allocation_can_be_edited_using_translated_name
    character = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Human', gender: 'Male')
    character['skill_point_rolls'][0] = 10
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Shortbow', points: 1)
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Короткий лук', points: 2)
    assert_equal 1, character['skill_allocations'].size
    assert_equal ['Shortbow', 2], character['skill_allocations'].first.values_at('specialization', 'points')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Короткий лук', points: 0)
    assert_empty character['skill_allocations']
  end

  def test_missing_vision_and_special_rules_do_not_invent_a_result
    assert_nil skill('aim').total_modifier(@character)
    assert_equal(-10, skill('aim', specialization: 'Bow').total_modifier(@character, related_modifiers: { 'Vision' => 6 }))
    assert_nil skill('weapon_specific', initial_points: 5).total_modifier(@character)
    assert_nil skill('ambidexterity', initial_points: 5).total_modifier(@character)
  end

  def test_invalid_investments_are_rejected
    assert_raises(ArgumentError) { skill('balance', initial_points: -1) }
  end

  def test_aim_and_hurl_use_weapon_specific_thresholds
    { 0 => -13, 4 => -13, 5 => 0, 6 => 0, 7 => 0, 9 => 0 }.each do |points, expected|
      assert_equal expected, skill('aim', initial_points: points, specialization: 'Bow').total_modifier(@character, related_modifiers: { 'Vision' => 0 })
    end
    { 0 => -10, 2 => -10, 3 => 0, 5 => 0, 7 => 0, 9 => 0 }.each do |points, expected|
      assert_equal expected, skill('hurl', initial_points: points, specialization: 'Spear').total_modifier(@character, related_modifiers: { 'Vision' => 0 })
    end
    assert_equal(-8, skill('aim', specialization: 'Bow', learning_attempts: 1).total_modifier(@character, related_modifiers: { 'Vision' => 0 }))
  end

  def test_aim_and_hurl_bonus_uses_matching_specific_weapon_points
    character = Fatal::Rules::Generator.new(random: Random.new(8)).generate(name: '', race: 'Bugbear', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::RacialSkills.choose_weapon(character, 'Spear')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'sPEAr', points: 4)
    assert_equal 9, Fatal::WeaponTraining.specific_points(character, 'SPEAR')
    assert_equal 0, Fatal::WeaponTraining.specific_points(character, 'Bow')
    %w[aim hurl].each do |id|
      definition = Fatal::SkillDefinition.catalog.fetch(id)
      trained = Fatal::Skill.new(definition: definition, initial_points: 5, specialization: 'spear')
      other = Fatal::Skill.new(definition: definition, initial_points: 5, specialization: 'bow')
      assert_equal 2, trained.total_modifier(character, related_modifiers: { 'Vision' => 0 }) -
                      other.total_modifier(character, related_modifiers: { 'Vision' => 0 })
    end
    untrained = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('hurl'), specialization: 'Spear')
    base = Fatal::SkillDefinition.catalog.fetch('hurl').base_modifier(character, related_modifiers: { 'Vision' => 0 })
    assert_equal base - 10 + 2, untrained.total_modifier(character, related_modifiers: { 'Vision' => 0 })
  end

  def test_racial_weapon_choice_and_requirements
    character = Fatal::Rules::Generator.new(random: Random.new(8)).generate(name: '', race: 'Bugbear', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['skill_point_rolls'][1] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::RacialSkills.choose_weapon(character, ' Sword ')
    assert_equal 'Sword', character['racial_weapon']
    assert_equal 5, Fatal::RacialSkills.weapon_points(character, 'weapon_specific', 'sword')
    assert_equal 0, Fatal::RacialSkills.weapon_points(character, 'weapon_specific', 'axe')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'sword', points: 5)
    character = Fatal::SkillLedger.replace(character, year: 2, skill_id: 'weapon_specific', specialization: 'sword', points: 5)
    result = Fatal::SkillRequirements.evaluate(character, id: 'weapon_mastery', specialization: 'SWORD')
    assert_equal 'met', result.find { |item| item['type'] == 'weapon_points' }['status']
    assert_equal character, JSON.parse(JSON.generate(character))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'sword'
    assert_raises(Fatal::Error) { Fatal::RacialSkills.choose_weapon(character, "sword\naxe") }
    assert_nil Fatal::RacialSkills.choose_weapon(character, '')['racial_weapon']
    assert_raises(Fatal::Error) { Fatal::RacialSkills.choose_weapon(@character, 'Sword') }
  end

  def test_skill_check_and_requirements_propagate_unresolved_sense_rolls
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'S', race: 'Human', gender: 'Male', age_years: 20)
    character.delete('sense_rolls')
    res = Fatal::SkillCheck.perform(character: character, skill_id: 'smell', threshold: 10, dice_engine: Fatal::Core::DiceEngine.new(seed: 1))
    assert_nil res.base_total_modifier
    assert_nil res.total
    assert_nil res.passed
    assert_nil res.trace

    # Verify SkillRequirements does not coerce missing sense_rolls to 0 for creation_points.
    fake_defn = Fatal::SkillDefinition.new('smell', { 'name' => 'Smell', 'source_page' => 321, 'requirements' => [{ 'type' => 'creation_points', 'minimum' => 1 }] })
    original_catalog = Fatal::SkillDefinition.method(:catalog)
    Fatal::SkillDefinition.define_singleton_method(:catalog) { { 'smell' => fake_defn } }
    begin
      req = Fatal::SkillRequirements.evaluate(character, id: 'smell').first
      assert_equal 'unknown', req['status']
    ensure
      Fatal::SkillDefinition.define_singleton_method(:catalog, original_catalog)
    end
  end

  def test_weapon_mastery_active_propagates_nil_total_points
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'W', race: 'Anakim', gender: 'Male', age_years: 20)
    assert_equal false, Fatal::SkillCheck.weapon_mastery_active?(character, 'Sword')

    entry_class = Struct.new(:id, :specialization, :total_points)
    fake_skills = Object.new
    fake_skills.define_singleton_method(:invested_entries) do
      [entry_class.new('weapon_specific', 'Sword', nil), entry_class.new('weapon_mastery', 'Sword', 5)]
    end
    fake_domain = Object.new
    fake_domain.define_singleton_method(:skills) { fake_skills }
    original_domain_for = Fatal::Rules.method(:domain_for)
    Fatal::Rules.define_singleton_method(:domain_for) { |*| fake_domain }
    begin
      assert_nil Fatal::SkillCheck.weapon_mastery_active?(character, 'Sword')
    ensure
      Fatal::Rules.define_singleton_method(:domain_for, original_domain_for)
    end

    fake_skills.define_singleton_method(:invested_entries) do
      [entry_class.new('weapon_specific', 'Sword', 15), entry_class.new('weapon_mastery', 'Sword', nil)]
    end
    Fatal::Rules.define_singleton_method(:domain_for) { |*| fake_domain }
    begin
      assert_nil Fatal::SkillCheck.weapon_mastery_active?(character, 'Sword')
    ensure
      Fatal::Rules.define_singleton_method(:domain_for, original_domain_for)
    end

    fake_skills.define_singleton_method(:invested_entries) do
      [entry_class.new('weapon_specific', 'Sword', 15), entry_class.new('weapon_mastery', 'Sword', 5)]
    end
    Fatal::Rules.define_singleton_method(:domain_for) { |*| fake_domain }
    begin
      assert_equal true, Fatal::SkillCheck.weapon_mastery_active?(character, 'Sword')
    ensure
      Fatal::Rules.define_singleton_method(:domain_for, original_domain_for)
    end
  end
end

