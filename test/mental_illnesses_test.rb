# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class MentalIllnessesTest < Minitest::Test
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

  def adult(gender: 'Male')
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: gender)
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character.delete('mental_illnesses')
    character
  end

  def test_table_boundaries_and_translations
    character = adult
    { 1 => 'abasiophilia', 2 => 'acrotomophilia', 3 => 'anorexia_nervosa', 50 => 'antisocial_personality',
      51 => 'autoabasiophilia', 91 => 'avoidant_personality', 92 => 'bipolar', 250 => 'depression',
      400 => 'narcissistic_personality', 401 => 'narratophilia', 450 => 'nymphomania',
      600 => 'pedophilia', 700 => 'phobia', 849 => 'satyromania', 978 => 'vaginismus', 998 => 'zoophilia' }.each do |roll, expected|
      character['mental_illnesses'] = [{ 'rolls' => [roll] }]
      item = Fatal::MentalIllnesses.result(character).first['items'].first
      assert_equal expected, item['id']
    end
    Fatal::MentalIllnesses::TABLE.each do |_, id|
      %i[en ru].each do |locale|
        key = "mental_illness.#{id}"
        refute_equal key, Fatal::I18n.t(locale, key)
      end
    end
  end

  def test_continuation_rolls_preserve_history_and_validate_tree
    original = adult
    first = Fatal::MentalIllnesses.add(original, random: FixedRandom.new(1000))
    assert_equal 2, Fatal::MentalIllnesses.result(first).first['pending']
    second = Fatal::MentalIllnesses.continue_roll(first, index: 0, random: FixedRandom.new(999))
    assert_equal 2, Fatal::MentalIllnesses.result(second).first['pending']
    third = Fatal::MentalIllnesses.continue_roll(second, index: 0, random: FixedRandom.new(250))
    assert_equal 1, Fatal::MentalIllnesses.result(third).first['pending']
    fourth = Fatal::MentalIllnesses.continue_roll(third, index: 0, random: FixedRandom.new(700))
    result = Fatal::Domain::Character.from(JSON.parse(JSON.generate(fourth))).life_path.mental_illnesses.first
    assert_equal 0, result['pending']
    assert_equal %w[depression phobia], result['items'].map { |item| item['id'] }
    assert_equal [1000, 999, 250, 700], fourth['mental_illnesses'][0]['rolls']
    refute original.key?('mental_illnesses')
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.continue_roll(fourth, index: 0, random: FixedRandom.new(1)) }
    fourth['mental_illnesses'][0]['rolls'] << 1
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(fourth) }
    assert_equal 'errors.invalid_mental_illness', error.key
  end

  def test_adult_gate_gender_conflicts_and_unimplemented_effects
    character = Fatal::MentalIllnesses.add(adult, random: FixedRandom.new(421))
    assert_equal 'gender_conflict', Fatal::MentalIllnesses.result(character).first['items'].first['status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Aedile ruling required'
    character['debauchery'] ||= { 'roll' => 50, 'state' => 'sober', 'state_rolls' => { 'buzzing' => nil, 'intoxicated' => nil } }
    assert_equal 'mental_effects_unknown', Fatal::Debauchery.result(character)['status']
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :mental_illness_effects_unresolved
    child = adult
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    child['mental_illnesses'] = character['mental_illnesses']
    random = FixedRandom.new(1)
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.add(child, random: random) }
    assert_equal 0, random.calls
    assert_nil Fatal::Domain::Character.from(child).life_path.mental_illnesses
    refute_includes Fatal::Sheet.render(child, locale: :en), 'MENTAL ILLNESSES'
    assert_equal character['mental_illnesses'], Fatal::Domain::Character.from(child).to_h['mental_illnesses']
  end

  def test_temperament_dice_are_explicit_preserved_and_legacy_safe
    character = adult
    character['mental_illnesses'] = [{ 'rolls' => [52] }]
    baseline = Fatal::Domain::Character.from(adult).abilities.adjusted_temperament['Sanguine']
    unresolved = Fatal::Domain::Character.from(character)
    assert_nil unresolved.abilities.adjusted_temperament['Sanguine']
    assert_nil unresolved.abilities.temperament_ranking
    assert_includes Fatal::Sheet.render(unresolved, locale: :en), 'Temperament ranking is unresolved'
    random = FixedRandom.new(7)
    updated = Fatal::MentalIllnesses.roll_temperament(character, random: random)
    assert_equal 2, random.calls
    refute character.key?('mental_temperament_rolls')
    assert_equal [7, 7], updated['mental_temperament_rolls'].first['dice']
    restored = Fatal::Domain::Character.from(JSON.parse(JSON.generate(updated)))
    assert_equal baseline - 14, restored.abilities.adjusted_temperament['Sanguine']
    refute_nil restored.abilities.temperament_ranking
    Fatal::MentalIllnesses.roll_temperament(updated, random: random)
    assert_equal 2, random.calls
    updated['mental_temperament_rolls'].first['dice'] = [21, 7]
    assert_equal 'errors.invalid_mental_illness', assert_raises(Fatal::Error) { Fatal::Rules.validate!(updated) }.key
    updated['mental_temperament_rolls'] = [5]
    assert_equal 'errors.invalid_mental_illness', assert_raises(Fatal::Error) { Fatal::Rules.validate!(updated) }.key
  end

  def test_unresolved_multiple_effects_and_adult_gate
    character = adult
    character['mental_illnesses'] = [{ 'rolls' => [146] }]
    abilities = Fatal::Domain::Character.from(character).abilities
    assert_nil abilities.adjusted_temperament['Sanguine']
    assert_nil abilities.adjusted_temperament['Melancholic']
    refute_nil abilities.adjusted_temperament['Choleric']
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    random = FixedRandom.new(7)
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.roll_temperament(character, random: random) }
    assert_equal 0, random.calls
    refute_nil Fatal::Domain::Character.from(character).abilities.adjusted_temperament['Sanguine']
  end

  def test_multiple_temperament_effects_keep_separate_dice_and_complete_missing_rolls
    character = adult
    character['mental_illnesses'] = [{ 'rolls' => [12] }]
    baseline = Fatal::Domain::Character.from(adult).abilities.adjusted_temperament
    random = FixedRandom.new(4)
    rolled = Fatal::MentalIllnesses.roll_temperament(character, random: random)
    assert_equal 5, random.calls
    assert_equal [[4, 4, 4], [4, 4]], rolled['mental_temperament_rolls'].map { |entry| entry['dice'] }
    restored = JSON.parse(JSON.generate(rolled))
    abilities = Fatal::Domain::Character.from(restored).abilities
    assert_equal baseline['Choleric'] + 12, abilities.adjusted_temperament['Choleric']
    assert_equal baseline['Melancholic'] + 8, abilities.adjusted_temperament['Melancholic']
    restored['mental_temperament_rolls'].pop
    partial = Fatal::Domain::Character.from(restored).abilities.adjusted_temperament
    assert_equal baseline['Choleric'] + 12, partial['Choleric']
    assert_nil partial['Melancholic']
    completed = Fatal::MentalIllnesses.roll_temperament(restored, random: random)
    assert_equal 7, random.calls
    assert_equal [4, 4, 4], completed['mental_temperament_rolls'].first['dice']
    completed['mental_temperament_rolls'] << completed['mental_temperament_rolls'].first.dup
    assert_equal 'errors.invalid_mental_illness', assert_raises(Fatal::Error) { Fatal::Rules.validate!(completed) }.key
  end

  def test_depression_and_schizoid_temperament_effects
    { 146 => { 'Melancholic' => 2, 'Sanguine' => -2 },
      850 => { 'Phlegmatic' => 2, 'Sanguine' => -2, 'Choleric' => -2, 'Melancholic' => -2 } }.each do |roll, changes|
      character = adult
      baseline = Fatal::Domain::Character.from(character).abilities.adjusted_temperament
      character['mental_illnesses'] = [{ 'rolls' => [roll] }]
      rolled = Fatal::MentalIllnesses.roll_temperament(character, random: FixedRandom.new(1))
      actual = Fatal::Domain::Character.from(rolled).abilities.adjusted_temperament
      changes.each { |name, change| assert_equal baseline[name] + change, actual[name] }
    end
  end

  def test_anorexia_recalculates_weight_bmi_abilities_and_life_without_mutating_rolls
    character = adult
    healthy = Fatal::Domain::Character.from(character)
    original_body = healthy.anatomy.current_body
    original_scores = healthy.abilities.adjusted_scores
    character['mental_illnesses'] = [{ 'rolls' => [3] }]
    afflicted = Fatal::Domain::Character.from(character)
    body = afflicted.anatomy.current_body
    assert_equal original_body['weight_pounds'] * Rational(3, 4), body['weight_pounds']
    assert_in_delta healthy.anatomy.bmi * 0.75, afflicted.anatomy.bmi, 0.0001
    scores = afflicted.abilities.adjusted_scores
    { 'Physical Fitness' => 90, 'Strength' => 75, 'Health' => 75 }.each do |name, percent|
      assert_equal (original_scores['Physique'][name] * Rational(percent, 100)).truncate, scores['Physique'][name]
    end
    assert_equal (original_scores['Wisdom']['Drive'] * Rational(110, 100)).truncate, scores['Wisdom']['Drive']
    original_modifier = Fatal::Body.ability_modifiers(character['body'], race: character['race'], gender: character['gender'], bmi_body: original_body)
    new_modifier = Fatal::Body.ability_modifiers(character['body'], race: character['race'], gender: character['gender'], bmi_body: body)
    expected = original_scores['Physique']['Bodily Attractiveness'] + new_modifier['Bodily Attractiveness'] - original_modifier['Bodily Attractiveness']
    expected -= Fatal::SkillModifier.for(original_scores['Physique']['Physical Fitness'])
    expected += Fatal::SkillModifier.for(scores['Physique']['Physical Fitness'])
    assert_equal (expected * Rational(90, 100)).truncate, scores['Physique']['Bodily Attractiveness']
    assert_equal Fatal::Vitality.life(character), afflicted.anatomy.life_points
    assert_equal healthy.anatomy.young_adult_body['weight_pounds'], character['body']['weight_pounds']
    assert_equal healthy.abilities.base_scores, afflicted.abilities.base_scores
    restored = Fatal::Domain::Character.from(JSON.parse(JSON.generate(character)))
    assert_equal body['weight_pounds'], restored.anatomy.current_body['weight_pounds']
    assert_equal scores, restored.abilities.adjusted_scores
  end

  def test_anorexia_mortality_rolls_are_conditional_explicit_and_preserved
    character = adult
    character['mental_illnesses'] = [{ 'rolls' => [3] }]
    assert_includes Fatal::Sheet.render(character, locale: :en), 'mortality roll has not been made'
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :anorexia_mortality_roll_pending
    random = FixedRandom.new(20)
    rolled = Fatal::MentalIllnesses.roll_anorexia_mortality(character, random: random)
    assert_equal 2, random.calls
    refute character.key?('mental_anorexia_rolls')
    assert_equal({ 'episode' => 0, 'item' => 0, 'risk' => 20, 'weeks' => 20 }, rolled['mental_anorexia_rolls'].first)
    refute_includes Fatal::Domain::Character.from(rolled).pending_decisions.map(&:id), :anorexia_mortality_roll_pending
    restored = JSON.parse(JSON.generate(rolled))
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'death in 20 weeks'
    Fatal::MentalIllnesses.roll_anorexia_mortality(restored, random: random)
    assert_equal 2, random.calls
    survivor_random = FixedRandom.new(21)
    survivor = Fatal::MentalIllnesses.roll_anorexia_mortality(character, random: survivor_random)
    assert_equal 1, survivor_random.calls
    assert_nil survivor['mental_anorexia_rolls'].first['weeks']
    assert_includes Fatal::Sheet.render(survivor, locale: :ru), 'срок смерти по этому правилу не назначен'
    survivor['mental_anorexia_rolls'].first['weeks'] = 10
    assert_equal 'errors.invalid_mental_illness', assert_raises(Fatal::Error) { Fatal::Rules.validate!(survivor) }.key
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    child_random = FixedRandom.new(1)
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.roll_anorexia_mortality(character, random: child_random) }
    assert_equal 0, child_random.calls
    character['mental_anorexia_rolls'] = rolled['mental_anorexia_rolls']
    refute_includes Fatal::Sheet.render(character, locale: :en), 'death in 20 weeks'
  end

  def test_effects_for_and_out_of_scope_exclusion
    character = adult
    character['mental_illnesses'] = [{ 'rolls' => [894] }, { 'rolls' => [600] }]
    effs = Fatal::MentalIllnesses.effects_for(character)
    assert_equal 2, effs.size
    assert(effs.all? { |e| e.source_id == 'schizophrenia' && e.value == -40 })
    assert Fatal::MentalIllnesses.out_of_scope?('pedophilia')
    assert Fatal::MentalIllnesses.out_of_scope?('raptophilia')
    refute Fatal::MentalIllnesses::DEBAUCHERY_EFFECTS.key?('pedophilia')
    refute Fatal::MentalIllnesses::DEBAUCHERY_EFFECTS.key?('raptophilia')

    { 600 => 'pedophilia', 800 => 'raptophilia', 250 => 'depression' }.each do |roll, _id|
      c = adult
      c['mental_illnesses'] = [{ 'rolls' => [roll] }]
      assert_nil Fatal::MentalIllnesses.debauchery_increase(c)
    end
  end

  def test_cascading_999_1000_all_unmapped_ids_puberty_gate_and_anorexia_boundaries
    rolls = [1000, 1000, 999, 250, 700, 400]
    holder = adult.merge('mental_illnesses' => [{ 'rolls' => rolls }])
    episode = Fatal::MentalIllnesses.result(holder).first
    assert_equal 0, episode['pending']
    assert_equal %w[depression phobia narcissistic_personality], episode['items'].map { |i| i['id'] }
    assert Fatal::MentalIllnesses.valid?([{ 'rolls' => rolls }])
    refute Fatal::MentalIllnesses.valid?([{ 'rolls' => rolls + [1] }])

    unmapped = Fatal::MentalIllnesses::TABLE.reject { |_, id| Fatal::MentalIllnesses::DEBAUCHERY_EFFECTS.key?(id) }
    assert_equal 47, unmapped.size
    unmapped.each do |high_roll, id|
      c = adult
      c['mental_illnesses'] = [{ 'rolls' => [high_roll] }]
      assert_nil Fatal::MentalIllnesses.debauchery_increase(c), "expected nil for #{id}"
    end

    puberty_human = adult
    puberty_human['age']['years'] = 17
    puberty_human['skill_point_rolls'] = Array.new(17, 1)
    puberty_human['occupation_percent_rolls'] = Array.new(17, 50)
    puberty_human['occupation'] = Fatal::Occupation.generate(puberty_human, random: Random.new(1))
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.add(puberty_human, random: FixedRandom.new(250)) }

    puberty_elf = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: '', race: 'Elf, Light', gender: 'Male', age_years: 200)
    puberty_elf['age']['elf_forest_roll'] = 4 # 1000-year lifespan -> 20% = puberty
    puberty_elf['age']['years'] = 200
    puberty_elf['skill_point_rolls'] = Array.new(200, 1)
    puberty_elf['occupation_percent_rolls'] = Array.new(200, 50)
    assert_equal 'puberty', Fatal::Age.category(puberty_elf['age'], race: puberty_elf['race'])
    assert_raises(Fatal::Error) { Fatal::MentalIllnesses.add(puberty_elf, random: FixedRandom.new(250)) }

    [1, 20].each do |risk|
      c = adult
      c['mental_illnesses'] = [{ 'rolls' => [3] }]
      c['mental_anorexia_rolls'] = [{ 'episode' => 0, 'item' => 0, 'risk' => risk, 'weeks' => 1 }]
      assert Fatal::MentalIllnesses.valid_anorexia_rolls?(c)
    end
    [21, 100].each do |risk|
      c = adult
      c['mental_illnesses'] = [{ 'rolls' => [3] }]
      c['mental_anorexia_rolls'] = [{ 'episode' => 0, 'item' => 0, 'risk' => risk, 'weeks' => nil }]
      assert Fatal::MentalIllnesses.valid_anorexia_rolls?(c)
    end
  end
end
