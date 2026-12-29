# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class WeaponPhysicsTest < Minitest::Test
  def test_armor_tier_uses_catalog_metadata_for_all_64_items
    catalog = Fatal::Armor.catalog
    assert_equal 64, catalog.size
    assert catalog.values.all? { |spec| spec.key?('penetration_tier') && spec.key?('metal_composition') }

    counts = Hash.new(0)
    catalog.each do |id, spec|
      tier = Fatal::Combat::WeaponPhysics.armor_tier(id)
      expected = spec['penetration_tier']&.to_sym
      expected.nil? ? assert_nil(tier, id) : assert_equal(expected, tier, id)
      counts[tier] += 1
    end

    assert_equal 14, counts[:light]
    assert_equal 17, counts[:medium]
    assert_equal 16, counts[:heavy]
    assert_equal 17, counts[nil]
    assert_equal :light, Fatal::Combat::WeaponPhysics.armor_tier('naked')
    assert_nil Fatal::Combat::WeaponPhysics.armor_tier('nonexistent_armor')
    assert_nil Fatal::Combat::WeaponPhysics.armor_tier('armor_shield_heater_steel')
    assert_equal :heavy, Fatal::Combat::WeaponPhysics.armor_tier('armor_muscle_mail')
  end

  def test_penetration_modifier_preserves_unresolved_nil
    assert_nil Fatal::Combat::WeaponPhysics.penetration_modifier(nil, tier: :light)
    assert_nil Fatal::Combat::WeaponPhysics.penetration_modifier({ 'M' => -5 }, tier: :light)
    assert_nil Fatal::Combat::WeaponPhysics.penetration_modifier({ 'L' => nil, 'M' => -5 }, tier: :light)
    assert_equal 0, Fatal::Combat::WeaponPhysics.penetration_modifier({ 'L' => 0, 'M' => -5, 'H' => -10 }, tier: :light)
    assert_equal(-10, Fatal::Combat::WeaponPhysics.penetration_modifier({ 'L' => 0, 'M' => -5, 'H' => -10 }, tier: :heavy))
  end

  def test_hurled_and_missile_ranges_validate_inputs_and_use_exact_rational
    assert_nil Fatal::Combat::WeaponPhysics.hurled_range(strength: 125, weight: 2, weapon_specific_sp: nil)
    assert_nil Fatal::Combat::WeaponPhysics.hurled_range(strength: 125, weight: 2, weapon_specific_sp: -1)
    assert_nil Fatal::Combat::WeaponPhysics.hurled_range(strength: Float::NAN, weight: 2)
    range = Fatal::Combat::WeaponPhysics.hurled_range(strength: 125, weight: 2, weapon_specific_sp: 10)
    assert_equal 125.0, range['max_range_ft']
    assert_equal 106.25, range['max_effective_range_ft']

    # Float 0.7 / 0.1 == 7.000000000000001 would ceil to 8 without Rational.
    exact = Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 0.7, range_increment: 0.1)
    assert_equal 7, exact['increment']
    assert_equal(-18, exact['penalty'])

    beyond = Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 110, range_increment: 60, max_effective_range: 100)
    assert_equal 'natural_30_only', beyond['status']
    assert_equal 'out_of_range', Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 601, range_increment: 60)['status']
    assert_nil Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: Complex(1, 1), range_increment: 10)
  end

  def test_fulcrum_damage_multiplier
    assert_equal Rational(9, 10), Fatal::Combat::WeaponPhysics.fulcrum_damage_multiplier(fulcrum: 10)
    assert_equal Rational(9, 20), Fatal::Combat::WeaponPhysics.fulcrum_damage_multiplier(fulcrum: 10, dull: true)
    assert_nil Fatal::Combat::WeaponPhysics.fulcrum_damage_multiplier(fulcrum: 101)

    # Effective range caps at 100% of max range; zero distance is increment 1, penalty 0.
    capped = Fatal::Combat::WeaponPhysics.hurled_range(strength: 1000, weight: 2, weapon_specific_sp: 100)
    assert_equal 250.0, capped['max_range_ft']
    assert_equal capped['max_range_ft'], capped['max_effective_range_ft']
    assert_nil Fatal::Combat::WeaponPhysics.hurled_range(strength: Float::INFINITY, weight: 2)
    assert_nil Fatal::Combat::WeaponPhysics.hurled_range(strength: 125, weight: Complex(2, 0))
    assert_equal({ 'status' => 'in_range', 'increment' => 1, 'penalty' => 0, 'source_page' => 432 },
                 Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 0, range_increment: 60))
    assert_nil Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 10, range_increment: 60, max_range: Float::INFINITY)
    assert_nil Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 10, range_increment: 60, max_effective_range: Float::NAN)
  end
end
