# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class CombatTrackerTest < Minitest::Test
  def make_character(seed:, name:)
    Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: name, race: 'Human', gender: 'Male', age_years: 24)
  end

  def test_initiative_turn_order_and_round_effect_progression
    pc = make_character(seed: 10, name: 'Alden')
    npc = make_character(seed: 20, name: 'Brigand')
    bleed = Fatal::Effects::Effect.new(id: 'b1', name: 'Bleed', source_type: :wound, target: 'LP', operation: :periodic_damage, value: 1, duration_rounds: 2, period_rounds: 1)

    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'pc1', character: pc, role: :pc)
                                          .add_combatant(id: 'npc1', character: npc, role: :enemy, effects: [bleed])
    dice = Fatal::Core::DiceEngine.new(seed: 55)
    tracker = tracker.roll_initiatives(dice_engine: dice)

    order = tracker.turn_order
    assert_equal 2, order.size
    assert order[0].initiative >= order[1].initiative
    assert_equal order[0].id, tracker.current_combatant.id

    tracker = tracker.next_turn
    assert_equal 1, tracker.round
    assert_equal order[1].id, tracker.current_combatant.id

    tracker = tracker.next_turn
    assert_equal 2, tracker.round
    assert_equal 1, tracker.clock.elapsed_rounds
    assert_equal 1, tracker.find_combatant('npc1').effects.first.remaining_rounds
    assert tracker.events.any? { |e| e['type'] == 'effect_periodic_damage' }
  end

  def test_full_attack_resolution_updates_defender_state_and_persists
    attacker = make_character(seed: 31, name: 'Attacker')
    defender = make_character(seed: 32, name: 'Defender')
    before_lp = Fatal::Wounds.state(defender).fetch('life')
    before_bpp = Fatal::Wounds.state(defender).fetch('parts').fetch('upper_torso')

    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'att', character: attacker, role: :pc, initiative: 50)
                                          .add_combatant(id: 'def', character: defender, role: :enemy, initiative: 40)

    # Force a clear hit above unarmored base defense (not equal to threshold)
    base = Fatal::CombatProfile.unarmored(defender)
    tracker, res = tracker.resolve_attack(
      attacker_id: 'att',
      defender_id: 'def',
      zone: 'upper_torso',
      type: 'hacking',
      natural: 20,
      total: base + 10,
      damage: 4
    )

    assert_equal 'hit', res.outcome
    assert_equal 4, res.final_damage
    assert res.wound_applied
    updated_def = tracker.find_combatant('def').character.to_h
    assert_equal before_lp - 4, Fatal::Wounds.state(updated_def).fetch('life')
    assert_equal before_bpp - 4, Fatal::Wounds.state(updated_def).fetch('parts').fetch('upper_torso')

    restored = Fatal::Combat::CombatTracker.from_h(JSON.parse(JSON.generate(tracker.to_h)))
    assert_equal before_lp - 4, Fatal::Wounds.state(restored.find_combatant('def').character.to_h).fetch('life')
    assert_equal tracker.events.size, restored.events.size
  end

  def test_unresolved_boundary_or_natural_thirty_does_not_mutate_defender
    attacker = make_character(seed: 41, name: 'A')
    defender = make_character(seed: 42, name: 'D')
    base = Fatal::CombatProfile.unarmored(defender)

    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'a', character: attacker, role: :pc)
                                          .add_combatant(id: 'd', character: defender, role: :enemy)

    next_tracker, res = tracker.resolve_attack(
      attacker_id: 'a',
      defender_id: 'd',
      zone: 'upper_torso',
      type: 'hacking',
      natural: 15,
      total: base,
      damage: 5
    )

    assert_equal 'unresolved', res.outcome
    refute res.wound_applied
    assert_empty next_tracker.find_combatant('d').character.to_h.fetch('wounds', [])
  end

  def test_turn_index_bounds_and_attacking_dead_target_rejected
    attacker = make_character(seed: 51, name: 'A')
    dead = Fatal::Wounds.apply(make_character(seed: 52, name: 'D'), part: 'upper_torso', damage: 500)
    assert_equal 'dead', Fatal::Wounds.state(dead).fetch('status')

    err = assert_raises(Fatal::Error) do
      Fatal::Combat::CombatTracker.new(round: 1, turn_index: 5, combatants: [
        Fatal::Combat::CombatTracker::Combatant.new(id: 'a', name: 'A', role: :pc, character: Fatal::Domain::Character.from(attacker), initiative: 10, effects: [], acted: false)
      ])
    end
    assert_equal 'errors.invalid_encounter', err.key

    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'a', character: attacker, role: :pc)
                                          .add_combatant(id: 'd', character: dead, role: :enemy)
    err2 = assert_raises(Fatal::Error) do
      tracker.resolve_attack(attacker_id: 'a', defender_id: 'd', zone: 'upper_torso', type: 'hacking', natural: 20, total: 50, damage: 5)
    end
    assert_equal 'errors.invalid_wounds', err2.key

    err_empty = assert_raises(Fatal::Error) { Fatal::Combat::CombatTracker.new(round: 1, turn_index: 1, combatants: []) }
    assert_equal 'errors.invalid_encounter', err_empty.key

    bad_role_data = tracker.to_h
    bad_role_data['combatants'][0]['role'] = 123
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) { Fatal::Combat::CombatTracker.from_h(bad_role_data) }.key
  end

  def test_empty_single_duplicate_removal_nat30_tie_and_missing_footwear_damage
    empty = Fatal::Combat::CombatTracker.new
    assert_nil empty.current_combatant
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) { empty.next_turn }.key

    c1 = make_character(seed: 61, name: 'One')
    c2 = make_character(seed: 62, name: 'Two')
    c3 = make_character(seed: 63, name: 'Three')

    # Single combatant wraps round and advances clock/effects.
    bleed = Fatal::Effects::Effect.new(id: 'b1', name: 'Bleed', source_type: :wound, target: 'LP', operation: :periodic_damage, value: 1, duration_rounds: 2, period_rounds: 1)
    single = empty.add_combatant(id: 'solo', character: c1, role: :pc, initiative: 30, effects: [bleed])
    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) { single.add_combatant(id: 'solo', character: c2, role: :enemy) }.key
    single = single.next_turn
    assert_equal 2, single.round
    assert_equal 1, single.clock.elapsed_rounds
    assert_equal 1, single.find_combatant('solo').effects.first.remaining_rounds

    # Removing first, active, or last combatant mid-round clamps turn_index cleanly.
    trio = empty.add_combatant(id: 'a', character: c1, role: :pc, initiative: 30)
                .add_combatant(id: 'b', character: c2, role: :ally, initiative: 20)
                .add_combatant(id: 'c', character: c3, role: :enemy, initiative: 10)
    trio = trio.next_turn.next_turn # turn_index == 2 ('c')
    without_last = Fatal::Combat::CombatTracker.new(
      round: trio.round, turn_index: [trio.turn_index, 1].min, clock: trio.clock,
      combatants: trio.combatants.reject { |c| c.id == 'c' }, events: trio.events
    )
    assert_equal 'b', without_last.current_combatant.id

    # Natural 30 and exact boundary tie rulings.
    base = Fatal::CombatProfile.unarmored(c2)
    pair = empty.add_combatant(id: 'att', character: c1, role: :pc, initiative: 50)
                .add_combatant(id: 'dfn', character: c2, role: :enemy, initiative: 40)
    _, pending_nat30 = pair.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: 'upper_torso', type: 'hacking', natural: 30, total: 1, damage: 4)
    assert_includes %w[unresolved approval_required], pending_nat30.outcome
    refute pending_nat30.wound_applied
    _, hit_nat30 = pair.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: 'upper_torso', type: 'hacking', natural: 30, total: 1, natural_hit: true, damage: 4)
    assert_equal 'hit', hit_nat30.outcome
    _, tie_miss = pair.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: 'upper_torso', type: 'hacking', natural: 15, total: base, boundary: 'miss', damage: 4)
    assert_equal 'miss', tie_miss.outcome
    _, tie_hit = pair.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: 'upper_torso', type: 'hacking', natural: 15, total: base, boundary: 'hit', damage: 4)
    assert_equal 'hit', tie_hit.outcome

    # Unconscious target remains attackable (dead targets raise errors.invalid_wounds).
    lp = Fatal::Vitality.life(c2)
    uncon = Fatal::Wounds.apply(c2, part: 'groin', damage: lp - lp / 5)
    assert_equal 'unconscious', Fatal::Wounds.state(uncon).fetch('status')
    uncon_tracker = empty.add_combatant(id: 'att', character: c1, role: :pc)
                         .add_combatant(id: 'dfn', character: uncon, role: :enemy)
    _, uncon_res = uncon_tracker.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: 'upper_torso', type: 'hacking', natural: 20, total: base + 10, damage: 1)
    assert_equal 'hit', uncon_res.outcome

    # All 8 footwear/glove items absent from Corebook pp. 479-480 stay unknown_modifier (unresolved).
    missing_ids = %w[armor_boots_calf armor_boots_knee armor_boots_thigh armor_gloves_leather armor_sandals armor_shoes armor_shoes_clogs armor_shoes_felt]
    missing_ids.each do |aid|
      zone = aid == 'armor_gloves_leather' ? 'left_hand' : 'left_foot'
      if Fatal::Armor.equippable?(aid)
        item = { 'name' => aid, 'catalog_id' => aid, 'quantity' => 1, 'weight' => 1, 'equipped' => true }
        armored = Fatal::Inventory.replace(c2, [item])
        t = empty.add_combatant(id: 'att', character: c1, role: :pc).add_combatant(id: 'dfn', character: armored, role: :enemy)
        _, res = t.resolve_attack(attacker_id: 'att', defender_id: 'dfn', zone: zone, type: 'hacking', natural: 20, total: 100, damage: 5)
        assert_equal 'unknown_modifier', res.armor_status, aid
        assert_nil res.final_damage, aid
        refute res.wound_applied, aid
      else
        hit = Fatal::AttackCheck.record(c2, zone: zone, type: 'hacking', total: 100, natural: 20)['attack_checks'].last.merge('armor_layers' => [aid])
        assert_equal 'unknown_modifier', Fatal::ArmorDamage.calculate(attack: hit, damage: 5).status, aid
      end
    end
  end
end
