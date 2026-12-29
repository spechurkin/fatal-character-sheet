# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class SkillCheckTest < Minitest::Test
  def test_skill_check_with_trace_fumble_and_time_quality
    char = Fatal::Rules::Generator.new(random: Random.new(19)).generate(name: 'S', race: 'Human', gender: 'Male', age_years: 20)
    engine = Fatal::Core::DiceEngine.new(random: Random.new(19))
    eff = Fatal::Effects::Effect.new(
      id: 'b1', name: 'Guidance', source_type: :spell, target: 'skill.climb',
      operation: :add, value: 4, source_page: 510
    )
    res = Fatal::SkillCheck.perform(
      character: char, skill_id: 'climb', threshold: 15, situational: 1,
      effects: [eff], dice_engine: engine
    )
    assert_equal 3, res.dice.size
    assert_equal res.natural + res.trace.total, res.total
    assert_equal(res.natural <= 6, res.fumble)
    assert_equal(res.fumble ? false : res.total >= 15, res.passed)

    assert_raises(Fatal::Error) { Fatal::SkillCheck.perform(character: char, skill_id: 'dismemberment') }
    assert_equal 0, Fatal::SkillCheck.damage_severity_bonus(char, 'dismemberment')

    tq = Fatal::SkillCheck.time_and_quality(90)
    assert_equal({ 'time_invested_percent' => 90, 'quality_percent' => 95, 'time_required_percent' => 150, 'source_page' => 317 }, tq)
  end

  def test_chronological_audit_and_weapon_mastery
    char = Fatal::Rules::Generator.new(random: Random.new(21)).generate(name: 'C', race: 'Human', gender: 'Male', age_years: 15)
    issues = Fatal::SkillChronology.audit(char)
    assert_equal [], issues

    occ_skill_id = Fatal::OccupationSkills.points(char).keys.first
    if occ_skill_id
      char['skill_allocations'] = [{ 'year' => 5, 'skill_id' => occ_skill_id, 'specialization' => nil, 'points' => 1 }]
      char['skill_point_rolls'][4] = 2
      issues = Fatal::SkillChronology.audit(char)
      assert(issues.any? { |i| i.code == 'occupation_before_starting_age' })
    end
    refute Fatal::SkillCheck.weapon_mastery_active?(char, 'longsword')
  end

  def test_specialization_does_not_fall_back_to_other_specialty
    char = Fatal::Rules::Generator.new(random: Random.new(19)).generate(name: 'S', race: 'Human', gender: 'Male', age_years: 20)
    yr = (1..20).find { |y| char['skill_point_rolls'][y - 1].to_i >= 3 }
    char = Fatal::SkillLedger.replace(char, year: yr, skill_id: 'weapon_specific', specialization: 'Dagger', points: 3)
    eng = Fatal::Core::DiceEngine.new(seed: 1)
    dagger = Fatal::SkillCheck.perform(character: char, skill_id: 'weapon_specific', specialty: 'Dagger', dice_engine: eng)
    greatsword = Fatal::SkillCheck.perform(character: char, skill_id: 'weapon_specific', specialty: 'Greatsword', dice_engine: eng)
    assert_equal 3, dagger.points_invested
    assert_equal 0, greatsword.points_invested
  end
end
