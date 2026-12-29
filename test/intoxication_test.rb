# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class IntoxicationTest < Minitest::Test
  def test_alcohol_table_and_451_499_gap_unresolved
    row = Fatal::Intoxication.alcohol_thresholds(weight_lbs: 155, beverage: 'beer', tolerant: true)
    assert_equal({ 'buzzing' => 3, 'intoxicated' => 5, 'vomiting' => 7, 'source_page' => 59 }, row)

    nontolerant = Fatal::Intoxication.alcohol_thresholds(weight_lbs: 155, beverage: 'beer', tolerant: false)
    assert_equal 1, nontolerant['buzzing']
    assert_equal 2, nontolerant['intoxicated']
    assert_equal 3, nontolerant['vomiting']

    assert_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 0, beverage: 'beer')
    refute_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 450, beverage: 'beer')
    assert_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 451, beverage: 'beer')
    assert_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 475, beverage: 'beer')
    assert_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 499, beverage: 'beer')
    refute_nil Fatal::Intoxication.alcohol_thresholds(weight_lbs: 500, beverage: 'beer')
    assert_equal 48, Fatal::Intoxication.alcohol_thresholds(weight_lbs: 10_000, beverage: 'beer')['buzzing']
    assert_equal 11, Fatal::Intoxication.alcohol_check_th(race: 'Ogre', gender: 'Male', health_score: 200)
    assert_equal 24, Fatal::Intoxication.alcohol_check_th(race: 'Elf, Light', gender: 'Female', health_score: 10)

    effects = Fatal::Intoxication.alcohol_effects('intoxicated')
    trace = Fatal::Effects::EffectEngine.apply_to(target: 'sub_ability.Agility', base_value: 100, effects: effects)
    assert_equal 80, trace.total
  end

  def test_marijuana_and_mushroom_mechanics
    ef = Fatal::Intoxication.marijuana_ef(inhalations: 8, elapsed: 'first_time', quality: 1.0)
    assert_equal 32, ef
    effs = Fatal::Intoxication.marijuana_effects(ef)
    assert_equal 2400, effs.first.duration_rounds
    trace = Fatal::Effects::EffectEngine.apply_to(target: 'sub_ability.Drive', base_value: 100, effects: effs)
    assert_equal 36, trace.total

    trip = Fatal::Intoxication.mushroom_trip(stems: 2, caps: 2, health_score: 100, random: Random.new(9))
    assert_equal 8, trip['trip_points']
    assert_equal 8 * 1200, trip['duration_rounds']

    unresolved = Fatal::Intoxication.mushroom_trip(stems: 1, caps: 1, health_score: 301, random: Random.new(9))
    assert_equal 'unresolved_health_modifier', unresolved['status']
    assert_nil unresolved['check_total']
    assert_nil unresolved['bad_trip']
  end
end
