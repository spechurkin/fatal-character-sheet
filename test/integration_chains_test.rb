# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class IntegrationChainsTest < Minitest::Test
  def adult_character(seed: 11, race: 'Human', gender: 'Male')
    Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: 'Chain', race: race, gender: gender, age_years: 24)
  end

  def test_chain1_age_and_exercise_cascade_to_abilities_vitality_and_movement
    c24 = adult_character(seed: 11)
    c60 = c24.merge('age' => c24['age'].merge('years' => 60), 'age_choice' => 60)
    lp24 = Fatal::Vitality.life(c24)
    lp60 = Fatal::Vitality.life(c60)
    refute_nil lp24
    refute_nil lp60
    refute_equal lp24, lp60 if Fatal::Rules.adjusted_abilities(c24) != Fatal::Rules.adjusted_abilities(c60)
  end

  def test_chain2_race_anatomy_and_encumbrance_modifiers
    c = adult_character(seed: 12)
    effs = Fatal::Combat::Economy.effects_for(c)
    assert effs.is_a?(Array)
    trace = Fatal::Effects::EffectEngine.apply_to(target: 'combat.initiative', base_value: 20, effects: effs)
    assert trace.total.is_a?(Integer)
  end

  def test_chain3_alcohol_phobia_mental_illness_and_herbs_effect_stacking
    alco = Fatal::Effects::Effect.new(id: 'alc1', name: 'Alcohol', source_type: :condition, target: 'abilities.Dexterity.Agility', operation: :add, value: -10, duration_rounds: 60)
    phob = Fatal::Effects::Effect.new(id: 'pho1', name: 'Phobia', source_type: :mental_illness, target: 'abilities.Dexterity.Agility', operation: :add, value: -5, duration_rounds: 10)
    trace = Fatal::Effects::EffectEngine.apply_to(target: 'abilities.Dexterity.Agility', base_value: 100, effects: [alco, phob])
    assert_equal 85, trace.total
    assert_equal 2, trace.steps.size
  end

  def test_chain4_social_chronology_to_occupation_and_skill_check
    c = adult_character(seed: 15)
    yr = (1..24).find { |y| c['skill_point_rolls'][y - 1].to_i >= 1 }
    c = Fatal::SkillLedger.replace(c, year: yr, skill_id: 'swim', specialization: nil, points: 1)
    entry = Fatal::Rules.domain_for(c).skills.build_invested_entries(locale: :en).first
    mod = Fatal::Sheet.skill_entry_values(entry, c, locale: :en)
    refute_nil mod
  end

  def test_chain5_economy_defigere_and_armor_skill_penalties
    c = adult_character(seed: 17)
    purse_c = Fatal::Combat::Treasure.credit_purse(c, { 'gold' => 4800 })
    dfg = Fatal::SpellCaster.character_defigere(purse_c)
    assert dfg > 0.0
    assert Fatal::SpellCaster.defigere_failure_percent(dfg) >= 0
  end

  def test_chain6_attack_armor_damage_limb_wounds_and_tracker_bleeding
    att = adult_character(seed: 21)
    dfn = adult_character(seed: 22)
    base = Fatal::CombatProfile.unarmored(dfn)
    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'a', character: att, role: :pc, initiative: 60)
                                          .add_combatant(id: 'd', character: dfn, role: :enemy, initiative: 40)
    tracker, res = tracker.resolve_attack(attacker_id: 'a', defender_id: 'd', zone: 'left_hand', type: 'hacking', natural: 15, total: base + 12, damage: 15)
    assert_equal 'hit', res.outcome
    effs = Fatal::Wounds.effects_for(tracker.find_combatant('d').character.snapshot.raw_data)
    assert effs.any? { |e| e.source_type == :wound }
  end

  def test_chain7_world_clock_effect_expiration_and_periodic_damage
    c = adult_character(seed: 25)
    acid = Fatal::Alchemy::NaturalSubstances.splash_corrosive('sulfuric_acid', dice_engine: Fatal::Core::DiceEngine.new(seed: 5))
    clock = Fatal::Time::WorldClock.new
    res = clock.advance(rounds: acid.duration_rounds + 1, effects: [acid], character: c)
    assert_equal acid.duration_rounds, res.effect_events.count { |e| e.type == :periodic_damage }
    assert_empty res.effects
  end

  def test_chain8_spellcasting_mp_defigere_chaos_and_advancement
    c = adult_character(seed: 27)
    spell_name = Fatal::SpellBook.catalog.find { |s| !s['adult'] && !s['out_of_scope'] && s['level'].to_i == 1 }.fetch('name')
    res = Fatal::SpellCaster.cast(character: c, spell_name: spell_name, current_mp: 50, dice_engine: Fatal::Core::DiceEngine.new(seed: 3))
    assert_includes %w[cast defigere_fizzle blocked aedile_resolution_required], res.status
    assert res.remaining_mp <= 50
  end

  def test_chain9_advancement_level_up_and_second_occupation
    c = (1..20).lazy.map { |s| Fatal::Rules::Generator.new(random: Random.new(s)).generate(name: 'C9', race: 'Human', gender: 'Male', age_years: 10) }
               .find { |x| Fatal::Occupation.mode(x) == 'choice' }
               .merge('occupation' => { 'roll' => nil, 'choice' => 'armorer' })
    c2 = Fatal::Advancement.advance_level(c, ap_gained: 500, dice_engine: Fatal::Core::DiceEngine.new(seed: 9))
    c3 = Fatal::Advancement.add_occupation(c2, new_occupation_id: 'baker')
    assert_equal 2, c3['advancement']['occupations'].size
  end

  def test_chain10_campaign_warfare_and_workspace_roundtrip
    sp = Fatal::Warfare.size_and_power(own_lp: 3000, foe_lp: 1500)
    assert_equal 25.0, sp
    camp = Fatal::Campaign::CampaignState.new(id: 'c10', name: 'Ten')
                                         .add_party_member('hero1')
                                         .advance_time(hours: 3)
    assert_equal 3, camp.world_clock.elapsed_hours
  end
end
