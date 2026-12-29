# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AppearanceTest < Minitest::Test
  def test_tongue_length_uses_race_age_and_saved_roll
    assert_equal 0.5, Fatal::Tongue.length(race: 'Human', category: 'young_adult', roll: 10)
    assert_equal 1, Fatal::Tongue.length(race: 'Human', category: 'young_adult', roll: 11)
    assert_equal 2.5, Fatal::Tongue.length(race: 'Elf, Dark', category: 'young_adult', roll: 61)
    assert_equal 7, Fatal::Tongue.length(race: 'Ogre, Cliff', category: 'young_adult', roll: 98)
    assert_equal 3, Fatal::Tongue.length(race: 'Troll, Hill', category: 'young_adult', roll: 60)
    assert_equal 0.5, Fatal::Tongue.length(race: 'Human', category: 'infant', roll: 90)
    assert_equal 1, Fatal::Tongue.length(race: 'Human', category: 'child', roll: 80)
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    character['tongue_roll'] = 1
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Tongue length outside mouth: 0.50 in'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['tongue_roll'] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    character['version'] = 29
    character.delete('tongue_roll')
    assert Fatal::Rules.validate!(character)
  end

  def test_attractive_and_repulsive_features_generate_distinct_ranges
    { 1 => 'hair', 15 => 'hair', 16 => 'eyes', 30 => 'lips', 31 => 'voice', 50 => 'face',
      51 => 'crotch', 56 => 'chest', 66 => 'waist', 76 => 'rump', 86 => 'legs',
      91 => 'hands_feet', 96 => 'mannerisms', 100 => 'mannerisms' }.each do |roll, id|
      assert_equal id, Fatal::BodyFeature.feature(roll)[1]
    end
    1000.times do |seed|
      features = Fatal::BodyFeature.generate(random: Random.new(seed))
      assert Fatal::BodyFeature.valid?(features)
    end
  end

  def test_minors_do_not_generate_or_expose_adult_body_features
    200.times do |seed|
      features = Fatal::BodyFeature.generate(random: Random.new(seed), adult: false)
      assert Fatal::BodyFeature.valid?(features)
      %w[attractive_roll repulsive_roll].each do |key|
        refute_includes Fatal::BodyFeature::ADULT_FEATURES, Fatal::BodyFeature.feature(features[key])[1]
      end
    end
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Female')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['body_features'] = { 'attractive_roll' => 51, 'repulsive_roll' => 56,
                                   'attractive_modifier' => 7, 'repulsive_modifier' => 4,
                                   'attractive_extra' => 3, 'repulsive_extra' => 2 }
    original = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(original)
    assert_equal 0, Fatal::BodyFeature.modifier(original['body_features'], 'Bodily Attractiveness', adult: false)
    neutral = original.merge('body_features' => original['body_features'].merge('attractive_roll' => 1, 'repulsive_roll' => 31))
    assert_equal Fatal::Rules.adjusted_abilities(neutral)['Physique']['Bodily Attractiveness'],
                 Fatal::Rules.adjusted_abilities(original)['Physique']['Bodily Attractiveness']
    sheet = Fatal::Sheet.render(original, locale: :en)
    refute_includes sheet, 'Most attractive feature: crotch'
    refute_includes sheet, 'Most repulsive feature: chest'
    assert_equal character, original
    mature = JSON.parse(JSON.generate(original))
    mature['age']['years'] = 25
    mature['skill_point_rolls'] = Array.new(25, 1)
    mature['occupation_percent_rolls'] = Array.new(25, 50)
    mature['occupation'] = Fatal::Occupation.generate(mature, random: Random.new(1))
    assert_equal 3, Fatal::BodyFeature.modifier(mature['body_features'], 'Bodily Attractiveness')
    assert_includes Fatal::Sheet.render(mature, locale: :en), 'Most attractive feature: crotch'
  end

  def test_generator_excludes_adult_body_features_for_minor_characters
    minors = 0
    30.times do |seed|
      character = Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: '', race: 'Human', gender: 'Female')
      next if Fatal::Sexuality.adult?(character)

      minors += 1
      %w[attractive_roll repulsive_roll].each do |key|
        refute_includes Fatal::BodyFeature::ADULT_FEATURES, Fatal::BodyFeature.feature(character['body_features'][key])[1]
      end
    end
    assert_operator minors, :>, 0
  end

  def test_body_features_change_scores_and_keep_old_saves_readable
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    character['body_features'] = { 'attractive_roll' => 51, 'repulsive_roll' => 31,
                                   'attractive_modifier' => 7, 'repulsive_modifier' => 4,
                                   'attractive_extra' => 3, 'repulsive_extra' => 2 }
    scores = Fatal::Rules.adjusted_abilities(character)
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Most attractive feature: crotch'
    assert_includes sheet, 'Additional manhood length adjustment: +3%'
    assert_includes sheet, 'Most repulsive feature: voice'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['version'] = 28
    character.delete('body_features')
    older = Fatal::Rules.adjusted_abilities(character)
    assert_equal older['Physique']['Bodily Attractiveness'] + 7, scores['Physique']['Bodily Attractiveness']
    assert_equal older['Charisma']['Vocal'] - 4, scores['Charisma']['Vocal']
    assert Fatal::Rules.validate!(character)
  end

  def test_female_chest_adjustment_and_invalid_feature_pair
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Female')
    character['body_features'] = { 'attractive_roll' => 56, 'repulsive_roll' => 1,
                                   'attractive_modifier' => 5, 'repulsive_modifier' => 2,
                                   'attractive_extra' => 6, 'repulsive_extra' => 1 }
    refute_includes Fatal::Sheet.render(character, locale: :en), 'Additional cup size adjustment'
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation_percent_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Additional cup size adjustment: +6'
    character['body_features']['repulsive_roll'] = 65
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_skin_boundaries_and_racial_rules
    { 5 => 'deathly_pale', 6 => 'pale', 15 => 'pale', 16 => 'fair',
      35 => 'fair', 36 => 'medium', 60 => 'medium', 61 => 'tan' }.each do |roll, expected|
      assert_equal expected, Fatal::Appearance.skin(race: 'Human', roll: roll)
    end
    assert_equal 'deathly_pale', Fatal::Appearance.skin(race: 'Elf, Light', roll: 85)
    assert_equal 'tan', Fatal::Appearance.skin(race: 'Ogre, Cliff', roll: 31)
    assert_equal 'dark_brown', Fatal::Appearance.skin(race: 'Ogre, Gruagach', roll: 1)
    assert_equal 'fur', Fatal::Appearance.skin(race: 'Bugbear', roll: 100)
    assert_equal 'greenish', Fatal::Appearance.skin(race: 'Troll, Hill', roll: 1)
  end

  def test_hair_tables_and_special_case
    assert_equal 'albino_blond', Fatal::Appearance.hair(race: 'Human', roll: 5)
    assert_equal 'blond', Fatal::Appearance.hair(race: 'Human', roll: 6)
    assert_equal 'red', Fatal::Appearance.hair(race: 'Dwarf, Brown', roll: 1)
    assert_equal 'white', Fatal::Appearance.hair(race: 'Elf, Light', roll: 100)
    assert_equal 'blond', Fatal::Appearance.hair(race: 'Ogre, Gruagach', roll: 100)
  end

  def test_persistence_validation_and_legacy
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    assert Fatal::Rules.validate!(character)
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Цвет кожи'
    character['appearance']['skin_roll'] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    character['version'] = 9
    character.delete('appearance')
    assert Fatal::Rules.validate!(character)
  end

  def test_length_age_and_fur
    details = { 'length_roll' => 100, 'fur_roll' => 4, 'type_roll' => 1, 'modifier_rolls' => [1, 2, 3, 4] }
    assert_equal ['thigh', 100], Fatal::Appearance.length(details, race: 'Human', age: 20, category: 'young_adult')
    assert_equal ['neck', 10], Fatal::Appearance.length(details, race: 'Human', age: 0, category: 'infant')
    assert_equal ['upper_back', 50], Fatal::Appearance.length(details, race: 'Human', age: 8, category: 'child')
    assert_equal ['fur', 4], Fatal::Appearance.length(details, race: 'Bugbear', age: 8, category: 'child')
    details['length_roll'] = 1
    assert_equal ['unknown', -69], Fatal::Appearance.length(details, race: 'Human', age: 1, category: 'infant')
    assert_equal 'some_gray', Fatal::Appearance.age_hair_color('middle_age')
    assert_equal 'white', Fatal::Appearance.age_hair_color('venerable')
  end

  def test_type_dice_modifiers_and_uncovered_rolls
    details = { 'length_roll' => 100, 'fur_roll' => 4, 'type_roll' => 1, 'modifier_rolls' => [1, 2, 3, 4] }
    result = Fatal::Appearance.hair_type(details, race: 'Human', gender: 'Male', category: 'young_adult')
    assert_equal ['thin_balding_frizzy', -10, 1], result.values_at('type', 'modifier', 'roll')
    result = Fatal::Appearance.hair_type(details, race: 'Human', gender: 'Female', category: 'young_adult')
    assert_equal ['thin_frizzy', -1, 9], result.values_at('type', 'modifier', 'roll')
    assert_nil Fatal::Appearance.hair_type(details, race: 'Human', gender: 'Male', category: 'infant')
    details['type_roll'] = 100
    assert_nil Fatal::Appearance.hair_type(details, race: 'Troll, Hill', gender: 'Female', category: 'young_adult')
  end

  def test_referee_hair_type_choice_preserves_rolls_and_updates_charisma
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female', age_years: 1)
    raw['hair_details']['type_roll'] = 1
    raw['hair_details']['modifier_rolls'] = [7, 2, 3, 4]
    raw['facial_feature'] = { 'roll' => 1, 'modifier_roll' => 1 }
    original = JSON.generate(raw)
    refute Fatal::Rules.domain_for(raw).abilities.ability_resolved?('Facial')
    chosen = Fatal::Appearance.choose_hair_type(raw, 'thick_curly')
    assert_equal original, JSON.generate(raw)
    assert_equal raw['hair_details'], chosen['hair_details']
    restored = JSON.parse(JSON.generate(chosen))
    assert Fatal::Rules.validate!(restored)
    domain = Fatal::Rules.domain_for(restored)
    assert_equal ['thick_curly', 7, -65], domain.anatomy.hair_type.values_at('type', 'modifier', 'roll')
    assert domain.abilities.ability_resolved?('Facial')
    refute_includes domain.pending_decisions.map(&:id), :hair_type_unresolved
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'selected by Aedile'
    assert_equal 'errors.invalid_appearance', assert_raises(Fatal::Error) { Fatal::Appearance.choose_hair_type(raw, 'invalid') }.key
    assert_equal 'errors.invalid_appearance', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored.merge('hair_type_choice' => 'invalid')) }.key
    in_range = JSON.parse(original)
    in_range['hair_details']['type_roll'] = 80
    assert_equal 'errors.invalid_appearance', assert_raises(Fatal::Error) { Fatal::Appearance.choose_hair_type(in_range, 'thick_curly') }.key
  end

  def test_hair_modifies_adjusted_facial_score_and_survives_json
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['hair_details'] = { 'length_roll' => 100, 'fur_roll' => 4, 'type_roll' => 1, 'modifier_rolls' => [1, 2, 3, 4] }
    character['version'] = 11
    with_hair = Fatal::Rules.adjusted_abilities(character)['Charisma']['Facial']
    character['version'] = 10
    assert_equal with_hair + 10, Fatal::Rules.adjusted_abilities(character)['Charisma']['Facial']
    character['version'] = 11
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Facial Charisma -10'
    character['hair_details']['modifier_rolls'][0] = 121
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_eye_color_racial_table_and_boundaries
    { 1 => 'black', 5 => 'black', 6 => 'brown', 70 => 'brown', 71 => 'blue_gray',
      80 => 'blue_gray', 81 => 'blue', 99 => 'blue', 100 => 'green' }.each do |roll, expected|
      assert_equal expected, Fatal::Appearance.eyes(race: 'Human', roll: roll)
    end
    assert_equal 'black', Fatal::Appearance.eyes(race: 'Elf, Dark', roll: 100)
    assert_equal 'blue_green', Fatal::Appearance.eyes(race: 'Elf, Light', roll: 81)
    assert_equal 'dark_brown', Fatal::Appearance.eyes(race: 'Dwarf, White', roll: 100)
    assert_equal 'dark_gray', Fatal::Appearance.eyes(race: 'Ogre, Cliff', roll: 71)
    assert_equal 'human_blood', Fatal::Appearance.eyes(race: 'Troll, Hill', roll: 99)
  end

  def test_eye_roll_survives_serialization_and_legacy_version
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    character['eye_roll'] = 100
    character = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Eye color: green'
    character['eye_roll'] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    character['version'] = 11
    character.delete('eye_roll')
    assert Fatal::Rules.validate!(character)
  end

  def test_breadth_uses_race_and_age_adjusted_height
    body = { 'height_inches' => 100, 'weight_pounds' => 100, 'foot_inches' => [10, 11], 'head_inches' => 20 }
    assert_equal 50, Fatal::Body.breadth(body, race: 'Human')
    assert_equal 60, Fatal::Body.breadth(body, race: 'Dwarf, Black')
    assert_equal 45, Fatal::Body.breadth(body, race: 'Ogre, Gruagach')
    assert_equal 60, Fatal::Body.breadth(body, race: 'Troll, Borbytingarna')
    assert_equal 50, Fatal::Body.breadth(body, race: 'Troll, Hill')
    child = Fatal::Body.at_age(body, category: 'child', years: 8)
    assert_equal 40, Fatal::Body.breadth(child, race: 'Human')
  end

  def test_facial_feature_modifiers_and_book_ambiguities
    value = { 'roll' => 1, 'modifier_roll' => 20 }
    assert_equal ['large_ears', -4], Fatal::FacialFeature.result(value, gender: 'Male').values_at('id', 'modifier')
    value['roll'] = 21
    assert_equal(-10, Fatal::FacialFeature.result(value, gender: 'Male')['modifier'])
    value['roll'] = 38
    assert_equal 0, Fatal::FacialFeature.result(value, gender: 'Male')['modifier']
    assert_equal(-4, Fatal::FacialFeature.result(value, gender: 'Female')['modifier'])
    value['roll'] = 41
    assert_equal 4, Fatal::FacialFeature.result(value, gender: 'Male')['modifier']
    assert_equal(-4, Fatal::FacialFeature.result(value, gender: 'Female')['modifier'])
    value['roll'] = 43
    assert_nil Fatal::FacialFeature.result(value, gender: 'Male')['modifier']
    assert_nil Fatal::FacialFeature.result(value, gender: 'Female')['modifier']
    value['roll'] = 88
    assert_equal 'overlap_nose', Fatal::FacialFeature.result(value, gender: 'Male')['id']
    value['roll'] = 100
    assert_equal ['unkempt_teeth', -4], Fatal::FacialFeature.result(value, gender: 'Male').values_at('id', 'modifier')
  end

  def test_facial_feature_is_persisted_and_affects_abilities
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    character['facial_feature'] = { 'roll' => 1, 'modifier_roll' => 4 }
    character = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(character)
    facial = Fatal::Rules.adjusted_abilities(character)['Charisma']['Facial']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Facial feature: large ears; Facial Charisma -4'
    character['version'] = 12
    assert_equal facial + 4, Fatal::Rules.adjusted_abilities(character)['Charisma']['Facial']
    character.delete('facial_feature')
    assert Fatal::Rules.validate!(character)
    character['version'] = 13
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_unresolved_facial_feature_does_not_produce_charisma_or_skill_modifiers
    raw = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    raw['hair_details']['type_roll'] = 50
    raw['facial_feature'] = { 'roll' => 43, 'modifier_roll' => 4 }
    domain = Fatal::Rules.domain_for(raw, validate: true)
    refute domain.abilities.ability_resolved?('Facial')
    refute domain.abilities.ability_resolved?('Charisma')
    assert_nil domain.abilities.skill_modifier('Charisma', 'Facial')
    assert_nil Fatal::SkillDefinition.catalog.fetch('acting_drama').base_modifier(raw)
  end
end
