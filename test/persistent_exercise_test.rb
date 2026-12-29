# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class PersistentExerciseTest < Minitest::Test
  def test_eligible_abilities_intervals_and_detraining
    assert Fatal::PersistentExercise.eligible?('Strength')
    assert Fatal::PersistentExercise.eligible?('Language')
    refute Fatal::PersistentExercise.eligible?('Facial')

    method = Fatal::PersistentExercise.roll_method_check(common_sense_score: 150, random: Random.new(4))
    assert_equal 18, method['threshold']

    interval = Fatal::PersistentExercise.roll_physical_interval(interval_key: '1_year', current_score: 100, random: Random.new(4))
    assert_equal 13, interval['threshold']
    assert_equal(interval['passed'] ? interval['gain_percent'] : 0, interval['points_gained'])

    detrain = Fatal::PersistentExercise.roll_detraining(years_exercised: 2, gains: 20, random: Random.new(4))
    assert_includes 22..220, detrain['duration_days']

    mental = Fatal::PersistentExercise.roll_mental_decade(challenged: true, random: Random.new(4))
    assert_includes 0..4, mental['delta']
  end
end
