# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AllergiesTest < Minitest::Test
  def test_health_table_boundaries
    { 1 => 6, 6 => 6, 7 => 5, 24 => 5, 25 => 4, 42 => 4, 43 => 3, 60 => 3, 61 => 2, 78 => 2, 79 => 1, 96 => 1, 97 => 0, 300 => 0 }.each do |health, expected|
      assert_equal expected, Fatal::Allergies.count(health)
    end
    assert_nil Fatal::Allergies.count(0)
    assert_nil Fatal::Allergies.count(301)
  end

  def test_mammal_scope_distance_and_duplicate_results
    character = Fatal::Rules::Generator.new(random: Random.new(41)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(2))
    character['abilities']['Physique']['Health'] = 50
    character['allergy_rolls'][0] = { 'type_roll' => 3, 'mammal_scope_roll' => 90, 'distance_roll' => 12 }
    character['allergy_rolls'][1] = { 'type_roll' => 3, 'mammal_scope_roll' => 91, 'distance_roll' => 3 }
    character['allergy_rolls'][2] = { 'type_roll' => 4, 'mammal_scope_roll' => 1, 'distance_roll' => 1 }
    results = Fatal::Allergies.results(character)
    assert_equal 3, results.length
    assert_equal ['mammals', true, 12], results[0].values_at('type', 'specific_species', 'distance_feet')
    assert_equal ['mammals', false, 3], results[1].values_at('type', 'specific_species', 'distance_feet')
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'one species to be chosen'
    assert_includes sheet, 'Repeated allergen rolls'
    assert_equal character, JSON.parse(JSON.generate(character))
    chosen = Fatal::Allergies.choose_species(character, '0' => ' Cat ')
    assert_equal 'Cat', Fatal::Allergies.results(chosen).first['species']
    assert_includes Fatal::Sheet.render(chosen, locale: :en), 'Mammals: Cat; range 12 ft'
    assert_equal chosen, JSON.parse(JSON.generate(chosen))
    assert_nil Fatal::Allergies.choose_species(chosen, '0' => '')['allergy_species']['0']
    assert_raises(Fatal::Error) { Fatal::Allergies.choose_species(chosen, '1' => 'Dog') }
    assert_raises(Fatal::Error) { Fatal::Allergies.choose_species(chosen, '0' => "bad\nname") }
    chosen['version'] = 20
    assert Fatal::Rules.validate!(chosen)
  end

  def test_validation_and_legacy
    character = Fatal::Rules::Generator.new(random: Random.new(41)).generate(name: '', race: 'Human', gender: 'Male')
    character['allergy_rolls'][0]['distance_roll'] = 21
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    character['version'] = 19
    character.delete('allergy_rolls')
    assert Fatal::Rules.validate!(character)
  end
end
