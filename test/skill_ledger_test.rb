# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class SkillLedgerTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31))
                                        .generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 20
    @character['skill_point_rolls'] = Array.new(20, 1)
    @character['skill_point_rolls'][0] = 6
    @character['skill_point_rolls'][1] = 4
    @character['skill_point_rolls'][15] = 6
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
  end

  def put(character, year, id, points, specialization = nil)
    Fatal::SkillLedger.replace(character, year: year, skill_id: id, points: points, specialization: specialization)
  end

  def test_allocations_are_yearly_and_do_not_mutate_source
    result = put(@character, 1, 'balance', 2)
    result = put(result, 1, 'climb', 3)
    assert_empty @character['skill_allocations']
    assert_equal 5, result['skill_allocations'].sum { |entry| entry['points'] }
    assert Fatal::Rules.validate!(result)
    assert_raises(Fatal::Error) { put(result, 1, 'climb', 4) }
    assert_raises(Fatal::Error) { put(@character, 1, 'balance', 5) }
  end

  def test_specializations_are_independent_and_required_for_specific_skills
    result = put(@character, 1, 'weapon_specific', 2, 'Sword')
    result = put(result, 1, 'weapon_specific', 3, 'Spear')
    assert_equal 2, Fatal::SkillLedger.summary(result)[['weapon_specific', 'Sword']]
    assert_equal 3, Fatal::SkillLedger.summary(result)[['weapon_specific', 'Spear']]
    assert_raises(Fatal::Error) { put(@character, 1, 'weapon_specific', 1) }
    assert_raises(Fatal::Error) { put(@character, 1, 'balance', 1, 'Sword') }
    assert_raises(Fatal::Error) { put(@character, 1, 'weapon_mastery', 1) }
    assert_equal 'Sword', put(@character, 1, 'weapon_mastery', 1, 'Sword')['skill_allocations'][0]['specialization']
  end

  def test_replacement_and_removal_are_case_insensitive_for_specialization
    result = put(@character, 1, 'weapon_specific', 2, 'Sword')
    result = put(result, 1, 'weapon_specific', 1, 'sword')
    assert_equal 1, result['skill_allocations'].length
    assert_equal 1, result['skill_allocations'][0]['points']
    result = put(result, 1, 'weapon_specific', 0, 'SWORD')
    assert_empty result['skill_allocations']
  end

  def test_specialization_points_combine_across_years_case_insensitively
    result = put(@character, 1, 'weapon_specific', 2, 'Sword')
    result = put(result, 2, 'weapon_specific', 2, 'sword')
    assert_equal({ ['weapon_specific', 'Sword'] => 4 }, Fatal::SkillLedger.summary(result))
  end

  def test_sheet_shows_translated_investments
    result = put(@character, 1, 'balance', 2)
    assert_includes Fatal::Sheet.render(result, locale: :en), 'Balance: 2 points'
    assert_includes Fatal::Sheet.render(result, locale: :ru), 'Равновесие: очки 2'
  end

  def test_ineligible_years_and_malformed_files_are_rejected
    assert_raises(Fatal::Error) { put(@character, 0, 'balance', 1) }
    assert_raises(Fatal::Error) { put(@character, 1, 'nonexistent', 1) }
    assert_raises(Fatal::Error) { put(@character, 1, 'sexual_adeptness', 1) }
    assert_raises(Fatal::Error) { put(@character, 16, 'sexual_adeptness', 1) }
    assert_raises(Fatal::Error) { put(@character, 1, 'weapon_specific', 1, "Sword\tSpear") }
    assert_raises(Fatal::Error) { put(@character, 1, 'nonexistent', 0) }
    @character['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'balance', 'specialization' => nil, 'points' => 6 }]
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(@character) }
  end

  def test_version_five_upgrades_without_rerolling
    old = @character.merge('version' => 5).reject { |key, _| key == 'skill_allocations' }
    result = put(old, 1, 'balance', 2)
    assert_equal 5, old['version']
    assert_equal 6, result['version']
    assert_equal old['skill_point_rolls'], result['skill_point_rolls']
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'character.json')
      Fatal::Sheet.write(path, result)
      assert_equal result, Fatal::Sheet.read(path)
    end
  end

  def test_legacy_unspecified_weapon_mastery_remains_readable_and_removable
    @character['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'weapon_mastery', 'specialization' => nil, 'points' => 1 }]
    assert Fatal::Rules.validate!(@character)
    assert_includes Fatal::Sheet.render(@character, locale: :en), 'specialization not specified'
    assert_empty put(@character, 1, 'weapon_mastery', 0)['skill_allocations']
    assert_raises(Fatal::Error) { put(@character, 1, 'weapon_mastery', 2) }
  end

  def test_previous_year_practice_is_explicit_and_preserved
    character = put(@character, 2, 'balance', 1)
    allocation = character['skill_allocations'].first
    assert_equal 'unknown', Fatal::SkillLedger.practice_status(character, allocation)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'previous-year practice requirement'
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :skill_previous_practice_unresolved
    practiced = Fatal::SkillLedger.set_practice(character, year: 1, id: 'balance', specialization: nil, practiced: true)
    refute character.key?('skill_practice')
    assert_equal 'met', Fatal::SkillLedger.practice_status(practiced, allocation)
    refute_includes Fatal::Domain::Character.from(practiced).pending_decisions.map(&:id), :skill_previous_practice_unresolved
    restored = JSON.parse(JSON.generate(practiced))
    assert Fatal::Rules.validate!(restored)
    assert_equal true, Fatal::SkillLedger.practice_for(restored, year: 1, id: 'balance')['practiced']
    denied = Fatal::SkillLedger.set_practice(restored, year: 1, id: 'balance', specialization: nil, practiced: false)
    assert_equal 'unmet', Fatal::SkillLedger.practice_status(denied, allocation)
    assert_includes Fatal::Domain::Character.from(denied).pending_decisions.map(&:id), :skill_previous_practice_unmet
    cleared = Fatal::SkillLedger.set_practice(denied, year: 1, id: 'balance', specialization: nil, practiced: nil)
    assert_equal 'unknown', Fatal::SkillLedger.practice_status(cleared, allocation)
    assert_empty cleared['skill_practice']
    assert_raises(Fatal::Error) { Fatal::SkillLedger.set_practice(character, year: 17, id: 'sexual_adeptness', specialization: nil, practiced: true) }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character.merge('skill_practice' => [{ 'year' => 1 }])) }
  end

  def test_practice_is_specific_and_first_year_is_unknown
    character = put(@character, 1, 'aim', 1, 'Bow')
    character = put(character, 2, 'aim', 1, 'Bow')
    character = Fatal::SkillLedger.set_practice(character, year: 1, id: 'aim', specialization: 'Bow', practiced: true)
    assert_equal 'unknown', Fatal::SkillLedger.practice_status(character, character['skill_allocations'].find { |entry| entry['year'] == 1 })
    assert_equal 'met', Fatal::SkillLedger.practice_status(character, character['skill_allocations'].find { |entry| entry['year'] == 2 })
    assert_nil Fatal::SkillLedger.practice_for(character, year: 1, id: 'aim', specialization: 'Crossbow')
    character = Fatal::SkillLedger.set_practice(character, year: 1, id: 'aim', specialization: 'bow', practiced: false)
    assert_equal 1, character['skill_practice'].length
    assert_equal 'unmet', Fatal::SkillLedger.practice_status(character, character['skill_allocations'].find { |entry| entry['year'] == 2 })
  end

  def test_general_armor_practice_and_learning_match_localized_specializations
    character = put(@character, 2, 'armor_general_type', 1, 'Light')
    character = Fatal::SkillLedger.set_practice(character, year: 1, id: 'armor_general_type', specialization: 'лёгкий', practiced: true)
    character = Fatal::SkillLedger.set_learning(character, id: 'armor_general_type', specialization: 'лёгкий', variant: nil, attempts: 2)
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'met', Fatal::SkillLedger.practice_status(restored, restored['skill_allocations'].first)
    assert_equal 2, Fatal::SkillLedger.learning_for(restored, id: 'armor_general_type', specialization: 'Light')['attempts']
    entries = Fatal::Domain::Character.from(restored).skills.invested_entries.select { |entry| entry.id == 'armor_general_type' }
    assert_equal 1, entries.length
    updated = Fatal::SkillLedger.set_practice(restored, year: 1, id: 'armor_general_type', specialization: 'Light', practiced: false)
    updated = Fatal::SkillLedger.set_learning(updated, id: 'armor_general_type', specialization: 'Light', variant: nil, attempts: 3)
    assert_equal 1, updated['skill_practice'].length
    assert_equal 1, updated['skill_learning'].length
    assert_equal 'лёгкий', updated['skill_learning'].first['specialization']
    assert_equal 'unmet', Fatal::SkillLedger.practice_status(updated, updated['skill_allocations'].first)
    assert_equal 2, restored['skill_learning'].first['attempts']
  end
end
