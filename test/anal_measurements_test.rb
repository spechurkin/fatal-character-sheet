# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AnalMeasurementsTest < Minitest::Test
  class FixedRandom
    attr_reader :calls

    def initialize(values)
      @values = values
      @calls = 0
    end

    def rand(range)
      value = @values.fetch(@calls)
      raise 'invalid test roll' unless range.cover?(value)

      @calls += 1
      value
    end
  end

  def adult(gender: 'Female')
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: gender)
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character.delete('anal_measurements')
    character
  end

  def test_preserved_rolls_independent_depth_and_adult_gate
    random = FixedRandom.new([50, 3, 4, 10, 11, 12])
    character = adult
    updated = Fatal::AnalMeasurements.roll_missing(character, random: random)
    assert_equal 6, random.calls
    refute character.key?('anal_measurements')
    result = Fatal::AnalMeasurements.result(updated)
    base = character['body']['height_inches'] / Rational(12, 1)
    assert_equal base * Rational(133, 100), result['depth_inches']
    assert_equal 'missing_factors', result['status']
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Anal depth potential:'
    assert_raises(Fatal::Error) { Fatal::AnalMeasurements.roll_missing(updated, random: random) }
    child = adult
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    assert_nil Fatal::AnalMeasurements.generate(child, random: random)
    assert_equal 6, random.calls
    assert_raises(Fatal::Error) { Fatal::AnalMeasurements.roll_missing(child, random: random) }
    child['anal_measurements'] = updated['anal_measurements']
    domain = Fatal::Domain::Character.from(child)
    assert_nil domain.anatomy.anal_measurements
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Anal depth potential'
    assert_equal updated['anal_measurements'], domain.to_h['anal_measurements']
  end

  def test_table_boundaries_and_racial_groups
    character = Fatal::AnalMeasurements.roll_missing(adult, random: FixedRandom.new([50, 3, 4, 10, 11, 12]))
    character = Fatal::AnalMeasurements.choose_factors(character, condition: false, additional_bonus: 0)
    { 1 => [3, 4], 10 => [3, 4], 11 => [4, 5], 20 => [4, 5], 21 => [5, 6], 60 => [5, 6],
      61 => [6, 8], 90 => [6, 8], 91 => [8, 10], 98 => [8, 10], 99 => [10, 15], 100 => [10, 15] }.each do |roll, expected|
      character['anal_measurements']['roll'] = roll
      assert_equal expected, Fatal::AnalMeasurements.result(character)['range_inches']
    end
    character['anal_measurements']['roll'] = 21
    character['race'] = 'Anakim'
    assert_equal [7, 9], Fatal::AnalMeasurements.result(character)['range_inches']
    character['race'] = 'Ogre'
    character['age']['years'] = 50
    assert_equal [9, 12], Fatal::AnalMeasurements.result(character)['range_inches']
  end

  def test_modifiers_recalculate_from_saved_rolls_and_open_upper_range
    original = Fatal::AnalMeasurements.roll_missing(adult(gender: 'Male'), random: FixedRandom.new([50, 3, 4, 10, 11, 12]))
    updated = Fatal::AnalMeasurements.choose_factors(original, condition: true, additional_bonus: 4)
    result = Fatal::AnalMeasurements.result(JSON.parse(JSON.generate(updated)))
    assert_equal 72, result['adjusted']
    assert_equal [6, 8], result['range_inches']
    assert_nil original['anal_measurements']['condition']
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Anal circumference potential: 6-8 in'
    updated['anal_measurements']['roll'] = 100
    assert_equal [122, 'resolved', [10, 15]], Fatal::AnalMeasurements.result(updated).values_at('adjusted', 'status', 'range_inches')
    refute_includes Fatal::Domain::Character.from(updated).pending_decisions.map(&:id), :anal_measurements_outside_table
    updated['anal_measurements']['roll'] = 96
    updated = Fatal::AnalMeasurements.choose_factors(updated, condition: false, additional_bonus: 0)
    assert_equal [101, [10, 15]], Fatal::AnalMeasurements.result(updated).values_at('adjusted', 'range_inches')
    assert_raises(Fatal::Error) { Fatal::AnalMeasurements.choose_factors(original, condition: false, additional_bonus: 21) }
  end
end
