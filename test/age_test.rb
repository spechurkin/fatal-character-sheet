# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class AgeTest < Minitest::Test
  def test_adjust_score_uses_exact_rational_truncation
    assert_equal 90, Fatal::Age.adjust_score('Physical Fitness', 100, 'puberty')
    assert_equal 60, Fatal::Age.adjust_score('Physical Fitness', 100, 'middle_age') - 30
    assert_equal 70, Fatal::Age.adjust_score('Strength', 200, 'old_age') - 80
    assert_equal 29, Fatal::Age.adjust_score('Rhetorical', 26, 'middle_age')
    assert_equal 14, Fatal::Age.adjust_score('Bodily Attractiveness', 29, 'old_age') - 3
  end

  def test_elf_starting_age_bounds_use_exact_rational_math
    random = Object.new
    calls = [1, 1, 66] # female extension=1, forest_roll=1 (250 -> 252), min=ceil(252*26/100)=66
    random.define_singleton_method(:rand) do |range|
      value = calls.shift
      raise "out of range #{value} not in #{range}" unless range.cover?(value)

      value
    end
    age, rolls = Fatal::Age.generate_with_rolls(race: 'Elf, Light', gender: 'Female', random: random)
    assert_equal 66, age['years']
    assert Fatal::Age.valid_rolls?(rolls)
    assert_equal 66, Rational(252 * 26, 100).ceil
    # Verify exact boundary: 252 * 26 / 100 = 65.52 -> ceil 66; check roll 65 rejected.
    refute Fatal::Age.valid_rolls?(rolls.merge('age_dice' => [65]))
    assert Fatal::Age.valid_rolls?(rolls.merge('age_dice' => [66]))
  end

  def test_dwarf_female_lifespan_and_age_zero_edge_cases
    random = Object.new
    calls = [10, 1000] # female extension=10, dwarf age=1000
    random.define_singleton_method(:rand) do |range|
      value = calls.shift
      raise "out of range #{value} not in #{range}" unless range.cover?(value)

      value
    end
    age, rolls = Fatal::Age.generate_with_rolls(race: 'Dwarf, White', gender: 'Female', random: random)
    assert_equal 1000, age['years']
    assert_equal 10, age['lifespan_extension_percent']
    assert Fatal::Age.valid_rolls?(rolls)
    assert_equal 'venerable', Fatal::Age.category(age, race: 'Dwarf, White')

    zero_age, zero_rolls = Fatal::Age.generate_with_rolls(race: 'Human', gender: 'Male', years: 0, random: Random.new(1))
    assert_equal 0, zero_age['years']
    assert_equal 'infant', Fatal::Age.category(zero_age, race: 'Human')
    assert Fatal::Age.valid_rolls?(zero_rolls)
  end
end
