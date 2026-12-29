# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class RacialAbilitiesTest < Minitest::Test
  def test_dwarf_and_elf_traits_and_shapeshift_cost
    assert Fatal::RacialAbilities.low_light_vision?('Dwarf, Black')
    assert Fatal::RacialAbilities.sunlight_petrifies?('Dwarf, White')
    assert Fatal::RacialAbilities.sunlight_petrifies?('Troll, Subterranean')
    refute Fatal::RacialAbilities.sunlight_petrifies?('Troll, Hill')
    assert Fatal::RacialAbilities.aging_immune?('Dwarf, Brown')
    assert_equal %w[cat dog fox rabbit], Fatal::RacialAbilities.shapeshift_forms('Elf, Light')

    dur = Fatal::RacialAbilities.roll_shapeshift_duration(race: 'Dwarf, Black', age_category: 'young_adult', random: Random.new(5))
    assert_includes 1..10, dur['duration']
    assert_equal 'hours', dur['unit']

    cost = Fatal::RacialAbilities.shapeshift_cost(units_maintained: 3, current_strength: 100, random: Random.new(5))
    assert_equal 3, cost['loss_dice'].size
    assert_equal 100 - cost['strength_loss'], cost['remaining_strength']
    refute cost['fatal']

    lethal = Fatal::RacialAbilities.shapeshift_cost(units_maintained: 5, current_strength: 5, random: Random.new(5))
    assert lethal['fatal']
  end

  def test_elf_distance_kobold_fire_and_anakim_catalog
    pen = Fatal::RacialAbilities.elf_forest_penalty(race: 'Elf, Dark', miles_from_forest: 5, current_strength: 50, current_health: 50)
    assert_equal(-5, pen['strength_penalty'])
    assert_equal(-5, pen['health_penalty'])
    refute pen['fatal']

    effects = Fatal::RacialAbilities.effects_for(race: 'Kobold')
    assert_equal 1, effects.size
    assert_equal(-50, effects.first.value)

    assert_equal 100, Fatal::AnakimTraits.catalog.size
    raw = Fatal::Rules::Generator.new(random: Random.new(10)).generate(name: 'A', race: 'Anakim', gender: 'Male', age_years: 25)
    raw['anakim_traits'] = [66, 79, 92, 99, 3]
    anakim_effects = Fatal::AnakimTraits.effects_for(raw, occupation_level: 4)
    assert_equal 4, anakim_effects.size
    assert(anakim_effects.any? { |e| e.target == 'immunity.magic_percent' && e.value == 4 })
    refute(anakim_effects.any? { |e| e.source_id == 'anakim_trait_3' })
  end
end
