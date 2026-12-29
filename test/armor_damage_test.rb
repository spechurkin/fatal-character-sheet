# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class ArmorDamageTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 25
    @character['skill_point_rolls'] = Array.new(25, 1)
    @character['occupation_percent_rolls'] = Array.new(25, 50)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
  end

  def test_catalog_rows_are_source_tagged_and_reference_known_armor
    types = %w[brawling hacking pounding stabbing burning freezing electrocution corrosion sonic wind]
    Fatal::ArmorDamage.catalog.each do |id, row|
      assert Fatal::Armor.catalog.key?(id)
      assert_equal 479, row['source_page']
      assert_equal 480, row['additional_source_page']
      assert_equal types.sort, row['modifiers'].keys.sort
      assert row['modifiers'].values.all? { |value| value.nil? || (value.is_a?(Integer) && (-100..100).cover?(value)) }
    end
    assert_equal [-50, -50, -30, -20], Fatal::ArmorDamage.catalog['armor_chainmail_hauberk_4']['modifiers'].values_at(*types.first(4))
    assert_equal [-40, -30, -20, -10], Fatal::ArmorDamage.catalog['armor_leather']['modifiers'].values_at(*types.first(4))
  end

  def attack(character, zone: 'head', type: 'hacking', shield_applies: false)
    Fatal::AttackCheck.record(character, zone: zone, type: type, total: 100, natural: 15,
                              shield_applies: shield_applies)['attack_checks'].last
  end

  def test_single_armor_fraction_and_explicit_rounding
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    character = Fatal::Inventory.replace(@character, [helmet])
    hit = attack(character)
    assert_equal ['armor_helm_great'], hit['armor_layers']
    assert_equal 4, Fatal::ArmorDamage.calculate(attack: hit, damage: 10).rounded
    fraction = Fatal::ArmorDamage.calculate(attack: hit, damage: 1)
    assert_equal Rational(2, 5), fraction.exact
    assert_equal 'rounding_required', fraction.status
    assert_equal 0, Fatal::ArmorDamage.calculate(attack: hit, damage: 1, rounding: 'truncate').rounded
    assert_equal 1, Fatal::ArmorDamage.calculate(attack: hit, damage: 1, rounding: 'ceil').rounded
    assert_equal 10, Fatal::ArmorDamage.calculate(attack: attack(@character), damage: 10).rounded
  end

  def test_layer_choice_is_explicit_and_snapshot_survives_equipment_changes
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    shield = { 'name' => 'Buckler', 'catalog_id' => 'armor_buckler_steel', 'quantity' => 1, 'weight' => 3,
               'equipped' => true, 'equipped_side' => 'left', 'shield_target' => 'head', 'shield_mode' => 'additional' }
    character = Fatal::Inventory.replace(@character, [helmet, shield])
    hit = attack(character, shield_applies: true)
    assert_equal %w[armor_helm_great armor_buckler_steel], hit['armor_layers']
    assert_equal 'stacking_required', Fatal::ArmorDamage.calculate(attack: hit, damage: 100).status
    assert_equal 16, Fatal::ArmorDamage.calculate(attack: hit, damage: 100, stacking: 'sequential').rounded
    assert_equal 'negative_factor', Fatal::ArmorDamage.calculate(attack: hit, damage: 100, stacking: 'additive').status
    assert_equal ['armor_helm_great'], attack(character, shield_applies: false)['armor_layers']
    assert_equal hit, JSON.parse(JSON.generate(hit))
    without_helmet = Fatal::Inventory.replace(character, [shield])
    assert_equal 16, Fatal::ArmorDamage.calculate(attack: hit, damage: 100, stacking: 'sequential').rounded
    refute_equal hit['armor_layers'], attack(without_helmet, shield_applies: true)['armor_layers']
  end

  def test_missing_rows_dashes_and_old_attacks_are_unresolved
    shoe = { 'name' => 'Shoes', 'catalog_id' => 'armor_shoes', 'quantity' => 1, 'weight' => 2, 'equipped' => true }
    hit = attack(Fatal::Inventory.replace(@character, [shoe]), zone: 'left_foot')
    assert_equal 'unknown_modifier', Fatal::ArmorDamage.calculate(attack: hit, damage: 10).status
    legacy = attack(@character).reject { |key, _| key == 'armor_layers' }
    assert Fatal::AttackCheck.valid_history?([legacy])
    assert_equal 'unknown_armor', Fatal::ArmorDamage.calculate(attack: legacy, damage: 10).status
    assert_nil Fatal::ArmorDamage.catalog.fetch('armor_gambeson').fetch('modifiers')['stabbing']
    assert_nil Fatal::ArmorDamage.catalog.fetch('armor_chainmail_breastplate').fetch('modifiers')['hacking']
  end

  def test_calculated_damage_is_saved_with_trace_and_can_be_undone
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    character = Fatal::Inventory.replace(@character, [helmet])
    character['head_face_percent'] = 7
    character = Fatal::AttackCheck.record(character, zone: 'head', type: 'hacking', total: 100, natural: 15)
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_calculated_attack(character, index: 0, damage: 1) }
    injured = Fatal::Wounds.apply_calculated_attack(character, index: 0, damage: 5)
    wound = injured['wounds'].last
    assert_equal 2, wound['damage']
    assert_equal({ 'raw_damage' => 5, 'modifiers' => [-60], 'stacking' => nil, 'rounding' => nil }, wound['armor_damage'])
    restored = JSON.parse(JSON.generate(injured))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Before armor: 5; armor adjustments: -60%'
    assert_equal Fatal::Wounds.state(injured), Fatal::Wounds.state(restored)
    assert_raises(Fatal::Error) { Fatal::Wounds.apply_calculated_attack(restored, index: 0, damage: 5) }
    damaged_data = restored['wounds'].last.merge('damage' => 3)
    invalid = restored.merge('wounds' => [damaged_data])
    assert_equal 'errors.invalid_wounds', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
    assert_empty Fatal::Wounds.undo_last(restored)['wounds']
    changed_equipment = Fatal::Inventory.replace(character, [])
    rounded = Fatal::Wounds.apply_calculated_attack(changed_equipment, index: 0, damage: 1, rounding: 'ceil')
    assert_equal 1, rounded['wounds'].last['damage']
    assert_equal [-60], rounded['wounds'].last['armor_damage']['modifiers']
  end
end
