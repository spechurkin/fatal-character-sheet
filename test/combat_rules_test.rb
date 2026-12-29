# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class CombatRulesTest < Minitest::Test
  def test_smiting_charging_called_shots_falling_and_bashing
    smite = Fatal::Combat::CombatRules.smiting_check(
      weapon_size: 'large', attack_type: 'pounding', creature_size: 'small',
      lp_damage: 14, potential_lp: 20, dice_engine: Fatal::Core::DiceEngine.new(seed: 1)
    )
    assert smite['smote']
    assert smite['auto']

    charge = Fatal::Combat::CombatRules.charging_modifiers('sprint')
    assert_equal(-40, charge['ca_percent'])
    assert_equal 40, charge['stabbing_damage_percent']

    assert_equal 18, Fatal::Combat::CombatRules.called_shot_penalty(attacker_height_inches: 108, target_size_inches: 7)

    fall = Fatal::Combat::CombatRules.falling_damage(race: 'Ogre', seconds: 9, dice_engine: Fatal::Core::DiceEngine.new(seed: 2))
    assert_equal '8d12', fall['expression']

    bash = Fatal::Combat::CombatRules.bash_door(
      weight_lbs: 189, sprint_speed: 72, wood: 'pine', thickness_inches: 1,
      dice_engine: Fatal::Core::DiceEngine.new(seed: 3)
    )
    assert_equal 'opened', bash['outcome']
  end

  def test_graphic_gore_adult_gate_fumbles_morale_and_wounds_effects
    gen = Fatal::Rules::Generator.new(random: Random.new(27))
    adult = gen.generate(name: 'Adult', race: 'Human', gender: 'Male', age_years: 25)
    child = gen.generate(name: 'Child', race: 'Human', gender: 'Female', age_years: 8)
    engine = Fatal::Core::DiceEngine.new(seed: 5)

    assert Fatal::Combat::CombatRules.graphic_gore_eligible?(natural: 25, attack_total: 25, defender_ca: 15)
    refute Fatal::Combat::CombatRules.graphic_gore_eligible?(natural: 25, attack_total: 16, defender_ca: 15)

    gore = Fatal::Combat::CombatRules.resolve_graphic_gore(character: adult, part: 'groin', attack_type: 'hacking', dice_engine: engine)
    refute gore.adult_gated
    assert gore.effect_text

    gated = Fatal::Combat::CombatRules.resolve_graphic_gore(character: child, part: 'groin', attack_type: 'hacking', dice_engine: engine)
    assert gated.adult_gated

    fumble = Fatal::Combat::CombatRules.resolve_fumble(1)
    assert_equal 'punished_by_the_gods', fumble['cause']
    assert_equal 'putrefaction', Fatal::Combat::CombatRules.decomposition_stage(72)

    injured = Fatal::Wounds.apply(adult, part: 'left_hand', damage: 50)
    effs = Fatal::Wounds.effects_for(injured)
    assert(effs.any? { |e| e.target == 'sub_ability.Hand-Eye Coordination' && e.value == -90 })
    assert_in_delta 100.0, Fatal::Wounds.infection_risks(attack_type: 'hacking', damage: 5, potential_bpp: 5)['gangrene_percent'], 0.01
  end

  def test_morale_check_uses_wisdom_drive_and_allows_equality
    gen = Fatal::Rules::Generator.new(random: Random.new(27))
    adult = gen.generate(name: 'Adult', race: 'Human', gender: 'Male', age_years: 25)
    drive = Fatal::Rules.adjusted_abilities(adult).fetch('Wisdom').fetch('Drive')

    fixed_engine = ->(total) {
      eng = Object.new
      eng.define_singleton_method(:roll) { |_expr| Struct.new(:total).new(total) }
      eng
    }

    eq_res = Fatal::Combat::CombatRules.morale_check(character: adult, dice_engine: fixed_engine.call(drive))
    assert_equal drive, eq_res['drive']
    assert_equal drive, eq_res['target']
    assert eq_res['stays']

    high_res = Fatal::Combat::CombatRules.morale_check(character: adult, circumstances: ['outnumbered_3_to_1'], dice_engine: fixed_engine.call(drive - 9))
    assert_equal(-10, high_res['penalty'])
    assert_equal drive - 10, high_res['target']
    refute high_res['stays']

    tracker = Fatal::Combat::CombatTracker.new.add_combatant(id: 'pc1', character: adult, role: :pc)
    assert tracker.morale_check('pc1', dice_engine: fixed_engine.call(drive - 1))['stays']
  end

  def test_hit_location_uses_racial_body_part_proportions
    assert_equal 'left_foot', Fatal::Vitality.hit_location(race: 'Human', roll: 1)['zone']
    assert_equal 'upper_torso', Fatal::Vitality.hit_location(race: 'Human', roll: 76)['zone']
    assert_equal 'face', Fatal::Vitality.hit_location(race: 'Human', roll: 93)['zone']
    assert_equal 'head', Fatal::Vitality.hit_location(race: 'Human', roll: 100)['zone']
    assert_equal 'lower_torso', Fatal::Vitality.hit_location(race: 'Troll, Hill', roll: 33)['zone']
    assert_nil Fatal::Vitality.hit_location(race: 'Human', roll: 101)
  end

  def test_gore_clears_breast_trauma_on_retry_exhaustion_and_checks_gender
    gen = Fatal::Rules::Generator.new(random: Random.new(27))
    male = gen.generate(name: 'M', race: 'Human', gender: 'Male', age_years: 25)
    always_low = Object.new
    always_low.define_singleton_method(:roll) { |_expr| Struct.new(:total).new(3) }

    male_res = Fatal::Combat::CombatRules.resolve_graphic_gore(
      character: male, part: 'upper_torso', attack_type: 'hacking', dice_engine: always_low
    )
    assert_nil male_res.row
    assert_nil male_res.effect_text

    missing_gender = male.reject { |k, _| k == 'gender' }
    assert_nil Fatal::Combat::CombatRules.resolve_graphic_gore(
      character: missing_gender, part: 'groin', attack_type: 'hacking', dice_engine: always_low
    )
    unknown_upper = Fatal::Combat::CombatRules.resolve_graphic_gore(
      character: missing_gender, part: 'upper_torso', attack_type: 'hacking', dice_engine: always_low
    )
    assert_nil unknown_upper.row
    assert_nil unknown_upper.effect_text

    # Reuses Sexuality.adult? (rejects version < 4)
    refute Fatal::Combat::CombatRules.adult_character?(male.merge('version' => 3))
  end

  def test_unresolved_morale_and_rational_thresholds
    gen = Fatal::Rules::Generator.new(random: Random.new(27))
    adult = gen.generate(name: 'Adult', race: 'Human', gender: 'Male', age_years: 25)

    assert_equal 'errors.invalid_encounter', assert_raises(Fatal::Error) {
      Fatal::Combat::CombatRules.morale_check(character: adult, circumstances: ['made_up_condition'])
    }.key

    smite = Fatal::Combat::CombatRules.smiting_check(
      weapon_size: 'medium', attack_type: 'pounding', creature_size: 'small',
      lp_damage: 1, potential_lp: 3, dice_engine: Fatal::Core::DiceEngine.new(seed: 1)
    )
    assert_kind_of Rational, smite['threshold']
    assert_equal Rational(200, 3), smite['threshold']

    assert_equal 'initial_decay', Fatal::Combat::CombatRules.decomposition_stage(47)
    assert_equal 'putrefaction', Fatal::Combat::CombatRules.decomposition_stage(48)
    assert_equal 'dry_decay', Fatal::Combat::CombatRules.decomposition_stage(60 * 24 + 1)

    no_mod = adult.merge('abilities' => adult['abilities'].merge('Dexterity' => adult['abilities']['Dexterity'].merge('Reaction Speed' => 999)))
    orig_for = Fatal::SkillModifier.method(:for)
    Fatal::SkillModifier.define_singleton_method(:for) { |_score| nil }
    begin
      assert_equal 'unresolved', Fatal::Combat::CombatRules.change_intention_check(character: no_mod)['status']
    ensure
      Fatal::SkillModifier.define_singleton_method(:for, orig_for)
    end
  end

  def test_nonfinite_guards_falling_modes_flinch_bash_and_fumbles
    engine = Fatal::Core::DiceEngine.new(seed: 9)
    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(1, 1)].each do |bad|
      assert_nil Fatal::Combat::CombatRules.flinch_check(cumulative_lp_lost_pct: bad, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.smiting_check(weapon_size: 'large', attack_type: 'pounding', creature_size: 'small', lp_damage: bad, potential_lp: 20, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.smiting_check(weapon_size: 'large', attack_type: 'pounding', creature_size: 'small', lp_damage: 5, potential_lp: bad, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.bash_door(weight_lbs: bad, sprint_speed: 50, wood: 'pine', thickness_inches: 1, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.bash_door(weight_lbs: 180, sprint_speed: bad, wood: 'pine', thickness_inches: 1, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.bash_door(weight_lbs: 180, sprint_speed: 50, wood: 'pine', thickness_inches: bad, dice_engine: engine)
      assert_nil Fatal::Combat::CombatRules.called_shot_penalty(attacker_height_inches: bad, target_size_inches: 7)
      assert_nil Fatal::Combat::CombatRules.called_shot_penalty(attacker_height_inches: 70, target_size_inches: bad)
      assert_nil Fatal::Combat::CombatRules.decomposition_stage(bad)
    end

    # Falling damage rule setting: table 8d8 vs example 8d20 for Human >= 6s.
    tbl = Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 6, dice_engine: engine, rule_settings: Fatal::Core::RuleSettings.new(falling_human_terminal: :table_8d8))
    ex = Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 6, dice_engine: engine, rule_settings: Fatal::Core::RuleSettings.new(falling_human_terminal: :example_8d20))
    assert_equal '8d8', tbl['expression']
    assert_equal '8d20', ex['expression']
    assert_nil Fatal::Combat::CombatRules.falling_damage(race: 'Unknown', seconds: 6, dice_engine: engine)
    assert_nil Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 0, dice_engine: engine)

    # Flinch check threshold boundaries (20%/24%/25%/30%) and Multiple Brawling Attacks table.
    refute Fatal::Combat::CombatRules.flinch_check(cumulative_lp_lost_pct: 19, dice_engine: engine)['required']
    [20, 24, 25, 30].each do |pct|
      res = Fatal::Combat::CombatRules.flinch_check(cumulative_lp_lost_pct: pct, dice_engine: engine)
      assert res['required']
      assert_equal(res['roll'] > pct, res['passed'])
    end
    assert_equal 1, Fatal::AbilityDetails.agility_details(30)['brawling_attacks']
    assert_equal 2, Fatal::AbilityDetails.agility_details(144)['brawling_attacks']
    assert_equal 3, Fatal::AbilityDetails.agility_details(145)['brawling_attacks']
    assert_equal 6, Fatal::AbilityDetails.agility_details(300)['brawling_attacks']

    # Bash door outcomes across all 5 tiers + barred/buttressed/hinges modifiers.
    assert_equal 'shattered', Fatal::Combat::CombatRules.bash_door(weight_lbs: 400, sprint_speed: 100, wood: 'pine', thickness_inches: 1, dice_engine: engine)['outcome']
    assert_equal 'hinges_broken', Fatal::Combat::CombatRules.bash_door(weight_lbs: 250, sprint_speed: 80, wood: 'pine', thickness_inches: 1, dice_engine: engine)['outcome']
    assert_equal 'opened', Fatal::Combat::CombatRules.bash_door(weight_lbs: 189, sprint_speed: 72, wood: 'pine', thickness_inches: 1, dice_engine: engine)['outcome']
    assert_equal 'chipped', Fatal::Combat::CombatRules.bash_door(weight_lbs: 150, sprint_speed: 70, wood: 'pine', thickness_inches: 1, dice_engine: engine)['outcome']
    assert_equal 'chipped', Fatal::Combat::CombatRules.bash_door(weight_lbs: 189, sprint_speed: 72, wood: 'pine', thickness_inches: 1, barred: true, buttressed: true, hinges_on_basher_side: true, dice_engine: engine)['outcome']
    assert_equal 'no_effect', Fatal::Combat::CombatRules.bash_door(weight_lbs: 100, sprint_speed: 50, wood: 'pine', thickness_inches: 1, dice_engine: engine)['outcome']

    # Fumble table boundaries.
    assert_nil Fatal::Combat::CombatRules.resolve_fumble(0)
    assert_nil Fatal::Combat::CombatRules.resolve_fumble(101)
    { 1 => 'punished_by_the_gods', 2 => 'over_extension', 17 => 'over_extension',
      18 => 'under_extension', 33 => 'under_extension', 34 => 'loss_of_grip',
      49 => 'loss_of_grip', 50 => 'loss_of_balance', 65 => 'loss_of_balance',
      66 => 'environmental_cause', 84 => 'environmental_cause', 85 => 'armor_anomaly',
      100 => 'armor_anomaly' }.each do |roll, cause|
      assert_equal cause, Fatal::Combat::CombatRules.resolve_fumble(roll)['cause'], roll.to_s
    end

    # Minor upper_torso gore never returns breast trauma.
    minor = Fatal::Rules::Generator.new(random: Random.new(27)).generate(name: 'Kid', race: 'Human', gender: 'Female', age_years: 12)
    always_low = Object.new
    always_low.define_singleton_method(:roll) { |_expr| Struct.new(:total).new(3) }
    minor_res = Fatal::Combat::CombatRules.resolve_graphic_gore(character: minor, part: 'upper_torso', attack_type: 'hacking', dice_engine: always_low)
    assert_nil minor_res.row
    refute minor_res.adult_gated
  end
end
