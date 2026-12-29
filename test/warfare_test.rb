# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class WarfareTest < Minitest::Test
  def test_size_and_power_and_corebook_example
    # Corebook p. 804: 3100 vs 620 -> ratio 5 -> (1 - 1/5)^2 * 100 = 64
    sp = Fatal::Warfare.size_and_power(own_lp: 3100, foe_lp: 620)
    assert_kind_of Rational, sp
    assert_equal Rational(64, 1), sp
    assert_equal Rational(25, 1), Fatal::Warfare.size_and_power(own_lp: 2000, foe_lp: 1000)
    assert_equal Rational(0), Fatal::Warfare.size_and_power(own_lp: 620, foe_lp: 3100)
    assert_nil Fatal::Warfare.size_and_power(own_lp: 0, foe_lp: 100)
    assert_nil Fatal::Warfare.size_and_power(own_lp: 100, foe_lp: -10)
    assert_nil Fatal::Warfare.size_and_power(own_lp: Float::NAN, foe_lp: 100)
  end

  def test_force_bonus_rejects_unknown_inputs
    bonus = Fatal::Warfare.force_bonus(
      own_lp: 2000, foe_lp: 1000, home_advantage: true,
      leader_age_category: 'middle_age', leader_victories: 2,
      fortification: 'castle', misc: 1.5
    )
    assert_kind_of Rational, bonus
    assert_equal Rational(125, 2), bonus

    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) {
      Fatal::Warfare.force_bonus(own_lp: 2000, foe_lp: 1000, leader_age_category: 'unknown')
    }.key
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) {
      Fatal::Warfare.force_bonus(own_lp: 2000, foe_lp: 1000, fortification: 'unknown')
    }.key
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) {
      Fatal::Warfare.force_bonus(own_lp: 0, foe_lp: 1000)
    }.key
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) {
      Fatal::Warfare.force_bonus(own_lp: 2000, foe_lp: 1000, leader_victories: -1)
    }.key
  end

  def test_resolve_battle_and_daily_food
    engine = Fatal::Core::DiceEngine.new(seed: 12)
    battle = Fatal::Warfare.resolve_battle(
      attacker: { own_lp: 3100, foe_lp: 620, leader_age_category: 'middle_age' },
      defender: { own_lp: 620, foe_lp: 3100, home_advantage: true, fortification: 'town_wall' },
      dice_engine: engine
    )
    assert_equal battle['attacker_roll'] + Rational(74, 1), battle['attacker_total']
    assert_equal battle['defender_roll'] + Rational(10, 1), battle['defender_total']
    assert_includes %w[attacker defender], battle['winner']
    assert_equal 500, Fatal::Warfare.daily_food_pounds(humans: 100, horses: 10)
  end

  def test_aerial_profile_and_unresolved_below_threshold
    # Corebook p. 813: FF < 0.75 is NA (nil), not 0.
    grounded = Fatal::Warfare.aerial_profile(
      wingspan_ft: 2, height_ft: 6, physical_fitness: 100,
      strength: 100, weight_lbs: 150, agility: 100
    )
    assert_kind_of Rational, grounded['flight_factor']
    assert_nil grounded['flight_speed_ft_per_round']
    assert_nil grounded['ceiling_ft']

    flying = Fatal::Warfare.aerial_profile(
      wingspan_ft: 14, height_ft: 6, physical_fitness: 120,
      strength: 100, weight_lbs: 150, agility: 100
    )
    assert_equal Rational(171, 100), flying['flight_factor']
    assert_equal 240, flying['flight_speed_ft_per_round']
    assert_equal 4000, flying['ceiling_ft']
    assert_equal Rational(3, 2), flying['maneuverability_factor']

    assert_nil Fatal::Warfare.aerial_profile(
      wingspan_ft: 14, height_ft: 0, physical_fitness: 120,
      strength: 100, weight_lbs: 150, agility: 100
    )
  end

  def test_naval_sinking_status_boundaries
    assert_equal({ 'status' => 'sunk_immediately', 'dice' => nil }, Fatal::Warfare.naval_sinking_status(remaining_ip: 25, initial_ip: 100))
    assert_equal({ 'status' => 'sunk_immediately', 'dice' => nil }, Fatal::Warfare.naval_sinking_status(remaining_ip: -5, initial_ip: 100))
    assert_equal({ 'status' => 'sinking', 'dice' => '1d10' }, Fatal::Warfare.naval_sinking_status(remaining_ip: 30, initial_ip: 100))
    assert_equal({ 'status' => 'sinking', 'dice' => '1d100' }, Fatal::Warfare.naval_sinking_status(remaining_ip: 40, initial_ip: 100))
    assert_equal({ 'status' => 'sinking', 'dice' => '5d100' }, Fatal::Warfare.naval_sinking_status(remaining_ip: 50, initial_ip: 100))
    assert_equal({ 'status' => 'afloat', 'dice' => nil }, Fatal::Warfare.naval_sinking_status(remaining_ip: 51, initial_ip: 100))
    assert_nil Fatal::Warfare.naval_sinking_status(remaining_ip: 10, initial_ip: 0)
  end

  def test_huge_armies_siege_tables_food_and_nonfinite_edge_cases
    huge = Fatal::Warfare.size_and_power(own_lp: 10 ** 12, foe_lp: 10 ** 6)
    assert_kind_of Rational, huge
    assert_operator huge, :>, 99
    assert_operator huge, :<=, 100

    assert_equal 35, Fatal::Warfare::SIEGE_TARGET_CA.fetch('large_city')
    assert_equal 20, Fatal::Warfare::FORTIFICATION_BONUSES.fetch('mountaintop_castle_moat_siege')
    assert_equal(-5, Fatal::Warfare::LEADER_AGE_BONUSES.fetch('puberty'))
    assert_equal(-5, Fatal::Warfare::LEADER_AGE_BONUSES.fetch('venerable'))
    assert_raises(ArgumentError) { Fatal::Warfare.force_bonus(own_lp: 100, foe_lp: 100, bogus: 1) }

    assert_nil Fatal::Warfare.daily_food_pounds(humans: -1, horses: 0)
    assert_nil Fatal::Warfare.daily_food_pounds(humans: 10, horses: -1)
    assert_nil Fatal::Warfare.daily_food_pounds(humans: 1.5, horses: 0)

    # Aerial FF boundaries: 0.74 -> nil, 0.75 -> 100/500, >= 256 -> 500/10_000.
    assert_nil Fatal::Warfare.aerial_profile(wingspan_ft: 74, height_ft: 100, physical_fitness: 100, strength: 100, weight_lbs: 100, agility: 100)['flight_speed_ft_per_round']
    low_fly = Fatal::Warfare.aerial_profile(wingspan_ft: 75, height_ft: 100, physical_fitness: 100, strength: 100, weight_lbs: 100, agility: 100)
    assert_equal [100, 500], low_fly.values_at('flight_speed_ft_per_round', 'ceiling_ft')
    max_fly = Fatal::Warfare.aerial_profile(wingspan_ft: 300, height_ft: 1, physical_fitness: 100, strength: 100, weight_lbs: 100, agility: 100)
    assert_equal [500, 10_000], max_fly.values_at('flight_speed_ft_per_round', 'ceiling_ft')

    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(1, 2)].each do |bad|
      assert_nil Fatal::Warfare.naval_sinking_status(remaining_ip: bad, initial_ip: 100)
      assert_nil Fatal::Warfare.naval_sinking_status(remaining_ip: 50, initial_ip: bad)
      assert_nil Fatal::Warfare.size_and_power(own_lp: bad, foe_lp: 100)
    end
  end
end
