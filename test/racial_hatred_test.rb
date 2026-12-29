# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class RacialHatredTest < Minitest::Test
  def test_base_matrix_matches_corebook_page_35
    assert_equal 1, Fatal::RacialHatred.base_level('Anakim', 'Anakim')
    assert_equal 4, Fatal::RacialHatred.base_level('Human', 'Anakim')
    assert_equal 2, Fatal::RacialHatred.base_level('Human', 'Dwarf, Brown')
    assert_equal 3, Fatal::RacialHatred.base_level('Human', 'Dwarf, White')
    assert_equal 2, Fatal::RacialHatred.base_level('Human', 'Elf, Light')
    assert_equal 5, Fatal::RacialHatred.base_level('Elf, Dark', 'Elf, Light')
    assert_equal 4, Fatal::RacialHatred.base_level('Troll, Hill', 'Troll, Hill')
    assert_equal 4, Fatal::RacialHatred.base_level('Troll, Borbytingarna', 'Troll, Borbytingarna')
    assert_equal 1, Fatal::RacialHatred.base_level('Troll, Subterranean', 'Troll, Subterranean')
    assert_nil Fatal::RacialHatred.base_level('Unknown', 'Human')
  end

  def test_individual_3d10_thresholds_and_seeded_roll
    assert_equal 1, Fatal::RacialHatred.individual_level(1, 21)
    assert_equal 2, Fatal::RacialHatred.individual_level(1, 22)
    assert_equal 5, Fatal::RacialHatred.individual_level(1, 30)
    assert_equal 1, Fatal::RacialHatred.individual_level(5, 3)
    assert_equal 2, Fatal::RacialHatred.individual_level(5, 4)
    assert_equal 5, Fatal::RacialHatred.individual_level(5, 12)
    assert_nil Fatal::RacialHatred.individual_level(1, 2)

    roll = Fatal::RacialHatred.roll_individual('Human', 'Elf, Light', random: Random.new(42))
    assert_equal 2, roll['base_level']
    assert_equal 3, roll['dice'].size
    assert_equal roll['dice'].sum, roll['total']
    assert_equal 35, roll['source_page']
  end
end
