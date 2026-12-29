# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class CupSizeTest < Minitest::Test
  class FixedRandom
    attr_reader :calls

    def initialize(values)
      @values = values
      @calls = 0
    end

    def rand(range)
      value = @values.fetch(@calls)
      raise 'invalid test roll' unless range.cover?(value)

      @calls += 1
      value
    end
  end

  def adult
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['body_features'] = { 'attractive_roll' => 1, 'repulsive_roll' => 31,
                                   'attractive_modifier' => 1, 'repulsive_modifier' => 1,
                                   'attractive_extra' => 1, 'repulsive_extra' => 1 }
    character['chest_measurements'] = { 'areola_roll' => 30, 'areola_d4' => 1, 'areola_d6' => 1,
                                        'hue_roll' => 30, 'hue_d4' => 1, 'hue_d6' => 1,
                                        'inversion_roll' => 2, 'inversion_side_roll' => nil,
                                        'nipple_roll' => 70, 'nipple_d4' => 1, 'nipple_d6' => 1 }
    character.delete('cup_size_data')
    character
  end

  def test_rolls_are_preserved_and_adult_gate_blocks_generation
    character = adult
    random = FixedRandom.new([50, 3, 7])
    updated = Fatal::CupSize.roll_missing(character, random: random)
    assert_equal 3, random.calls
    assert_equal({ 'roll' => 50, 'attractiveness_rolls' => [3, 7], 'build' => nil, 'pregnant' => nil }, updated['cup_size_data'])
    refute character.key?('cup_size_data')
    assert_equal 'missing_factors', Fatal::CupSize.result(updated)['status']
    assert_raises(Fatal::Error) { Fatal::CupSize.roll_missing(updated, random: random) }
    child = adult
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    random = FixedRandom.new([50, 3, 7])
    assert_nil Fatal::CupSize.generate(child, random: random)
    assert_equal 0, random.calls
    assert_raises(Fatal::Error) { Fatal::CupSize.roll_missing(child, random: random) }
    child['cup_size_data'] = updated['cup_size_data']
    domain = Fatal::Domain::Character.from(child)
    assert_nil domain.anatomy.cup_size
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Cup size'
    assert_equal updated['cup_size_data'], domain.to_h['cup_size_data']
  end

  def test_table_boundaries_use_saved_modifier_dice
    character = Fatal::CupSize.roll_missing(adult, random: FixedRandom.new([50, 3, 7]))
    character = Fatal::CupSize.choose_factors(character, build: 'average', pregnant: false)
    { 1 => ['aa', -10], 10 => ['aa', -10], 11 => ['a', -3], 25 => ['a', -3],
      26 => ['b', 0], 70 => ['b', 0], 71 => ['c', 3], 92 => ['c', 3],
      93 => ['d', 10], 99 => ['d', 10], 100 => ['over_d', 0] }.each do |roll, expected|
      character['cup_size_data']['roll'] = roll
      assert_equal expected, Fatal::CupSize.result(character).values_at('size', 'attractiveness_modifier')
    end
  end

  def test_changed_choices_recalculate_sexuality_and_ability_without_losing_rolls
    character = Fatal::CupSize.roll_missing(adult, random: FixedRandom.new([20, 3, 7]))
    character['sexuality'] = { 'roll' => 7, 'cup_size' => nil }
    before = Fatal::Domain::Character.from(character).abilities.score('Physique', 'Bodily Attractiveness')
    updated = Fatal::CupSize.choose_factors(character, build: 'skinny', pregnant: true)
    domain = Fatal::Domain::Character.from(JSON.parse(JSON.generate(updated)))
    assert_equal 'a', domain.anatomy.cup_size['size']
    assert_equal before - 3, domain.abilities.score('Physique', 'Bodily Attractiveness')
    assert_equal [3, 'homosexual'], domain.life_path.sexuality.values_at('adjusted', 'value')
    assert_equal [20, [3, 7]], domain.to_h['cup_size_data'].values_at('roll', 'attractiveness_rolls')
    assert_includes Fatal::Sheet.render(domain, locale: :en), 'Cup size: A; roll 20, adjusted 20'
  end

  def test_low_modified_roll_uses_open_ended_first_row_and_high_roll_is_unresolved
    character = Fatal::CupSize.roll_missing(adult, random: FixedRandom.new([10, 3, 7]))
    character = Fatal::CupSize.choose_factors(character, build: 'skinny', pregnant: false)
    assert_equal [-15, 'aa', -10], Fatal::CupSize.result(character).values_at('adjusted', 'size', 'attractiveness_modifier')
    character['cup_size_data']['roll'] = 1
    assert_equal [-24, 'aa'], Fatal::CupSize.result(character).values_at('adjusted', 'size')
    character['cup_size_data']['roll'] = 100
    character = Fatal::CupSize.choose_factors(character, build: 'fat', pregnant: false)
    assert_equal 'outside_table', Fatal::CupSize.result(character)['status']
    character = Fatal::CupSize.choose_factors(character, build: 'average', pregnant: false)
    character['body_features']['attractive_roll'] = 56
    assert_equal 'chest_ambiguous', Fatal::CupSize.result(character)['status']
    character['version'] = 28
    character.delete('body_features')
    assert_equal 'missing_body_features', Fatal::CupSize.result(character)['status']
  end

  def test_saved_cup_rolls_are_preserved_but_hidden_after_gender_change
    character = Fatal::CupSize.roll_missing(adult, random: FixedRandom.new([50, 3, 7]))
    character['gender'] = 'Male'
    character['age']['lifespan_extension_percent'] = 0
    character['sexuality'] = { 'roll' => 2, 'cup_size' => 'a' }
    domain = Fatal::Domain::Character.from(character)
    assert_nil domain.anatomy.cup_size
    assert_equal 50, domain.to_h['cup_size_data']['roll']
    assert_equal 'homosexual', domain.life_path.sexuality['value']
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Cup size:'
    assert_raises(Fatal::Error) { Fatal::CupSize.choose_factors(character, build: 'average', pregnant: false) }
  end

  def test_unresolved_cup_modifier_propagates_to_dependent_checks
    character = Fatal::CupSize.roll_missing(adult, random: FixedRandom.new([20, 3, 7]))
    character['piety'] = { 'base' => 50, 'checks' => Fatal::Piety::CHANCES.keys.to_h { |key| [key, 100] }, 'anakim_bonus' => 1 }
    character['piety']['checks']['bodily'] = 1
    domain = Fatal::Domain::Character.from(character)
    refute domain.abilities.ability_resolved?('Bodily Attractiveness')
    assert_nil domain.abilities.skill_modifier('Physique', 'Bodily Attractiveness')
    assert_nil domain.abilities.group_modifier('Physique')
    assert_nil Fatal::SkillDefinition.catalog.fetch('seduction').base_modifier(character)
    assert_nil Fatal::SkillDefinition.catalog.fetch('intimidation').base_modifier(character)
    requirement = Fatal::OccupationRequirements.evaluate(character, id: 'dancer').find { |entry| entry['ability'] == 'Bodily Attractiveness' }
    assert_equal 'unknown', requirement['status']
    assert_nil requirement['current']
    assert_nil Fatal::Piety.result(character)['value']
    assert_includes Fatal::Piety.result(character)['unknown'], 'bodily'
    assert_match(/Bodily Attractiveness\s+\d+ \/\s+\? \/ \?/, Fatal::Sheet.render(domain, locale: :en))

    resolved = Fatal::CupSize.choose_factors(character, build: 'average', pregnant: false)
    assert Fatal::Domain::Character.from(resolved).abilities.ability_resolved?('Bodily Attractiveness')
    refute_nil Fatal::SkillDefinition.catalog.fetch('seduction').base_modifier(resolved)
    refute_nil Fatal::Piety.result(resolved)['value']
    refute_equal 'unknown', Fatal::OccupationRequirements.evaluate(resolved, id: 'dancer').find { |entry| entry['ability'] == 'Bodily Attractiveness' }['status']
  end

  def test_unexpected_age_category_is_unresolved_for_intimate_measurements
    female = Fatal::VaginalCircumference.roll_missing(adult, random: FixedRandom.new([50, 3, 4, 5]))
    female = Fatal::VaginalCircumference.choose_factors(female, mother: false, condition: false, additional_bonus: 0)
    female = Fatal::AnalMeasurements.roll_missing(female, random: FixedRandom.new([50, 3, 4, 10, 11, 12]))
    female = Fatal::AnalMeasurements.choose_factors(female, condition: false, additional_bonus: 0)
    original_category = Fatal::Age.method(:category)
    Fatal::Age.define_singleton_method(:category) { |*_args, **_kwargs| 'unexpected' }
    begin
      assert_equal 'unresolved_age_category', Fatal::VaginalCircumference.result(female)['status']
      assert_equal 'unresolved_age_category', Fatal::AnalMeasurements.result(female)['status']
    ensure
      Fatal::Age.define_singleton_method(:category, original_category)
    end
    assert_equal 'resolved', Fatal::VaginalCircumference.result(female)['status']
    assert_equal 'resolved', Fatal::AnalMeasurements.result(female)['status']

    minor = adult
    minor['age']['years'] = 17
    minor['skill_point_rolls'] = Array.new(17, 1)
    minor['occupation_percent_rolls'] = Array.new(17, 50)
    minor['occupation'] = Fatal::Occupation.generate(minor, random: Random.new(1))
    assert_nil Fatal::VaginalCircumference.result(minor)
    assert_nil Fatal::AnalMeasurements.result(minor)
    assert_nil Fatal::CupSize.result(minor)
  end
end
