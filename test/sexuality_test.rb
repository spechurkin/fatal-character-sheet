# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class SexualityTest < Minitest::Test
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

  def character(gender: 'Male', race: 'Human', years: 25)
    raw = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: race, gender: gender)
    raw['age']['years'] = years
    raw['skill_point_rolls'] = Array.new(years, 1)
    raw['occupation_percent_rolls'] = Array.new(years, 50)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    raw.delete('sexuality')
    raw
  end

  def test_generation_and_actions_require_adulthood_and_preserve_rolls
    child = character(years: 10)
    random = FixedRandom.new(2)
    assert_nil Fatal::Sexuality.generate(child, random: random)
    assert_equal 0, random.calls
    error = assert_raises(Fatal::Error) { Fatal::Sexuality.roll_missing(child, random: random) }
    assert_equal 'errors.sexuality_adult_required', error.key
    assert_equal 0, random.calls
    adult = character
    updated = Fatal::Sexuality.roll_missing(adult, random: random)
    assert_equal 1, random.calls
    assert_equal({ 'roll' => 2, 'cup_size' => nil }, updated['sexuality'])
    refute adult.key?('sexuality')
    assert_raises(Fatal::Error) { Fatal::Sexuality.roll_missing(updated, random: random) }
    assert_equal 1, random.calls
    restored = JSON.parse(JSON.generate(updated))
    assert_equal 'homosexual', Fatal::Domain::Character.from(restored).life_path.sexuality['value']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Sexuality: homosexual; roll 2, adjusted 2.'
  end

  def test_female_cup_choice_is_explicit_and_preserves_the_roll
    adult = character(gender: 'Female')
    adult = Fatal::Sexuality.roll_missing(adult, random: FixedRandom.new(7))
    assert_equal 'missing_cup_size', Fatal::Sexuality.result(adult)['status']
    selected = Fatal::Sexuality.choose_cup_size(adult, 'a')
    assert_equal 7, selected['sexuality']['roll']
    assert_equal [3, 'homosexual'], Fatal::Sexuality.result(selected).values_at('adjusted', 'value')
    assert_nil adult['sexuality']['cup_size']
    assert_raises(Fatal::Error) { Fatal::Sexuality.choose_cup_size(adult, 'unknown') }
    larger = Fatal::Sexuality.choose_cup_size(adult, 'd')
    assert_equal [11, 'heterosexual'], Fatal::Sexuality.result(larger).values_at('adjusted', 'value')
  end

  def test_table_boundaries_and_racial_adjustments
    adult = character
    { 1 => 'asexual', 2 => 'homosexual', 3 => 'homosexual', 4 => 'bisexual',
      5 => 'bisexual', 6 => 'heterosexual', 100 => 'heterosexual' }.each do |roll, expected|
      adult['sexuality'] = { 'roll' => roll, 'cup_size' => nil }
      assert_equal expected, Fatal::Sexuality.result(adult)['value']
    end
    adult['race'] = 'Bugbear'
    adult['sexuality']['roll'] = 1
    assert_equal [6, 'heterosexual'], Fatal::Sexuality.result(adult).values_at('adjusted', 'value')
    adult['sexuality']['roll'] = 100
    assert_equal 'outside_table', Fatal::Sexuality.result(adult)['status']
  end

  def test_light_elf_overlap_and_modified_roll_outside_table_are_unresolved
    elf = character(race: 'Elf, Light', years: 300)
    elf['sexuality'] = { 'roll' => 11, 'cup_size' => nil }
    assert_equal 'conflict', Fatal::Sexuality.result(elf)['status']
    assert_includes Fatal::Domain::Character.from(elf).pending_decisions.map(&:id), :sexuality_conflict
    elf['sexuality']['roll'] = 5
    assert_equal 'outside_table', Fatal::Sexuality.result(elf)['status']
    elf['sexuality']['roll'] = 46
    assert_equal 'heterosexual', Fatal::Sexuality.result(elf)['value']
  end

  def test_underage_saved_data_is_never_displayed_or_modified
    adult = Fatal::Sexuality.roll_missing(character, random: FixedRandom.new(2))
    adult['age']['years'] = 10
    adult['skill_point_rolls'] = Array.new(10, 1)
    adult['occupation_percent_rolls'] = Array.new(10, 50)
    adult['occupation'] = Fatal::Occupation.generate(adult, random: Random.new(1))
    domain = Fatal::Domain::Character.from(adult)
    assert_nil domain.life_path.sexuality
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Sexuality:'
    refute domain.pending_decisions.any? { |decision| decision.id.to_s.start_with?('sexuality_') }
    assert_raises(Fatal::Error) { Fatal::Sexuality.choose_cup_size(adult, 'a') }
    assert_equal 2, domain.to_h['sexuality']['roll']
    young_elf = character(race: 'Elf, Light', years: 200)
    random = FixedRandom.new(2)
    assert_nil Fatal::Sexuality.generate(young_elf, random: random)
    assert_equal 0, random.calls
  end

  def test_over_d_cup_size_maps_to_dd_modifier_in_sexuality
    female = character(gender: 'Female')
    female['body_features'] = { 'attractive_roll' => 1, 'repulsive_roll' => 31,
                                'attractive_modifier' => 1, 'repulsive_modifier' => 1,
                                'attractive_extra' => 1, 'repulsive_extra' => 1 }
    female['cup_size_data'] = { 'roll' => 100, 'attractiveness_rolls' => [3, 7], 'build' => 'average', 'pregnant' => false }
    female['sexuality'] = { 'roll' => 2, 'cup_size' => nil }
    assert_equal 'over_d', Fatal::CupSize.result(female)['size']
    assert_equal [6, 'heterosexual'], Fatal::Sexuality.result(female).values_at('adjusted', 'value')
  end

  def test_light_elf_exact_overlap_boundaries
    elf = character(race: 'Elf, Light', years: 300)
    { 5 => ['outside_table', nil], 10 => ['resolved', 'bisexual'], 11 => ['conflict', nil],
      45 => ['conflict', nil], 46 => ['resolved', 'heterosexual'] }.each do |roll, (expected_status, expected_value)|
      elf['sexuality'] = { 'roll' => roll, 'cup_size' => nil }
      result = Fatal::Sexuality.result(elf)
      assert_equal expected_status, result['status'], "roll #{roll}"
      assert_equal expected_value, result['value'], "roll #{roll}" unless expected_value.nil?
    end
  end
end
