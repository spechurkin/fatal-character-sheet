# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class LanguagesTest < Minitest::Test
  def test_missing_anakim_intelligence_roll_does_not_produce_language_limits
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Anakim', gender: 'Male', age_years: 25)
    character['version'] = 33
    character['anakim_traits'] = [73]
    character['anakim_trait_details'] = [nil]
    character['anakim_physical_traits'] = [nil]
    row = Fatal::Social.row(race: 'Anakim', roll: 51, birth_status: 'legitimate')
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 51,
                               'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    character['occupation'] = { 'roll' => 381, 'choice' => nil }
    character['druid_written_languages'] = ['Sapian']
    assert Fatal::Rules.validate!(character)
    profile = Fatal::Languages.profile(character)
    assert_nil profile['language_limit']
    assert_nil profile['intelligence_limit']
    assert_equal 'unknown', Fatal::Languages.druid_literacy_status(character)
    assert_raises(Fatal::Error) { Fatal::Languages.choose_druid_written(character, ['Sapian']) }
    assert_empty Fatal::Languages.choose_druid_written(character, [])['druid_written_languages']
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Language capacity is unresolved or outside the published table.'
    assert_includes sheet, 'Vocabulary limit example: ?'
    assert_includes sheet, 'Highest possible mathematics with training: ?'
    assert_includes sheet, 'Unfamiliar object assembly limit (pieces): ?'
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 2 }
    resolved = Fatal::AnakimTraits.roll_missing_misc(character, random: random)
    refute_nil Fatal::Languages.profile(resolved)['language_limit']
    refute_nil Fatal::Languages.profile(resolved)['intelligence_limit']
    assert_equal ['Sapian'], character['druid_written_languages']
    assert_equal ['Sapian'], resolved['druid_written_languages']
  end

  def test_capacity_boundaries_and_racial_coverage
    { 1 => 0, 18 => 0, 19 => 1, 66 => 1, 67 => 2, 96 => 2, 97 => 3,
      126 => 3, 127 => 4, 294 => 10, 295 => 11, 300 => 11 }.each do |score, expected|
      assert_equal expected, Fatal::Languages.capacity(score)
    end
    assert_nil Fatal::Languages.capacity(0)
    assert_nil Fatal::Languages.capacity(301)
    assert_equal Fatal::Rules::RACES.map(&:first).sort, Fatal::Languages::RACIAL.keys.sort
    assert_equal 'kobold_buggeric', Fatal::Languages::RACIAL['Bugbear']
  end

  def test_distinct_spoken_and_written_specializations_count_once
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 5
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(2))
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'language_speak', specialization: 'Sapian', points: 2)
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'language_read_write', specialization: 'SAPIAN', points: 2)
    assert_equal ['sapian'], Fatal::Languages.recorded(character).map(&:downcase)
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Обычный язык расы: сапианский'
    character = Fatal::Languages.choose_native(character, ' Sapian ')
    assert_equal ['sapian'], Fatal::Languages.recorded(character).map(&:downcase)
    speaking = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('language_speak'), specialization: 'SAPIAN')
    reading = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('language_read_write'), specialization: 'Sapian')
    assert speaking.native_speech?(character)
    assert_nil speaking.total_modifier(character)
    refute reading.native_speech?(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'native speech, no check'
    assert_equal character, JSON.parse(JSON.generate(character))
    assert_nil Fatal::Languages.choose_native(character, '')['native_language']
    assert_raises(Fatal::Error) { Fatal::Languages.choose_native(character, "bad\nname") }
    character['version'] = 22
    assert Fatal::Rules.validate!(character)
  end

  def test_conflicting_limits_are_reported_instead_of_guessed
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities'].each_value { |scores| scores.each_key { |key| scores[key] = 100 } }
    character['abilities']['Intelligence']['Language'] = 30
    profile = Fatal::Languages.profile(character)
    assert_equal 1, profile['language_limit']
    assert_equal 2, profile['intelligence_limit']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'skill description instead refers to overall Intelligence'
  end

  def test_anakim_trait_languages_are_recorded_once_and_localized
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 32
    character['anakim_traits'] = [90, 94, 90]
    character.delete('anakim_skill_traits')
    character.delete('anakim_natural_weapon_traits')
    character.delete('anakim_appearance_traits')
    character.delete('anakim_wisdom_traits')
    character['anakim_trait_details'] = [{ 'Language' => 10 }, { 'Language' => 20 }, { 'Language' => 30 }]
    character = Fatal::Languages.choose_native(character, 'Демонический')
    assert_equal %w[demonic underworld], Fatal::Languages.trait_languages(character)
    assert_equal 2, Fatal::Languages.recorded(character).length
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Language known from an Anakim trait: Demonic'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Язык, известный благодаря черте анаким: Язык подземного мира'
    refute Fatal::Languages.native_speech?(character, 'language_speak', 'Underworld')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['version'] = 30
    assert_empty Fatal::Languages.trait_languages(character)
  end
end
