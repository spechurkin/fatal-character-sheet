# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class ChestMeasurementsTest < Minitest::Test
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
    character.delete('chest_measurements')
    character
  end

  def rolls
    { 'areola_roll' => 90, 'areola_d4' => 2, 'areola_d6' => 4, 'hue_roll' => 60, 'hue_d4' => 3, 'hue_d6' => 5,
      'inversion_roll' => 2, 'inversion_side_roll' => nil, 'nipple_roll' => 90, 'nipple_d4' => 1, 'nipple_d6' => 6 }
  end

  def test_tables_and_gender_specific_modifiers
    female = adult
    female['chest_measurements'] = rolls
    result = Fatal::ChestMeasurements.result(female)
    assert_equal [3, 'medium', Rational(3, 4), 2], result.values_at('areola_inches', 'hue', 'nipple_inches', 'attractiveness_modifier')
    female['gender'] = 'Male'
    female['age']['lifespan_extension_percent'] = 0
    male = Fatal::ChestMeasurements.result(female)
    assert_equal [2, Rational(1, 2), 0], male.values_at('areola_inches', 'nipple_inches', 'attractiveness_modifier')
    female['chest_measurements']['nipple_roll'] = 1
    assert_equal 'outside_table', Fatal::ChestMeasurements.result(female)['status']
    assert_equal 0, Fatal::ChestMeasurements.result(female)['attractiveness_modifier']
  end

  def test_table_boundaries_and_racial_values
    character = adult
    character['chest_measurements'] = rolls
    { 1 => 1, 25 => 1, 26 => Rational(3, 2), 65 => Rational(3, 2), 66 => 2,
      85 => 2, 86 => 3, 95 => 3, 96 => 4, 100 => 4 }.each do |roll, expected|
      character['chest_measurements']['areola_roll'] = roll
      assert_equal expected, Fatal::ChestMeasurements.result(character)['areola_inches']
    end
    character['chest_measurements']['areola_roll'] = 26
    character['race'] = 'Anakim'
    assert_equal 3, Fatal::ChestMeasurements.result(character)['areola_inches']
    character['race'] = 'Ogre'
    character['age']['years'] = 50
    assert_equal 5, Fatal::ChestMeasurements.result(character)['areola_inches']
  end

  def test_areola_open_first_row_includes_zero_and_negative_modified_rolls
    character = adult(gender: 'Male')
    character['chest_measurements'] = rolls.merge('nipple_roll' => 80)
    [1, 15, 16, 40].each do |roll|
      character['chest_measurements']['areola_roll'] = roll
      result = Fatal::ChestMeasurements.result(character)
      assert_equal 'resolved', result['status']
      assert_equal 1, result['areola_inches']
    end
    character['chest_measurements']['nipple_roll'] = 15
    assert_equal 'outside_table', Fatal::ChestMeasurements.result(character)['status']
  end

  def test_inversion_and_explicit_backfill_preserve_all_rolls
    original = adult
    random = FixedRandom.new([1, 90, 2, 4, 60, 3, 5, 85, 90, 1, 6])
    character = Fatal::ChestMeasurements.roll_missing(original, random: random)
    assert_equal 11, random.calls
    assert_equal 'left', Fatal::ChestMeasurements.result(character)['inversion']
    refute original.key?('chest_measurements')
    assert_equal character, JSON.parse(JSON.generate(character))
    assert_raises(Fatal::Error) { Fatal::ChestMeasurements.roll_missing(character, random: random) }
    assert_equal 11, random.calls
    character['chest_measurements']['inversion_side_roll'] = nil
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    assert_equal 'errors.invalid_chest_measurements', error.key
  end

  def test_attractiveness_and_dependent_checks_update_from_saved_rolls
    character = adult
    character['body_features'] = { 'attractive_roll' => 1, 'repulsive_roll' => 31, 'attractive_modifier' => 1,
                                   'repulsive_modifier' => 1, 'attractive_extra' => 1, 'repulsive_extra' => 1 }
    character['cup_size_data'] = { 'roll' => 50, 'attractiveness_rolls' => [1, 1], 'build' => 'average', 'pregnant' => false }
    before = Fatal::Domain::Character.from(character)
    refute before.abilities.ability_resolved?('Bodily Attractiveness')
    assert_nil Fatal::SkillDefinition.catalog.fetch('seduction').base_modifier(character)
    baseline = before.abilities.score('Physique', 'Bodily Attractiveness')
    character['chest_measurements'] = rolls
    after = Fatal::Domain::Character.from(character)
    assert after.abilities.ability_resolved?('Bodily Attractiveness')
    assert_equal baseline + 2, after.abilities.score('Physique', 'Bodily Attractiveness')
    refute_nil Fatal::SkillDefinition.catalog.fetch('seduction').base_modifier(character)
    assert_equal rolls, after.to_h['chest_measurements']
  end

  def test_adult_gate_and_unresolved_modifier
    character = adult(gender: 'Male')
    assert_equal 'missing_roll', Fatal::ChestMeasurements.result(character)['status']
    refute Fatal::Domain::Character.from(character).abilities.ability_resolved?('Bodily Attractiveness')
    character['chest_measurements'] = rolls
    assert Fatal::Domain::Character.from(character).abilities.ability_resolved?('Bodily Attractiveness')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Areola diameter:'
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    random = FixedRandom.new([])
    assert_nil Fatal::ChestMeasurements.generate(character, random: random)
    assert_equal 0, random.calls
    assert_raises(Fatal::Error) { Fatal::ChestMeasurements.roll_missing(character, random: random) }
    domain = Fatal::Domain::Character.from(character)
    assert_nil domain.anatomy.chest_measurements
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Areola diameter:'
    assert_equal rolls, domain.to_h['chest_measurements']
  end
end
