# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class BodyChoicesTest < Minitest::Test
  def test_height_changes_weight_foot_and_abilities_without_changing_original_rolls
    original = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    original['body'] = original['body'].merge('height_inches' => 70, 'weight_pounds' => 160)
    chosen = Fatal::Body.choose_measurements(original, height_inches: 80)
    assert_equal original['body'], chosen['body']
    assert_equal original['body_rolls'], chosen['body_rolls']
    assert_equal original['abilities'], chosen['abilities']
    effective = Fatal::Rules.domain_for(chosen).anatomy.young_adult_body
    assert_equal 80, effective['height_inches']
    assert_equal 260, effective['weight_pounds']
    assert_equal [13, 14], effective['foot_inches']
    refute_equal Fatal::Rules.domain_for(original).abilities.score('Physique', 'Strength'),
                 Fatal::Rules.domain_for(chosen).abilities.score('Physique', 'Strength')
    restored = JSON.parse(JSON.generate(chosen))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Manual young-adult height: 80'
    assert_equal effective, Fatal::Rules.domain_for(restored).anatomy.young_adult_body
    overridden = Fatal::Body.choose_measurements(restored, height_inches: 80, weight_pounds: 200)
    assert_equal 200, Fatal::Rules.domain_for(overridden).anatomy.young_adult_body['weight_pounds']
    reset = Fatal::Body.choose_measurements(overridden)
    assert_equal original['body'], Fatal::Rules.domain_for(reset).anatomy.young_adult_body
  end

  def test_height_recalculates_adult_measurements_but_not_for_minors
    adult = Fatal::Rules::Generator.new(random: Random.new(21)).generate(name: '', race: 'Human', gender: 'Female', age_years: 25)
    adjusted = Fatal::Body.choose_measurements(adult, height_inches: adult['body']['height_inches'] + 12)
    before = Fatal::SexualMeasurements.result(adult)['depth_inches']
    after = Fatal::SexualMeasurements.result(adjusted)['depth_inches']
    assert_operator after, :>, before
    assert_equal adult['sexual_measurements'], adjusted['sexual_measurements']
    minor = Fatal::Rules::Generator.new(random: Random.new(21)).generate(name: '', race: 'Human', gender: 'Female', age_years: 7)
    adjusted_minor = Fatal::Body.choose_measurements(minor, height_inches: minor['body']['height_inches'] + 5)
    assert_nil Fatal::SexualMeasurements.result(adjusted_minor)
    refute adjusted_minor.key?('sexual_measurements')
  end

  def test_legacy_height_requires_original_foot_roll_but_weight_can_be_chosen
    legacy = Fatal::Rules::Generator.new(random: Random.new(21)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    legacy.delete('body_rolls')
    assert_raises(Fatal::Error) { Fatal::Body.choose_measurements(legacy, height_inches: 75) }
    weighted = Fatal::Body.choose_measurements(legacy, weight_pounds: 200)
    assert_equal 200, Fatal::Rules.domain_for(weighted).anatomy.young_adult_body['weight_pounds']
    refute weighted.key?('body_rolls')
    no_roll = JSON.generate(legacy)
    Fatal::Sheet.render(legacy, locale: :en)
    assert_equal no_roll, JSON.generate(legacy)
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..100); 42 }
    backfilled = Fatal::Body.roll_missing_foot(legacy, random: random)
    assert_equal 42, backfilled['body_foot_roll']
    refute legacy.key?('body_foot_roll')
    assert_equal legacy['body'], backfilled['body']
    refute backfilled.key?('body_rolls')
    resized = Fatal::Body.choose_measurements(backfilled, height_inches: 75)
    restored = JSON.parse(JSON.generate(resized))
    assert Fatal::Rules.validate!(restored)
    assert_equal 75, Fatal::Rules.domain_for(restored).anatomy.young_adult_body['height_inches']
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'новый, не исходный'
    assert_raises(Fatal::Error) { Fatal::Body.roll_missing_foot(restored, random: random) }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored.merge('body_foot_roll' => 101)) }
  end
end
