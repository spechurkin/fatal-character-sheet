# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class EconomyTest < Minitest::Test
  def test_currency_conversions_and_bullion
    purse = { 'gp' => 2, 'ep' => 1, 'sp' => 5, 'cp' => 3, 'bp' => 2 }
    assert_equal 2 * 320 + 160 + 5 * 16 + 3 * 4 + 2, Fatal::Currency.to_bp(purse)
    assert_equal Rational(894, 16), Fatal::Currency.to_sp(purse)

    spent = Fatal::Currency.subtract({ 'gp' => 1, 'sp' => 0 }, cost_sp: 5)
    assert_equal({ 'gp' => 0, 'sp' => 15, 'cp' => 0, 'bp' => 0 }, spent)
    assert_raises(Fatal::Error) { Fatal::Currency.subtract({ 'sp' => 2 }, cost_sp: 3) }
    assert_equal 4800, Fatal::Currency.bullion_value_sp(bars: 1, metal: 'gold')
  end

  def test_buy_sell_transfer_containers_and_effects
    gen = Fatal::Rules::Generator.new(random: Random.new(25))
    a = gen.generate(name: 'A', race: 'Elf, Light', gender: 'Male', age_years: 25)
    b = gen.generate(name: 'B', race: 'Human', gender: 'Male', age_years: 25)
    a['purse'] = { 'gp' => 50, 'sp' => 0, 'cp' => 0, 'bp' => 0 }

    a = Fatal::Combat::Economy.buy(a, catalog_id: 'backpack_leather', quantity: 1, instance_id: 'bp1')
    a = Fatal::Combat::Economy.buy(a, catalog_id: 'armor_helm_gladiatorial', quantity: 1)
    # Elf armor price scaling: 600 * 67/100 = 402 sp; weight 4 * 67/100 = 2.68 lb (p. 455)
    assert_in_delta 402.0, a['inventory'][1]['price_sp'], 0.01
    assert_in_delta 2.68, a['inventory'][1]['weight'], 0.01

    a = Fatal::Combat::Economy.equip(a, index: 1)
    effs = Fatal::Combat::Economy.effects_for(a)
    assert(effs.any? { |e| e.target == 'sub_ability.Vision' && e.value == -10 })
    assert(effs.any? { |e| e.target == 'skill.sound' && e.value == -10 })

    a = Fatal::Combat::Economy.buy(a, name: 'Iron Ingot', weight: 35, price_sp: 5, quantity: 1)
    err = assert_raises(Fatal::Error) do
      Fatal::Combat::Economy.pack_into_container(a, index: 2, container_instance_id: 'bp1')
    end
    assert_equal 'errors.container_capacity_exceeded', err.key

    a, b = Fatal::Combat::Economy.transfer(a, b, index: 2, quantity: 1)
    assert_equal 2, a['inventory'].size
    assert_equal 1, b['inventory'].size

    a = Fatal::Combat::Economy.sell(a, index: 1, quantity: 1)
    assert_equal 1, a['inventory'].size
  end

  def test_weapon_physics_ranges_and_encumbrance_tiers
    assert_equal :light, Fatal::Combat::WeaponPhysics.armor_tier('armor_leather')
    assert_equal :heavy, Fatal::Combat::WeaponPhysics.armor_tier('armor_platemail_suit')
    range = Fatal::Combat::WeaponPhysics.hurled_range(strength: 125, weight: 2, weapon_specific_sp: 10)
    assert_in_delta 125.0, range['max_range_ft'], 0.01
    assert_in_delta 106.25, range['max_effective_range_ft'], 0.01

    miss_res = Fatal::Combat::WeaponPhysics.missile_range_result(distance_feet: 80, range_increment: 60)
    assert_equal 'in_range', miss_res['status']
    assert_equal(-3, miss_res['penalty'])

    assert_equal :unencumbered, Fatal::Combat::Economy.encumbrance_tier(load: 10, dead_lift: 100)
    assert_nil Fatal::Combat::Economy.encumbrance_tier(load: 25, dead_lift: 100)
  end

  def test_repack_bugbear_price_missing_purse_and_used_resale
    gen = Fatal::Rules::Generator.new(random: Random.new(25))
    human = gen.generate(name: 'H', race: 'Human', gender: 'Male', age_years: 25)
    assert_raises(Fatal::Error) { Fatal::Combat::Economy.buy(human, catalog_id: 'armor_leather', quantity: 1) }

    human['purse'] = { 'gp' => 50, 'sp' => 0, 'cp' => 0, 'bp' => 0 }
    human = Fatal::Combat::Economy.buy(human, catalog_id: 'sack', quantity: 1, instance_id: 'bag1')
    human = Fatal::Combat::Economy.buy(human, name: 'Rock', weight: 3.0, price_sp: 0, quantity: 1, container_id: 'bag1')
    repacked = Fatal::Combat::Economy.pack_into_container(human, index: 1, container_instance_id: 'bag1')
    assert_equal 'bag1', repacked['inventory'][1]['container_id']

    human = Fatal::Combat::Economy.buy(human, catalog_id: 'armor_leather', quantity: 1, used: true)
    assert_in_delta 35.0, human['inventory'][2]['price_sp'], 0.01
    before_sp = Fatal::Currency.to_sp(human['purse'])
    human = Fatal::Combat::Economy.sell(human, index: 2, quantity: 1)
    assert_equal Rational(35), Fatal::Currency.to_sp(human['purse']) - before_sp

    ['Bugbear', 'Troll, Hill', 'Troll, Borbytingarna'].each do |race|
      ch = gen.generate(name: race, race: race, gender: 'Male', age_years: 25)
      ch['purse'] = { 'gp' => 50, 'sp' => 0, 'cp' => 0, 'bp' => 0 }
      assert_nil Fatal::Combat::Economy.scaled_armor_price(70, race: race)
      err = assert_raises(Fatal::Error) { Fatal::Combat::Economy.buy(ch, catalog_id: 'armor_leather', quantity: 1) }
      assert_equal 'errors.armor_price_unresolved', err.key
      purchased = Fatal::Combat::Economy.buy(ch, catalog_id: 'armor_leather', quantity: 1, price_sp: 70)
      assert_in_delta 70.0, purchased['inventory'].first['price_sp'], 0.01
    end
  end

  def test_shield_unequip_transfer_repair_and_active_both_effects
    gen = Fatal::Rules::Generator.new(random: Random.new(25))
    a = gen.generate(name: 'A', race: 'Human', gender: 'Male', age_years: 25)
    b = gen.generate(name: 'B', race: 'Human', gender: 'Male', age_years: 25)
    shield = {
      'name' => 'Steel buckler', 'catalog_id' => 'armor_buckler_steel', 'quantity' => 1, 'weight' => 3,
      'equipped' => true, 'equipped_side' => 'left', 'shield_target' => 'head', 'shield_mode' => 'additional'
    }
    a = Fatal::Inventory.replace(a, [shield])
    unequipped = Fatal::Combat::Economy.unequip(a, index: 0)
    refute unequipped['inventory'][0]['equipped']
    refute unequipped['inventory'][0].key?('shield_target')
    refute unequipped['inventory'][0].key?('shield_mode')

    a_after, b_after = Fatal::Combat::Economy.transfer(a, b, index: 0, quantity: 1)
    assert_empty a_after['inventory']
    refute b_after['inventory'][0].key?('shield_target')
    refute b_after['inventory'][0].key?('shield_mode')

    # Repair validates negative cost and missing purse when cost_sp > 0
    broken_gauntlets = {
      'name' => 'Clamshell gauntlets', 'catalog_id' => 'armor_gauntlets_clamshell', 'quantity' => 2,
      'weight' => 1, 'equipped' => true, 'equipped_side' => 'both'
    }
    worn = Fatal::Inventory.replace(a, [broken_gauntlets])
    effs = Fatal::Combat::Economy.effects_for(worn)
    assert(effs.any? { |e| e.target == 'sub_ability.Hand-Eye Coordination' && e.value == -30 })
    assert(effs.any? { |e| e.target == 'skill.hide' && e.value == -2 })
    assert(effs.any? { |e| e.target == 'skill.silence' && e.value == -4 })

    broken_single = broken_gauntlets.merge('quantity' => 1, 'equipped_side' => 'left', 'integrity_damage' => 15, 'condition' => 'broken')
    broken_char = Fatal::Inventory.replace(a, [broken_single])
    assert_empty Fatal::Combat::Economy.effects_for(broken_char)
    assert_equal 'errors.invalid_currency', assert_raises(Fatal::Error) { Fatal::Combat::Economy.repair(broken_char, index: 0, cost_sp: -1) }.key
    assert_equal 'errors.invalid_currency', assert_raises(Fatal::Error) { Fatal::Combat::Economy.repair(broken_char, index: 0, cost_sp: 5) }.key
    free_fix = Fatal::Combat::Economy.repair(broken_char, index: 0, cost_sp: 0)
    assert_equal 0, free_fix['inventory'][0]['integrity_damage']
    assert_equal 'used', free_fix['inventory'][0]['condition']

    paid_char = broken_char.merge('purse' => { 'gp' => 1, 'sp' => 0, 'cp' => 0, 'bp' => 0 })
    paid_fix = Fatal::Combat::Economy.repair(paid_char, index: 0, cost_sp: 5)
    assert_equal Rational(15), Fatal::Currency.to_sp(paid_fix['purse'])

    # Non-armor inventory item must not crash effects_for
    sword = { 'name' => 'Broadsword', 'catalog_id' => 'weapon_sword_broad', 'quantity' => 1, 'weight' => 3 }
    assert_kind_of Array, Fatal::Combat::Economy.effects_for(Fatal::Inventory.replace(a, [sword]))

    # Inventory.catalog includes food_beverages and barding
    assert Fatal::Inventory.catalog.key?('ale_tankard')
    assert Fatal::Inventory.catalog.key?('caparison')
    stocked = Fatal::Combat::Economy.buy(paid_char, catalog_id: 'ale_tankard', quantity: 1)
    assert_equal 'ale_tankard', stocked['inventory'].last['catalog_id']
  end

  def test_encumbrance_gap_policy_uses_exact_rational
    policy = Fatal::Core::RuleSettings.new(encumbrance_gap_policy: :lower_tier)
    assert_equal :unencumbered, Fatal::Combat::Economy.encumbrance_tier(load: 2599, dead_lift: 10_000, rule_settings: policy)
    assert_equal :light, Fatal::Combat::Economy.encumbrance_tier(load: 26, dead_lift: 100, rule_settings: policy)
    assert_equal :light, Fatal::Combat::Economy.encumbrance_tier(load: 5099, dead_lift: 10_000, rule_settings: policy)
    assert_equal :heavy, Fatal::Combat::Economy.encumbrance_tier(load: 95, dead_lift: 100, rule_settings: policy)
  end

  def test_pull_and_push_capacity_read_current_body_weight_pounds
    gen = Fatal::Rules::Generator.new(random: Random.new(25))
    char = gen.generate(name: 'Lifter', race: 'Human', gender: 'Male', age_years: 25)
    str = Fatal::Rules.adjusted_abilities(char).fetch('Physique').fetch('Strength')
    wt = Fatal::Rules.domain_for(char).anatomy.current_body.fetch('weight_pounds')
    dl = Fatal::Strength.lifting(str).fetch('dead_lift')
    bp = Fatal::Strength.bench_press(str)

    assert_equal dl + wt, Fatal::Combat::Economy.pull_capacity(char)
    assert_equal bp + wt, Fatal::Combat::Economy.push_capacity(char)
    assert_equal Rational((dl + wt) * 2, 100), Fatal::Combat::Economy.pull_duration_rounds(char, weight: 100, roll_1d4: 2)
    assert_equal Rational((bp + wt) * 3, 100), Fatal::Combat::Economy.push_duration_rounds(char, weight: 100, roll_1d4: 3)

    nonpositive = char.merge('body' => char['body'].merge('weight_pounds' => 0))
    assert_nil Fatal::Combat::Economy.pull_capacity(nonpositive)
    assert_nil Fatal::Combat::Economy.push_capacity(nonpositive)

    legacy = char.merge('version' => 1).reject { |k, _| k == 'body' }
    assert_nil Fatal::Combat::Economy.pull_capacity(legacy)
    assert_nil Fatal::Combat::Economy.push_capacity(legacy)
  end

  def test_rare_economy_anorexia_age_anomaly_coins_and_nonfinite_guards
    gen = Fatal::Rules::Generator.new(random: Random.new(25))
    adult = gen.generate(name: 'Rare', race: 'Human', gender: 'Male', age_years: 25)
    purse = { 'gp' => 50, 'sp' => 0, 'cp' => 0, 'bp' => 0 }
    adult = adult.merge('purse' => purse)

    # Anorexic weight scaling (3/4) flows through pull/push capacity via current_body.
    anorexic = adult.merge('mental_illnesses' => [{ 'rolls' => [11] }])
    assert Fatal::MentalIllnesses.anorexia?(anorexic)
    expected_wt = Fatal::Rules.domain_for(anorexic).anatomy.current_body.fetch('weight_pounds')
    assert_equal adult['body']['weight_pounds'] * Rational(3, 4), expected_wt
    str = Fatal::Rules.adjusted_abilities(anorexic).fetch('Physique').fetch('Strength')
    assert_equal Fatal::Strength.lifting(str).fetch('dead_lift') + expected_wt, Fatal::Combat::Economy.pull_capacity(anorexic)

    # Age-scaled weight (age 10) flows dynamically without mutating base body roll.
    young = adult.merge('age' => adult['age'].merge('years' => 10))
    young_wt = Fatal::Rules.domain_for(young).anatomy.current_body.fetch('weight_pounds')
    young_str = Fatal::Rules.adjusted_abilities(young).fetch('Physique').fetch('Strength')
    assert_equal Fatal::Strength.lifting(young_str).fetch('dead_lift') + young_wt, Fatal::Combat::Economy.pull_capacity(young)

    # Strength 871..876 preserves printed anomalous bench press (1005) and flags anomaly.
    anom_char = adult.merge('abilities' => adult['abilities'].merge('Physique' => adult['abilities']['Physique'].merge('Strength' => 871)))
    anom_str = Fatal::Rules.adjusted_abilities(anom_char).fetch('Physique').fetch('Strength')
    if (871..876).cover?(anom_str)
      assert Fatal::Strength.bench_press_anomaly?(anom_str)
      anom_wt = Fatal::Rules.domain_for(anom_char).anatomy.current_body.fetch('weight_pounds')
      assert_equal 1005 + anom_wt, Fatal::Combat::Economy.push_capacity(anom_char)
    end

    # Shield replace-mode cleared on unequip/transfer + food/barding JSON round-trip.
    shield = {
      'name' => 'Steel buckler', 'catalog_id' => 'armor_buckler_steel', 'quantity' => 1, 'weight' => 3,
      'equipped' => true, 'equipped_side' => 'right', 'shield_target' => 'head', 'shield_mode' => 'replace'
    }
    with_shield = Fatal::Inventory.replace(adult, [shield])
    unequipped = Fatal::Combat::Economy.unequip(with_shield, index: 0)
    refute unequipped['inventory'][0].key?('shield_target')
    refute unequipped['inventory'][0].key?('shield_mode')

    stocked = Fatal::Combat::Economy.buy(adult, catalog_id: 'ale_tankard', quantity: 2)
    stocked = Fatal::Combat::Economy.buy(stocked, catalog_id: 'caparison', quantity: 1)
    reloaded = JSON.parse(JSON.generate(stocked))
    assert Fatal::Rules.validate!(reloaded)
    assert_equal %w[ale_tankard caparison], reloaded['inventory'].map { |i| i['catalog_id'] }

    # Huge repair cost fails cleanly with insufficient_funds.
    err = assert_raises(Fatal::Error) { Fatal::Combat::Economy.repair(stocked, index: 0, cost_sp: 1_000_000_000) }
    assert_equal 'errors.insufficient_funds', err.key

    # Coin weight policy 240/lb vs 128/lb with electrum (Currency + RuleSettings).
    coin_opts = Fatal::Currency.coin_weight_options(240)
    assert_equal Rational(240, 128), coin_opts['ounce_rule']
    assert_equal Rational(1), coin_opts['pound_rule']
    ep_char = adult.merge('purse' => { 'gp' => 0, 'ep' => 240, 'sp' => 0, 'cp' => 0, 'bp' => 0 })
    assert_equal Rational(240 * 160, 16), Fatal::Currency.to_sp(ep_char['purse'])

    # Non-finite and Complex inputs fail cleanly.
    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(1, 2)].each do |bad|
      assert_nil Fatal::Combat::Economy.scaled_armor_price(bad, race: 'Human')
      assert_nil Fatal::Combat::Economy.scaled_armor_weight(bad, race: 'Human')
      assert_nil Fatal::Combat::Economy.encumbrance_tier(load: bad, dead_lift: 100, rule_settings: Fatal::Core::RuleSettings.new(encumbrance_gap_policy: :lower_tier))
      assert_nil Fatal::Combat::Economy.pull_duration_rounds(adult, weight: bad, roll_1d4: 1)
      assert_nil Fatal::Combat::Economy.push_duration_rounds(adult, weight: bad, roll_1d4: 1)
      assert_raises(Fatal::Error) { Fatal::Combat::Economy.buy(adult, name: 'Bad', weight: bad, price_sp: 1) }
      assert_raises(Fatal::Error) { Fatal::Combat::Economy.buy(adult, name: 'Bad', weight: 1, price_sp: bad) }
      assert_raises(Fatal::Error) { Fatal::Combat::Economy.sell(stocked, index: 0, used_ratio: bad) }
    end
  end
end
