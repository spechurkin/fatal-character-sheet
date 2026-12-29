# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class VitalityTest < Minitest::Test
  def test_anakim_tail_and_wings_keep_independent_points_and_lift
    tail = Fatal::AnakimTraits.physical_effects('tail_inches' => 12, 'tail_strength' => 70)
    assert_equal 1, tail['tail_bpp']
    refute tail['prehensile']
    assert_equal Fatal::Strength.lifting(70)['dead_lift'], tail['tail_lift']
    tail = Fatal::AnakimTraits.physical_effects('tail_inches' => 13, 'tail_strength' => 70)
    assert_equal Rational(13, 12), tail['tail_bpp']
    assert tail['prehensile']
    wings = Fatal::AnakimTraits.physical_effects('wingspan_feet' => 10)
    assert_equal 10, wings['wings_bpp']
    assert_equal 100, wings['wing_weight']
    refute wings['flight']
    assert Fatal::AnakimTraits.physical_effects('wingspan_feet' => 11)['flight']
  end

  def test_health_and_drive_match_every_range_in_the_book
    source = JSON.parse(File.read(File.expand_path('../data/vitality_reference.json', __dir__), encoding: 'UTF-8'))
    { 'health' => Fatal::Vitality::HEALTH, 'drive' => Fatal::Vitality::DRIVE }.each do |name, table|
      assert_equal 50, source.fetch(name).length
      source.fetch(name).each_with_index do |expected, index|
        [index * 6 + 1, index * 6 + 6].each do |score|
          assert_equal expected, Fatal::Vitality.table_modifier(score, table), "#{name} at #{score}"
        end
      end
    end
  end

  def test_ability_table_boundaries
    { 1 => -8, 12 => -8, 13 => -7, 96 => -1, 97 => 0, 102 => 0,
      103 => 1, 114 => 1, 115 => 2, 300 => 17, 301 => 17 }.each do |score, expected|
      assert_equal expected, Fatal::Vitality.strength_modifier(score)
    end
    assert_equal(-20, Fatal::Vitality.table_modifier(6, Fatal::Vitality::HEALTH))
    assert_equal(-15, Fatal::Vitality.table_modifier(7, Fatal::Vitality::HEALTH))
    assert_equal 0, Fatal::Vitality.table_modifier(102, Fatal::Vitality::HEALTH)
    assert_equal 1, Fatal::Vitality.table_modifier(103, Fatal::Vitality::HEALTH)
    assert_equal 0, Fatal::Vitality.table_modifier(108, Fatal::Vitality::DRIVE)
    assert_equal 1, Fatal::Vitality.table_modifier(109, Fatal::Vitality::DRIVE)
    assert_nil Fatal::Vitality.table_modifier(301, Fatal::Vitality::HEALTH)
    assert_nil Fatal::Vitality.strength_modifier(0)
  end

  def test_life_points_use_adjusted_characteristics_and_body_part_proportions
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities'].each_value { |scores| scores.each_key { |key| scores[key] = 100 } }
    assert_equal 23, Fatal::Vitality.life(character)
    assert_equal 1, Fatal::Vitality.body_parts(character)['left_foot']
    assert_equal 13, Fatal::Vitality.body_parts(character)['lower_torso']
    refute Fatal::Vitality.body_parts(character).key?('head')
    character['version'] = 3
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Life points:'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Очки частей тела:'
  end

  def test_all_races_have_base_life_and_negative_scores_remain_unresolved
    assert_equal Fatal::Rules::RACES.map(&:first).sort, Fatal::Vitality::BASE_LIFE.keys.sort
    character = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Physique']['Health'] = 301
    assert_nil Fatal::Vitality.life(character)
    assert_nil Fatal::Vitality.body_parts(character)
  end

  def test_unconscious_threshold_uses_current_life_points_and_handles_low_totals
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 3
    character['abilities'].each_value { |scores| scores.each_key { |key| scores[key] = 100 } }
    character['abilities']['Physique']['Strength'] = 55
    character['abilities']['Wisdom']['Drive'] = 20
    character['abilities']['Physique']['Health'] = 40
    domain = Fatal::Domain::Character.from(character)
    assert_equal 4, domain.anatomy.life_points
    assert_equal 0, domain.anatomy.unconscious_threshold
    assert_includes Fatal::Sheet.render(domain, locale: :en), 'No positive whole life-point threshold'
    assert_includes Fatal::Sheet.render(domain, locale: :ru), 'Положительного целого порога потери сознания нет'

    character['abilities']['Physique']['Health'] = 50
    updated = Fatal::Domain::Character.from(JSON.parse(JSON.generate(character)))
    assert_equal 6, updated.anatomy.life_points
    assert_equal 1, updated.anatomy.unconscious_threshold
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Unconsciousness threshold: 1 LP or less'
    assert_equal 0, domain.anatomy.unconscious_threshold

    character['abilities']['Physique']['Health'] = 20
    assert_nil Fatal::Domain::Character.from(character).anatomy.unconscious_threshold
  end

  def test_shared_head_face_points_are_chosen_explicitly_and_saved
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 3
    character['abilities'].each_value { |scores| scores.each_key { |key| scores[key] = 100 } }
    assert_nil character['head_face_percent']
    updated = Fatal::Vitality.choose_head_face_proportion(character, 8)
    life = Fatal::Vitality.life(updated)
    assert_equal [life * 3 * 8 / 100, 1].max, Fatal::Vitality.body_parts(updated)['head_face']
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'head and face (shared)'
    assert_includes Fatal::Sheet.render(updated, locale: :ru), 'общая доля головы и лица: 8%'
    assert_equal updated, JSON.parse(JSON.generate(updated))
    assert_nil Fatal::Vitality.choose_head_face_proportion(updated, nil)['head_face_percent']
    assert_raises(Fatal::Error) { Fatal::Vitality.choose_head_face_proportion(updated, 101) }
    updated['version'] = 21
    assert Fatal::Rules.validate!(updated)
    updated['head_face_percent'] = -1
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(updated) }
  end

  def test_anakim_skull_bonus_changes_head_points_without_changing_life
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 34
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['anakim_traits'] = [73]
    character['anakim_trait_details'] = [nil]
    character['anakim_physical_traits'] = [nil]
    character['anakim_misc_traits'] = [{ 'ability_penalty' => 1, 'head_bpp' => 4 }]
    character['head_face_percent'] = 8
    life = Fatal::Vitality.life(character)
    base = [life * 3 * 8 / 100, 1].max
    assert_equal base + 4, Fatal::Vitality.body_parts(character)['head_face']
    assert_equal life, Fatal::Vitality.life(character)
    injured = Fatal::Wounds.apply(character, part: 'head_face', damage: base + 1)
    assert_equal 3, Fatal::Wounds.state(injured)['parts']['head_face']
    refute_equal 'dead', Fatal::Wounds.state(injured)['status']
    old_history = character.merge('wounds' => [{ 'part' => 'head_face', 'damage' => base, 'disabled_at_injury' => true }])
    assert_equal 'dead', Fatal::Wounds.state(old_history)['status']
    legacy = character.merge('version' => 33)
    assert_nil Fatal::Vitality.body_parts(legacy)['head_face']
    assert_includes Fatal::Sheet.render(legacy, locale: :en), 'additional head BPP die is missing'
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..4); 2 }
    filled = Fatal::AnakimTraits.roll_missing_head_bpp(legacy, random: random)
    assert_equal [2], filled['anakim_head_bpp_backfill']
    assert_equal base + 2, Fatal::Vitality.body_parts(filled)['head_face']
    assert_nil legacy['anakim_head_bpp_backfill']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(filled)))
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_head_bpp(filled, random: random) }
    invalid = filled.merge('anakim_head_bpp_backfill' => [5])
    assert_equal 'errors.invalid_anakim_traits', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
    upgraded = filled.merge('version' => 34)
    assert_equal base + 2, Fatal::Vitality.body_parts(upgraded)['head_face']
  end

  def test_missing_skull_rolls_preserve_existing_rolls_and_trait_indexes
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 33
    character['anakim_traits'] = [73, 73, 2]
    character['anakim_trait_details'] = [nil, nil, nil]
    character['anakim_physical_traits'] = [nil, nil, nil]
    character['anakim_head_bpp_backfill'] = [1, nil, nil]
    character['head_face_percent'] = 8
    assert Fatal::Rules.validate!(character)
    assert_nil Fatal::Vitality.body_parts(character)['head_face']
    random = Object.new
    calls = []
    random.define_singleton_method(:rand) { |range| calls << range; 2 }
    filled = Fatal::AnakimTraits.roll_missing_head_bpp(character, random: random)
    assert_equal [1, 2, nil], filled['anakim_head_bpp_backfill']
    assert_equal [1..4], calls
    assert_equal [1, nil, nil], character['anakim_head_bpp_backfill']
    assert_equal 3, Fatal::AnakimTraits.head_bpp_bonus(filled)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(filled)))
    invalid = filled.merge('anakim_head_bpp_backfill' => [1, 2, 1])
    assert_equal 'errors.invalid_anakim_traits', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
  end
end
