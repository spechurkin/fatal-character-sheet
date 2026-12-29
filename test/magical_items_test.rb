# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class MagicalItemsTest < Minitest::Test
  def test_magical_item_tables_generation_and_conflict_resolution
    assert_equal 80, Fatal::MagicalItems.categories.size
    assert Fatal::MagicalItems.data['rarity_erratum'].include?('1d1000')
    assert_equal 2000, Fatal::RandomMagicalEffects.catalog.size

    item = Fatal::MagicalItems.generate(dice_engine: Fatal::Core::DiceEngine.new(seed: 4))
    assert item.category
    refute_nil item.extraordinary

    # Ch 11 pp. 504-505 precedence & mutual negation test:
    e_vuln = Fatal::Effects::Effect.new(
      id: 'v1', name: 'Greater Vulnerability to Cold', source_type: :spell,
      target: 'cold_damage', operation: :percent, value: 200
    )
    e_inv = Fatal::Effects::Effect.new(
      id: 'i1', name: 'Invincibility to Cold', source_type: :spell,
      target: 'cold_damage', operation: :percent, value: -100
    )
    resolved = Fatal::MagicalItems.resolve_conflicts([
                                                       Fatal::MagicalItems::ConflictEntry.new(effect: e_vuln, conflict_group: 'cold_ward', polarity: :vuln, spell_level: 4, caster_level: 5, ap: 100),
                                                       Fatal::MagicalItems::ConflictEntry.new(effect: e_inv, conflict_group: 'cold_ward', polarity: :invinc, spell_level: 8, caster_level: 10, ap: 200)
                                                     ])
    assert_equal ['i1'], resolved.map(&:id)

    # Equal spell_level, caster_level, AP -> mutual negation
    e_inv_tie = Fatal::Effects::Effect.new(
      id: 'i2', name: 'Fearlessness', source_type: :magic_item,
      target: 'fear', operation: :restrict, value: false
    )
    e_fear_tie = Fatal::Effects::Effect.new(
      id: 'f2', name: 'Force Fear', source_type: :spell,
      target: 'fear', operation: :restrict, value: true
    )
    assert_equal [], Fatal::MagicalItems.resolve_conflicts([
                                                             Fatal::MagicalItems::ConflictEntry.new(effect: e_inv_tie, conflict_group: 'fear', polarity: :brave, spell_level: 4, caster_level: 5, ap: 100),
                                                             Fatal::MagicalItems::ConflictEntry.new(effect: e_fear_tie, conflict_group: 'fear', polarity: :fear, spell_level: 4, caster_level: 5, ap: 100)
                                                           ])
  end

  def test_random_magical_effects_uniform_safety_and_effect_parsing
    gen = Fatal::Rules::Generator.new(random: Random.new(41))
    child = gen.generate(name: 'Child', race: 'Human', gender: 'Female', age_years: 10)
    engine = Fatal::Core::DiceEngine.new(seed: 7)

    # Out-of-scope entry 0002 must always be blocked
    blocked_oos = Fatal::RandomMagicalEffects.trigger(character: child, dice_engine: engine, id: 2)
    assert blocked_oos.blocked
    assert blocked_oos.out_of_scope

    # Entry 0040 grants -12 CA for 3d10 hours
    res = Fatal::RandomMagicalEffects.trigger(character: child, dice_engine: engine, id: 40)
    refute res.blocked
    assert_equal 'combat.ca', res.effect.target
    assert_equal(-12, res.effect.value)
  end
end
