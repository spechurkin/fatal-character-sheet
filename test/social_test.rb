# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class SocialTest < Minitest::Test
  class SequenceRandom
    def initialize(*values)
      @values = values
    end

    def rand(range)
      value = @values.shift || range.begin
      raise "#{value} outside #{range}" unless range.cover?(value)

      value
    end
  end

  def row(race, roll, birth_status = 'legitimate')
    Fatal::Social.row(race: race, roll: roll, birth_status: birth_status)
  end

  def test_coin_weight_reports_both_conflicting_book_rules
    weights = Fatal::Currency.coin_weight_options(240)
    assert_equal Rational(15, 8), weights['ounce_rule']
    assert_equal 1, weights['pound_rule']
    assert_nil Fatal::Currency.coin_weight_options(-1)
    assert_nil Fatal::Currency.coin_weight_options(1.5)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    assert_includes Fatal::Sheet.render(character, locale: :en), '240-coins-per-pound rule'
    assert_includes Fatal::Sheet.render(character, locale: :ru), '240 монет на фунт'
  end

  def test_social_class_boundaries_and_birth_modifiers
    assert_equal 'slave', row('Human', 30).first
    assert_equal 'peasant', row('Human', 31).first
    assert_equal 'serf', row('Human', 94).first
    assert_equal 'nobility', row('Human', 98).first
    assert_equal 'royalty', row('Human', 100).first
    assert_equal 'nobility', row('Human', 100, 'illegitimate').first
    assert_equal 'slave', row('Human', 32, 'illegitimate').first
    assert_equal 'peasant', row('Anakim', 100, 'illegitimate').first
    assert_nil row('Troll, Hill', 100, 'not_applicable')
  end

  def test_generates_birthday_class_funds_and_only_child
    random = SequenceRandom.new(13, 12, 20, 100, 100, 1, 2, 3, 4, 5, 100, 1)
    social = Fatal::Social.generate(race: 'Human', random: random)
    assert_equal [13, 31], social.values_at('birthday_month', 'birthday_day')
    assert_equal 'legitimate', social['birth_status']
    assert_equal 100, social['class_roll']
    assert_equal [1, 2, 3, 4, 5], social['funds_rolls']
    assert_equal 'capital', Fatal::Social.birthplace(social, race: 'Human')
    assert_equal [0, 0, 1], social.values_at('brothers', 'sisters', 'birth_rank')
    assert Fatal::Social.valid?(social, race: 'Human')
  end

  def test_brown_dwarves_receive_no_funds_even_for_a_rich_class_roll
    social = Fatal::Social.generate(race: 'Dwarf, Brown', random: SequenceRandom.new(1, 1, 1, 100, 100, 1, 1))
    assert_equal 'royalty', row('Dwarf, Brown', social['class_roll']).first
    assert_empty social['funds_rolls']
    assert Fatal::Social.valid?(social, race: 'Dwarf, Brown')
  end

  def test_sibling_table_and_racial_adjustments
    assert_equal [6, 0], Fatal::Social.siblings('Human', SequenceRandom.new(30, 6))
    assert_equal [0, 6], Fatal::Social.siblings('Human', SequenceRandom.new(31, 6))
    assert_equal [4, 4], Fatal::Social.siblings('Human', SequenceRandom.new(66, 4, 4))
    assert_equal [8, 8], Fatal::Social.siblings('Kobold', SequenceRandom.new(100, 8, 8))
    assert_equal [0, 0], Fatal::Social.siblings('Dwarf', SequenceRandom.new(35))
    assert_equal [0, 0], Fatal::Social.siblings('Anakim', SequenceRandom.new)
  end

  def test_missing_class_table_and_ogre_birthplace
    social = Fatal::Social.generate(race: 'Troll, Hill', random: SequenceRandom.new)
    assert_nil social['class_roll']
    assert_nil Fatal::Social.birthplace(social, race: 'Troll, Hill')
    assert Fatal::Social.valid?(social, race: 'Troll, Hill')
    ogre = { 'class_roll' => 20, 'birth_status' => 'not_applicable', 'birthplace_roll' => 90 }
    assert_equal 'hamlet', Fatal::Social.birthplace(ogre, race: 'Ogre')
    ogre['birthplace_roll'] = 91
    assert_equal 'village', Fatal::Social.birthplace(ogre, race: 'Ogre')
  end

  def test_races_without_marriage_have_no_birth_status_roll
    %w[Kobold Ogre].each do |race|
      social = Fatal::Social.generate(race: race, random: SequenceRandom.new)
      assert_equal 'not_applicable', social['birth_status']
      assert Fatal::Social.valid?(social, race: race)
    end
  end

  def test_all_races_generate_valid_social_backgrounds
    Fatal::Rules::RACES.each do |race, _|
      10.times do |seed|
        social = Fatal::Social.generate(race: race, random: Random.new(seed))
        assert Fatal::Social.valid?(social, race: race), "#{race}, seed #{seed}"
      end
    end
  end

  def test_current_version_roundtrip_and_skill_edit_do_not_drop_social
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['skill_point_rolls'][0] = 3
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    updated = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'balance', specialization: nil, points: 1)
    assert_equal 37, updated['version']
    assert_equal character['social'], updated['social']
    assert_equal updated, JSON.parse(JSON.generate(updated))
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Social class:'
    assert_includes Fatal::Sheet.render(updated, locale: :ru), 'Порядок рождения:'
    updated['social']['birthday_month'] = 14
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(updated) }
  end

  def test_version_seven_social_data_survives_skill_edit
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 7
    character.delete('occupation')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['skill_point_rolls'][0] = 3
    updated = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'balance', specialization: nil, points: 1)
    assert_equal 7, updated['version']
    assert_equal character['social'], updated['social']
    assert Fatal::Rules.validate!(updated)
  end
end
