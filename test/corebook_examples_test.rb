# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class CorebookExamplesTest < Minitest::Test
  def test_currency_conversions_p402
    bp = Fatal::Currency.to_bp({ 'gp' => 1, 'ep' => 1, 'sp' => 1, 'cp' => 1, 'bp' => 1 })
    assert_equal 320 + 160 + 16 + 4 + 1, bp
    assert_equal 4800, Fatal::Currency::BULLION_SP_PER_BAR['gold']
  end

  def test_defigere_failure_thresholds_p500
    assert_equal 0, Fatal::SpellCaster.defigere_failure_percent(10.0)
    assert_equal 100, Fatal::SpellCaster.defigere_failure_percent(2500.0)
    assert Fatal::SpellCaster.defigere_failure_percent(50.0).is_a?(Integer)
  end

  def test_falling_damage_and_bash_door_pp482_483
    engine = Fatal::Core::DiceEngine.new(seed: 4)
    fall = Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 2, dice_engine: engine)
    refute_nil fall
    bash = Fatal::Combat::CombatRules.bash_door(weight_lbs: 200, sprint_speed: 20, wood: 'oak_white', thickness_inches: 2, dice_engine: engine)
    refute_nil bash
  end

  def test_suffocation_progression_p481
    r1 = Fatal::Combat::CombatRules.suffocation_round(round_number: 1, dice_engine: Fatal::Core::DiceEngine.new(seed: 1))
    r6 = Fatal::Combat::CombatRules.suffocation_round(round_number: 6, dice_engine: Fatal::Core::DiceEngine.new(seed: 2))
    assert r1.is_a?(Hash) && r6.is_a?(Hash)
  end

  def test_session_bonus_caps_p785
    capped = Fatal::Advancement.session_bonus(base_bp: 1000, cohesiveness_pct: 99, task_pct: 99, odds_pct: 99, creativity_pct: 99)
    assert_equal 250, capped.cohesiveness
    assert_equal 250, capped.task_performance
    assert_equal 100, capped.insurmountable_odds
    assert_equal 100, capped.creativity
    assert_equal 700, capped.total_ap
  end

  def test_warfare_size_power_and_flight_factor_pp804_813
    assert_equal 25.0, Fatal::Warfare.size_and_power(own_lp: 2000, foe_lp: 1000)
    aerial = Fatal::Warfare.aerial_profile(wingspan_ft: 14.0, height_ft: 6.0, physical_fitness: 120, strength: 100, weight_lbs: 150.0, agility: 100.0)
    assert_equal 240, aerial['flight_speed_ft_per_round']
    assert_equal 4000, aerial['ceiling_ft']
  end
end
