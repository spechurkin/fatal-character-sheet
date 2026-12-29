# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class WeaponTrainingTest < Minitest::Test
  def test_melee_reference_has_book_types_and_localized_names
    catalog = Fatal::WeaponTraining.melee_catalog
    assert_equal ['A', 'axes_clubs_hammers', 2], catalog.fetch('axe_hand_melee').values_at('attack_type', 'general_type', 'weight')
    assert_equal ['S', 'swords', 15], catalog.fetch('sword_zweihander').values_at('attack_type', 'general_type', 'weight')
    catalog.each do |id, item|
      assert_includes Fatal::WeaponTraining::ATTACK_TYPES, item['attack_type']
      assert_includes Fatal::WeaponTraining::GENERAL_TYPES, item['general_type'] if item['general_type']
      %w[en ru].each { |locale| refute_equal "weapons.#{id}", Fatal::I18n.t(locale, "weapons.#{id}") }
    end
    assert_equal ['SA', nil, 12, 50], catalog.fetch('flail_foot_sprinkler').values_at('attack_type', 'general_type', 'weight', 'price_sp')
    assert_equal ['A', nil, 3, 20], catalog.fetch('bullwhip').values_at('attack_type', 'general_type', 'weight', 'price_sp')
  end

  def test_threshold_and_bonus_for_specific_weapon
    assert_equal ['incomplete', 1], Fatal::WeaponTraining.effect(id: 'weapon_specific', specialty: 'Sword', points: 4).values_at('status', 'remaining')
    assert_equal ['trained', 0], Fatal::WeaponTraining.effect(id: 'weapon_specific', specialty: 'Sword', points: 5).values_at('status', 'bonus')
    assert_equal 0, Fatal::WeaponTraining.effect(id: 'weapon_specific', specialty: 'Sword', points: 9)['bonus']
    assert_equal 1, Fatal::WeaponTraining.effect(id: 'weapon_specific', specialty: 'Sword', points: 10)['bonus']
    assert_equal 1, Fatal::WeaponTraining.effect(id: 'weapon_general_type', specialty: 'Swords', points: 10)['bonus']
    assert_nil Fatal::WeaponTraining.effect(id: 'weapon_specific', specialty: nil, points: 5)
  end

  def test_general_categories_and_unknown_specialization
    assert_equal 'swords', Fatal::WeaponTraining.general_type('Мечи')
    assert_equal 'swords', Fatal::WeaponTraining.general_type('SWORDS')
    assert_equal 'unknown_type', Fatal::WeaponTraining.effect(id: 'weapon_general_type', specialty: 'Longsword', points: 5)['status']
  end

  def test_professional_and_invested_points_contribute_to_same_weapon
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['skill_point_rolls'][0] = 10
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => [], 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::Occupation.choose(character, 'acrobat')
    character = Fatal::OccupationSkills.choose_weapons(character, ['Sword'])
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'sword', points: 5)
    assert_equal 10, Fatal::WeaponTraining.specific_points(character, 'SWORD')
    assert_equal 0, Fatal::WeaponTraining.specific_points(character, 'Bow')
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'occupation points 5'
    assert_includes sheet, 'Proficiency threshold reached; bonus +1'
    character = Fatal::WeaponTraining.choose_attack_type(character, 'Sword', 'A')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Weapon type A:'
    character = Fatal::WeaponTraining.choose_general_type(character, 'sword', 'swords')
    before = Fatal::WeaponTraining.attack_profile(character, specialty: 'Sword', points: 10)
    assert_nil before['total']
    character['skill_point_rolls'][1] = 10
    character = Fatal::SkillLedger.replace(character, year: 2, skill_id: 'weapon_general_type', specialization: 'Мечи', points: 5)
    after = Fatal::WeaponTraining.attack_profile(character, specialty: 'sword', points: 10)
    assert_equal 5, after['general_points']
    assert_equal after['base'] + 1, after['total']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Base attack modifier with both trained proficiencies'
    assert_equal character, JSON.parse(JSON.generate(character))
    character['version'] = 25
    assert Fatal::Rules.validate!(character)
    assert_raises(Fatal::Error) { Fatal::WeaponTraining.choose_general_type(character, 'Sword', 'unknown') }
    assert_empty Fatal::WeaponTraining.choose_general_type(character, 'SWORD', nil)['weapon_general_types']
  end

  def test_localized_catalog_names_match_weapon_training_and_racial_choice
    character = Fatal::Rules::Generator.new(random: Random.new(8)).generate(name: '', race: 'Bugbear', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::RacialSkills.choose_weapon(character, 'Широкий меч')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'Broadsword', points: 4)
    character = Fatal::WeaponTraining.choose_attack_type(character, 'Broadsword', 'SA')
    character = Fatal::WeaponTraining.choose_general_type(character, 'Broadsword', 'swords')
    assert_equal 9, Fatal::WeaponTraining.specific_points(character, 'Широкий меч')
    assert_equal 5, Fatal::RacialSkills.weapon_points(character, 'weapon_specific', 'Широкий меч')
    assert_equal 'SA', Fatal::WeaponTraining.attack_type(character, 'Широкий меч')
    assert_equal 'swords', Fatal::WeaponTraining.weapon_category(character, 'Широкий меч')
    entries = Fatal::Sheet.render(character, locale: :en).lines.grep(/points; racial bonus/)
    assert_equal 1, entries.count { |line| line.include?('Weapon, Specific (') }
    assert_equal 0, Fatal::WeaponTraining.specific_points(character, 'Короткий меч')
    assert Fatal::WeaponTraining.same_weapon?('Custom sword', 'CUSTOM SWORD')
    refute Fatal::WeaponTraining.same_weapon?('Custom sword', 'Другой меч')
  end

  def test_missile_names_match_across_locales_for_weapon_proficiency
    character = Fatal::Rules::Generator.new(random: Random.new(8)).generate(name: '', race: 'Bugbear', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['skill_point_rolls'][0] = 10
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::RacialSkills.choose_weapon(character, 'Shortbow')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'Shortbow', points: 4)
    assert_equal 9, Fatal::WeaponTraining.specific_points(character, 'Короткий лук')
    assert_equal 0, Fatal::WeaponTraining.specific_points(character, 'Длинный лук')
  end

  def test_melee_combat_history_reduces_both_penalties_for_the_matching_weapon
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::WeaponTraining.choose_attack_type(character, 'Sword', 'A')
    character = Fatal::WeaponTraining.choose_general_type(character, 'Sword', 'swords')
    character = Fatal::SkillLedger.set_learning(character, id: 'weapon_specific', specialization: 'Sword', variant: nil, attempts: 2)
    profile = Fatal::WeaponTraining.attack_profile(character, specialty: 'sword', points: 0)
    assert_equal(-1, profile['specific_penalty'])
    assert_equal(-1, profile['general_penalty'])
    assert_nil profile['total']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'specific weapon learning penalty -1; general weapon learning penalty -1'
    assert_equal 0, Fatal::WeaponTraining.attack_profile(character, specialty: 'sword', points: 5)['specific_penalty']
    other = Fatal::WeaponTraining.choose_attack_type(character, 'Axe', 'A')
    other = Fatal::WeaponTraining.choose_general_type(other, 'Axe', 'axes_clubs_hammers')
    assert_equal(-5, Fatal::WeaponTraining.attack_profile(other, specialty: 'Axe', points: 0)['specific_penalty'])
  end

  def test_attack_type_attributes_and_additional_attack_thresholds
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Dexterity']['Hand-Eye Coordination'] = 92
    character['abilities']['Dexterity']['Agility'] = 109
    { 'S' => [-3, 100], 'SA' => [0, 30], 'A' => [1, 20] }.each do |type, (expected_base, threshold)|
      selected = Fatal::WeaponTraining.choose_attack_type(character, 'Sword', type)
      before = Fatal::WeaponTraining.attack_profile(selected, specialty: 'sword', points: threshold - 1)
      after = Fatal::WeaponTraining.attack_profile(selected, specialty: 'SWORD', points: threshold)
      assert_equal expected_base, before['base']
      assert_equal 0, before['extra_attacks']
      assert_equal 1, after['extra_attacks']
      assert_equal selected, JSON.parse(JSON.generate(selected))
    end
    selected = Fatal::WeaponTraining.choose_attack_type(character, 'Sword', 'S')
    selected = Fatal::WeaponTraining.choose_attack_type(selected, 'sword', 'A')
    assert_equal({ 'sword' => 'A' }, selected['weapon_attack_types'])
    assert_empty Fatal::WeaponTraining.choose_attack_type(selected, 'SWORD', nil)['weapon_attack_types']
    assert_raises(Fatal::Error) { Fatal::WeaponTraining.choose_attack_type(character, 'Sword', 'unknown') }
    assert_raises(Fatal::Error) { Fatal::WeaponTraining.choose_attack_type(character, "bad\nname", 'S') }
  end
end
