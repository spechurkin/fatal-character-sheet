# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AbilityDetailsTest < Minitest::Test
  def test_deep_sleep_recovery_boundaries
    { 1 => 7, 12 => 7, 13 => 6, 60 => 3, 61 => 2, 144 => 2, 145 => 1, 198 => 1, 199 => 0, 300 => 0 }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.sleep_recovery(score)
    end
    assert_nil Fatal::AbilityDetails.sleep_recovery(0)
    assert_nil Fatal::AbilityDetails.sleep_recovery(301)
  end

  def test_enunciation_table_and_assembly_boundaries
    { 1 => [40, nil], 18 => [60, nil], 19 => [70, 130], 96 => [190, 10], 97 => [200, 0], 103 => [210, -2], 300 => [530, -66] }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.enunciation(score).values_at('maximum_speech', 'casting_percent')
    end
    assert_nil Fatal::AbilityDetails.object_assembly(6)
    { 7 => 2, 48 => 10, 97 => 200, 150 => 1750, 300 => 24_000 }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.object_assembly(score)
    end
    assert_nil Fatal::AbilityDetails.object_assembly(301)
  end

  def test_derived_values_are_rendered_from_current_scores
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Dexterity']['Reaction Speed'] = 1
    character['abilities']['Dexterity']['Enunciation'] = 97
    character['abilities']['Intelligence']['Spatial'] = 97
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Deep sleep recovery (rounds): 7'
    assert_includes sheet, 'Maximum speech rate (words/minute): 200'
    assert_includes sheet, 'Spell casting time adjustment: +0%'
    assert_includes sheet, 'Unfamiliar object assembly limit (pieces): 200'
  end

  def test_speech_variants_are_limited_by_enunciation
    assert_equal [150], Fatal::AbilityDetails.average_speech(rhetorical: 100, enunciation: 100, variant: 1)
    assert_equal [190], Fatal::AbilityDetails.average_speech(rhetorical: 100, enunciation: 100, variant: 2)
    assert_equal [150, 190], Fatal::AbilityDetails.average_speech(rhetorical: 100, enunciation: 100)
    assert_equal [120], Fatal::AbilityDetails.average_speech(rhetorical: 100, enunciation: 50)
    assert_nil Fatal::AbilityDetails.average_speech(rhetorical: 0, enunciation: 100)
  end

  def test_speech_choice_is_saved_and_legacy_values_remain_unresolved
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['speech_variant'] = 1
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['speech_variant'] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    character['version'] = 2
    character.delete('speech_variant')
    character['abilities']['Charisma']['Rhetorical'] = 100
    character['abilities']['Dexterity']['Enunciation'] = 100
    assert_includes Fatal::Sheet.render(character, locale: :en), '150 / 190; random choice not saved'
  end

  def test_finger_precision_agility_and_rest_boundaries
    assert_equal 12, Fatal::AbilityDetails.finger_precision(1)
    assert_equal Rational(1, 16), Fatal::AbilityDetails.finger_precision(102)
    assert_equal Rational(1, 1000), Fatal::AbilityDetails.finger_precision(300)
    assert_equal [Rational(1, 4), 9], Fatal::AbilityDetails.agility_details(6).values_at('brawling_attacks', 'stand_seconds')
    assert_equal [2, 3], Fatal::AbilityDetails.agility_details(144).values_at('brawling_attacks', 'stand_seconds')
    assert_equal [3, 2], Fatal::AbilityDetails.agility_details(145).values_at('brawling_attacks', 'stand_seconds')
    assert_equal [6, 1], Fatal::AbilityDetails.agility_details(300).values_at('brawling_attacks', 'stand_seconds')
    assert_equal 24, Fatal::AbilityDetails.rest_hours(1)
    assert_equal 16, Fatal::AbilityDetails.rest_hours(102)
    assert_equal 0, Fatal::AbilityDetails.rest_hours(300)
    assert_nil Fatal::AbilityDetails.agility_details(nil)
  end

  def test_highest_math_level_uses_book_boundaries
    { 1 => 'addition', 18 => 'addition', 19 => 'subtraction', 37 => 'multiplication', 55 => 'division', 73 => 'fractions', 91 => 'algebra', 109 => 'geometry', 127 => 'trigonometry', 300 => 'trigonometry' }.each do |score, level|
      assert_equal level, Fatal::AbilityDetails.math_level(score)
    end
    assert_nil Fatal::AbilityDetails.math_level(301)
  end

  def test_common_sense_examples_follow_ranges_and_gate_adult_content
    { 1 => 'attack_deity', 6 => 'attack_deity', 7 => 'deceive_own_deity', 12 => 'deceive_own_deity', 13 => 'deceive_deity', 48 => 'insult_army', 49 => 'friend_spouse', 54 => 'friend_spouse', 55 => 'steal_master', 72 => 'flirt_fight', 73 => 'no_example', 126 => 'no_example', 127 => 'trust_immediate_family', 162 => 'trust_strangers', 163 => 'no_trouble_year', 198 => 'trouble_once', 199 => 'no_trouble_life', 205 => 'sought_locally', 222 => 'sought_locally', 223 => 'sought_nearby_countries', 241 => 'sought_worldwide', 259 => 'sought_other_worlds', 283 => 'sought_other_planes', 300 => 'sought_other_planes' }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.common_sense_example(score, adult: true)
    end
    assert_nil Fatal::AbilityDetails.common_sense_example(49, adult: false)
    assert_nil Fatal::AbilityDetails.common_sense_example(54, adult: false)
    assert_nil Fatal::AbilityDetails.common_sense_example(0, adult: true)
    assert_nil Fatal::AbilityDetails.common_sense_example(301, adult: true)
    Fatal::AbilityDetails::COMMON_SENSE_EXAMPLES.each do |_, id|
      %i[en ru].each do |locale|
        key = "common_sense_example.#{id}"
        refute_equal key, Fatal::I18n.t(locale, key)
      end
    end

    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Wisdom']['Common Sense'] = 130
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Common Sense table example: likely trusted by immediate family.'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Пример из таблицы здравого смысла:'
    character['abilities']['Wisdom']['Common Sense'] = 50
    refute_includes Fatal::Sheet.render(character, locale: :en), 'Common Sense table example:'
  end

  def test_charisma_descriptions_follow_book_bands_and_adult_gate
    { 'Facial' => { 1 => 'monstrous', 72 => 'homely', 73 => 'plain', 126 => 'plain', 127 => 'attractive', 222 => 'true_beauty', 223 => 'arousal_response', 234 => 'arousal_response', 235 => 'inspires_jealousy', 247 => 'inspires_lust', 289 => 'orgasm_response', 295 => 'perfection' }, 'Vocal' => { 1 => 'ambiguous_source', 72 => 'frequent_fillers', 73 => 'normal', 126 => 'normal', 127 => 'avoids_fillers', 253 => 'projecting', 277 => 'otherworldly' }, 'Kinetic' => { 1 => 'degenerate', 72 => 'awkward', 73 => 'ordinary', 126 => 'ordinary', 127 => 'smooth', 265 => 'cat_like', 283 => 'glabrous', 300 => 'glabrous' } }.each do |type, cases|
      cases.each { |score, expected| assert_equal expected, Fatal::AbilityDetails.charisma_description(type, score, adult: true) }
    end
    [223, 234, 247, 258, 289, 294].each do |score|
      assert_nil Fatal::AbilityDetails.charisma_description('Facial', score, adult: false)
    end
    assert_equal 'inspires_jealousy', Fatal::AbilityDetails.charisma_description('Facial', 235, adult: false)
    assert_nil Fatal::AbilityDetails.charisma_description('Vocal', 0, adult: true)
    assert_nil Fatal::AbilityDetails.charisma_description('Kinetic', 301, adult: true)
    assert_nil Fatal::AbilityDetails.charisma_description('Rhetorical', 100, adult: true)

    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    domain = Fatal::Domain::Character.from(character)
    description = domain.abilities.charisma_description('Vocal')
    assert_includes Fatal::Sheet.render(domain, locale: :en), Fatal::I18n.t(:en, "charisma_description.#{description}")
    assert_includes Fatal::Sheet.render(domain, locale: :ru), Fatal::I18n.t(:ru, "charisma_description.#{description}")

    Fatal::AbilityDetails::CHARISMA_DESCRIPTIONS.each_value do |rows|
      rows.each do |_, id|
        %i[en ru].each do |locale|
          key = "charisma_description.#{id}"
          refute_equal key, Fatal::I18n.t(locale, key)
        end
      end
    end
  end

  def test_vocabulary_limit_uses_adjusted_language_and_preserves_missing_rows
    { 1 => 'not_applicable', 12 => 'not_applicable', 13 => 'ga_ga', 18 => 'ga_ga', 19 => 'mom', 96 => 'conversion', 97 => 'instantaneous', 156 => 'neminecontradicente', 157 => 'antidisestablishmentarianism', 162 => 'antidisestablishmentarianism' }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.vocabulary_limit(score)
    end
    [nil, 0, 163, 300, 301].each { |score| assert_nil Fatal::AbilityDetails.vocabulary_limit(score) }

    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Intelligence']['Language'] = 100
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Vocabulary limit example: instantaneous'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Пример предела словаря: мгновенный'
    character['abilities']['Intelligence']['Language'] = 199
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Vocabulary limit example: ?'
  end

  def test_health_immunity_and_intoxication_follow_the_book_table
    { 1 => [99, 0], 12 => [74, 14], 96 => [3, 55], 97 => [0, 57], 108 => [-3, 58], 198 => [-41, 80], 300 => [-74, 99] }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.health(score).values_at('intoxication_modifier', 'illness_immunity_percent')
    end
    assert_nil Fatal::AbilityDetails.health(0)
    assert_nil Fatal::AbilityDetails.health(301)
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Physique']['Health'] = 100
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Intoxication and vomiting modifier: +0'
    assert_includes sheet, 'Illness immunity: 57%'
  end

  def test_earliest_memory_uses_reflection_table
    { 1 => ['day_ago', nil], 7 => ['month_ago', nil], 13 => ['year_ago', nil], 19 => ['age_years', 8], 61 => ['age_years', 4], 97 => ['age_years', 3], 145 => ['age_years', 1], 193 => ['age_months', 11], 258 => ['age_months', 1], 259 => ['week', nil], 265 => ['day', nil], 271 => ['hour', nil], 277 => ['minute', nil], 283 => ['second', nil], 289 => ['birth', nil], 300 => ['womb', nil] }.each do |score, expected|
      assert_equal expected, Fatal::AbilityDetails.earliest_memory(score)
    end
    assert_nil Fatal::AbilityDetails.earliest_memory(301)
  end

  def test_memory_age_conflict_is_shown_for_young_character
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 1
    character['skill_point_rolls'] = [1]
    character['occupation_percent_rolls'] = [1]
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Wisdom']['Reflection'] = 199
    assert_includes Fatal::Sheet.render(character, locale: :en), "memory age exceeds the character's current age"
  end

  def test_cognitive_tier_low_intellect_strength_and_unconscious_threshold
    assert_equal 'impaired', Fatal::AbilityDetails.cognitive_tier('Human', 70)
    assert_equal 'slow', Fatal::AbilityDetails.cognitive_tier('Human', 71)
    assert_equal 'average', Fatal::AbilityDetails.cognitive_tier('Human', 100)
    assert_equal 'gifted', Fatal::AbilityDetails.cognitive_tier('Human', 120)
    assert_equal 'genius', Fatal::AbilityDetails.cognitive_tier('Human', 135)

    assert_equal 30, Fatal::AbilityDetails.low_intellect_strength_chance('Human', 61)
    assert_equal 0, Fatal::AbilityDetails.low_intellect_strength_chance('Human', 71)
    bonus = Fatal::AbilityDetails.roll_low_intellect_strength(race: 'Human', intelligence_score: 50, random: Random.new(2))
    assert_equal 63, bonus['chance_percent']
    assert_equal 4, Fatal::AbilityDetails.unconscious_threshold(20)
    assert_equal 4, Fatal::AbilityDetails.unconscious_threshold(24)
  end
end
