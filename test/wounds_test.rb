# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class WoundsTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 25
    @character['skill_point_rolls'] = Array.new(25, 1)
    @character['occupation_percent_rolls'] = Array.new(25, 50)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
    @character['head_face_percent'] = 7
  end

  def test_limb_damage_is_capped_and_distal_parts_become_unusable
    max_life = Fatal::Vitality.life(@character)
    max_parts = Fatal::Vitality.body_parts(@character)
    injured = Fatal::Wounds.apply(@character, part: 'left_upper_arm', damage: max_parts['left_upper_arm'] + 10)
    state = Fatal::Wounds.state(injured)
    assert_equal max_life - max_parts['left_upper_arm'], state['life']
    assert_equal 0, state['parts']['left_upper_arm']
    assert_includes state['unusable'], 'left_lower_arm'
    assert_includes state['unusable'], 'left_hand'
    assert_equal max_parts['left_hand'], state['parts']['left_hand']
    refute @character.key?('wounds')
    assert_equal state, Fatal::Wounds.state(JSON.parse(JSON.generate(injured)))
    assert Fatal::Rules.validate!(injured)
    assert_includes Fatal::Sheet.render(injured, locale: :en), 'Unusable:'
    restored = Fatal::Wounds.undo_last(injured)
    assert_equal max_life, Fatal::Wounds.state(restored)['life']
    assert_equal 1, injured['wounds'].length
  end

  def test_vital_injury_death_unconsciousness_and_validation
    life = Fatal::Vitality.life(@character)
    unconscious = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    assert_equal 'unconscious', Fatal::Wounds.state(unconscious)['status']
    killed = Fatal::Wounds.apply(@character, part: 'head_face', damage: Fatal::Vitality.body_parts(@character)['head_face'])
    assert_equal 'dead', Fatal::Wounds.state(killed)['status']
    assert_raises(Fatal::Error) { Fatal::Wounds.apply(killed, part: 'groin', damage: 1) }
    invalid = @character.merge('wounds' => [{ 'part' => 'head_face', 'damage' => -1 }])
    assert_equal 'errors.invalid_wounds', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
    unresolved = @character.merge('head_face_percent' => nil, 'wounds' => [{ 'part' => 'head_face', 'damage' => 1 }])
    assert_nil Fatal::Wounds.state(unresolved)
    assert_includes Fatal::Sheet.render(unresolved, locale: :en), 'Current health is unresolved'
  end

  def test_damage_links_to_recorded_hit_once_and_undo_restores_eligibility
    attack = Fatal::AttackCheck.record(@character, zone: 'face', type: 'hacking', total: 100, natural: 15)
    injured = Fatal::Wounds.apply_attack(attack, index: 0, damage: 1)
    assert_equal({ 'part' => 'head_face', 'damage' => 1, 'attack_index' => 0,
                   'potential_bpp' => Fatal::Vitality.body_parts(attack)['head_face'] }, injured['wounds'].last)
    refute attack.key?('wounds')
    restored = JSON.parse(JSON.generate(injured))
    assert Fatal::Rules.validate!(restored)
    assert_equal Fatal::Vitality.life(@character) - 1, Fatal::Wounds.state(restored)['life']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Linked resolved damage: 1'
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(restored, index: 0, damage: 1) }
    undone = Fatal::Wounds.undo_last(restored)
    assert_equal 1, Fatal::Wounds.apply_attack(undone, index: 0, damage: 1)['wounds'].length
    wrong_part = restored.merge('wounds' => [restored['wounds'].first.merge('part' => 'groin')])
    assert_equal 'errors.invalid_wounds', assert_raises(Fatal::Error) { Fatal::Rules.validate!(wrong_part) }.key
    duplicate = restored.merge('wounds' => restored['wounds'] * 2)
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(duplicate) }
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(attack, index: -1, damage: 1) }
    miss = Fatal::AttackCheck.record(@character, zone: 'head', type: 'hacking', total: -100, natural: 15)
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(miss, index: 0, damage: 1) }
  end

  def test_anakim_weapon_immunity_requires_and_preserves_explicit_magic_status
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [95]
    attack = Fatal::AttackCheck.record(character, zone: 'groin', type: 'hacking', total: 100, natural: 15)
    assert_equal 'errors.weapon_magic_required', assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(attack, index: 0, damage: 2) }.key
    ordinary = Fatal::AttackCheck.choose_weapon_magic(attack, index: 0, choice: 'nonmagical')
    assert_equal 'errors.nonmagical_weapon_immunity', assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(ordinary, index: 0, damage: 2) }.key
    assert_equal Fatal::Wounds.state(attack), Fatal::Wounds.state(ordinary)
    magical = Fatal::AttackCheck.choose_weapon_magic(ordinary, index: 0, choice: 'magical')
    injured = Fatal::Wounds.apply_calculated_attack(magical, index: 0, damage: 2)
    assert_equal Fatal::Wounds.state(magical)['life'] - 2, Fatal::Wounds.state(injured)['life']
    restored = JSON.parse(JSON.generate(injured))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'magical', restored['attack_checks'][0]['weapon_magic']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Weapon: Magical.'
    assert_raises(Fatal::Error) { Fatal::AttackCheck.choose_weapon_magic(restored, index: 0, choice: 'nonmagical') }
    assert_nil Fatal::AttackCheck.choose_weapon_magic(magical, index: 0, choice: nil)['attack_checks'][0]['weapon_magic']
    assert_equal attack['attack_checks'][0]['total'], magical['attack_checks'][0]['total']
    assert_raises(Fatal::Error) { Fatal::AttackCheck.choose_weapon_magic(attack, index: 0, choice: 'invalid') }
    assert Fatal::Rules.validate!(attack)
  end

  def test_anakim_skull_resistance_preserves_input_and_explicit_rulings
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [73]
    character['anakim_head_bpp_backfill'] = [2]
    character['head_face_percent'] = 7
    head = Fatal::AttackCheck.record(character, zone: 'head', type: 'hacking', total: 100, natural: 15)
    assert_equal 'errors.head_rounding_required', assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(head, index: 0, damage: 3) }.key
    rounded = Fatal::Wounds.apply_attack(head, index: 0, damage: 3, head_rounding: 'ceil')
    assert_equal 2, rounded['wounds'].last['damage']
    assert_equal 3, rounded['wounds'].last.dig('head_resistance', 'input_damage')
    assert_equal Fatal::Wounds.state(head)['life'] - 2, Fatal::Wounds.state(rounded)['life']
    assert_includes Fatal::Sheet.render(rounded, locale: :en), 'Skull resistance applied to 3 damage'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(rounded)))
    zero = Fatal::Wounds.apply_attack(head, index: 0, damage: 1, head_rounding: 'truncate')
    assert_equal 0, zero['wounds'].last['damage']
    assert_equal Fatal::Wounds.state(head)['life'], Fatal::Wounds.state(zero)['life']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(zero)))
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(zero, index: 0, damage: 1, head_rounding: 'ceil') }
    assert_equal head['attack_checks'], Fatal::Wounds.undo_last(zero)['attack_checks']
    calculated = Fatal::Wounds.apply_calculated_attack(head, index: 0, damage: 4)
    assert_equal 2, calculated['wounds'].last['damage']
    assert_equal 4, calculated['wounds'].last.dig('armor_damage', 'raw_damage')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(calculated)))
    bad = calculated.merge('wounds' => [calculated['wounds'].last.merge('damage' => 3)])
    assert_equal 'errors.invalid_wounds', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }.key
    face = Fatal::AttackCheck.record(character, zone: 'face', type: 'pounding', total: 100, natural: 15)
    assert_equal 'errors.head_face_ruling_required', assert_raises(Fatal::Error) { Fatal::Wounds.apply_attack(face, index: 0, damage: 4) }.key
    assert_equal 4, Fatal::Wounds.apply_attack(face, index: 0, damage: 4, face_choice: false)['wounds'].last['damage']
    assert_equal 2, Fatal::Wounds.apply_attack(face, index: 0, damage: 4, face_choice: true)['wounds'].last['damage']
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    armored = Fatal::Inventory.replace(character, [helmet])
    armored = Fatal::AttackCheck.record(armored, zone: 'head', type: 'hacking', total: 100, natural: 15)
    error = assert_raises(Fatal::Error) do
      Fatal::Wounds.apply_calculated_attack(armored, index: 0, damage: 1, rounding: 'ceil', head_rounding: 'ceil')
    end
    assert_equal 'errors.head_armor_order_unresolved', error.key
    assert_equal 1, Fatal::Wounds.apply_attack(armored, index: 0, damage: 2)['wounds'].last['damage']
  end

  def test_severe_injuries_use_potential_at_time_of_attack
    part = 'left_upper_arm'
    potential = Fatal::Vitality.body_parts(@character)[part]
    %w[hacking pounding stabbing brawling].each do |type|
      attack = Fatal::AttackCheck.record(@character, zone: part, type: type, total: 100, natural: 15)
      at_limit = Fatal::Wounds.apply_attack(attack, index: 0, damage: potential)
      assert_empty Fatal::Wounds.state(at_limit)['severe']
      injured = Fatal::Wounds.apply_attack(attack, index: 0, damage: potential + 1)
      effect = Fatal::Wounds.state(injured)['severe'].first
      if type == 'brawling'
        assert_nil effect
        next
      end
      expected = { 'hacking' => 'dismembered', 'pounding' => 'fracture', 'stabbing' => 'impalement_pending' }.fetch(type)
      assert_equal expected, effect['effect']
      assert_equal potential, injured['wounds'].first['potential_bpp']
      restored = JSON.parse(JSON.generate(injured))
      assert_equal effect, Fatal::Wounds.state(restored)['severe'].first
      restored['abilities']['Physique']['Strength'] = 199
      assert_equal effect, Fatal::Wounds.state(restored)['severe'].first
      assert_empty Fatal::Wounds.state(Fatal::Wounds.undo_last(restored))['severe']
      old = restored.merge('wounds' => [restored['wounds'].first.reject { |key, _| key == 'potential_bpp' }])
      assert Fatal::Rules.validate!(old)
      assert_equal 'unresolved', Fatal::Wounds.state(old)['severe'].first['effect']
      invalid = restored.merge('wounds' => [restored['wounds'].first.merge('potential_bpp' => 0)])
      assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
    end
  end

  def test_leg_injury_limits_movement_and_preserves_manual_ruling
    part = 'left_foot'
    potential = Fatal::Vitality.body_parts(@character)[part]
    unknown = Fatal::Wounds.apply(@character, part: part, damage: potential)
    assert_equal 'unresolved', Fatal::Domain::Character.from(unknown).combat.injury_mobility
    assert_nil Fatal::Domain::Character.from(unknown).combat.injury_speed_limit
    assert_includes Fatal::Sheet.render(unknown, locale: :en), 'whether the limb is attached is unknown'
    attached = Fatal::Wounds.apply(@character, part: part, damage: potential, limb_state: 'attached')
    combat = Fatal::Domain::Character.from(attached).combat
    assert_equal 'walk', combat.injury_mobility
    adjusted = Fatal::Rules.adjusted_abilities(attached)
    agility = (adjusted['Dexterity']['Agility'] * Rational(1, 10)).truncate
    assert_equal agility, Fatal::Rules.effective_agility(attached)
    assert_equal agility, Fatal::Rules.effective_agility(attached, adjusted: adjusted)
    assert_equal Fatal::SkillModifier.for(agility), Fatal::SkillDefinition.catalog.fetch('balance').base_modifier(attached)
    assert_includes Fatal::Sheet.render(attached, locale: :en), 'Agility after leg injury:'
    assert_equal combat.movement_profile['walk'], combat.injury_speed_limit
    assert_equal combat.movement_profile['walk'], combat.injury_speed_limit(walking_stick: true)
    grown = JSON.parse(JSON.generate(attached))
    grown['abilities']['Physique']['Strength'] = 199
    assert_equal 0, Fatal::Wounds.state(grown)['parts'][part]
    assert_equal 'walk', Fatal::Domain::Character.from(grown).combat.injury_mobility
    assert_nil combat.injury_speed_limit(loaded: true)
    loaded = Fatal::Domain::Character.from(attached.merge('carried_weight' => 0)).combat
    assert_equal loaded.movement_profile['walk'], loaded.injury_speed_limit(loaded: true)
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    armored = Fatal::Inventory.replace(attached, [helmet])
    assert_nil Fatal::Rules.effective_agility(armored)
    ruling = %w[armor injury load]
    chosen = Fatal::Movement.choose_agility_order(armored, ruling)
    ruling[0] = 'modified'
    assert_equal %w[armor injury load], chosen['agility_order']
    expected = ((adjusted['Dexterity']['Agility'] - 1) * Rational(1, 10)).truncate
    assert_equal expected, Fatal::Rules.effective_agility(chosen)
    assert_equal expected, Fatal::Rules.effective_agility(chosen, adjusted: adjusted)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(chosen)))
    assert_includes Fatal::Sheet.render(chosen, locale: :en), 'Aedile Agility adjustment order:'
    assert_nil Fatal::Rules.effective_agility(Fatal::Movement.choose_agility_order(chosen, nil))
    assert_raises(Fatal::Error) { Fatal::Movement.choose_agility_order(chosen, %w[armor armor load]) }
    heavy = attached.merge('carried_weight' => Fatal::Strength.lifting(adjusted['Physique']['Strength'])['dead_lift'] * Rational(3, 5))
    assert_nil Fatal::Rules.effective_agility(heavy)
    detached = Fatal::Wounds.apply(@character, part: part, damage: potential, limb_state: 'dismembered')
    restored = JSON.parse(JSON.generate(detached))
    assert Fatal::Rules.validate!(restored)
    combat = Fatal::Domain::Character.from(restored).combat
    assert_equal 'crawl', combat.injury_mobility
    assert_equal combat.movement_profile['hands_knees'], combat.injury_speed_limit
    assert_equal combat.movement_profile['prone'], combat.injury_speed_limit(crawl_style: 'prone')
    assert_equal combat.movement_profile['walk'], combat.injury_speed_limit(walking_stick: true)
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'ограничивает движение без помощи ползанием'
    assert_raises(Fatal::Error) { Fatal::Wounds.apply(@character, part: 'groin', damage: 1, limb_state: 'attached') }
    assert_raises(Fatal::Error) { Fatal::Wounds.apply(@character, part: part, damage: potential - 1, limb_state: 'attached') } if potential > 1
    arm = Fatal::Wounds.apply(@character, part: 'left_hand', damage: 1)
    refute_nil Fatal::Rules.effective_agility(arm)
  end

  def test_linked_leg_attacks_distinguish_attached_and_detached
    part = 'left_lower_leg'
    potential = Fatal::Vitality.body_parts(@character)[part]
    hit = Fatal::AttackCheck.record(@character, zone: part, type: 'hacking', total: 100, natural: 15)
    attached = Fatal::Wounds.apply_attack(hit, index: 0, damage: potential)
    detached = Fatal::Wounds.apply_attack(hit, index: 0, damage: potential + 1)
    assert_equal 'walk', Fatal::Domain::Character.from(attached).combat.injury_mobility
    assert_equal 'crawl', Fatal::Domain::Character.from(detached).combat.injury_mobility
    legacy = detached.merge('wounds' => [detached['wounds'].first.reject { |key, _| key == 'potential_bpp' }])
    assert_equal 'unresolved', Fatal::Domain::Character.from(legacy).combat.injury_mobility
    assert_nil Fatal::Rules.effective_agility(attached)
    %w[once per_leg per_part].zip([Rational(1, 10), Rational(1, 10), Rational(1, 100)]).each do |choice, factor|
      ruled = Fatal::Wounds.choose_agility_stacking(attached, choice)
      assert_equal factor, Fatal::Wounds.agility_factor(ruled)
      agility = Fatal::Rules.adjusted_abilities(ruled)['Dexterity']['Agility']
      assert_equal (agility * factor).truncate, Fatal::Rules.effective_agility(ruled)
      assert Fatal::Rules.validate!(JSON.parse(JSON.generate(ruled)))
      assert_equal attached['wounds'], ruled['wounds']
    end
    two_legs = Fatal::Wounds.apply(attached, part: 'right_foot', damage: Fatal::Vitality.body_parts(attached)['right_foot'])
    assert_nil Fatal::Rules.effective_agility(two_legs)
    assert_equal Rational(1, 100), Fatal::Wounds.agility_factor(Fatal::Wounds.choose_agility_stacking(two_legs, 'per_leg'))
    assert_equal Rational(1, 1000), Fatal::Wounds.agility_factor(Fatal::Wounds.choose_agility_stacking(two_legs, 'per_part'))
    assert_raises(Fatal::Error) { Fatal::Wounds.choose_agility_stacking(attached, 'invalid') }
    ruled = Fatal::Wounds.choose_agility_stacking(attached, 'once')
    assert_nil Fatal::Rules.effective_agility(Fatal::Wounds.choose_agility_stacking(ruled, nil))
  end

  def test_vital_zero_bpp_anakim92_bleedout_chain_and_nonfinite_risks
    # Zero BPP on head/torso kills immediately.
    %w[head_face upper_torso lower_torso].each do |vital|
      potential = Fatal::Vitality.body_parts(@character).fetch(vital)
      dead = Fatal::Wounds.apply(@character, part: vital, damage: potential)
      assert_equal 0, Fatal::Wounds.state(dead).fetch('parts').fetch(vital)
      assert_equal 'dead', Fatal::Wounds.state(dead).fetch('status')
    end

    # Anakim trait 92 doubles daily natural healing (20% for young_adult instead of 10%).
    anakim = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: 'An', race: 'Anakim', gender: 'Male', age_years: 25)
    anakim['version'] = 31
    anakim['anakim_traits'] = [92]
    injured_a = Fatal::Wounds.apply(anakim, part: 'groin', damage: 20)
    healed_a = Fatal::Wounds.heal(injured_a, days: 1)
    assert_equal 0, healed_a.fetch('natural_healing').last.fetch('healing_trait_index')
    expected_life = [Fatal::Wounds.state(injured_a)['life'] + Rational(Fatal::Vitality.life(anakim) * 20, 100), Fatal::Vitality.life(anakim)].min
    assert_equal expected_life, Fatal::Wounds.state(healed_a)['life']

    # 20% LP unconscious boundary, 14 initial / 25 retry stabilization, bleedout round 20 order, undo chain.
    life = Fatal::Vitality.life(@character)
    exact_20 = Fatal::Wounds.apply(@character, part: 'groin', damage: life - (life / 5))
    assert_equal 'unconscious', Fatal::Wounds.state(exact_20)['status']
    if life % 5 == 0
      above_20 = Fatal::Wounds.apply(@character, part: 'groin', damage: life - (life / 5) - 1)
      assert_equal 'above_threshold', Fatal::Wounds.state(above_20)['status']
    end

    # Fixed modifier=0 health character for deterministic 14 / 25 / coma checks.
    mod = Fatal::Rules.domain_for(exact_20).abilities.skill_modifier('Physique', 'Health')
    need_14 = [[14 - mod, 3].max, 30].min
    make_roll = ->(sum) {
      d1 = [sum / 3, 1].max.clamp(1, 10)
      d2 = [(sum - d1) / 2, 1].max.clamp(1, 10)
      d3 = sum - d1 - d2
      if (1..10).cover?(d3)
        rng = Object.new
        vals = [d1, d2, d3]
        rng.define_singleton_method(:rand) { |_r| vals.shift }
        rng
      end
    }
    if (rng14 = make_roll.call(need_14))
      st14 = Fatal::Wounds.record_stabilization(exact_20, random: rng14)
      assert_equal 'stabilized', Fatal::Wounds.stabilization(st14)['initial_outcome']
    end

    one = Object.new
    one.define_singleton_method(:rand) { |_r| 1 }
    failed = Fatal::Wounds.record_stabilization(exact_20, random: one)
    assert Fatal::Wounds.stabilization(failed)['coma']
    assert_equal 'failed', Fatal::Wounds.stabilization(failed)['initial_outcome'] unless mod >= 11
    unless Fatal::Wounds.stabilization(failed)['outcome'] == 'stabilized'
      with_interval = Fatal::Wounds.roll_bleeding_interval(failed, random: one)
      assert_equal 'errors.undo_bleeding_interval_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization(with_interval) }.key
      retried = with_interval
      19.times { retried = Fatal::Wounds.retry_stabilization(retried, random: one) }
      assert_equal 'errors.bleeding_order_required', assert_raises(Fatal::Error) { Fatal::Wounds.retry_stabilization(retried, random: one) }.key
      before_loss = Fatal::Wounds.retry_stabilization(retried, random: one, bleeding_order: 'before')
      assert_equal Fatal::Wounds.state(exact_20)['life'] - 1, Fatal::Wounds.state(before_loss)['life']
      undone_retry = Fatal::Wounds.undo_stabilization_retry(before_loss)
      assert_equal 'errors.undo_bleeding_loss_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization_retry(undone_retry) }.key if undone_retry['wounds'].last['stabilization']['retries'].length < 20
      undone_loss = Fatal::Wounds.undo_bleeding_loss(undone_retry)
      assert_equal Fatal::Wounds.state(exact_20)['life'], Fatal::Wounds.state(undone_loss)['life']
    end

    # Non-finite and Complex values return nil / 0.0 safely.
    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(1, 2)].each do |bad|
      assert_nil Fatal::Wounds.continual_bleeding_chance(damage: bad, potential_bpp: 10)
      assert_nil Fatal::Wounds.continual_bleeding_chance(damage: 5, potential_bpp: bad)
      assert_equal 0.0, Fatal::Wounds.infection_risks(attack_type: 'hacking', damage: bad, potential_bpp: 10)['gangrene_percent']
      assert_equal 0.0, Fatal::Wounds.infection_risks(attack_type: 'hacking', damage: 5, potential_bpp: bad)['gangrene_percent']
    end
  end
end
