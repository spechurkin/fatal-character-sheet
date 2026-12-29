# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class InitiativeTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 25
    @character['skill_point_rolls'] = Array.new(25, 1)
    @character['occupation_percent_rolls'] = Array.new(25, 50)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
    @random = Object.new
    @random.define_singleton_method(:rand) { |range| raise unless range == (1..100); 40 }
  end

  def record(**overrides)
    choices = { mode: 'individual', attack_kind: 'melee', first_attack: true, delivery_penalty: 5,
                sprint_percent: 25, reach_rule: 'corebook', reach: nil }
    Fatal::Initiative.record(@character, **choices.merge(overrides), random: @random)
  end

  def test_melee_catalog_contains_book_measurements_and_ranges
    catalog = Fatal::WeaponTraining.melee_catalog
    assert_equal 59, catalog.size
    assert catalog.values.all? { |weapon| weapon.key?('size_inches_rule') && weapon.key?('swing_distribution_percent') && weapon.key?('swing_fulcrum_range') }
    assert_equal ['24+12', 80, [10, 60]], catalog.fetch('flail_horse_two_balls').values_at('size_inches_rule', 'swing_distribution_percent', 'swing_fulcrum_range')
    assert_equal ['11-18', nil, nil], catalog.fetch('dagger_double').values_at('size_inches_rule', 'swing_distribution_percent', 'swing_fulcrum_range')
    assert_equal ['>95', 85, [5, 90]], catalog.fetch('polearm_bill').values_at('size_inches_rule', 'swing_distribution_percent', 'swing_fulcrum_range')
  end

  def test_catalog_choice_is_saved_and_validated_without_retroactive_rerolls
    parameters = { 'motion' => 'swing', 'weapon_class' => 'A', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 15, 'weight_hundredths' => 200, 'distribution_percent' => 80,
                   'fulcrum' => 10, 'rounding' => 'truncate' }
    saved = record(melee_parameters: parameters, melee_weapon_id: 'axe_hand_melee')
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'axe_hand_melee', restored['initiative_checks'][0]['melee_weapon_id']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Melee weapon:'
    revised = Fatal::Initiative.revise(restored, index: 0, mode: 'individual', attack_kind: 'melee', first_attack: true,
                                       delivery_penalty: 5, sprint_percent: 30, reach_rule: 'corebook', reach: nil)
    assert_equal 'axe_hand_melee', revised['initiative_checks'][0]['melee_weapon_id']
    assert_equal 40, revised['initiative_checks'][0]['roll']
    assert_raises(Fatal::Error) { record(melee_parameters: parameters.merge('fulcrum' => 9), melee_weapon_id: 'axe_hand_melee') }
    assert_raises(Fatal::Error) { record(melee_parameters: parameters.merge('size_inches' => 16), melee_weapon_id: 'axe_hand_melee') }
    assert_raises(Fatal::Error) { record(melee_parameters: parameters.merge('weight_hundredths' => 201), melee_weapon_id: 'axe_hand_melee') }
    assert Fatal::Initiative.size_allowed?('11-18', 11)
    assert Fatal::Initiative.size_allowed?('11-18', 18)
    refute Fatal::Initiative.size_allowed?('>95', 95)
    assert Fatal::Initiative.size_allowed?('>95', 96)
    assert Fatal::Initiative.size_allowed?('24+12', 36)
    refute Fatal::Initiative.size_allowed?('<156', 156)
    # Existing saved choices remain readable if the source catalog is later corrected.
    restored['initiative_checks'][0]['melee_parameters']['fulcrum'] = 1
    assert Fatal::Rules.validate!(restored)
  end

  def test_melee_delivery_parameters_survive_reload_and_revise
    parameters = { 'motion' => 'swing', 'weapon_class' => 'S', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 36, 'weight_hundredths' => 10, 'distribution_percent' => 80,
                   'fulcrum' => 10, 'rounding' => 'truncate' }
    saved = record(delivery_penalty: nil, melee_parameters: parameters)
    parameters['fulcrum'] = 100
    restored = JSON.parse(JSON.generate(saved))
    entry = restored.fetch('initiative_checks').last
    assert_equal 10, entry.fetch('melee_parameters').fetch('fulcrum')
    assert Fatal::Rules.validate!(restored)
    domain = Fatal::Rules.domain_for(restored)
    expected = Fatal::MeleeDelivery.calculate(entry['melee_parameters'], strength: domain.abilities.score('Physique', 'Strength'),
                                              agility: domain.abilities.effective_agility,
                                              height_inches: domain.anatomy.current_body.fetch('height_inches'))
    refute_nil expected.delivery
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Melee calculation: resolved'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Расчёт оружия: рассчитано'
    assert_equal expected.delivery, Fatal::Initiative.result(restored, entry)['delivery']
    revised = Fatal::Initiative.revise(restored, index: 0, mode: 'individual', attack_kind: 'melee', first_attack: true,
                                       delivery_penalty: nil, sprint_percent: 25, reach_rule: 'corebook', reach: nil)
    assert_equal entry, revised['initiative_checks'].last
    assert_equal 40, revised['initiative_checks'].last['roll']
  end

  def test_individual_initiative_keeps_roll_and_recalculates_derived_values
    saved = record
    entry = saved.fetch('initiative_checks').last
    result = Fatal::Initiative.result(saved, entry)
    reaction = Fatal::CombatProfile.reaction_modifier(saved)
    breadth = Fatal::Rules.domain_for(saved).anatomy.breadth
    assert_equal 40 + reaction + breadth - 5 - 20, result['total']
    assert_equal 20, result['movement']
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Initiative (Individual): roll 40'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Инициатива (Личный): бросок 40'
    restored['body']['height_inches'] += 12
    assert_equal result['total'] + 6, Fatal::Initiative.result(restored, restored['initiative_checks'].last)['total']
    assert_equal 40, restored['initiative_checks'].last['roll']
    assert_empty Fatal::Initiative.undo(saved)['initiative_checks']
    refute @character.key?('initiative_checks')
  end

  def test_reach_conflict_group_mode_and_missing_values
    undecided = record(reach_rule: nil)
    assert_nil Fatal::Initiative.result(undecided, undecided['initiative_checks'].last)['total']
    revised = Fatal::Initiative.revise(undecided, index: 0, mode: 'individual', attack_kind: 'melee', first_attack: true,
                                       delivery_penalty: 5, sprint_percent: 25, reach_rule: 'sheet', reach: 6)
    assert_equal 40, revised['initiative_checks'][0]['roll']
    refute_nil Fatal::Initiative.result(revised, revised['initiative_checks'].last)['total']
    assert_nil undecided['initiative_checks'][0]['reach_rule']
    sheet = record(reach_rule: 'sheet', reach: 6)
    core = record
    assert_equal Fatal::Initiative.result(core, core['initiative_checks'].last)['total'] + 6,
                 Fatal::Initiative.result(sheet, sheet['initiative_checks'].last)['total']
    later = record(first_attack: false, reach_rule: 'sheet', reach: 6)
    assert_equal 0, Fatal::Initiative.result(later, later['initiative_checks'].last)['breadth']
    group = record(mode: 'group', delivery_penalty: nil, sprint_percent: nil, reach_rule: nil)
    assert_equal 40, Fatal::Initiative.result(group, group['initiative_checks'].last)['total']
    unarmed = record(attack_kind: 'unarmed', delivery_penalty: nil, sprint_percent: 0, reach_rule: nil)
    assert_equal 40 + Fatal::CombatProfile.reaction_modifier(unarmed), Fatal::Initiative.result(unarmed, unarmed['initiative_checks'].last)['total']
    missing = record(attack_kind: 'missile', delivery_penalty: nil)
    assert_nil Fatal::Initiative.result(missing, missing['initiative_checks'].last)['total']
  end

  def test_invalid_choices_do_not_roll_and_legacy_saves_remain_readable
    random = Object.new
    random.define_singleton_method(:rand) { |_range| raise 'should not roll' }
    error = assert_raises(Fatal::Error) do
      Fatal::Initiative.record(@character, mode: 'individual', attack_kind: 'melee', first_attack: true,
                               delivery_penalty: 'invalid', sprint_percent: 0, reach_rule: nil, reach: nil, random: random)
    end
    assert_equal 'errors.invalid_initiative', error.key
    bad = record.merge('initiative_checks' => [{ 'roll' => 101 }])
    assert_equal 'errors.invalid_initiative', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }.key
    assert Fatal::Rules.validate!(@character)
  end

  def test_missile_catalog_penalty_and_signed_manual_override
    selected = record(attack_kind: 'missile', delivery_penalty: nil, sprint_percent: 0, weapon_id: 'missile_shortbow')
    entry = selected['initiative_checks'].last
    result = Fatal::Initiative.result(selected, entry)
    assert_equal 20, result['delivery']
    assert_equal 40 + Fatal::CombatProfile.reaction_modifier(selected) - 20, result['total']
    assert_includes Fatal::Sheet.render(selected, locale: :en), 'Missile weapon: Shortbow.'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(selected)))
    revised = Fatal::Initiative.revise(selected, index: 0, mode: 'individual', attack_kind: 'missile', first_attack: false,
                                       delivery_penalty: nil, sprint_percent: 10, reach_rule: nil, reach: nil)
    assert_equal 'missile_shortbow', revised['initiative_checks'][0]['weapon_id']
    assert_equal 40, revised['initiative_checks'][0]['roll']
    manual = record(attack_kind: 'missile', delivery_penalty: -3, sprint_percent: 0, weapon_id: 'missile_shortbow')
    assert_equal(-3, Fatal::Initiative.result(manual, manual['initiative_checks'].last)['delivery'])
    assert_equal 40 + Fatal::CombatProfile.reaction_modifier(manual) + 3,
                 Fatal::Initiative.result(manual, manual['initiative_checks'].last)['total']
    ammunition = record(attack_kind: 'missile', delivery_penalty: nil, weapon_id: 'missile_arrows_12')
    assert_nil Fatal::Initiative.result(ammunition, ammunition['initiative_checks'].last)['total']
    assert_raises(Fatal::Error) { record(weapon_id: 'missing_weapon') }
  end

  def test_missile_penalties_match_source_tables
    expected = { 'missile_arrows_12' => nil, 'missile_hatchet' => 20, 'missile_bolas' => 20, 'missile_bolts_20' => nil,
                 'missile_boomerang' => 10, 'missile_bottle' => 10, 'missile_oil_bottle' => 20, 'missile_shortbow' => 20,
                 'missile_longbow' => 30, 'missile_cleaver' => 10, 'missile_hand_crossbow' => 70,
                 'missile_wheel_crossbow' => 100, 'missile_dagger' => 10, 'missile_dart' => 5, 'missile_flask' => 10,
                 'missile_oil_flask' => 10, 'missile_tool_hammer' => 20, 'missile_war_hammer' => 20,
                 'missile_grappling_hook' => 40, 'missile_hurlbat' => 40, 'missile_javelin' => 20,
                 'missile_hunting_knife' => 10, 'missile_throwing_knife' => 5, 'missile_weighted_net' => 100,
                 'missile_pilum' => 10, 'missile_rock' => 10, 'missile_sling' => 5, 'missile_medium_spear' => 30,
                 'missile_vial' => 5 }
    catalog = Fatal::WeaponTraining.missile_catalog
    assert_equal expected.keys.sort, catalog.keys.sort
    expected.each do |id, penalty|
      actual = catalog.fetch(id).fetch('delivery_penalty')
      penalty.nil? ? assert_nil(actual, id) : assert_equal(penalty, actual, id)
      assert_includes [440, 441], catalog.fetch(id).fetch('source_page')
    end
  end

  def test_nil_melee_result_returns_unresolved_instead_of_crashing
    parameters = { 'motion' => 'swing', 'weapon_class' => 'S', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 36, 'weight_hundredths' => 10, 'distribution_percent' => 80,
                   'fulcrum' => 10, 'rounding' => 'truncate' }
    saved = record(delivery_penalty: nil, melee_parameters: parameters)
    orig = Fatal::Initiative.method(:melee_result)
    Fatal::Initiative.define_singleton_method(:melee_result) { |_domain, _entry| nil }
    begin
      res = Fatal::Initiative.result(saved, saved['initiative_checks'].last)
      assert_nil res['delivery']
      assert_nil res['total']
    ensure
      Fatal::Initiative.define_singleton_method(:melee_result, orig)
    end
  end
end
