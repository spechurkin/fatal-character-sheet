# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AttackCheckTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    item = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1,
             'weight' => 3, 'equipped' => true }
    @character = Fatal::Inventory.replace(@character, [item])
  end

  def check(total, natural: 15, natural_hit: nil, zone: 'head')
    Fatal::AttackCheck.evaluate(@character, zone: zone, type: 'hacking', total: total,
                                natural: natural, natural_hit: natural_hit)
  end

  def test_checks_against_worn_armor_and_preserves_threshold_conflicts
    base = Fatal::CombatProfile.unarmored(@character)
    armor = Fatal::Armor.zonal_protection(@character).fetch('head').fetch('hacking')
    assert_equal 'miss', check(base - 1).outcome
    assert_equal 'unresolved', check(base).outcome
    assert_equal 'armor', check(base + 1).outcome
    assert_equal 'unresolved', check(armor).outcome
    assert_equal 'hit', check(armor + 1).outcome
    assert_equal [base, armor], [check(base).base_armor, check(base).current_armor]
    assert_equal 'hit', check(base + 1, zone: 'left_hand').outcome
  end

  def test_natural_thirty_needs_approval_to_override_defense
    base = Fatal::CombatProfile.unarmored(@character)
    assert_equal 'approval_required', check(base - 1, natural: 30).outcome
    assert_equal 'hit', check(base - 1, natural: 30, natural_hit: true).outcome
    assert_equal 'miss', check(base - 1, natural: 30, natural_hit: false).outcome
    assert_equal 'errors.invalid_attack_check', assert_raises(Fatal::Error) { check(1, natural: 2) }.key
  end

  def test_shield_only_contributes_when_selected_and_covering_zone
    shield = { 'name' => 'Heater shield', 'catalog_id' => 'armor_shield_heater_steel', 'quantity' => 1,
               'weight' => 7, 'equipped' => true, 'equipped_side' => 'left' }
    character = Fatal::Inventory.replace(@character, [shield])
    args = { zone: 'left_hand', type: 'hacking', total: 100, natural: 15 }
    without = Fatal::AttackCheck.evaluate(character, **args)
    with = Fatal::AttackCheck.evaluate(character, **args, shield_applies: true)
    assert_equal without.current_armor + 15, with.current_armor
    args[:zone] = 'right_hand'
    assert_equal Fatal::AttackCheck.evaluate(character, **args).current_armor,
                 Fatal::AttackCheck.evaluate(character, **args, shield_applies: true).current_armor
  end

  def test_explicit_threshold_ruling_is_saved_as_historical_result
    armor = Fatal::Armor.zonal_protection(@character).fetch('head').fetch('hacking')
    args = { zone: 'head', type: 'hacking', total: armor, natural: 15 }
    assert_raises(Fatal::Error) { Fatal::AttackCheck.record(@character, **args) }
    assert_raises(Fatal::Error) { Fatal::AttackCheck.record(@character, **args, boundary: 'miss') }
    recorded = Fatal::AttackCheck.record(@character, **args, boundary: 'armor')
    refute @character.key?('attack_checks')
    restored = JSON.parse(JSON.generate(recorded))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'armor', restored['attack_checks'][0]['boundary']
    assert_equal armor, restored['attack_checks'][0]['current_armor']
    restored['abilities']['Dexterity']['Agility'] = 120
    assert_equal armor, restored['attack_checks'][0]['current_armor']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'threshold ruling: armor struck'
    invalid = restored.merge('attack_checks' => [{ 'outcome' => 'hit' }])
    assert_equal 'errors.invalid_attack_check', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
    invalid = restored.merge('attack_checks' => [restored['attack_checks'].first.merge('outcome' => 'hit')])
    assert_equal 'errors.invalid_attack_check', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
  end

  def test_attacker_melee_penalty_is_applied_and_snapshotted_on_defender
    attacker = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: 'attacker', race: 'Human', gender: 'Male')
    strength = Fatal::Rules.domain_for(attacker).abilities.score('Physique', 'Strength')
    parameters = { 'motion' => 'swing', 'weapon_class' => 'S', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 2, 'weight_hundredths' => strength * 100, 'distribution_percent' => 100,
                   'fulcrum' => 0, 'rounding' => nil }
    attacker = Fatal::Initiative.record(attacker, mode: 'individual', attack_kind: 'melee', first_attack: false,
                                        delivery_penalty: nil, sprint_percent: 0, reach_rule: 'corebook', reach: nil,
                                        melee_parameters: parameters, random: Random.new(1))
    base = Fatal::CombatProfile.unarmored(@character)
    args = { zone: 'head', type: 'hacking', total: base + 5, natural: 15, attacker: attacker, initiative_index: 0 }
    assert_equal 'miss', Fatal::AttackCheck.evaluate(@character, **args).outcome
    saved = Fatal::AttackCheck.record(@character, **args)
    entry = saved['attack_checks'].last
    assert_equal base - 1, entry['total']
    assert_equal 6, entry['melee_adjustment']['penalty']
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'penalty: 6'
    attacker['initiative_checks'][0]['melee_parameters']['weight_hundredths'] = 1
    assert_equal 6, restored['attack_checks'].last['melee_adjustment']['penalty']
    assert_raises(Fatal::Error) { Fatal::AttackCheck.evaluate(@character, **args.merge(initiative_index: 9)) }
    unknown = JSON.parse(JSON.generate(attacker))
    unknown['initiative_checks'][0]['melee_parameters'].merge!('motion' => 'stabbing', 'size_inches' => 999,
                                                               'weight_hundredths' => 1)
    assert_raises(Fatal::Error) { Fatal::AttackCheck.evaluate(@character, **args.merge(attacker: unknown, type: 'stabbing')) }
    invalid = restored['attack_checks'].last['melee_adjustment'].merge('penalty' => 5)
    restored['attack_checks'].last['melee_adjustment'] = invalid
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_weapon_damage_dice_preserve_attack_type_and_special_exceptions
    catalog = Fatal::WeaponTraining.melee_catalog
    assert_equal '2d10', catalog['sword_gladius']['damage_dice']['stabbing']
    assert_equal '4d8', catalog['sword_gladius']['damage_dice']['hacking']
    assert_equal '1d20+2', catalog['war_hammer_horse']['damage_dice']['stabbing']
    assert_empty catalog['garrote']['damage_dice']
    assert_empty catalog['whip']['damage_dice']
    assert_empty catalog['cat_o_nine_tails']['damage_dice']
    profile = { 'weapon_id' => 'maul', 'count' => 1, 'sides' => 10, 'bonus' => 0,
                'fulcrum' => 20, 'strength_percent' => 25 }
    assert_equal 10, Fatal::WeaponDamage.exact(profile, [10])
  end

  def test_weapon_damage_roll_is_preserved_and_uses_attack_time_profile
    attacker = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: 'attacker', race: 'Human', gender: 'Male')
    parameters = { 'motion' => 'swing', 'weapon_class' => 'A', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 15, 'weight_hundredths' => 200, 'distribution_percent' => 80,
                   'fulcrum' => 10, 'rounding' => nil }
    attacker = Fatal::Initiative.record(attacker, mode: 'individual', attack_kind: 'melee', first_attack: false,
                                        delivery_penalty: nil, sprint_percent: 0, reach_rule: 'corebook', reach: nil,
                                        melee_weapon_id: 'axe_hand_melee', melee_parameters: parameters)
    saved = Fatal::AttackCheck.record(@character, zone: 'head', type: 'hacking', total: 100, natural: 15,
                                      attacker: attacker, initiative_index: 0)
    profile = saved['attack_checks'].last['weapon_damage_profile']
    assert_equal ['axe_hand_melee', 1, 10, 10], profile.values_at('weapon_id', 'count', 'sides', 'fulcrum')
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 8 }
    rolled = Fatal::AttackCheck.roll_weapon_damage(saved, index: 0, random: random)
    refute saved['attack_checks'].last.key?('weapon_damage_dice')
    entry = rolled['attack_checks'].last
    assert_equal [8], entry['weapon_damage_dice']
    assert_equal Rational(36, 5), Fatal::WeaponDamage.exact(profile, entry['weapon_damage_dice'])
    assert_nil Fatal::WeaponDamage.rounded(profile, entry['weapon_damage_dice'])
    assert_equal 7, Fatal::WeaponDamage.rounded(profile, entry['weapon_damage_dice'], rounding: 'truncate')
    assert_equal 8, Fatal::WeaponDamage.rounded(profile, entry['weapon_damage_dice'], rounding: 'ceil')
    rolled = Fatal::AttackCheck.choose_weapon_damage_rounding(rolled, index: 0, rounding: 'ceil', edge: 'dull')
    assert_equal Rational(18, 5), Fatal::WeaponDamage.exact(profile, entry['weapon_damage_dice'], edge: 'dull')
    assert_equal 4, Fatal::WeaponDamage.rounded(profile, entry['weapon_damage_dice'], edge: 'dull', rounding: 'ceil')
    restored = JSON.parse(JSON.generate(rolled))
    assert_equal 'ceil', restored['attack_checks'].last['weapon_damage_rounding']
    assert_equal 'dull', restored['attack_checks'].last['weapon_damage_edge']
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Weapon damage dice: 8; before armor: 18/5'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Оружие было затуплено'
    assert_raises(Fatal::Error) { Fatal::AttackCheck.roll_weapon_damage(restored, index: 0) }
    restored['attack_checks'][0]['weapon_damage_dice'] = [11]
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_original_dice_are_optional_validated_and_persisted
    dice = Fatal::AttackCheck.roll(random: Random.new(19))
    assert_equal dice, Fatal::AttackCheck.roll(random: Random.new(19))
    assert_equal 3, dice.length
    assert dice.all? { |die| (1..10).cover?(die) }
    args = { zone: 'head', type: 'hacking', total: 100, natural: dice.sum, dice: dice }
    saved = Fatal::AttackCheck.record(@character, **args)
    dice[0] = dice[0] == 1 ? 2 : 1
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    refute_equal dice, restored['attack_checks'].last['dice']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Original dice:'
    assert_raises(Fatal::Error) { Fatal::AttackCheck.record(@character, **args) }
    bad = restored.merge('attack_checks' => [restored['attack_checks'].first.merge('dice' => [0, 1, 2])])
    assert_equal 'errors.invalid_attack_check', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }.key
    legacy = Fatal::AttackCheck.record(@character, zone: 'head', type: 'hacking', total: 100, natural: 15)
    refute legacy['attack_checks'].last.key?('dice')
    assert Fatal::Rules.validate!(legacy)
  end
end
