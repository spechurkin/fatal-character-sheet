# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class SexualMeasurementsTest < Minitest::Test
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

  def adult(gender: 'Male')
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: gender)
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['body_features'] = { 'attractive_roll' => 1, 'repulsive_roll' => 31, 'attractive_modifier' => 1,
                                   'repulsive_modifier' => 1, 'attractive_extra' => 7, 'repulsive_extra' => 3 }
    character.delete('sexual_measurements')
    character
  end

  def test_male_dimensions_use_separate_saved_rolls_and_current_height
    original = adult
    random = FixedRandom.new(50)
    character = Fatal::SexualMeasurements.roll_missing(original, random: random)
    assert_equal 20, random.calls
    refute original.key?('sexual_measurements')
    result = Fatal::SexualMeasurements.result(character)
    base = character['body']['height_inches'] / Rational(12, 1)
    assert_equal [99, 99], result.values_at('length_roll', 'circumference_roll')
    assert_equal [base, base * Rational(85, 100)], result.values_at('length_inches', 'circumference_inches')
    assert_equal result, Fatal::SexualMeasurements.result(JSON.parse(JSON.generate(character)))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Genital length:'
  end

  def test_crotch_adjustment_requires_a_ruling_and_preserves_rolls
    character = Fatal::SexualMeasurements.roll_missing(adult, random: FixedRandom.new(50))
    character['body_features']['attractive_roll'] = 51
    pending = Fatal::SexualMeasurements.result(character)
    assert_equal 'crotch_scope_pending', pending['status']
    assert_nil pending['length_inches']
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :sexual_measurements_crotch_scope_pending
    chosen = Fatal::SexualMeasurements.choose_crotch_scope(character, 'both')
    base = character['body']['height_inches'] / Rational(12, 1)
    assert_equal [base * Rational(107, 100), base * Rational(85, 100) * Rational(107, 100)],
                 Fatal::SexualMeasurements.result(chosen).values_at('length_inches', 'circumference_inches')
    assert_nil character['sexual_measurements']['crotch_scope']
    assert_equal character['sexual_measurements']['length_rolls'], chosen['sexual_measurements']['length_rolls']
  end

  def test_conflicting_book_example_is_not_guessed
    character = Fatal::SexualMeasurements.roll_missing(adult, random: FixedRandom.new(58))
    result = Fatal::SexualMeasurements.result(character)
    assert_equal 115, result['length_roll']
    assert_equal 'table_conflict', result['status']
    assert_nil result['length_inches']
    assert_includes Fatal::Sheet.render(character, locale: :ru), '+24% или +28%'
  end

  def test_conflict_in_one_measurement_preserves_the_other_and_its_feature_modifier
    character = Fatal::SexualMeasurements.roll_missing(adult, random: FixedRandom.new(50))
    character['sexual_measurements']['length_rolls'] = Array.new(10, 58)
    character['body_features']['attractive_roll'] = 51
    character = Fatal::SexualMeasurements.choose_crotch_scope(character, 'circumference')
    result = Fatal::SexualMeasurements.result(character)
    base = character['body']['height_inches'] / Rational(12, 1)
    assert_equal 'table_conflict', result['status']
    assert_nil result['length_inches']
    assert_equal base * Rational(85, 100) * Rational(107, 100), result['circumference_inches']
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Genital length: ?'
    assert_includes sheet, '+24% or +28%'
    character['sexual_measurements']['crotch_scope'] = nil
    assert_nil Fatal::SexualMeasurements.result(character)['circumference_inches']
    character['sexual_measurements']['length_rolls'] = Array.new(10, 50)
    character['sexual_measurements']['circumference_rolls'] = Array.new(10, 58)
    character = Fatal::SexualMeasurements.choose_crotch_scope(character, 'length')
    result = Fatal::SexualMeasurements.result(character)
    assert_equal base * Rational(107, 100), result['length_inches']
    assert_nil result['circumference_inches']
  end

  def test_referee_resolves_115_without_changing_the_rolls
    character = Fatal::SexualMeasurements.roll_missing(adult, random: FixedRandom.new(58))
    base = character['body']['height_inches'] / Rational(12, 1)
    table = Fatal::SexualMeasurements.choose_size_modifier(character, 'table')
    example = Fatal::SexualMeasurements.choose_size_modifier(character, 'example')
    assert_equal base * Rational(124, 100), Fatal::SexualMeasurements.result(table)['length_inches']
    assert_equal base * Rational(128, 100), Fatal::SexualMeasurements.result(example)['length_inches']
    assert_equal base * Rational(85, 100) * Rational(128, 100), Fatal::SexualMeasurements.result(example)['circumference_inches']
    assert_equal character['sexual_measurements']['length_rolls'], example['sexual_measurements']['length_rolls']
    refute character['sexual_measurements'].key?('size_modifier_115')
    restored = JSON.parse(JSON.generate(example))
    Fatal::Rules.validate!(restored)
    assert_equal Fatal::SexualMeasurements.result(example), Fatal::SexualMeasurements.result(restored)
    assert_raises(Fatal::Error) { Fatal::SexualMeasurements.choose_size_modifier(character, 'invalid') }
    child = character.merge('age' => character['age'].merge('years' => 10), 'skill_point_rolls' => Array.new(10, 1),
                            'occupation_percent_rolls' => Array.new(10, 50))
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    assert_raises(Fatal::Error) { Fatal::SexualMeasurements.choose_size_modifier(child, 'table') }
  end

  def test_female_depth_uses_preserved_dice_and_minors_are_gated
    character = adult(gender: 'Female')
    random = FixedRandom.new(10)
    updated = Fatal::SexualMeasurements.roll_missing(character, random: random)
    assert_equal 2, random.calls
    base = character['body']['height_inches'] / Rational(12, 1)
    assert_equal base * Rational(120, 100), Fatal::SexualMeasurements.result(updated)['depth_inches']
    child = adult(gender: 'Female')
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    assert_nil Fatal::SexualMeasurements.generate(child, random: random)
    assert_equal 2, random.calls
    assert_raises(Fatal::Error) { Fatal::SexualMeasurements.roll_missing(child, random: random) }
    child['sexual_measurements'] = updated['sexual_measurements']
    domain = Fatal::Domain::Character.from(child)
    assert_nil domain.anatomy.sexual_measurements
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Vaginal depth potential'
  end

  def test_gender_change_requires_explicit_backfill_and_preserves_previous_rolls
    female = Fatal::SexualMeasurements.roll_missing(adult(gender: 'Female'), random: FixedRandom.new(10))
    female['gender'] = 'Male'
    female['age']['lifespan_extension_percent'] = 0
    assert Fatal::SexualMeasurements.missing?(female)
    assert_equal 'missing_roll', Fatal::SexualMeasurements.result(female)['status']
    male = Fatal::SexualMeasurements.roll_missing(female, random: FixedRandom.new(50))
    assert_equal [10, 10], male['sexual_measurements']['depth_rolls']
    assert_equal Array.new(10, 50), male['sexual_measurements']['length_rolls']
    assert_nil female['sexual_measurements']['length_rolls']
  end
end
