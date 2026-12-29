# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class SkillRequirementsTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(5))
                                        .generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 20
    @character['skill_point_rolls'] = Array.new(20, 1)
    @character['skill_point_rolls'][0, 3] = [10, 10, 10]
    @character['abilities'].each_value { |scores| scores.each_key { |name| scores[name] = 100 } }
    @character['abilities']['Intelligence']['Math'] = 98
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
  end

  def put(character, year, id, points, specialization = nil)
    Fatal::SkillLedger.replace(character, year: year, skill_id: id, points: points, specialization: specialization)
  end

  def statuses(character, id, specialization = nil)
    Fatal::SkillRequirements.evaluate(character, id: id, specialization: specialization).map { |rule| rule['status'] }
  end

  def test_skill_prerequisite_requires_known_skill_and_modifier
    character = put(@character, 1, 'math_algebra', 1)
    assert_equal %w[unknown met], statuses(character, 'math_algebra')
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'знать навык «Математика: основы», модификатор не ниже 5: не определено'
    character = put(character, 1, 'math_fundamental', 1)
    assert_equal %w[unmet met], statuses(character, 'math_algebra')
    character = put(character, 1, 'math_fundamental', 5)
    assert_equal %w[met met], statuses(character, 'math_algebra')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Math, Fundamental known, modifier at least 5: met now'
  end

  def test_forgery_literacy_can_come_from_education_or_a_reading_skill
    character = JSON.parse(JSON.generate(@character))
    status = character['social']['birth_status']
    literate_roll = (1..100).find { |roll| Fatal::Social.row(race: 'Human', roll: roll, birth_status: status)[3] }
    illiterate_roll = (1..100).find { |roll| !Fatal::Social.row(race: 'Human', roll: roll, birth_status: status)[3] }
    character['social']['class_roll'] = literate_roll
    assert_equal ['met'], statuses(character, 'forgery')
    character['social']['class_roll'] = illiterate_roll
    assert_equal ['unknown'], statuses(character, 'forgery')
    character['skill_allocations'] = [{ 'year' => 1, 'skill_id' => 'language_read_write', 'specialization' => 'Sapian', 'points' => 1 }]
    assert_equal ['met'], statuses(character, 'forgery')
    assert_includes Fatal::Sheet.requirement_text(Fatal::SkillRequirements.evaluate(character, id: 'forgery').first, locale: :ru), 'грамотность'
  end

  def test_incomplete_occupation_keeps_unmet_skill_modifier_unresolved
    character = @character.dup
    character['age'] = character['age'].merge('years' => 10)
    character['skill_point_rolls'] = Array.new(10, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::Occupation.choose(character, 'acrobat')
    character = put(character, 1, 'math_fundamental', 1)
    assert_equal %w[unknown unmet], statuses(character, 'math_algebra')
    character = Fatal::Occupation.choose(character, 'baker')
    assert_equal %w[unmet unmet], statuses(character, 'math_algebra')
  end

  def test_ability_and_creation_point_requirements_are_independent
    character = put(@character, 1, 'ambidexterity', 1)
    assert_equal %w[unmet unmet], statuses(character, 'ambidexterity')
    character['abilities']['Dexterity']['Hand-Eye Coordination'] = 145
    character = put(character, 1, 'ambidexterity', 5)
    assert_equal %w[met met], statuses(character, 'ambidexterity')
  end

  def test_spellcasting_occupation_is_confirmed_only_for_known_casters
    character = JSON.parse(JSON.generate(@character))
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    %w[chancellor druid hierophant mage sorcerer].each do |id|
      selected = Fatal::Occupation.choose(character, id)
      assert_equal ['met'], statuses(selected, 'spellcasting_familiarity'), id
      assert_equal ['met'], statuses(selected, 'spellcasting_specific', 'Fire'), id
    end
    baker = Fatal::Occupation.choose(character, 'baker')
    assert_equal ['unknown'], statuses(baker, 'spellcasting_specific', 'Fire')
    assert_includes Fatal::Sheet.requirement_text(Fatal::SkillRequirements.evaluate(baker, id: 'spellcasting_specific', specialization: 'Fire').first,
                                                  locale: :ru), 'профессия жреца или волшебника'
  end

  def test_mathematical_potential_is_an_independent_requirement
    character = put(@character, 1, 'math_fundamental', 8)
    character = put(character, 2, 'math_fundamental', 7)
    character['abilities']['Intelligence']['Math'] = 80
    assert_equal %w[met unmet], statuses(character, 'math_algebra')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Highest possible mathematics with training: fractions'
    character['abilities']['Intelligence']['Math'] = 120
    assert_equal 'met', statuses(character, 'math_geometry').last
    assert_equal 'unmet', statuses(character, 'math_trigonometry').last
    character['abilities']['Intelligence']['Math'] = 150
    assert_equal 'met', statuses(character, 'math_trigonometry').last
    character['abilities']['Intelligence']['Math'] = 301
    assert_equal 'unknown', statuses(character, 'math_trigonometry').last
  end

  def test_weapon_mastery_uses_points_in_the_matching_weapon
    character = put(@character, 1, 'weapon_specific', 8, 'Sword')
    character = put(character, 1, 'weapon_mastery', 1, 'Sword')
    character = put(character, 2, 'weapon_specific', 7, 'sword')
    character = put(character, 2, 'weapon_mastery', 2, 'Sword')
    character = put(character, 3, 'weapon_mastery', 2, 'Sword')
    assert_equal %w[met met], statuses(character, 'weapon_mastery', 'Sword')
    assert_equal %w[unmet unmet], statuses(character, 'weapon_mastery', 'Spear')
  end

  def test_weapon_mastery_requirements_follow_localized_weapon_names
    character = put(@character, 1, 'weapon_specific', 8, 'Broadsword')
    character = put(character, 1, 'weapon_mastery', 1, 'Broadsword')
    character = put(character, 2, 'weapon_specific', 7, 'Broadsword')
    character = put(character, 2, 'weapon_mastery', 2, 'Broadsword')
    character = put(character, 3, 'weapon_mastery', 2, 'Broadsword')
    assert_equal %w[met met], statuses(character, 'weapon_mastery', 'Широкий меч')
    assert_equal %w[unmet unmet], statuses(character, 'weapon_mastery', 'Короткий меч')
  end

  def test_unresolved_rules_and_missing_specialization_are_not_guessed
    assert_equal Array.new(5, 'unknown'), statuses(@character, 'chemistry')
    assert_equal %w[unknown unmet], statuses(@character, 'weapon_mastery')
  end

  def test_racial_skill_can_satisfy_a_prerequisite_without_spending_points
    character = Fatal::Rules::Generator.new(random: Random.new(16))
                                       .generate(name: '', race: 'Dwarf, Black', gender: 'Male')
    character['age']['years'] = 60
    character['skill_point_rolls'] = Array.new(60, 1)
    character['skill_point_rolls'][0] = 2
    character['abilities']['Physique']['Strength'] = 150
    character['abilities']['Intelligence']['Spatial'] = 150
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = put(character, 1, 'armorsmithing', 1)
    assert_equal ['met'], statuses(character, 'armorsmithing')
  end

  def test_requirement_targets_refer_to_known_skills
    Fatal::SkillDefinition.catalog.each_value do |definition|
      definition.requirements.each do |requirement|
        next unless requirement['skill_id']

        assert Fatal::SkillDefinition.catalog.key?(requirement['skill_id']), definition.id
      end
    end
  end
end


