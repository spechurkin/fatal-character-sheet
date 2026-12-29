# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class SkillChronologyTest < Minitest::Test
  def human(age: 12, class_roll: 81)
    character = Fatal::Rules::Generator.new(random: Random.new(21)).generate(name: 'Chron', race: 'Human', gender: 'Male', age_years: age)
    social = Fatal::Social.row(race: 'Human', roll: class_roll, birth_status: character['social']['birth_status'])
    character['social'].merge!('class_roll' => class_roll, 'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    character['skill_point_rolls'] = Array.new(age, 1)
    character['occupation_percent_rolls'] = Array.new(age, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character
  end

  def test_uses_skill_points_divisor_budget_and_reports_missing_roll
    character = human(age: 35, class_roll: 81)
    character['skill_point_rolls'][34] = 4 # Human middle_age roll 4 with divisor 2 => budget 1, not 4.
    character['skill_allocations'] = [{ 'year' => 35, 'skill_id' => 'balance', 'specialization' => nil, 'points' => 2 }]
    issues = Fatal::SkillChronology.audit(character)
    overspent = issues.find { |i| i.year == 35 && i.code == 'overspent_year_budget' }
    refute_nil overspent
    assert_equal({ 'spent' => 2, 'budget' => 1 }, overspent.detail)

    character['skill_point_rolls'][34] = nil
    issues = Fatal::SkillChronology.audit(character)
    assert(issues.any? { |i| i.year == 35 && i.code == 'missing_roll' })
    refute(issues.any? { |i| i.year == 35 && i.code == 'overspent_year_budget' })
  end

  def test_reports_invalid_non_integer_points_without_coercion
    character = human(age: 10, class_roll: 40)
    character['skill_point_rolls'][0] = 6
    character['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'balance', 'specialization' => nil, 'points' => '2' }]
    issues = Fatal::SkillChronology.audit(character)
    assert(issues.any? { |i| i.year == 1 && i.code == 'invalid_points' })
  end

  def test_detects_hash_unpracticed_occupation_overflow
    character = human(age: 11, class_roll: 40)
    character['occupation'] = { 'roll' => 876, 'choice' => nil }
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][9] = 4
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.choose_quota_rounding(character, 'up')
    character = Fatal::OccupationSkills.choose_weapons(character, %w[Bow Sword])
    character = Fatal::OccupationSkills.choose_specialties(character, 'aim' => 'Bow')
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'aim', specialization: 'Bow', points: 2)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'animal_handling', specialization: nil, points: 1)
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'aim', specialization: 'Bow', practiced: false)
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'animal_handling', specialization: nil, practiced: false)
    overflow = Fatal::SkillLedger.unpracticed_occupation_overflow(character, 11)
    assert_equal({ 'points' => 3, 'required' => 2, 'overflow' => 1 }, overflow)
    issue = Fatal::SkillChronology.audit(character).find { |i| i.year == 11 && i.code == 'unpracticed_occupation_overflow' }
    refute_nil issue
    assert_equal overflow, issue.detail

    # At 100% occupation roll, overflow disappears cleanly.
    character['occupation_percent_rolls'][10] = 100
    assert_nil Fatal::SkillLedger.unpracticed_occupation_overflow(character, 11)
    refute(Fatal::SkillChronology.audit(character).any? { |i| i.year == 11 && i.code == 'unpracticed_occupation_overflow' })
  end

  def test_legacy_missing_rolls_split_violation_early_occupation_age_zero_and_elf
    zero = human(age: 0, class_roll: 40)
    assert_equal [], Fatal::SkillChronology.audit(zero)

    legacy = human(age: 3, class_roll: 40)
    legacy['version'] = 4
    legacy.delete('skill_point_rolls')
    legacy_issues = Fatal::SkillChronology.audit(legacy)
    assert_equal [1, 2, 3], legacy_issues.select { |i| i.code == 'missing_roll' }.map(&:year)

    split = human(age: 11, class_roll: 40)
    split['skill_point_rolls'][0] = 4 # 3 SP available
    split['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'balance', 'specialization' => nil, 'points' => 3 }]
    assert(Fatal::SkillChronology.audit(split).any? { |i| i.year == 1 && i.code == 'must_split_three_or_more_sp' })

    early = human(age: 11, class_roll: 40)
    early['occupation'] = { 'roll' => 876, 'choice' => nil }
    early = Fatal::OccupationSkills.choose_weapons(early, %w[Bow Sword])
    early = Fatal::OccupationSkills.choose_specialties(early, 'aim' => 'Bow')
    early['skill_point_rolls'][0] = 4
    early['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'aim', 'specialization' => 'Bow', 'points' => 1 }]
    assert(Fatal::SkillChronology.audit(early).any? { |i| i.year == 1 && i.code == 'occupation_before_starting_age' })

    elf = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: 'Elf', race: 'Elf, Light', gender: 'Male', age_years: 200)
    elf['skill_point_rolls'] = Array.new(200, 1)
    elf['occupation_percent_rolls'] = Array.new(200, 50)
    assert_equal [], Fatal::SkillChronology.audit(elf)
  end
end
