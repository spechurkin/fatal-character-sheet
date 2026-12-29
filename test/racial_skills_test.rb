# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class RacialSkillsTest < Minitest::Test
  def test_anakim_animal_trait_grants_skill_points
    sheet = character('Anakim')
    sheet['version'] = 31
    sheet['anakim_traits'] = [63, 63]
    assert_equal 3, Fatal::RacialSkills.bonus(sheet, 'animal_handling')
    assert_equal 3, Fatal::RacialSkills.bonus(sheet, 'animal_conditioning')
    assert_includes Fatal::Sheet.render(sheet, locale: :en), 'Animal Handling: 0 points; racial bonus +3'
    sheet['anakim_traits'] = [1]
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'animal_handling')
  end

  def character(race, gender = 'Male')
    Fatal::Rules::Generator.new(random: Random.new(16)).generate(name: '', race: race, gender: gender)
  end

  def test_all_races_and_racial_skill_ids_are_covered
    assert_equal Fatal::Rules::RACES.map(&:first).sort, Fatal::RacialSkills::BONUSES.keys.sort
    ids = Fatal::RacialSkills::BONUSES.values.flat_map(&:keys) +
          Fatal::RacialSkills::SPECIFIC.values.flatten(1).map(&:first)
    assert_empty ids.uniq - Fatal::SkillDefinition.catalog.keys
  end

  def test_racial_bonuses_affect_modifier_without_spending_skill_points
    sheet = character('Dwarf, Black')
    definition = Fatal::SkillDefinition.catalog.fetch('blacksmithing')
    base = definition.base_modifier(sheet)
    refute_nil base
    assert_equal base + 8, Fatal::Skill.new(definition: definition).total_modifier(sheet)
    assert_empty sheet['skill_allocations']
    assert_includes Fatal::Sheet.render(sheet, locale: :en), 'Blacksmithing: 0 points; racial bonus +8'
    assert_includes Fatal::Sheet.render(sheet, locale: :ru), 'Кузнечное дело: очки 0; расовый бонус +8'
  end

  def test_racial_points_combine_with_invested_points_for_learning_curve
    sheet = character('Dwarf, Black')
    definition = Fatal::SkillDefinition.catalog.fetch('armorsmithing')
    base = definition.base_modifier(sheet)
    refute_nil base
    assert_equal base + 3 - 17, Fatal::Skill.new(definition: definition).total_modifier(sheet)
    assert_equal base + 5, Fatal::Skill.new(definition: definition, initial_points: 2).total_modifier(sheet)
  end

  def test_gruagach_sense_penalty_is_preserved
    assert_equal(-5, Fatal::RacialSkills.bonus(character('Ogre, Gruagach'), 'smell'))
  end

  def test_underage_character_does_not_receive_adult_skill
    sheet = character('Anakim')
    sheet['age']['years'] = 17
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'sexual_adeptness')
    sheet['age']['years'] = 22
    assert_equal 5, Fatal::RacialSkills.bonus(sheet, 'sexual_adeptness')
  end

  def test_specific_bonuses_match_the_specialization_in_either_locale
    sheet = character('Elf, Light')
    assert_equal 3, Fatal::RacialSkills.bonus(sheet, 'musical_instrument', specialization: 'ПЕНИЕ')
    assert_equal 3, Fatal::RacialSkills.bonus(sheet, 'musical_instrument', specialization: 'Singing')
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'musical_instrument', specialization: 'Lute')
    troll = character('Troll, Hill')
    assert_equal 5, Fatal::RacialSkills.bonus(troll, 'weapon_specific', specialization: 'Когти')
    assert_includes Fatal::Sheet.render(troll, locale: :ru), 'Оружие: конкретный вид (Когти): очки 0; расовый бонус +5; очки профессии 0; модификатор ?'
  end

  def test_cliff_ogre_hurl_choice_matches_catalog_names_across_locales
    sheet = character('Ogre, Cliff')
    sheet['skill_point_rolls'][0] = 2
    sheet = Fatal::RacialSkills.choose_hurl_weapon(sheet, 'Rock')
    sheet = Fatal::SkillLedger.replace(sheet, year: 1, skill_id: 'hurl', specialization: 'Камень', points: 1)
    assert_equal 5, Fatal::RacialSkills.bonus(sheet, 'hurl', specialization: 'Камень')
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'hurl', specialization: 'Дротик')
    assert_equal 1, Fatal::Sheet.render(sheet, locale: :en).lines.count { |line| line.start_with?('  Hurl (') }
  end

  def test_racial_weapon_points_contribute_to_weapon_requirements
    sheet = character('Troll, Hill')
    sheet['age']['years'] = 20
    sheet['skill_point_rolls'] = Array.new(20, 1)
    sheet['skill_point_rolls'][0] = 12
    sheet = Fatal::SkillLedger.replace(sheet, year: 1, skill_id: 'weapon_specific', specialization: 'claws', points: 10)
    requirements = Fatal::SkillRequirements.evaluate(sheet, id: 'weapon_mastery', specialization: 'claws')
    assert_equal 'met', requirements.find { |rule| rule['type'] == 'weapon_points' }['status']
  end

  def test_cliff_ogre_hurl_bonus_is_specific_to_chosen_weapon
    sheet = character('Ogre, Cliff')
    sheet['age']['years'] = 30
    sheet['skill_point_rolls'] = Array.new(30, 1)
    sheet['occupation'] = Fatal::Occupation.generate(sheet, random: Random.new(2))
    sheet['abilities']['Dexterity']['Hand-Eye Coordination'] = 150
    sheet['vision_roll'] = 26
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'hurl', specialization: 'Rock')
    sheet = Fatal::RacialSkills.choose_hurl_weapon(sheet, 'Rock')
    assert_equal 5, Fatal::RacialSkills.bonus(sheet, 'hurl', specialization: 'rock')
    assert_equal 0, Fatal::RacialSkills.bonus(sheet, 'hurl', specialization: 'Spear')
    definition = Fatal::SkillDefinition.catalog.fetch('hurl')
    base = definition.base_modifier(sheet)
    refute_nil base
    assert_equal base, Fatal::Skill.new(definition: definition, specialization: 'Rock').total_modifier(sheet)
    assert_equal base - 10, Fatal::Skill.new(definition: definition, specialization: 'Spear').total_modifier(sheet)
    assert_includes Fatal::Sheet.render(sheet, locale: :en), 'Hurl (Rock)'
  end

  def test_innate_and_invested_specialization_are_not_duplicated
    sheet = character('Elf, Light')
    sheet['skill_point_rolls'][0] = 2
    sheet = Fatal::SkillLedger.replace(sheet, year: 1, skill_id: 'musical_instrument', specialization: 'Пение', points: 1)
    rendered = Fatal::Sheet.render(sheet, locale: :en)
    entries = rendered.lines.grep(/points; racial bonus/)
    assert_equal 1, entries.count { |line| line.include?('Musical Instrument (') }
    assert_includes rendered, 'racial bonus +3'
  end

  def test_unselected_racial_weapon_is_reported
    assert_includes Fatal::Sheet.render(character('Bugbear'), locale: :en), 'a specific weapon still needs to be selected'
    refute_includes Fatal::Sheet.render(character('Human'), locale: :en), 'a specific weapon still needs to be selected'
  end
end
