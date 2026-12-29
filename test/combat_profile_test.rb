# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class CombatProfileTest < Minitest::Test
  def test_agility_table_boundaries
    { 1 => -16, 6 => -16, 7 => -15, 96 => -1, 97 => 0, 102 => 0,
      103 => 1, 108 => 1, 109 => 2, 300 => 33 }.each do |score, expected|
      assert_equal expected, Fatal::CombatProfile.agility_armor_modifier(score)
    end
    assert_nil Fatal::CombatProfile.agility_armor_modifier(0)
    assert_nil Fatal::CombatProfile.agility_armor_modifier(301)
  end

  def test_racial_base_armor_and_adjusted_abilities
    assert_equal Fatal::Rules::RACES.map(&:first).sort, Fatal::CombatProfile::BASE_ARMOR.keys.sort
    character = Fatal::Rules::Generator.new(random: Random.new(10)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Dexterity']['Agility'] = 103
    character['abilities']['Dexterity']['Reaction Speed'] = 109
    assert_equal 11, Fatal::CombatProfile.unarmored(character)
    assert_equal 6, Fatal::CombatProfile.reaction_modifier(character)
    character['abilities']['Dexterity']['Agility'] = 1
    assert_equal 1, Fatal::CombatProfile.unarmored(character)
    character['abilities']['Dexterity']['Agility'] = 301
    assert_nil Fatal::CombatProfile.unarmored(character)
  end

  def test_sheet_explains_the_scope_of_the_values
    character = Fatal::Rules::Generator.new(random: Random.new(10)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 3
    character['abilities']['Dexterity']['Reaction Speed'] = 100
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Racial base armor: 10'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Поправка реакции к инициативе:'
  end
end
