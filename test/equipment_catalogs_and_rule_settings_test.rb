# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class EquipmentCatalogsAndRuleSettingsTest < Minitest::Test
  def test_ch9_food_vehicles_and_barding_catalogs_and_compendium
    assert_equal 36, Fatal::Combat::EquipmentCatalogs.food_beverages.size
    assert_equal 45, Fatal::Combat::EquipmentCatalogs.vehicles_siege.size
    assert_equal 6, Fatal::Combat::EquipmentCatalogs.barding.size

    assert_equal 2, Fatal::Combat::EquipmentCatalogs.food_beverages['ale_tankard']['price_sp']
    assert_equal 50_000, Fatal::Combat::EquipmentCatalogs.vehicles_siege['trebuchet']['price_sp']
    assert_equal 12, Fatal::Combat::EquipmentCatalogs.barding['caparison_chainmail']['armor_bonus']

    idx = Fatal::Compendium::Index.new
    assert_equal 21, Fatal::Compendium::Index::KINDS.size
    assert_equal 1, idx.search(kind: :food_beverages, query: 'caviar').size
    assert_equal 1, idx.search(kind: :vehicles_siege, query: 'trebuchet').size
    assert_equal 1, idx.search(kind: :barding, query: 'chamfron').size

    ru_caviar = idx.search(kind: :food_beverages, query: 'икра', locale: :ru)
    assert_equal 1, ru_caviar.size
    assert_equal 'Икра', ru_caviar.first.name
    assert_equal 'Требушет', idx.search(kind: :vehicles_siege, query: 'требушет', locale: :ru).first.name
    assert_equal 'Шамфрон (защита морды)', idx.search(kind: :barding, query: 'шамфрон', locale: :ru).first.name

    assert_equal 'Эль, кружка', Fatal::Inventory.display_name({ 'name' => 'Ale, tankard of', 'quantity' => 1, 'weight' => 2.0 }, locale: :ru)
    assert_equal 'Конская попона', Fatal::Inventory.display_name({ 'name' => 'Caparison', 'quantity' => 1, 'weight' => 5.0 }, locale: :ru)
    assert_equal 'Эдил', Fatal::I18n.t(:ru, 'ui.workspace.tabs.aedile')
    assert_equal 'Раб', Fatal::I18n.t(:ru, 'occupations.slave')
  end

  def test_rule_settings_defaults_and_overrides
    default_rs = Fatal::Core::RuleSettings.default
    assert_equal :table_8d8, default_rs.falling_human_terminal
    assert_equal :table_1000, default_rs.green_tourmaline_sp
    assert_equal :unresolved, default_rs.encumbrance_gap_policy
    assert_equal :unresolved, default_rs.calendar_month_days

    engine = Fatal::Core::DiceEngine.new(seed: 10)
    f_table = Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 6, dice_engine: engine, rule_settings: default_rs)
    assert_equal '8d8', f_table['expression']

    override_rs = Fatal::Core::RuleSettings.new(
      falling_human_terminal: :example_8d20,
      green_tourmaline_sp: :text_100000,
      encumbrance_gap_policy: :lower_tier,
      calendar_month_days: :fixed_28
    )
    f_example = Fatal::Combat::CombatRules.falling_damage(race: 'Human', seconds: 6, dice_engine: engine, rule_settings: override_rs)
    assert_equal '8d20', f_example['expression']

    # Gap percentage 25.5% (255 / 1000): nil under default, :unencumbered under :lower_tier
    assert_nil Fatal::Combat::Economy.encumbrance_tier(load: 255, dead_lift: 1000, rule_settings: default_rs)
    assert_equal :unencumbered, Fatal::Combat::Economy.encumbrance_tier(load: 255, dead_lift: 1000, rule_settings: override_rs)

    assert_raises(Fatal::Error) { Fatal::Core::RuleSettings.new(falling_human_terminal: :invalid) }
  end
end
