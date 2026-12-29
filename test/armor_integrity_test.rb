# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class ArmorIntegrityTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    @character = Fatal::Inventory.replace(@character, [@helmet])
  end

  def attack(total)
    Fatal::AttackCheck.record(@character, zone: 'head', type: 'hacking', total: total, natural: 15)
  end

  def test_armor_strike_records_damage_and_destroyed_armor_stops_protecting
    base = Fatal::CombatProfile.unarmored(@character)
    recorded = attack(base + 1)
    assert_equal 'armor', recorded['attack_checks'].last['outcome']
    damaged = Fatal::ArmorIntegrity.apply(recorded, attack_index: 0, item_index: 0, damage: 30)
    assert_equal 25, damaged['inventory'][0]['integrity_damage']
    assert_equal 30, damaged['attack_checks'][0]['armor_integrity']['damage']
    assert_nil Fatal::Armor.zonal_protection(damaged)
    refute Fatal::Armor.worn?(damaged)
    restored = JSON.parse(JSON.generate(damaged))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Armor destroyed'
    assert_raises(Fatal::Error) { Fatal::ArmorIntegrity.apply(restored, attack_index: 0, item_index: 0, damage: 1) }
    assert_raises(Fatal::Error) { Fatal::AttackCheck.undo_last(restored) }
    undone = Fatal::ArmorIntegrity.undo(restored, attack_index: 0)
    assert_equal 0, undone['inventory'][0]['integrity_damage']
    assert Fatal::Armor.worn?(undone)
    refute undone['attack_checks'][0].key?('armor_integrity')
  end

  def test_armor_strike_can_roll_weapon_damage
    attacker = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: 'Human', gender: 'Male')
    parameters = { 'motion' => 'swing', 'weapon_class' => 'A', 'hands' => 1, 'preferred_hands' => nil,
                   'size_inches' => 15, 'weight_hundredths' => 200, 'distribution_percent' => 80,
                   'fulcrum' => 10, 'rounding' => nil }
    attacker = Fatal::Initiative.record(attacker, mode: 'individual', attack_kind: 'melee', first_attack: false,
                                        delivery_penalty: nil, sprint_percent: 0, reach_rule: 'corebook', reach: nil,
                                        melee_weapon_id: 'axe_hand_melee', melee_parameters: parameters)
    base = Fatal::CombatProfile.unarmored(@character)
    recorded = Fatal::AttackCheck.record(@character, zone: 'head', type: 'hacking', total: base + 1, natural: 15,
                                         attacker: attacker, initiative_index: 0)
    assert_equal 'armor', recorded['attack_checks'].last['outcome']
    rolled = Fatal::AttackCheck.roll_weapon_damage(recorded, index: 0, random: Random.new(2))
    assert_equal 1, rolled['attack_checks'].last['weapon_damage_dice'].length
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(rolled)))
  end

  def test_hit_also_damages_armor_and_stack_is_not_silently_split
    recorded = attack(100)
    assert_equal 'hit', recorded['attack_checks'].last['outcome']
    damaged = Fatal::ArmorIntegrity.apply(recorded, attack_index: 0, item_index: 0, damage: 4)
    assert_equal 4, damaged['inventory'][0]['integrity_damage']
    refute_nil Fatal::Armor.zonal_protection(damaged)
    stacked = Fatal::Inventory.replace(recorded, [@helmet.merge('quantity' => 2)])
    assert_raises(Fatal::Error) { Fatal::ArmorIntegrity.apply(stacked, attack_index: 0, item_index: 0, damage: 4) }
    assert_raises(Fatal::Error) { Fatal::ArmorIntegrity.apply(recorded, attack_index: 0, item_index: 0, damage: 0) }
  end
end
