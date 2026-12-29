# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class DebaucheryTest < Minitest::Test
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

  def adult(gender: 'Male', race: 'Human', years: 25)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: race, gender: gender)
    character['age']['years'] = years
    character['skill_point_rolls'] = Array.new(years, 1)
    character['occupation_percent_rolls'] = Array.new(years, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['sexuality'] = { 'roll' => 6, 'cup_size' => gender == 'Female' ? 'other' : nil }
    character.delete('debauchery')
    character
  end

  def test_adult_only_and_explicit_backfill
    child = adult(years: 10)
    random = FixedRandom.new(50)
    assert_nil Fatal::Debauchery.generate(child, random: random)
    assert_equal 0, random.calls
    assert_raises(Fatal::Error) { Fatal::Debauchery.roll_missing(child, random: random) }
    assert_equal 0, random.calls
    character = adult
    updated = Fatal::Debauchery.roll_missing(character, random: random)
    assert_equal 50, updated['debauchery']['roll']
    assert_equal 1, random.calls
    refute character.key?('debauchery')
    assert_raises(Fatal::Error) { Fatal::Debauchery.roll_missing(updated, random: random) }
    assert_equal 1, random.calls
    child['debauchery'] = updated['debauchery']
    domain = Fatal::Domain::Character.from(child)
    assert_nil domain.life_path.debauchery
    refute_includes Fatal::Sheet.render(domain, locale: :en), 'Debauchery:'
    assert_equal 50, domain.to_h['debauchery']['roll']
  end

  def test_asexual_modifier_and_state_rolls_are_preserved
    character = Fatal::Debauchery.roll_missing(adult, random: FixedRandom.new(50))
    character['sexuality']['roll'] = 1
    assert_equal 1, Fatal::Debauchery.result(character)['score']
    random = FixedRandom.new(10)
    buzzing = Fatal::Debauchery.set_state(character, 'buzzing', random: random)
    assert_equal 1, random.calls
    assert_equal 1, Fatal::Debauchery.result(buzzing)['score']
    sober = Fatal::Debauchery.set_state(buzzing, 'sober', random: random)
    again = Fatal::Debauchery.set_state(sober, 'buzzing', random: random)
    assert_equal 1, random.calls
    again['sexuality']['roll'] = 6
    assert_equal 60, Fatal::Debauchery.result(again)['score']
    restored = JSON.parse(JSON.generate(again))
    assert_equal 10, restored['debauchery']['state_rolls']['buzzing']
    assert_equal 60, Fatal::Domain::Character.from(restored).life_path.debauchery['score']
  end

  def test_sexuality_unknown_and_light_elf_overlap
    female = Fatal::Debauchery.roll_missing(adult(gender: 'Female'), random: FixedRandom.new(50))
    female['sexuality']['cup_size'] = nil
    female.delete('cup_size_data')
    assert_equal 'sexuality_unknown', Fatal::Debauchery.result(female)['status']
    assert_includes Fatal::Domain::Character.from(female).pending_decisions.map(&:id), :debauchery_sexuality_unknown
    elf = adult(race: 'Elf, Light', years: 300)
    elf['sexuality']['roll'] = 11
    elf = Fatal::Debauchery.roll_missing(elf, random: FixedRandom.new(50))
    assert_equal 'conflict', Fatal::Sexuality.result(elf)['status']
    assert_equal 40, Fatal::Debauchery.result(elf)['score']
  end

  def test_adult_whore_occupation_adds_to_debauchery
    character = Fatal::Debauchery.roll_missing(adult, random: FixedRandom.new(50))
    social = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40,
                               'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(951))
    assert_equal 'whore', Fatal::Occupation.result(character)['id']
    assert_equal 55, Fatal::Debauchery.result(character)['score']
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(700))
    assert_equal 50, Fatal::Debauchery.result(character)['score']
  end

  def test_table_boundaries_and_clamping
    character = Fatal::Debauchery.roll_missing(adult, random: FixedRandom.new(50))
    { 1 => 'refuse', 2 => 'receive_manual', 4 => 'provide_vaginal', 5 => 'provide_manual',
      50 => 'provide_oral', 51 => 'multiple_partners', 99 => 'ingest_feces', 100 => 'anything' }.each do |roll, expected|
      character['debauchery']['roll'] = roll
      assert_equal expected, Fatal::Debauchery.result(character)['band']
    end
    character['race'] = 'Anakim'
    character['debauchery']['roll'] = 100
    assert_equal 100, Fatal::Debauchery.result(character)['score']
    female = Fatal::Debauchery.roll_missing(adult(gender: 'Female'), random: FixedRandom.new(50))
    { 5 => 'refuse', 6 => 'provide_manual', 55 => 'receive_vaginal', 56 => 'receive_mammary',
      91 => 'receive_anal', 92 => 'urinate_on_partner' }.each do |roll, expected|
      female['debauchery']['roll'] = roll
      assert_equal expected, Fatal::Debauchery.result(female)['band']
    end
  end

  def test_mental_illness_effects_preserve_rolls_and_leave_unknowns_unresolved
    character = Fatal::Debauchery.roll_missing(adult, random: FixedRandom.new(30))
    character['mental_illnesses'] = [{ 'rolls' => [271] }]
    assert_equal 35, Fatal::Debauchery.result(character)['score']
    assert_equal 30, character['debauchery']['roll']
    assert_equal [271], character['mental_illnesses'][0]['rolls']
    character['mental_illnesses'] = [{ 'rolls' => [301] }]
    assert_equal 100, Fatal::Debauchery.result(character)['score']
    character['mental_illnesses'] = [{ 'rolls' => [1000, 271, 306] }]
    assert_equal 40, Fatal::Debauchery.result(character)['score']
    character['mental_illnesses'] = [{ 'rolls' => [1000, 271] }]
    assert_equal 'mental_effects_unknown', Fatal::Debauchery.result(character)['status']
    character['mental_illnesses'] = [{ 'rolls' => [271] }, { 'rolls' => [271] }]
    assert_equal 'mental_effects_unknown', Fatal::Debauchery.result(character)['status']
    character['mental_illnesses'] = [{ 'rolls' => [12] }]
    assert_equal 'mental_effects_unknown', Fatal::Debauchery.result(character)['status']
    character['mental_illnesses'] = [{ 'rolls' => [421] }]
    assert_equal 'mental_effects_unknown', Fatal::Debauchery.result(character)['status']
  end
end
