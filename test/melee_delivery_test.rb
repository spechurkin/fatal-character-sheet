# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class MeleeDeliveryTest < Minitest::Test
  def swing(**changes)
    { 'motion' => 'swing', 'weapon_class' => 'SA', 'hands' => 2, 'preferred_hands' => nil,
      'size_inches' => 36, 'weight_hundredths' => 700, 'distribution_percent' => 80,
      'fulcrum' => 10, 'rounding' => 'truncate' }.merge(changes.transform_keys(&:to_s))
  end

  def stabbing(**changes)
    swing(motion: 'stabbing', weapon_class: 'A', size_inches: 60, weight_hundredths: 300,
          distribution_percent: nil, fulcrum: nil, **changes)
  end

  def test_book_examples_and_ineffective_handling
    result = Fatal::MeleeDelivery.calculate(swing, strength: 130, agility: 100, height_inches: 72)
    assert_equal Rational(1701, 25), result.required_strength
    assert_equal 61, result.delivery
    assert_equal 0, result.attack_penalty
    one = Fatal::MeleeDelivery.calculate(swing(hands: 1), strength: 130, agility: 100, height_inches: 72)
    assert_equal 9, one.attack_penalty
    spear = Fatal::MeleeDelivery.calculate(stabbing, strength: 80, agility: 103, height_inches: 40)
    assert_equal 19, spear.delivery
    assert_equal Rational(45, 2), spear.required_strength
  end

  def test_unresolved_choices_and_limits
    assert_equal 'cannot_wield', Fatal::MeleeDelivery.calculate(swing, strength: 10, agility: 100, height_inches: 72).status
    assert_equal 'rounding_required', Fatal::MeleeDelivery.calculate(swing(rounding: nil), strength: 130, agility: 100, height_inches: 72).status
    assert_equal 'hand_choice_required', Fatal::MeleeDelivery.calculate(stabbing(size_inches: 20), strength: 80, agility: 103, height_inches: 72).status
    one = Fatal::MeleeDelivery.calculate(stabbing(hands: 1), strength: 80, agility: 103, height_inches: 40)
    assert one.reach_penalty_unknown
    assert_nil one.attack_penalty
    light = Fatal::MeleeDelivery.calculate(stabbing(size_inches: 20, weight_hundredths: 50), strength: 80, agility: 103, height_inches: 72)
    assert_equal(-3, light.delivery)
  end
end
