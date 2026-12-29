# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class EffectEngineTest < Minitest::Test
  def test_priority_order_stacking_conflict_resolution_and_trace
    effects = [
      Fatal::Effects::Effect.new(id: 'e1', name: 'Ring +10', source_type: :magic_item, target: 'Strength', operation: :add, value: 10, stacking: :stack, priority: 1, source_page: 700),
      Fatal::Effects::Effect.new(id: 'e2', name: 'Potion +20%', source_type: :spell, target: 'Strength', operation: :percent, value: 20, stacking: :stack, priority: 2, duration_rounds: 10, source_page: 520),
      Fatal::Effects::Effect.new(id: 'e3', name: 'Armor Cap 110', source_type: :equipment, target: 'Strength', operation: :cap, value: 110, stacking: :stack, priority: 3, source_page: 455),
      Fatal::Effects::Effect.new(id: 'e4', name: 'Weak Buff', source_type: :spell, target: 'Strength', operation: :add, value: 5, stacking: :highest, priority: 0),
      Fatal::Effects::Effect.new(id: 'e5', name: 'Strong Buff', source_type: :spell, target: 'Strength', operation: :add, value: 15, stacking: :highest, priority: 0)
    ]

    trace = Fatal::Effects::EffectEngine.apply_to(target: 'Strength', base_value: 80, effects: effects)
    # Highest add = +15 replaces stack +10 -> 95; +20% -> 114; cap 110 -> 110
    assert_equal 110, trace.total
    assert_equal 80, trace.base
    assert_equal 3, trace.steps.size
    assert_includes trace.source_page, 520
    assert_includes trace.source_page, 455
  end

  def test_conflict_resolution_caps_signed_highest_and_replace_precedence
    cap_high = Fatal::Effects::Effect.new(id: 'c1', name: 'Cap 110', source_type: :equipment, target: 'Strength', operation: :cap, value: 110, stacking: :highest)
    cap_low = Fatal::Effects::Effect.new(id: 'c2', name: 'Cap 90', source_type: :spell, target: 'Strength', operation: :cap, value: 90, stacking: :highest)
    cap_trace = Fatal::Effects::EffectEngine.apply_to(target: 'Strength', base_value: 120, effects: [cap_high, cap_low])
    assert_equal 90, cap_trace.total
    assert_equal 1, cap_trace.steps.size

    add_stack = Fatal::Effects::Effect.new(id: 's1', name: 'Stack +10', source_type: :magic_item, target: 'Strength', operation: :add, value: 10, stacking: :stack, priority: 0)
    add_replace = Fatal::Effects::Effect.new(id: 'r1', name: 'Replace +4', source_type: :spell, target: 'Strength', operation: :add, value: 4, stacking: :replace, priority: 1)
    rep_trace = Fatal::Effects::EffectEngine.apply_to(target: 'Strength', base_value: 80, effects: [add_stack, add_replace])
    assert_equal 84, rep_trace.total
    assert_equal 1, rep_trace.steps.size

    buff = Fatal::Effects::Effect.new(id: 'b1', name: 'Buff +5', source_type: :spell, target: 'Strength', operation: :add, value: 5, stacking: :highest)
    debuff = Fatal::Effects::Effect.new(id: 'd1', name: 'Debuff -20', source_type: :poison, target: 'Strength', operation: :add, value: -20, stacking: :highest)
    signed_trace = Fatal::Effects::EffectEngine.apply_to(target: 'Strength', base_value: 100, effects: [buff, debuff])
    assert_equal 105, signed_trace.total
    assert_equal 1, signed_trace.steps.size
  end

  def test_paused_effects_survive_advance_and_large_round_jumps_use_period_stepping
    paused = Fatal::Effects::Effect.new(id: 'p1', name: 'Paused', source_type: :spell, target: 'Strength', operation: :add, value: 5, duration_rounds: 3, active: false)
    expired = Fatal::Effects::Effect.new(id: 'x1', name: 'Expired', source_type: :spell, target: 'Strength', operation: :add, value: 5, duration_rounds: 3, remaining_rounds: 0, active: false)
    daily = Fatal::Effects::Effect.new(id: 'd1', name: 'Daily', source_type: :race, target: 'LP', operation: :periodic_heal, value: 1, period_rounds: 28_800)

    updated, events = Fatal::Effects::EffectEngine.advance([paused, expired, daily], rounds: 10_512_000)
    assert_equal %w[p1 d1], updated.map(&:id)
    assert_equal 3, updated.first.remaining_rounds
    assert_equal 365, events.count { |e| e.effect_id == 'd1' && e.type == :periodic_heal }
    assert_equal 10_512_000, updated.last.elapsed_rounds
  end

  def test_override_and_restrict_operations
    override = Fatal::Effects::Effect.new(id: 'ov1', name: 'Set Agility', source_type: :aedile, target: 'Agility', operation: :override, value: 50, priority: 5)
    add = Fatal::Effects::Effect.new(id: 'a1', name: 'Haste', source_type: :spell, target: 'Agility', operation: :add, value: 20, priority: 1)
    restrict = Fatal::Effects::Effect.new(id: 'r1', name: 'Paralyzed', source_type: :poison, target: 'move', operation: :restrict, value: true, duration_rounds: 3)

    trace = Fatal::Effects::EffectEngine.apply_to(target: 'Agility', base_value: 100, effects: [add, override])
    assert_equal 50, trace.total
    assert Fatal::Effects::EffectEngine.restricted?(target: 'move', effects: [restrict])
  end

  def test_advance_handles_periodic_ticks_expiration_and_permanent_effects
    bleed = Fatal::Effects::Effect.new(id: 'bleed', name: 'Bleeding', source_type: :wound, target: 'LP', operation: :periodic_damage, value: 2, duration_rounds: 5, period_rounds: 2, source_page: 474)
    aura = Fatal::Effects::Effect.new(id: 'aura', name: 'Regen', source_type: :race, target: 'LP', operation: :periodic_heal, value: 1, period_rounds: 3)

    updated, events = Fatal::Effects::EffectEngine.advance([bleed, aura], rounds: 5)
    assert_equal 1, updated.size
    assert_equal 'aura', updated.first.id

    bleed_ticks = events.select { |e| e.effect_id == 'bleed' && e.type == :periodic_damage }
    assert_equal [2, 4], bleed_ticks.map(&:round_offset)
    assert events.any? { |e| e.effect_id == 'bleed' && e.type == :expired }
    regen_ticks = events.select { |e| e.effect_id == 'aura' && e.type == :periodic_heal }
    assert_equal [3], regen_ticks.map(&:round_offset)
  end

  def test_serialization_round_trip_and_validation
    effect = Fatal::Effects::Effect.new(id: 'e1', name: 'Poison', source_type: :poison, source_id: 'viper', target: 'Health', operation: :add, value: -10, duration_rounds: 12, remaining_rounds: 8, priority: 1, stacking: :unique, source_page: 82)
    payload = JSON.parse(JSON.generate(Fatal::Effects::EffectEngine.serialize([effect])))
    assert Fatal::Effects::EffectEngine.valid_list?(payload)
    restored = Fatal::Effects::EffectEngine.deserialize(payload)
    assert_equal [effect], restored

    assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: '', name: 'X', source_type: :spell, target: 'LP', operation: :add, value: 1) }.key
    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(1, 2)].each do |bad_val|
      err = assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'bad', name: 'X', source_type: :spell, target: 'LP', operation: :add, value: bad_val) }
      assert_equal 'errors.invalid_effect', err.key
    end
    err = assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'bad', name: 'X', source_type: :spell, source_id: 42, target: 'LP', operation: :add, value: 1) }
    assert_equal 'errors.invalid_effect', err.key
  end

  def test_permanent_periodic_effect_ticks_across_single_round_advances
    aura = Fatal::Effects::Effect.new(id: 'perm_tick', name: 'Curse', source_type: :spell, target: 'LP', operation: :periodic_damage, value: 1, period_rounds: 5)
    effects = [aura]
    events = []
    6.times do
      effects, step_events = Fatal::Effects::EffectEngine.advance(effects, rounds: 1)
      events.concat(step_events)
    end
    assert_equal 1, events.count { |e| e.type == :periodic_damage }
    assert_equal 6, effects.first.elapsed_rounds

    legacy_hash = aura.to_h.reject { |k, _| k == 'elapsed_rounds' }
    assert_equal 0, Fatal::Effects::Effect.from_h(legacy_hash).elapsed_rounds
  end

  def test_tick_storm_cap_zero_advance_rational_values_and_unique_ids
    per_round = Fatal::Effects::Effect.new(id: 'acid', name: 'Acid', source_type: :spell, target: 'LP', operation: :periodic_damage, value: 1, period_rounds: 1)
    err = assert_raises(Fatal::Error) { Fatal::Effects::EffectEngine.advance([per_round], rounds: 10_512_000) }
    assert_equal 'errors.invalid_effect', err.key

    paused_perm = Fatal::Effects::Effect.new(id: 'pp', name: 'PausedPerm', source_type: :spell, target: 'LP', operation: :periodic_heal, value: 2, period_rounds: 1, active: false)
    kept, paused_events = Fatal::Effects::EffectEngine.advance([paused_perm], rounds: 500)
    assert_equal [paused_perm], kept
    assert_empty paused_events

    expired = Fatal::Effects::Effect.new(id: 'ex', name: 'Exp', source_type: :spell, target: 'LP', operation: :add, value: 1, duration_rounds: 5, remaining_rounds: 0)
    noop_list, noop_events = Fatal::Effects::EffectEngine.advance([expired], rounds: 0)
    assert_equal [expired], noop_list
    assert_empty noop_events

    rat_add = Fatal::Effects::Effect.new(id: 'ra', name: 'RatAdd', source_type: :spell, target: 'Strength', operation: :add, value: Rational(3, 2), stacking: :stack)
    neg_pct = Fatal::Effects::Effect.new(id: 'np', name: 'Half', source_type: :poison, target: 'Strength', operation: :percent, value: -50, stacking: :stack)
    neg_cap = Fatal::Effects::Effect.new(id: 'nc1', name: 'NegCap', source_type: :spell, target: 'Strength', operation: :cap, value: -10, stacking: :highest)
    pos_cap = Fatal::Effects::Effect.new(id: 'nc2', name: 'PosCap', source_type: :equipment, target: 'Strength', operation: :cap, value: 5, stacking: :highest)
    ovr = Fatal::Effects::Effect.new(id: 'ov', name: 'Override', source_type: :aedile, target: 'Strength', operation: :override, value: 42, stacking: :replace)
    trace = Fatal::Effects::EffectEngine.apply_to(target: :Strength, base_value: Rational(197, 2), effects: [rat_add, neg_pct, neg_cap, pos_cap, ovr])
    assert_equal 42, trace.total
    assert_equal 100, Fatal::Effects::EffectEngine.apply_to(target: :Strength, base_value: Rational(197, 2), effects: [rat_add]).total
    assert_equal 50, Fatal::Effects::EffectEngine.apply_to(target: :Strength, base_value: Rational(197, 2), effects: [rat_add, neg_pct]).total
    assert_equal(-10, Fatal::Effects::EffectEngine.apply_to(target: :Strength, base_value: Rational(197, 2), effects: [rat_add, neg_pct, neg_cap, pos_cap]).total)
    assert_equal %i[add percent cap override], trace.steps.map(&:operation)

    u1 = Fatal::Effects::Effect.new(id: 'u1', name: 'Viper1', source_type: :poison, source_id: 'viper', target: 'Health', operation: :add, value: -5, stacking: :unique)
    u2 = Fatal::Effects::Effect.new(id: 'u2', name: 'Viper2', source_type: :poison, source_id: 'viper', target: 'Health', operation: :add, value: -9, stacking: :unique)
    u3 = Fatal::Effects::Effect.new(id: 'u3', name: 'Cobra', source_type: :poison, source_id: 'cobra', target: 'Health', operation: :add, value: -3, stacking: :unique)
    u_trace = Fatal::Effects::EffectEngine.apply_to(target: 'Health', base_value: 100, effects: [u1, u2, u3])
    assert_equal 92, u_trace.total
    assert_equal 2, u_trace.steps.size

    [Float::NAN, Float::INFINITY, Complex(1, 1)].each do |bad_base|
      assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) {
        Fatal::Effects::EffectEngine.apply_to(target: 'Strength', base_value: bad_base, effects: [])
      }.key
    end

    assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'd0', name: 'Z', source_type: :spell, target: 'LP', operation: :add, value: 1, duration_rounds: 0) }.key
    assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'r6', name: 'O', source_type: :spell, target: 'LP', operation: :add, value: 1, duration_rounds: 5, remaining_rounds: 6) }.key
    assert_equal 0, Fatal::Effects::Effect.new(id: 'z0', name: 'ZeroTick', source_type: :spell, target: 'LP', operation: :periodic_damage, value: 0, period_rounds: 1).value
    assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'zm', name: 'NegTick', source_type: :spell, target: 'LP', operation: :periodic_damage, value: -1, period_rounds: 1) }.key
    assert_equal 'errors.invalid_effect', assert_raises(Fatal::Error) { Fatal::Effects::Effect.new(id: 'zf', name: 'FloatTick', source_type: :spell, target: 'LP', operation: :periodic_damage, value: 1.5, period_rounds: 1) }.key
    refute Fatal::Effects::EffectEngine.restricted?(target: 'move', effects: [
      Fatal::Effects::Effect.new(id: 'rp', name: 'Paused', source_type: :poison, target: 'move', operation: :restrict, value: true, active: false),
      Fatal::Effects::Effect.new(id: 'rx', name: 'Expired', source_type: :poison, target: 'move', operation: :restrict, value: true, duration_rounds: 2, remaining_rounds: 0)
    ])
  end
end
