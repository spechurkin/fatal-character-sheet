# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class NamesTest < Minitest::Test
  def test_dwarven_table_boundaries_and_rerolls
    assert_equal 'Anshelmus', Fatal::Names.result(race: 'Dwarf, Black', gender: 'Male', roll: 1)
    assert_equal 'Wortwinus', Fatal::Names.result(race: 'Dwarf, White', gender: 'Male', roll: 96)
    assert_nil Fatal::Names.result(race: 'Dwarf, White', gender: 'Male', roll: 97)
    assert_nil Fatal::Names.result(race: 'Dwarf, White', gender: 'Male', roll: 100)
    assert_equal 'Adelheidis', Fatal::Names.result(race: 'Dwarf, Brown', gender: 'Female', roll: 1)
    assert_equal 'Adelheidis', Fatal::Names.result(race: 'Dwarf, Brown', gender: 'Female', roll: 5)
    assert_equal 'Aleidis', Fatal::Names.result(race: 'Dwarf, Brown', gender: 'Female', roll: 6)
    assert_equal 'Reinhedis', Fatal::Names.result(race: 'Dwarf, Brown', gender: 'Female', roll: 100)
    assert_nil Fatal::Names.result(race: 'Human', gender: 'Female', roll: 1)
    assert_nil Fatal::Names.result(race: 'Dwarf, Unknown', gender: 'Female', roll: 1)
    assert (1..96).all? { |roll| Fatal::Names.result(race: 'Dwarf, Black', gender: 'Male', roll: roll).is_a?(String) }
    assert (1..100).all? { |roll| Fatal::Names.result(race: 'Dwarf, White', gender: 'Female', roll: roll).is_a?(String) }
  end

  def test_bugbear_name_tables_cover_all_rolls_and_preserve_four_dice
    assert_equal 'Aarinn Vestvindr', Fatal::Names.bugbear_result(gender: 'Male', rolls: [1, 1, 100, 100])
    assert_equal 'Adalbera Vevor', Fatal::Names.bugbear_result(gender: 'Female', rolls: [1, 1, 100, 100])
    %w[Male Female].each do |gender|
      4.times do |index|
        (1..100).each do |value|
          rolls = [1, 1, 1, 1]
          rolls[index] = value
          refute_nil Fatal::Names.bugbear_result(gender: gender, rolls: rolls)
        end
      end
    end
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Bugbear', gender: 'Female', age_years: 25)
    random = Object.new
    values = [1, 1, 100, 100]
    random.define_singleton_method(:rand) { |range| raise unless range == (1..100); values.shift }
    saved = Fatal::Names.roll(character, random: random)
    assert_equal 'Adalbera Vevor', saved['name']
    assert_equal [1, 1, 100, 100], saved['name_roll_history'].last['rolls']
    assert_equal character['body_rolls'], saved['body_rolls']
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :ru), '1, 1, 100, 100'
    restored['name_roll_history'].last['rolls'][0] = 0
    assert_equal 'errors.invalid_name_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }.key
  end

  def test_human_and_anakim_tables_preserve_all_surname_overlaps
    assert (1..1000).all? { |roll| Fatal::Names.human_options('male_first', roll).one? }
    assert (1..100).all? { |roll| Fatal::Names.human_options('female_first', roll).one? }
    overlaps = (1..1000).select { |roll| Fatal::Names.human_options('surname', roll).length > 1 }
    assert_equal [120] + (301..350).to_a, overlaps
    assert_equal %w[Brettenham Brettingham], Fatal::Names.human_options('surname', 120)
    assert_equal %w[Hall Harcourt], Fatal::Names.human_options('surname', 301)
    assert_equal ['West’’'], Fatal::Names.human_options('surname', 971)
  end

  def test_surname_conflict_requires_explicit_choice_without_rerolling
    original = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Human', gender: 'Male', age_years: 25)
    random = Object.new
    values = [1, 120]
    random.define_singleton_method(:rand) { |range| raise unless range == (1..1000); values.shift }
    pending = Fatal::Names.roll(original, random: random)
    entry = pending['name_roll_history'].last
    assert_equal [1, 120], entry['rolls']
    assert_equal 'Original', pending['name']
    assert_nil entry['result']
    assert_includes Fatal::Rules.domain_for(pending).pending_decisions.map(&:id), :surname_conflict
    assert_includes Fatal::Sheet.render(pending, locale: :ru), 'Brettenham, Brettingham'
    assert_raises(Fatal::Error) { Fatal::Names.roll(pending, random: random) }
    assert_raises(Fatal::Error) { Fatal::Names.choose_surname(pending, choice: 'Other') }
    saved = Fatal::Names.choose_surname(pending, choice: 'Brettingham')
    assert_equal 'Abelot Brettingham', saved['name']
    assert_equal [1, 120], saved['name_roll_history'].last['rolls']
    refute_includes Fatal::Rules.domain_for(saved).pending_decisions.map(&:id), :surname_conflict
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    refute original.key?('name_roll_history')
  end

  def test_explicit_rolls_preserve_rerolls_and_unrelated_character_data
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Dwarf, Black', gender: 'Male', age_years: 25)
    random = Object.new
    values = [99, 1]
    random.define_singleton_method(:rand) { |range| raise unless range == (1..100); values.shift }
    pending = Fatal::Names.roll(character, random: random)
    assert_equal 'Original', pending['name']
    assert_nil pending['name_roll_history'].last['result']
    resolved = Fatal::Names.roll(pending, random: random)
    assert_equal 'Anshelmus', resolved['name']
    assert_equal [99, 1], resolved['name_roll_history'].map { |entry| entry['roll'] }
    assert_equal character['ability_rolls'], resolved['ability_rolls']
    assert_equal character['body_rolls'], resolved['body_rolls']
    refute character.key?('name_roll_history')
    restored = JSON.parse(JSON.generate(resolved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'roll again'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Anshelmus'
    restored['name_roll_history'][0]['roll'] = 101
    assert_equal 'errors.invalid_name_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }.key
  end

  def test_elven_tables_preserve_gaps_and_overlaps
    assert_equal [753, 817, 818], (1..1000).select { |roll| Fatal::Names.elf_options('Male', roll).empty? }
    assert_equal [271, 272], (1..1000).select { |roll| Fatal::Names.elf_options('Male', roll).length > 1 }
    assert_equal %w[Ceolwulf Ceoluulf], Fatal::Names.elf_options('Male', 271)
    assert (1..100).all? { |roll| Fatal::Names.elf_options('Female', roll).one? }
    assert_equal ['Acha'], Fatal::Names.elf_options('Female', 1)
  end

  def test_elven_conflicts_and_missing_rows_require_explicit_resolution
    original = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Elf, Light', gender: 'Male', age_years: 25)
    [271, 753, 817].each do |value|
      random = Object.new
      random.define_singleton_method(:rand) { |range| raise unless range == (1..1000); value }
      pending = Fatal::Names.roll(original, random: random)
      entry = pending['name_roll_history'].last
      assert_equal value, entry['roll']
      assert_nil entry['result']
      assert_equal 'Original', pending['name']
      decision = Fatal::Rules.domain_for(pending).pending_decisions.find { |item| item.id == :elf_name_conflict }
      assert_equal(value == 817 ? 956 : 955, decision.source_page)
      assert_raises(Fatal::Error) { Fatal::Names.roll(pending, random: random) }
      assert_raises(Fatal::Error) { Fatal::Names.choose_elf_name(pending, choice: '') }
      choice = value == 271 ? 'Ceoluulf' : 'Referee name'
      assert_raises(Fatal::Error) { Fatal::Names.choose_elf_name(pending, choice: 'Other') } if value == 271
      assert_includes Fatal::Sheet.render(pending, locale: :ru), value.to_s
      saved = Fatal::Names.choose_elf_name(pending, choice: choice)
      assert_equal choice, saved['name']
      assert_equal value, saved['name_roll_history'].last['roll']
      assert_equal original['body_rolls'], saved['body_rolls']
      assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
      refute_includes Fatal::Rules.domain_for(saved).pending_decisions.map(&:id), :elf_name_conflict
    end
  end

  def test_kobold_names_cover_both_tables_and_preserve_roll
    %w[Male Female].each do |gender|
      assert (1..1000).all? { |roll| Fatal::Names.kobold_result(gender: gender, roll: roll).is_a?(String) }
    end
    assert_equal 'Abadi', Fatal::Names.kobold_result(gender: 'Male', roll: 1)
    assert_equal 'Zainuri', Fatal::Names.kobold_result(gender: 'Male', roll: 1000)
    assert_equal 'Adinda', Fatal::Names.kobold_result(gender: 'Female', roll: 1)
    assert_equal 'Yustiani', Fatal::Names.kobold_result(gender: 'Female', roll: 1000)
    assert_nil Fatal::Names.kobold_result(gender: 'Male', roll: 1001)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Kobold', gender: 'Female', age_years: 25)
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..1000); 1000 }
    saved = Fatal::Names.roll(character, random: random)
    assert_equal 'Yustiani', saved['name']
    assert_equal 1000, saved['name_roll_history'].last['roll']
    assert_equal character['body_rolls'], saved['body_rolls']
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Yustiani'
    restored['name_roll_history'].last['roll'] = 1001
    assert_equal 'errors.invalid_name_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }.key
  end

  def test_subterranean_troll_names_preserve_female_overlap
    assert (1..1000).all? { |roll| Fatal::Names.troll_options('Male', roll).one? }
    assert_equal [192], (1..1000).select { |roll| Fatal::Names.troll_options('Female', roll).length != 1 }
    assert_equal %w[Eileithyia Ekhidna], Fatal::Names.troll_options('Female', 192)
    assert_equal ['Adeimon'], Fatal::Names.troll_options('Male', 1)
    assert_equal ['Xenokles'], Fatal::Names.troll_options('Male', 1000)
    assert_equal ['Aethra'], Fatal::Names.troll_options('Female', 1)
    assert_equal ['Xuthe'], Fatal::Names.troll_options('Female', 1000)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Troll, Subterranean', gender: 'Female', age_years: 25)
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..1000); 192 }
    pending = Fatal::Names.roll(character, random: random)
    assert_nil pending['name_roll_history'].last['result']
    assert_equal 'Original', pending['name']
    decision = Fatal::Rules.domain_for(pending).pending_decisions.find { |item| item.id == :troll_name_conflict }
    assert_equal 962, decision.source_page
    assert_includes Fatal::Sheet.render(pending, locale: :ru), 'Eileithyia, Ekhidna'
    assert_raises(Fatal::Error) { Fatal::Names.roll(pending, random: random) }
    assert_raises(Fatal::Error) { Fatal::Names.choose_elf_name(pending, choice: 'Other') }
    saved = Fatal::Names.choose_elf_name(pending, choice: 'Ekhidna')
    assert_equal 'Ekhidna', saved['name']
    assert_equal 192, saved['name_roll_history'].last['roll']
    assert_equal character['body_rolls'], saved['body_rolls']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    refute_includes Fatal::Rules.domain_for(saved).pending_decisions.map(&:id), :troll_name_conflict
  end

  def test_ogre_and_troll_nicknames_preserve_two_rolls_and_book_gender_scope
    expected = {
      'Ogre' => ['Ass-Beater', 'Shit-Squisher'],
      'Ogre, Cliff' => ['Body-Bumper', 'Wanderer-Tosser'],
      'Ogre, Gruagach' => ['Dumb-Ass', 'Stupid-Shit'],
      'Ogre, Kinder-fresser' => ['Baby-Abductor', 'Son-Thief'],
      'Troll, Borbytingarna' => ['Ass-Clawer', 'Shit-Tearer'],
      'Troll, Hill' => ['Ass-Clawer', 'Shit-Tearer']
    }
    expected.each do |race, names|
      assert_equal names[0], Fatal::Names.nickname_result(race: race, gender: 'Male', rolls: [1, 1])
      assert_equal names[1], Fatal::Names.nickname_result(race: race, gender: 'Male', rolls: [100, 100])
      2.times do |index|
        (1..100).each do |value|
          rolls = [1, 1]
          rolls[index] = value
          refute_nil Fatal::Names.nickname_result(race: race, gender: 'Male', rolls: rolls)
        end
      end
      if race.start_with?('Ogre')
        assert_nil Fatal::Names.nickname_result(race: race, gender: 'Female', rolls: [1, 1])
      else
        assert_equal names[0], Fatal::Names.nickname_result(race: race, gender: 'Female', rolls: [1, 1])
      end
    end
    assert_equal 'Dumb-Ass', Fatal::Names.nickname_result(race: 'Ogre, Gruagach', gender: 'Male', rolls: [1, 33])
    assert_equal 'Dumb-Fuck', Fatal::Names.nickname_result(race: 'Ogre, Gruagach', gender: 'Male', rolls: [1, 34])
    assert_equal 'Dumb-Shit', Fatal::Names.nickname_result(race: 'Ogre, Gruagach', gender: 'Male', rolls: [1, 67])
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Original', race: 'Troll, Hill', gender: 'Female', age_years: 25)
    random = Object.new
    values = [1, 100]
    random.define_singleton_method(:rand) { |range| raise unless range == (1..100); values.shift }
    saved = Fatal::Names.roll(character, random: random)
    assert_equal 'Ass-Tearer', saved['name']
    assert_equal [1, 100], saved['name_roll_history'].last['rolls']
    assert_equal character['body_rolls'], saved['body_rolls']
    restored = JSON.parse(JSON.generate(saved))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Ass-Tearer'
    restored['name_roll_history'].last['rolls'][0] = 0
    assert_equal 'errors.invalid_name_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }.key
  end

  def test_sheet_explains_missing_female_ogre_nickname_table
    female = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Ogre, Cliff', gender: 'Female', age_years: 25)
    male = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Ogre, Cliff', gender: 'Male', age_years: 25)
    assert_includes Fatal::Sheet.render(female, locale: :en), 'No female ogre nickname table'
    assert_includes Fatal::Sheet.render(female, locale: :ru), 'Таблица женских прозвищ огров отсутствует'
    refute_includes Fatal::Sheet.render(male, locale: :en), 'No female ogre nickname table'
    named = female.merge('name' => 'Chosen name')
    refute_includes Fatal::Sheet.render(named, locale: :en), 'No female ogre nickname table'
  end

end
