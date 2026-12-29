# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class ArmorTrainingTest < Minitest::Test
  def test_general_armor_threshold_and_locale_matching
    assert_equal 0, Fatal::ArmorTraining.effect(id: 'armor_general_type', specialty: 'Light', points: 4)['armor']
    assert_equal 1, Fatal::ArmorTraining.effect(id: 'armor_general_type', specialty: 'лёгкий', points: 5)['armor']
    assert_equal 1, Fatal::ArmorTraining.effect(id: 'armor_general_type', specialty: 'Heavy', points: 10)['armor']
    assert Fatal::ArmorTraining.effect(id: 'armor_general_type', specialty: 'Heavy', points: 10)['over_limit']
    assert_equal 'unknown_type', Fatal::ArmorTraining.effect(id: 'armor_general_type', specialty: 'Chainmail', points: 5)['status']
  end

  def test_specific_armor_awards_two_defense_and_one_second_per_five_points
    assert_equal [0, 0], Fatal::ArmorTraining.effect(id: 'armor_specific', specialty: 'Chainmail', points: 4).values_at('armor', 'seconds')
    assert_equal [2, 1], Fatal::ArmorTraining.effect(id: 'armor_specific', specialty: 'Chainmail', points: 5).values_at('armor', 'seconds')
    assert_equal [4, 2], Fatal::ArmorTraining.effect(id: 'armor_specific', specialty: 'Chainmail', points: 12).values_at('armor', 'seconds')
    assert_nil Fatal::ArmorTraining.effect(id: 'armor_specific', specialty: nil, points: 5)
  end

  def test_sheet_includes_professional_points_without_changing_unarmored_defense
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['skill_point_rolls'][0] = 3
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => [], 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::Occupation.choose(character, 'knight')
    character = Fatal::OccupationSkills.choose_specialties(character, 'armor_specific' => 'Chainmail')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'armor_specific', specialization: 'chainmail', points: 2)
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'occupation points 3; modifier no skill check'
    assert_includes sheet, 'armor +2; donning time reduced by 1 s'
    assert_includes sheet, 'Unarmored current armor'
  end

  def test_general_armor_allocations_across_languages_keep_original_rolls_and_sum
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 10)
    character['skill_point_rolls'][0..1] = [3, 5]
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'armor_general_type', specialization: 'Light', points: 2)
    character = Fatal::SkillLedger.replace(character, year: 2, skill_id: 'armor_general_type', specialization: 'лёгкий', points: 3)
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_equal ['Light', 'лёгкий'], restored['skill_allocations'].map { |entry| entry['specialization'] }
    assert_equal 5, Fatal::SkillLedger.summary(restored).values.sum
    entries = Fatal::Domain::Character.from(restored).skills.invested_entries.select { |entry| entry.id == 'armor_general_type' }
    assert_equal 1, entries.length
    assert_equal [5, 1], [entries.first.invested_points, entries.first.armor_effect['armor']]
    updated = Fatal::SkillLedger.replace(restored, year: 1, skill_id: 'armor_general_type', specialization: 'лёгкий', points: 1)
    assert_equal 2, updated['skill_allocations'].length
    assert_equal 'Light', updated['skill_allocations'].first['specialization']
    assert_equal 4, Fatal::SkillLedger.summary(updated).values.sum
    assert_equal 5, Fatal::SkillLedger.summary(restored).values.sum
  end
end
