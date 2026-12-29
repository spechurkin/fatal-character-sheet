# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class SpellCasterTest < Minitest::Test
  def test_defigere_load_failure_and_mp_costs
    assert_in_delta 316.0, Fatal::SpellCaster.defigere_for('carbon_steel' => 40.0), 0.1
    assert_equal 16, Fatal::SpellCaster.defigere_failure_percent(316.0)
    assert_equal 0, Fatal::SpellCaster.defigere_failure_percent(5.0)
    assert_equal 100, Fatal::SpellCaster.defigere_failure_percent(2500.0)
    assert_equal 1800, Fatal::SpellCaster.mp_cost(10)
    assert_equal 6, Fatal::SpellCaster.mp_recovery_per_hour(occupation_id: 'mage', level: 2, sleeping: true)
    assert_equal 2, Fatal::SpellCaster.mp_recovery_per_hour(occupation_id: 'druid', level: 2)
  end

  def test_chaos_requirements_casting_clock_and_defigere_fizzle
    gen = Fatal::Rules::Generator.new(random: Random.new(31))
    mage = gen.generate(name: 'Redemund', race: 'Human', gender: 'Male', age_years: 25)
    clock = Fatal::Time::WorldClock.new

    reqs = Fatal::SpellCaster.generate_chaos_requirements(spell_level: 3, dice_engine: Fatal::Core::DiceEngine.new(seed: 10))
    assert reqs.key?('chant')
    assert reqs.key?('ingredients_count')

    # Check Acidic Touch enriched metadata from Ch 12
    acid = Fatal::SpellBook.catalog.find { |s| s['name'] == 'Acidic Touch' }
    assert_equal 'Touch', acid['range']
    assert_equal 8, acid['magic_points']

    res = Fatal::SpellCaster.cast(
      character: mage,
      spell_name: 'Acidic Touch',
      current_mp: 20,
      dice_engine: Fatal::Core::DiceEngine.new(seed: 11),
      world_clock: clock,
      timing: 'autumn_to_winter'
    )
    assert_equal 8, res.mp_spent
    assert_equal 12, res.remaining_mp
    assert_equal 50, res.timing_bonus_pct

    assert_raises(Fatal::Error) do
      Fatal::SpellCaster.cast(character: mage, spell_name: 'Acidic Touch', current_mp: 4)
    end
  end

  def test_defigere_gaps_electrum_and_coin_weight_policy
    assert_equal 1, Fatal::SpellCaster.defigere_failure_percent(25.0)
    assert_equal 2, Fatal::SpellCaster.defigere_failure_percent(25.00005)
    assert_equal 4, Fatal::SpellCaster.defigere_failure_percent(75.00005)
    assert_equal 8, Fatal::SpellCaster.defigere_failure_percent(150.00005)
    assert_equal 16, Fatal::SpellCaster.defigere_failure_percent(300.00005)
    assert_equal 32, Fatal::SpellCaster.defigere_failure_percent(600.00005)
    assert_equal 64, Fatal::SpellCaster.defigere_failure_percent(1200.00005)

    mage = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'El', race: 'Human', gender: 'Male', age_years: 25)
    mage = mage.merge('purse' => { 'gp' => 0, 'ep' => 240, 'sp' => 0, 'cp' => 0, 'bp' => 0 }, 'inventory' => [])
    assert_in_delta 1.2, Fatal::SpellCaster.character_defigere(mage), 0.001

    heavy = Fatal::Core::RuleSettings.new(coin_weight_policy: :eighth_ounce_128_per_lb)
    assert_in_delta 2.25, Fatal::SpellCaster.character_defigere(mage, rule_settings: heavy), 0.001
  end

  def test_mp_cost_conflict_nil_guards_timing_and_ephesia_single_source
    mage = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'El', race: 'Human', gender: 'Male', age_years: 25)
    mage = mage.merge('purse' => { 'gp' => 0, 'ep' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 }, 'inventory' => [])

    demokritos = Fatal::SpellBook.catalog.find { |s| s['name'].include?('Demokritos') && s['level'] == 1 }
    info = Fatal::SpellCaster.mp_cost_for(demokritos)
    assert_equal 'conflict', info['status']
    assert_equal [8, 16], [info['table_cost'], info['spell_cost']]
    assert_nil info['cost']

    conflict_res = Fatal::SpellCaster.cast(character: mage, spell_name: demokritos['name'], current_mp: 20)
    assert_equal 'mp_cost_conflict', conflict_res.status
    assert_equal 0, conflict_res.mp_spent
    assert_equal 20, conflict_res.remaining_mp

    entry_res = Fatal::SpellCaster.cast(character: mage, spell_name: demokritos['name'], current_mp: 20, mp_cost_policy: :spell_entry)
    assert_equal 16, entry_res.mp_spent
    table_res = Fatal::SpellCaster.cast(character: mage, spell_name: demokritos['name'], current_mp: 20, mp_cost_policy: :level_table)
    assert_equal 8, table_res.mp_spent

    assert_raises(Fatal::Error) { Fatal::SpellCaster.cast(character: mage, spell_name: 'Acidic Touch', current_mp: nil) }
    assert_equal 'unresolved', Fatal::SpellCaster.mp_cost_for({ 'level' => 99, 'magic_points' => nil })['status']

    timing_res = Fatal::SpellCaster.cast(character: mage, spell_name: 'Acidic Touch', current_mp: 20, timing: 'blood_moon')
    assert_equal 'unresolved_timing', timing_res.status
    assert_nil timing_res.timing_bonus_pct
    assert_equal 0, timing_res.mp_spent

    assert_equal Fatal::ChaosRequirements::SOUNDS.map(&:last), Fatal::SpellCaster::EPHESIA_GRAMMATA.map(&:last)
    assert_nil Fatal::SpellCaster.defigere_for('brass' => 5)
    assert_nil Fatal::SpellCaster.defigere_failure_percent(nil)
  end

  def test_character_defigere_uses_armor_metadata_and_flags_unresolved_items
    base = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'El', race: 'Human', gender: 'Male', age_years: 25)
    base = base.merge('purse' => { 'gp' => 0, 'ep' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 })

    bronze_armor = { 'catalog_id' => 'armor_muscle_mail', 'name' => 'Muscle Mail', 'quantity' => 1, 'weight' => 10, 'equipped' => true }
    arming_cap = { 'catalog_id' => 'armor_arming_cap', 'name' => 'Arming Cap', 'quantity' => 1, 'weight' => nil, 'equipped' => true }
    with_known = base.merge('inventory' => [bronze_armor, arming_cap])
    assert_equal Rational(18, 1), Fatal::SpellCaster.character_defigere(with_known)

    composite = { 'catalog_id' => 'armor_scalemail_brass_iron', 'name' => 'Scale', 'quantity' => 1, 'weight' => 20, 'equipped' => true }
    with_unresolved = base.merge('inventory' => [composite])
    details = Fatal::SpellCaster.character_defigere_details(with_unresolved)
    assert_equal 'unresolved', details['status']
    assert_nil details['load']
    assert_nil Fatal::SpellCaster.character_defigere(with_unresolved)
    cast_res = Fatal::SpellCaster.cast(character: with_unresolved, spell_name: 'Acidic Touch', current_mp: 20)
    assert_equal 'unresolved_defigere', cast_res.status
    assert_equal 0, cast_res.mp_spent
  end

  def test_spell_book_catalog_for_filters_adult_spells_for_minors
    minor = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Kid', race: 'Human', gender: 'Male', age_years: 10)
    minor['occupation'] = { 'roll' => nil, 'choice' => 'sorcerer' }
    refute Fatal::SpellBook.catalog_for(minor).any? { |s| s['adult'] }
    refute Fatal::SpellBook.catalog_for(minor, adult: true).any? { |s| s['adult'] }

    adult = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Ade', race: 'Human', gender: 'Male', age_years: 25)
    adult = adult.merge('social' => adult['social'].merge('class_roll' => 40, 'funds_rolls' => Array.new(Fatal::Social.row(race: 'Human', roll: 40, birth_status: adult['social']['birth_status'])[1], 1)))
    adult['occupation'] = { 'roll' => nil, 'choice' => 'sorcerer' }
    adult['occupation_override'] = 'sorcerer'
    refute Fatal::SpellBook.catalog_for(adult, adult: false).any? { |s| s['adult'] }
  end

  def test_nil_mp_spells_full_defigere_matrix_ephesia_all_100_and_mp_edge_cases
    nil_mp_spells = Fatal::SpellBook.catalog.select { |s| s['magic_points'].nil? }
    assert_equal 15, nil_mp_spells.size
    nil_mp_spells.each do |spell|
      info = Fatal::SpellCaster.mp_cost_for(spell)
      assert_equal 'resolved', info['status'], spell['name']
      expected = spell['name'] == 'Evanescence' ? 24 : 1800
      assert_equal expected, info['cost'], spell['name']
    end

    (1..100).each do |roll|
      from_helper = Fatal::ChaosRequirements.sound_for(roll)
      from_table = Fatal::SpellCaster::EPHESIA_GRAMMATA.find { |rng, _| rng.cover?(roll) }.last
      assert_equal from_helper, from_table, "roll #{roll}"
    end

    base = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'El', race: 'Human', gender: 'Male', age_years: 25)
    base = base.merge('purse' => { 'gp' => 0, 'ep' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 })

    # Pure carbon_steel coif (10 lb * 7.9 = 79) + pure bronze muscle mail (10 lb * 1.8 = 18) = 97.
    pure_items = [
      { 'catalog_id' => 'armor_chainmail_coif_4', 'name' => 'Coif', 'quantity' => 1, 'weight' => 10, 'equipped' => true },
      { 'catalog_id' => 'armor_muscle_mail', 'name' => 'Muscle Mail', 'quantity' => 1, 'weight' => 10, 'equipped' => true },
      { 'catalog_id' => 'armor_arming_cap', 'name' => 'Arming Cap', 'quantity' => 1, 'weight' => nil, 'equipped' => true }
    ]
    assert_equal Rational(97, 1), Fatal::SpellCaster.character_defigere(base.merge('inventory' => pure_items))

    %w[armor_gorget armor_scalemail_brass armor_scalemail_brass_iron].each do |cid|
      inv = [{ 'catalog_id' => cid, 'name' => cid, 'quantity' => 1, 'weight' => 5, 'equipped' => true }]
      details = Fatal::SpellCaster.character_defigere_details(base.merge('inventory' => inv))
      assert_equal 'unresolved', details['status'], cid
      assert_nil details['load'], cid
    end

    assert_raises(Fatal::Error) { Fatal::SpellCaster.cast(character: base.merge('inventory' => []), spell_name: 'Acidic Touch', current_mp: 0) }
    assert_raises(Fatal::Error) { Fatal::SpellCaster.cast(character: base.merge('inventory' => []), spell_name: 'Acidic Touch', current_mp: -5) }

    minor = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Kid', race: 'Human', gender: 'Male', age_years: 10)
    adult_spell = Fatal::SpellBook.catalog.find { |s| s['adult'] && !s['out_of_scope'] }
    blocked = Fatal::SpellCaster.cast(character: minor, spell_name: adult_spell['name'], current_mp: 100)
    assert_equal 'blocked', blocked.status
    assert_equal 0, blocked.mp_spent
    assert_equal 100, blocked.remaining_mp
  end
end
