# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class PietyTest < Minitest::Test
  def character(race)
    character = Fatal::Rules::Generator.new(random: Random.new(41)).generate(name: '', race: race, gender: 'Male')
    character['piety'] = { 'base' => 50, 'checks' => Fatal::Piety::CHANCES.keys.to_h { |key| [key, 100] }, 'anakim_bonus' => 7 }
    character
  end

  def test_base_roll_racial_bonus_and_culture
    human = character('Human')
    assert_equal 50, Fatal::Piety.result(human)['value']
    assert_includes Fatal::Sheet.render(human, locale: :ru), 'Очки благочестия: 50,00'
    anakim = character('Anakim')
    assert_equal 57, Fatal::Piety.result(anakim)['value']
    ogre = character('Ogre')
    ogre['piety']['checks']['culture'] = 1
    assert_equal 1, Fatal::Piety.result(ogre)['value']
  end

  def test_age_is_fractional_and_elf_age_does_not_apply
    human = character('Human')
    human['age']['years'] = 23
    human['skill_point_rolls'] = Array.new(23, 1)
    human['occupation'] = Fatal::Occupation.generate(human, random: Random.new(2))
    human['piety']['checks']['age'] = 1
    assert_equal Rational(254, 5), Fatal::Piety.result(human)['value']
    elf = character('Elf, Light')
    elf['piety']['checks']['age'] = 1
    assert_equal 50, Fatal::Piety.result(elf)['value']
  end

  def test_unresolved_max_age_and_compatibility
    dwarf = character('Dwarf, White')
    dwarf['piety']['checks']['age'] = 1
    result = Fatal::Piety.result(dwarf)
    assert_nil result['value']
    assert_includes result['unknown'], 'age'
    assert_includes Fatal::Sheet.render(dwarf, locale: :en), 'maximum age'
    dwarf['version'] = 17
    dwarf.delete('piety')
    assert Fatal::Rules.validate!(dwarf)
    dwarf['version'] = 18
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(dwarf) }
  end
end
