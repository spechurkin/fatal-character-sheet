# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class StrengthTest < Minitest::Test
  def test_bench_press_table_boundaries_and_printed_anomaly
    { 1 => 1, 6 => 1, 7 => 8, 96 => 106, 97 => 113, 102 => 113,
      103 => 120, 294 => 337, 295 => 343, 300 => 343, 301 => 350,
      600 => 693, 601 => 700, 870 => 1008, 871 => 1005, 876 => 1005,
      877 => 1022, 1200 => 1393 }.each do |score, expected|
      assert_equal expected, Fatal::Strength.bench_press(score), score.to_s
    end
    assert_nil Fatal::Strength.bench_press(0)
    assert_nil Fatal::Strength.bench_press(1201)
    assert Fatal::Strength.bench_press_anomaly?(871)
    refute Fatal::Strength.bench_press_anomaly?(870)
  end

  def test_lifting_table_preserves_printed_values
    assert_equal({ 'clean_and_jerk' => 37, 'bench_press' => 78, 'dead_lift' => 115 }, Fatal::Strength.lifting(67))
    assert_equal({ 'clean_and_jerk' => 56, 'bench_press' => 113, 'dead_lift' => 169 }, Fatal::Strength.lifting(100))
    assert_equal({ 'clean_and_jerk' => 696, 'bench_press' => 1393, 'dead_lift' => 2089 }, Fatal::Strength.lifting(1200))
    assert_nil Fatal::Strength.lifting(1201)
  end

  def test_strength_modifiers_match_all_rows_of_the_book
    source = JSON.parse(File.read(Fatal::Strength::DATA_PATH, encoding: 'UTF-8'))
    assert_equal 200, source.fetch('skill_modifiers').length
    assert_equal 200, source.fetch('life_modifiers').length
    source.fetch('skill_modifiers').zip(source.fetch('life_modifiers')).each_with_index do |(skill, life), index|
      [index * 6 + 1, index * 6 + 6].each do |score|
        assert_equal skill, Fatal::SkillModifier.for(score, strength: true), "skill at #{score}"
        assert_equal life, Fatal::Vitality.strength_modifier(score), "life at #{score}"
      end
    end
  end

  def test_melee_damage_adjustment_uses_strength_table
    assert_equal(-99, Fatal::Strength.melee_damage_percent(1))
    assert_equal 0, Fatal::Strength.melee_damage_percent(100)
    assert_equal 9, Fatal::Strength.melee_damage_percent(115)
    assert_equal 250, Fatal::Strength.melee_damage_percent(1200)
    assert_nil Fatal::Strength.melee_damage_percent(0)
    character = Fatal::Rules::Generator.new(random: Random.new(3)).generate(name: '', race: 'Human', gender: 'Male')
    score = Fatal::Rules.adjusted_abilities(character)['Physique']['Strength']
    value = Fatal::Strength.melee_damage_percent(score)
    assert_includes Fatal::Sheet.render(character, locale: :en), "Strength adjustment to normal melee damage: #{format('%+d', value)}%"
  end

  def test_bench_requirement_uses_adjusted_strength_and_age_adjusted_weight
    character = Fatal::Rules::Generator.new(random: Random.new(3)).generate(name: '', race: 'Human', gender: 'Male')
    rule = Fatal::OccupationRequirements.evaluate(character, id: 'acrobat').last
    strength = Fatal::Rules.adjusted_abilities(character)['Physique']['Strength']
    assert_equal Fatal::Strength.bench_press(strength), rule['current']
    assert_equal Fatal::OccupationRequirements.current_weight(character), rule['minimum']
    assert_equal(rule['current'] >= rule['minimum'] ? 'met' : 'unmet', rule['status'])
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Bench press:'
    character['version'] = 2
    assert_equal 'unknown', Fatal::OccupationRequirements.evaluate(character, id: 'acrobat').last['status']
  end
end
