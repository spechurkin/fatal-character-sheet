# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'
require_relative '../lib/fatal/export/printable_html'

class TreasureAlchemyWarfareTest < Minitest::Test
  def test_treasure_generation_and_credit_purse
    engine = Fatal::Core::DiceEngine.new(random: Random.new(42))
    ind = Fatal::Combat::Treasure.generate_individual(dice_engine: engine)
    assert_equal Fatal::Combat::Treasure::CATEGORIES.sort, ind.keys.sort

    hoard = Fatal::Combat::Treasure.generate_hoard(size: 'small', dice_engine: engine)
    assert_equal 'small', hoard['size']
    assert_equal Fatal::Combat::Treasure::CATEGORIES.sort, hoard['contents'].keys.sort

    gem = Fatal::Combat::Treasure.roll_gem(dice_engine: engine, rough: true)
    assert_equal 768, gem['source_page']
    assert gem['total_sp'] > 0

    jewelry = Fatal::Combat::Treasure.roll_jewelry(dice_engine: engine)
    assert_equal 772, jewelry['source_page']
    assert jewelry['value_sp'] > 0

    plunder = Fatal::Combat::Treasure.roll_plunder_category(dice_engine: engine)
    refute_nil plunder
    refute_equal 'out_of_scope', plunder['category']

    char = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: 'T', race: 'Human', gender: 'Male')
    credited = Fatal::Combat::Treasure.credit_purse(char, { 'gold' => 2, 'silver' => 15 })
    assert_equal 2, credited['purse']['gp']
    assert_equal 15, credited['purse']['sp']
  end

  def test_alchemy_corrosives_herbs_and_poisons
    engine = Fatal::Core::DiceEngine.new(random: Random.new(7))
    eff = Fatal::Alchemy::NaturalSubstances.splash_corrosive('sulfuric_acid', dice_engine: engine)
    assert_equal :poison, eff.source_type
    assert_equal :periodic_damage, eff.operation
    assert eff.value.between?(1, 4)

    willow = Fatal::Alchemy::NaturalSubstances.apply_herb('willow', dice_engine: engine)
    assert_equal 1, willow['heal_lp_per_wound']
    assert_equal true, willow['max_once_per_day']

    yarrow = Fatal::Alchemy::NaturalSubstances.apply_herb('yarrow', form: 'ointment', dice_engine: engine)
    assert yarrow['heal_lp_per_wound'].between?(1, 6)
    assert yarrow['melancholic_delta'].between?(-10, -1)

    antidotes = Fatal::Alchemy::NaturalSubstances.antidotes_for('aconitine')
    assert_includes antidotes, 'rue'
    assert_equal 7, Fatal::Alchemy::NaturalSubstances::CORROSIVES.size
    assert_equal 23, Fatal::Alchemy::NaturalSubstances::HERBS.size
    assert_equal 31, Fatal::Alchemy::NaturalSubstances::POISONS.size
  end

  def test_warfare_rules_flight_and_naval
    engine = Fatal::Core::DiceEngine.new(random: Random.new(99))
    sp = Fatal::Warfare.size_and_power(own_lp: 2000, foe_lp: 1000)
    assert_equal 25.0, sp

    battle = Fatal::Warfare.resolve_battle(
      attacker: { own_lp: 2000, foe_lp: 1000, home_advantage: true },
      defender: { own_lp: 1000, foe_lp: 2000, fortification: 'town_wall' },
      dice_engine: engine
    )
    assert_includes %w[attacker defender], battle['winner']
    assert_equal 804, battle['source_page']

    assert_equal 500, Fatal::Warfare.daily_food_pounds(humans: 100, horses: 10)

    aerial = Fatal::Warfare.aerial_profile(
      wingspan_ft: 14.0, height_ft: 6.0,
      physical_fitness: 120, strength: 100,
      weight_lbs: 150.0, agility: 100.0
    )
    assert_equal 1.71, aerial['flight_factor']
    assert_equal 240, aerial['flight_speed_ft_per_round']
    assert_equal 4000, aerial['ceiling_ft']

    sinking = Fatal::Warfare.naval_sinking_status(remaining_ip: 35, initial_ip: 100)
    assert_equal 'sinking', sinking['status']
    assert_equal '1d100', sinking['dice']
  end

  def test_compendium_batch5_categories_and_printable_html_extended_summary
    index = Fatal::Compendium::Index.new
    assert_equal 1, index.search(kind: :gems, query: 'ruby').size
    assert_equal 7, index.search(kind: :corrosives).size
    assert_equal 23, index.search(kind: :herbs).size
    assert_equal 31, index.search(kind: :poisons).size

    char = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: 'PrintTest', race: 'Human', gender: 'Male')
    char = Fatal::Combat::Treasure.credit_purse(char, { 'gold' => 3 })
    html = Fatal::Export::PrintableHTML.render(char, locale: :en)
    assert_includes html, 'Extended Character Summary'
    assert_includes html, '3 gp'
  end
end
