# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class MaritalStatusTest < Minitest::Test
  class FixedRandom
    attr_reader :calls

    def initialize(value)
      @value = value
      @calls = 0
    end

    def rand(range)
      raise 'invalid test roll' unless range.cover?(@value)

      @calls += 1
      @value
    end
  end

  def human(gender: 'Male', years: 25)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: gender)
    character['age']['years'] = years
    character['skill_point_rolls'] = Array.new(years, 1)
    character['occupation_percent_rolls'] = Array.new(years, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['sexuality'] = { 'roll' => 6, 'cup_size' => gender == 'Female' ? 'other' : nil }
    character.delete('marital_status')
    character
  end

  def test_table_boundaries_and_saved_roll
    character = human
    random = FixedRandom.new(50)
    updated = Fatal::MaritalStatus.roll_missing(character, random: random)
    assert_equal 1, random.calls
    refute character.key?('marital_status')
    assert_raises(Fatal::Error) { Fatal::MaritalStatus.roll_missing(updated, random: random) }
    { 1 => 'divorced', 2 => 'separated', 3 => 'separated', 4 => 'unhappily_married', 43 => 'unhappily_married',
      44 => 'single', 83 => 'single', 84 => 'happily_married', 100 => 'happily_married' }.each do |roll, expected|
      updated['marital_status']['rolls'] = [roll]
      assert_equal expected, Fatal::MaritalStatus.result(updated)['value']
    end
    assert_equal updated['marital_status'], JSON.parse(JSON.generate(updated))['marital_status']
  end

  def test_conditional_reroll_preserves_history_and_reacts_to_changed_choices
    character = Fatal::MaritalStatus.roll_missing(human, random: FixedRandom.new(90))
    character['sexuality']['roll'] = 2
    assert_equal 'reroll_required', Fatal::MaritalStatus.result(character)['status']
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :marital_status_reroll_required
    second = Fatal::MaritalStatus.reroll(character, random: FixedRandom.new(95))
    assert_equal 'reroll_required', Fatal::MaritalStatus.result(second)['status']
    third = Fatal::MaritalStatus.reroll(second, random: FixedRandom.new(44))
    assert_equal [90, 95, 44], third['marital_status']['rolls']
    assert_equal 'single', Fatal::MaritalStatus.result(third)['value']
    assert_equal [90], character['marital_status']['rolls']
    third['sexuality']['roll'] = 6
    assert_equal 'happily_married', Fatal::MaritalStatus.result(third)['value']
    assert_equal 90, Fatal::MaritalStatus.result(third)['roll']
  end

  def test_culture_age_conflict_and_underage_gate
    character = human(years: 10)
    character.delete('sexuality')
    character['marital_status'] = { 'rolls' => [4] }
    assert Fatal::MaritalStatus.result(character)['age_conflict']
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :marital_status_age_conflict
    character['marital_status']['rolls'] = [90]
    assert_equal 'sexuality_unknown', Fatal::MaritalStatus.result(character)['status']
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Marital status unresolved: a required condition has not been determined.'
    refute_includes sheet, 'Sexuality:'
    character['race'] = 'Ogre'
    assert_equal 'not_applicable', Fatal::MaritalStatus.result(character)['status']
    random = FixedRandom.new(5)
    assert_nil Fatal::MaritalStatus.generate(character, random: random)
    assert_equal 0, random.calls
  end

  def test_legacy_and_invalid_rolls_are_not_backfilled
    character = human
    character['version'] = 1
    assert_equal 'age_unknown', Fatal::MaritalStatus.result(character)['status']
    refute Fatal::Domain::Character.from(character).to_h.key?('marital_status')
    character['version'] = 2
    character['marital_status'] = { 'rolls' => [] }
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
    assert_equal 'errors.invalid_marital_status', error.key
  end
end
