# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class VaginalCircumferenceTest < Minitest::Test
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

  def adult
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character.delete('vaginal_circumference')
    character
  end

  def test_explicit_backfill_and_age_gate
    character = adult
    random = FixedRandom.new([50, 3, 4, 5])
    updated = Fatal::VaginalCircumference.roll_missing(character, random: random)
    assert_equal 4, random.calls
    refute character.key?('vaginal_circumference')
    assert_equal [50, 3, 4, 5], updated['vaginal_circumference'].values_at('roll', 'mother_roll', 'condition_roll', 'optional_roll')
    assert_equal 'missing_factors', Fatal::VaginalCircumference.result(updated)['status']
    assert_raises(Fatal::Error) { Fatal::VaginalCircumference.roll_missing(updated, random: random) }
    child = adult
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    assert_nil Fatal::VaginalCircumference.generate(child, random: random)
    assert_equal 4, random.calls
    assert_raises(Fatal::Error) { Fatal::VaginalCircumference.roll_missing(child, random: random) }
    child['vaginal_circumference'] = updated['vaginal_circumference']
    domain = Fatal::Domain::Character.from(child)
    assert_nil domain.anatomy.vaginal_circumference
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Vaginal circumference'
    assert_equal updated['vaginal_circumference'], domain.to_h['vaginal_circumference']
  end

  def test_table_boundaries_and_three_racial_groups
    character = Fatal::VaginalCircumference.roll_missing(adult, random: FixedRandom.new([50, 3, 4, 5]))
    character = Fatal::VaginalCircumference.choose_factors(character, mother: false, condition: false, additional_bonus: 0)
    { 1 => [3, 4], 5 => [3, 4], 6 => [4, 5], 15 => [4, 5], 17 => [5, 6], 50 => [5, 6],
      51 => [6, 8], 85 => [6, 8], 86 => [8, 10], 95 => [8, 10], 96 => [10, 15], 100 => [10, 15] }.each do |roll, expected|
      character['vaginal_circumference']['roll'] = roll
      assert_equal expected, Fatal::VaginalCircumference.result(character)['range_inches']
    end
    character['vaginal_circumference']['roll'] = 17
    character['race'] = 'Anakim'
    assert_equal [7, 9], Fatal::VaginalCircumference.result(character)['range_inches']
    character['race'] = 'Ogre'
    character['age']['years'] = 50
    assert_equal [9, 12], Fatal::VaginalCircumference.result(character)['range_inches']
  end

  def test_factors_recalculate_from_preserved_rolls_and_missing_rows_are_explicit
    original = Fatal::VaginalCircumference.roll_missing(adult, random: FixedRandom.new([16, 3, 4, 5]))
    chosen = Fatal::VaginalCircumference.choose_factors(original, mother: false, condition: false, additional_bonus: 0)
    assert_equal 'missing_table_entry', Fatal::VaginalCircumference.result(chosen)['status']
    assert_includes Fatal::Domain::Character.from(chosen).pending_decisions.map(&:id), :vaginal_circumference_missing_table_entry
    updated = Fatal::VaginalCircumference.choose_factors(chosen, mother: true, condition: true, additional_bonus: 5)
    result = Fatal::VaginalCircumference.result(JSON.parse(JSON.generate(updated)))
    assert_equal 43, result['adjusted']
    assert_equal [5, 6], result['range_inches']
    assert_nil original['vaginal_circumference']['mother']
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Vaginal circumference potential: 5-6 in'
    updated['vaginal_circumference']['roll'] = 100
    result = Fatal::VaginalCircumference.result(updated)
    assert_equal [127, 'resolved', [10, 15]], result.values_at('adjusted', 'status', 'range_inches')
    refute_includes Fatal::Domain::Character.from(updated).pending_decisions.map(&:id), :vaginal_circumference_outside_table
    updated = Fatal::VaginalCircumference.choose_factors(updated, mother: false, condition: false, additional_bonus: 1)
    assert_equal [101, [10, 15]], Fatal::VaginalCircumference.result(updated).values_at('adjusted', 'range_inches')
    assert_raises(Fatal::Error) { Fatal::VaginalCircumference.choose_factors(chosen, mother: false, condition: false, additional_bonus: 21) }
  end
end
