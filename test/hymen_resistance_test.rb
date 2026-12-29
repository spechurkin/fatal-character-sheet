# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class HymenResistanceTest < Minitest::Test
  class FixedRandom
    attr_reader :calls

    def initialize(value)
      @value = value
      @calls = 0
    end

    def rand(range)
      raise 'invalid test roll' unless range.cover?(@value)

      @calls += 1
      @value
    end
  end

  def adult
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character.delete('hymen_resistance_rolls')
    character
  end

  def test_roll_preserves_individual_dice_and_special_result
    character = adult
    random = FixedRandom.new(20)
    updated = Fatal::HymenResistance.roll_missing(character, random: random)
    assert_equal 5, random.calls
    refute character.key?('hymen_resistance_rolls')
    assert_equal Array.new(5, 20), updated['hymen_resistance_rolls']
    result = Fatal::Domain::Character.from(JSON.parse(JSON.generate(updated))).anatomy.hymen_resistance
    assert_equal 100, result['value']
    assert result['absent_at_birth']
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Hymen resistance: 100.'
    assert_raises(Fatal::Error) { Fatal::HymenResistance.roll_missing(updated, random: random) }
    assert_equal 5, random.calls
    updated['hymen_resistance_rolls'] = Array.new(5, 1)
    assert_equal({ 'status' => 'resolved', 'value' => 5, 'absent_at_birth' => false }, Fatal::HymenResistance.result(updated))
  end

  def test_missing_invalid_and_underage_rolls_are_handled_without_backfill
    character = adult
    assert_equal 'missing_roll', Fatal::HymenResistance.result(character)['status']
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :hymen_resistance_missing_roll
    character['hymen_resistance_rolls'] = [1, 1, 1, 1, 21]
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    assert_equal 'errors.invalid_hymen_resistance', error.key
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['hymen_resistance_rolls'] = [1, 2, 3, 4, 5]
    random = FixedRandom.new(1)
    assert_nil Fatal::HymenResistance.generate(character, random: random)
    assert_equal 0, random.calls
    assert_raises(Fatal::Error) { Fatal::HymenResistance.roll_missing(character, random: random) }
    domain = Fatal::Domain::Character.from(character)
    assert_nil domain.anatomy.hymen_resistance
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Hymen resistance'
    assert_equal [1, 2, 3, 4, 5], domain.to_h['hymen_resistance_rolls']
  end

  def test_nonfemale_character_does_not_roll_or_display_the_value
    character = adult
    character['gender'] = 'Male'
    character['age']['lifespan_extension_percent'] = 0
    random = FixedRandom.new(1)
    assert_nil Fatal::HymenResistance.generate(character, random: random)
    assert_equal 0, random.calls
    assert_raises(Fatal::Error) { Fatal::HymenResistance.roll_missing(character, random: random) }
  end
end
