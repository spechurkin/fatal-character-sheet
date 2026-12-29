# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class OccupationTest < Minitest::Test
  class FixedRandom
    def initialize(value)
      @value = value
    end

    def rand(range)
      raise 'invalid test roll' unless range.cover?(@value)

      @value
    end
  end

  def human(age:, class_roll:)
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = age
    character['skill_point_rolls'] = Array.new(age, 1)
    row = Fatal::Social.row(race: 'Human', roll: class_roll, birth_status: 'legitimate')
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => class_roll,
                               'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(1))
    character
  end

  def test_occupation_ability_requirements_use_adjusted_scores
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'farmer')
    character['abilities']['Physique']['Strength'] = 1
    requirement = Fatal::OccupationRequirements.evaluate(character, id: 'farmer').find { |entry| entry['ability'] == 'Strength' }
    assert_equal 'unmet', requirement['status']
    assert_equal Fatal::Rules.adjusted_abilities(character)['Physique']['Strength'], requirement['current']
    intelligence = Fatal::OccupationRequirements.evaluate(character, id: 'farmer').find { |entry| entry['ability'] == 'Intelligence' }
    assert_equal Fatal::Rules.averages(character, adjusted: true)['Intelligence'], intelligence['current']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Occupation requirement Strength: at least 80'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Требование профессии:'
    decision = Fatal::Rules.domain_for(character).pending_decisions.find { |item| item.id == :occupation_ability_unmet && item.metadata[:ability] == 'Strength' }
    refute_nil decision
    assert_equal :open_ability_constructor, Fatal::Builder::DecisionGuide.route(decision).last
    assert_equal 80, decision.metadata[:minimum]
    assert_equal requirement['current'], decision.metadata[:current]
    %i[en ru].each do |locale|
      label = Fatal::Builder::DecisionGuide.label(decision, locale: locale)
      assert_includes label, Fatal::I18n.name(locale, 'Strength')
      assert_includes label, requirement['current'].to_s
    end
    assert_nil Fatal::OccupationRequirements.evaluate(character, id: 'sorcerer')
    assert_empty Fatal::OccupationRequirements.evaluate(character, id: 'bandit')
  end

  def test_conditional_occupation_requirements_remain_visible
    character = human(age: 10, class_roll: 40)
    acrobat = Fatal::Sheet.occupation_requirement_lines(character, id: 'acrobat', locale: :en)
    assert acrobat.any? { |line| line.include?('bench press') }
    assert_equal 6, Fatal::OccupationRequirements.evaluate(character, id: 'acrobat').size
    musician = Fatal::Sheet.occupation_requirement_lines(character, id: 'musician_minstrel', locale: :ru)
    assert musician.any? { |line| line.include?('вокальную харизму') }
    soldier = Fatal::Sheet.occupation_requirement_lines(character, id: 'soldier', locale: :en)
    assert soldier.any? { |line| line.include?('average for the character') }
  end

  def test_unmet_occupation_bench_requirement_is_actionable
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    character = Fatal::Body.choose_measurements(character, weight_pounds: 300)
    decision = Fatal::Domain::Character.from(character).pending_decisions.find { |item| item.id == :occupation_bench_unmet }
    refute_nil decision
    assert_equal :open_ability_constructor, Fatal::Builder::DecisionGuide.route(decision).last
    %i[en ru].each { |locale| refute_includes Fatal::Builder::DecisionGuide.label(decision, locale: locale), 'ui.creation.' }
  end

  def test_occupation_requirement_catalog_references_known_abilities_and_occupations
    known = Fatal::Rules::ABILITIES.keys + Fatal::Rules::ABILITIES.values.flatten
    Fatal::OccupationRequirements.catalog.each do |id, entry|
      assert Fatal::Occupation.data.fetch('names').key?(id), id
      assert_empty entry.fetch('abilities').keys - known, id
      assert_operator entry.fetch('source_page'), :>, 200
      assert entry.fetch('abilities').values.all? { |minimum| minimum.is_a?(Integer) && minimum.positive? }, id
    end
  end

  def test_verified_occupation_requirements_and_culture_dependent_age
    character = human(age: 20, class_roll: 40)
    expected = {
      'animal_conditioner' => { 'Intelligence' => 75, 'Drive' => 100, 'Intuition' => 110 },
      'assassin' => { 'Physical Fitness' => 105, 'Hand-Eye Coordination' => 110, 'Agility' => 110,
                      'Reaction Speed' => 105, 'Intelligence' => 85, 'Drive' => 105, 'Intuition' => 105 },
      'druid' => { 'Intelligence' => 115, 'Wisdom' => 115 }
    }
    expected.each do |id, values|
      assert_equal values, Fatal::OccupationRequirements.evaluate(character, id: id).to_h { |rule| [rule['ability'], rule['minimum']] }
    end
    assert_equal [{ 'type' => 'gladiator_culture_age', 'status' => 'unknown' }], Fatal::OccupationRequirements.evaluate(character, id: 'gladiator')
    assert_includes Fatal::Sheet.occupation_requirement_lines(character, id: 'gladiator', locale: :en).first, 'age 25'
    assert_includes Fatal::Sheet.occupation_requirement_lines(character, id: 'gladiator', locale: :ru).first, '25 лет'
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(751))
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :gladiator_culture_age_unresolved
  end

  def test_gladiator_culture_is_explicit_persistent_and_age_dependent
    character = human(age: 20, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(751))
    human_culture = Fatal::OccupationRequirements.choose_gladiator_culture(character, 'human')
    refute character.key?('gladiator_culture')
    assert_equal 'unmet', Fatal::OccupationRequirements.evaluate(human_culture, id: 'gladiator').last['status']
    decision = Fatal::Domain::Character.from(human_culture).pending_decisions.find { |item| item.id == :occupation_gladiator_age_unmet }
    refute_nil decision
    assert_equal :open_gladiator_culture, Fatal::Builder::DecisionGuide.route(decision).last
    refute_includes Fatal::Domain::Character.from(human_culture).pending_decisions.map(&:id), :gladiator_culture_age_unresolved
    other = Fatal::OccupationRequirements.choose_gladiator_culture(human_culture, 'other')
    restored = JSON.parse(JSON.generate(other))
    assert_equal 'met', Fatal::OccupationRequirements.evaluate(restored, id: 'gladiator').last['status']
    refute_includes Fatal::Domain::Character.from(restored).pending_decisions.map(&:id), :occupation_gladiator_age_unmet
    assert Fatal::Rules.validate!(restored)
    assert_equal 'unknown', Fatal::OccupationRequirements.evaluate(restored.merge('gladiator_culture' => nil), id: 'gladiator').last['status']
    assert_equal 'errors.invalid_occupation', assert_raises(Fatal::Error) { Fatal::OccupationRequirements.choose_gladiator_culture(other, 'invalid') }.key
    assert_equal 'errors.invalid_occupation', assert_raises(Fatal::Error) { Fatal::Rules.validate!(other.merge('gladiator_culture' => 'invalid')) }.key
    older = human(age: 25, class_roll: 40)
    older['occupation'] = Fatal::Occupation.generate(older, random: FixedRandom.new(751))
    assert_equal 'met', Fatal::OccupationRequirements.evaluate(older.merge('gladiator_culture' => 'human'), id: 'gladiator').last['status']
    assert_equal 'unmet', Fatal::OccupationRequirements.evaluate(human_culture.merge('gender' => 'Female'), id: 'gladiator').last['status']
    assert_equal 'met', Fatal::OccupationRequirements.evaluate(older.merge('gender' => 'Female', 'gladiator_culture' => 'human'), id: 'gladiator').last['status']
    assert_equal 'unknown', Fatal::OccupationRequirements.evaluate(human_culture.merge('race' => 'Kobold'), id: 'gladiator').last['status']
  end

  def test_book_tables_cover_every_roll_and_preserve_overlap
    Fatal::Occupation.data.fetch('tables').each do |table, entries|
      (1..1000).each do |roll|
        matches = entries.count { |low, high, _id| (low..high).cover?(roll) }
        assert_equal(table == 'serf' && roll == 476 ? 2 : 1, matches, "#{table} #{roll}")
      end
    end
  end

  def test_adult_peasant_uses_random_table
    character = human(age: 20, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(700))
    assert_equal({ 'status' => 'selected', 'id' => 'farmer' }, Fatal::Occupation.result(character))
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Профессия: Земледелец'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'estimated level: 3'
    assert Fatal::Rules.validate!(character)
  end

  def test_schoolmaster_taught_skills_use_explicit_referee_choices
    character = human(age: 20, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(646))
    assert_equal 'schoolmaster', Fatal::OccupationSkills.occupation_id(character)
    assert_equal 5, Fatal::OccupationSkills.generic_points(character, 'teaching')
    assert_includes Fatal::Rules.domain_for(character).pending_decisions.map(&:id), :schoolmaster_subject_unresolved
    ruled = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'music_theory', specialization: nil, bonus: 3)
    assert_equal 3, Fatal::OccupationSkills.generic_points(ruled, 'music_theory')
    assert Fatal::OccupationSkills.occupational_skill?(ruled, 'music_theory', nil)
    assert_includes Fatal::Sheet.render(ruled, locale: :en), 'Music, Theory: 0 points; racial bonus +0; occupation points 3'
    refute_includes Fatal::Rules.domain_for(ruled).pending_decisions.map(&:id), :schoolmaster_subject_unresolved
    ruled = Fatal::OccupationSkills.choose_bonus_ruling(ruled, id: 'musical_instrument', specialization: 'Lute', bonus: 0)
    assert Fatal::OccupationSkills.occupational_skill?(ruled, 'musical_instrument', 'lute')
    refute Fatal::OccupationSkills.occupational_skill?(ruled, 'musical_instrument', 'Flute')
    assert_includes Fatal::Sheet.render(ruled, locale: :en), 'Musical Instrument (lute)'
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(ruled, id: 'teaching', specialization: nil, bonus: 5) }
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(ruled, id: 'musical_instrument', specialization: nil, bonus: 3) }
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(ruled)))
    adult = Fatal::OccupationSkills.choose_bonus_ruling(ruled, id: 'sexual_adeptness', specialization: nil, bonus: 3)
    minor = JSON.parse(JSON.generate(adult))
    minor['age']['years'] = 17
    minor['skill_point_rolls'] = minor['skill_point_rolls'].take(17)
    minor['occupation_percent_rolls'] = minor['occupation_percent_rolls'].take(17) if minor['occupation_percent_rolls']
    assert Fatal::Rules.validate!(minor)
    assert_equal 0, Fatal::OccupationSkills.generic_points(minor, 'sexual_adeptness')
    refute_includes Fatal::Sheet.render(minor, locale: :en), 'Sexual Adeptness'
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(minor, id: 'sexual_adeptness', specialization: nil, bonus: 3) }
    refute character.key?('occupation_bonus_rulings')
  end

  def test_courtesan_music_requires_explicit_referee_decision
    character = human(age: 20, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(191))
    assert_equal 'courtesan', Fatal::OccupationSkills.occupation_id(character)
    assert_includes Fatal::Rules.domain_for(character).pending_decisions.map(&:id), :courtesan_music_unresolved
    music = Fatal::SkillDefinition.catalog.fetch('music_theory')
    assert_nil Fatal::Skill.new(definition: music).total_modifier(character, related_modifiers: { 'Math' => 4 })
    ruled = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'music_theory', specialization: nil, bonus: 3)
    assert_equal 7, Fatal::Skill.new(definition: music).total_modifier(ruled, related_modifiers: { 'Math' => 4 })
    assert_includes Fatal::Sheet.render(ruled, locale: :en), 'Music, Theory: 0 points; racial bonus +0; occupation points 3'
    refute_includes Fatal::Rules.domain_for(ruled).pending_decisions.map(&:id), :courtesan_music_unresolved
    assert_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('music_counterpoint')).total_modifier(ruled)
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'music_theory', specialization: nil, bonus: 2) }
    ruled = Fatal::OccupationSkills.choose_bonus_ruling(ruled, id: 'musical_instrument', specialization: 'Lute', bonus: 3)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(ruled, 'musical_instrument', 'lute')
    assert_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('musical_instrument'), specialization: 'Flute').total_modifier(ruled)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(ruled)))
    minor = JSON.parse(JSON.generate(ruled))
    minor['age']['years'] = 17
    assert_nil Fatal::OccupationSkills.occupation_id(minor)
    assert_equal 0, Fatal::OccupationSkills.generic_points(minor, 'music_theory')
    refute_includes Fatal::Rules.domain_for(minor).pending_decisions.map(&:id), :courtesan_music_unresolved
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(minor, id: 'music_theory', specialization: nil, bonus: 3) }
  end

  def test_adult_occupation_skills_and_requirements_follow_book_entries
    { 'brotheler' => [91, 'cosmetics', 3], 'courtesan' => [191, 'sexual_adeptness', 5],
      'wench' => [921, 'haggling', 3], 'whore' => [951, 'seduction', 5] }.each do |id, (roll, skill, value)|
      character = human(age: 20, class_roll: 90)
      character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(roll))
      assert_equal id, Fatal::Occupation.result(character)['id']
      assert_equal value, Fatal::OccupationSkills.points(character)[skill]
      assert_equal id != 'courtesan', Fatal::OccupationSkills.complete?(character)
      refute_nil Fatal::OccupationRequirements.evaluate(character, id: id)
      assert Fatal::Rules.validate!(character)
    end
    assert_equal 224, Fatal::OccupationRequirements.catalog['brotheler']['source_page']
    assert_equal 312, Fatal::OccupationRequirements.catalog['whore']['source_page']
  end

  def test_occupation_weight_requirement_uses_current_disease_adjusted_weight
    character = human(age: 20, class_roll: 40)
    character['mental_illnesses'] = [{ 'rolls' => [3] }]
    body = Fatal::Domain::Character.from(character).anatomy.current_body
    assert_equal body['weight_pounds'], Fatal::OccupationRequirements.current_weight(character)
    assert_equal body['weight_pounds'], Fatal::OccupationRequirements.evaluate(character, id: 'acrobat').last['minimum']
  end

  def test_young_character_can_choose_and_choice_survives_roundtrip
    character = human(age: 10, class_roll: 40)
    assert_equal 'pending_choice', Fatal::Occupation.result(character)['status']
    assert_includes Fatal::Occupation.options(character), 'assassin'
    character = Fatal::Occupation.choose(character, 'farmer')
    assert_equal 'farmer', Fatal::Occupation.result(character)['id']
    assert_equal character, JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(character)
  end

  def test_magic_points_preserve_rolls_and_use_explicit_caster_level
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Magic points: enter the occupational level'
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    assert_equal({ 'level' => 2, 'maximum' => 78, 'awake' => 4, 'asleep' => 6 }, Fatal::MagicPoints.result(character))
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(20))
    assert_equal [1, 1, 20], character['magic_points']['mage']['rolls']
    assert_equal 136, Fatal::MagicPoints.result(character)['maximum']
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(20))
    assert_equal 39, Fatal::MagicPoints.result(character)['maximum']
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(20))
    assert_equal [1, 1, 20], character['magic_points']['mage']['rolls']
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'максимум 136'
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_equal Fatal::MagicPoints.result(character), Fatal::MagicPoints.result(restored)

    sorcerer = Fatal::Occupation.choose(character, 'sorcerer')
    assert_empty Fatal::MagicPoints.result(sorcerer)
    sorcerer = Fatal::MagicPoints.set_level(sorcerer, level: 1, random: FixedRandom.new(20))
    assert_equal 58, Fatal::MagicPoints.result(sorcerer)['maximum']
    assert_equal [1, 1, 20], sorcerer['magic_points']['mage']['rolls']
    assert_raises(Fatal::Error) { Fatal::MagicPoints.set_level(sorcerer, level: 0) }
    sorcerer['magic_points']['sorcerer']['rolls'][0] = 21
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(sorcerer) }
  end

  def test_druid_and_spellcasting_hierophant_magic_points
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'druid')
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(12))
    assert_equal({ 'level' => 3, 'maximum' => 90, 'awake' => 3, 'asleep' => 3 }, Fatal::MagicPoints.result(character))
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    assert_equal 30, Fatal::MagicPoints.result(character)['maximum']
    character = Fatal::Occupation.choose(character, 'hierophant')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Only hierophants whose priesthood grants spellcasting'
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    assert_equal({ 'level' => 2, 'maximum' => 54, 'awake' => 2, 'asleep' => 2 }, Fatal::MagicPoints.result(character))
    assert_equal [12, 12, 12], character['magic_points']['druid']['rolls']
    assert_nil Fatal::WizardAdvancement.result(character)
    assert_empty Fatal::SpellBook.entries(character)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['magic_points']['hierophant']['rolls'][0] = 13
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_druid_training_and_non_opposed_disciplines
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'druid')
    assert_equal 10, Fatal::Occupation.start_age(character)
    assert_equal 20, Fatal::Occupation.work_start_age(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'younger than the druid starting age'
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    character = Fatal::DruidMagic.configure(character, disciplines: %w[air earth], random: FixedRandom.new(4))
    assert_equal({ 'disciplines' => %w[air earth], 'known_spells' => 8 }, Fatal::DruidMagic.result(character))
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'стр. 244 даёт две непротивоположные дисциплины'
    assert_raises(Fatal::Error) { Fatal::DruidMagic.configure(character, disciplines: %w[air water]) }
    assert_raises(Fatal::Error) { Fatal::DruidMagic.configure(character, disciplines: %w[air air]) }
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    assert_equal 4, Fatal::DruidMagic.result(character)['known_spells']
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(1))
    assert_empty Fatal::DruidMagic.result(character)
    character = Fatal::DruidMagic.configure(character, disciplines: %w[air ether], random: FixedRandom.new(1))
    assert_equal [4, 4, 1], character['druid_magic']['spell_rolls']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))

    adult = human(age: 21, class_roll: 40)
    adult['occupation'] = { 'roll' => 381, 'choice' => nil }
    adult['occupation_percent_rolls'] = Array.new(21, 50)
    assert_nil Fatal::SkillLedger.occupation_quota(adult, 20)
    refute_nil Fatal::SkillLedger.occupation_quota(adult, 21)
    assert_includes Fatal::Sheet.render(adult, locale: :en), 'Estimated experience: 1 years'
  end

  def test_druid_professional_bonuses_and_instrument_are_counted
    character = human(age: 21, class_roll: 40)
    character['occupation'] = { 'roll' => 381, 'choice' => nil }
    character['occupation_percent_rolls'] = Array.new(21, 50)
    character['skill_point_rolls'][20] = 6
    bonuses = Fatal::OccupationSkills.points(character)
    assert_equal 33, bonuses.size
    assert_equal [3, 5, 8, 5, 5], bonuses.values_at('agriculture', 'animal_handling', 'religion_cultural', 'ritual_complex', 'wilderness_lore')
    assert_empty bonuses.keys - Fatal::SkillDefinition.catalog.keys
    refute Fatal::OccupationSkills.complete?(character)
    character = Fatal::OccupationSkills.choose_specialties(character, 'musical_instrument' => 'Harp')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'musical_instrument', 'harp')
    character = Fatal::SkillLedger.replace(character, year: 21, skill_id: 'musical_instrument', specialization: 'harp', points: 3)
    quota = Fatal::SkillLedger.occupation_quota(character, 21)
    assert_equal ['met', 3], quota.values_at('status', 'known')
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'one musical instrument without a point bonus'
    assert_includes sheet, 'Musical Instrument (harp): 3 points; racial bonus +0; occupation points ?'
    assert_includes sheet, 'Religion, Cultural: 0 points; racial bonus +0; occupation points 8'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_druid_written_languages_use_intelligence_capacity_and_preserve_choices
    character = human(age: 21, class_roll: 40)
    character['occupation'] = { 'roll' => 381, 'choice' => nil }
    character['abilities'].each_value { |group| group.transform_values! { 115 } }
    character = Fatal::Languages.choose_native(character, 'Sapian')
    character = Fatal::Languages.choose_druid_written(character, [' Sapian ', 'Elven'])
    assert_equal %w[Sapian Elven], Fatal::Languages.druid_written(character)
    assert_equal %w[sapian elven], Fatal::Languages.recorded(character).map(&:downcase)
    assert_equal 'met', Fatal::Languages.druid_literacy_status(character)
    assert_equal 'met', Fatal::SkillRequirements.evaluate(character, id: 'forgery').first['status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Druid reading/writing languages: Sapian, Elven'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Чтение и письмо друида'
    assert_raises(Fatal::Error) { Fatal::Languages.choose_druid_written(character, %w[Sapian SAPIAN]) }
    assert_raises(Fatal::Error) { Fatal::Languages.choose_druid_written(character, %w[A B C D]) }
    restored = JSON.parse(JSON.generate(character))
    restored['abilities']['Intelligence'].transform_values! { 1 }
    assert Fatal::Rules.validate!(restored)
    assert_equal 'unknown', Fatal::Languages.druid_literacy_status(restored)
    assert_equal %w[Sapian Elven], restored['druid_written_languages']
    restored['occupation'] = { 'roll' => 700, 'choice' => nil }
    assert_empty Fatal::Languages.druid_written(restored)
    assert_equal %w[Sapian Elven], restored['druid_written_languages']
    restored['druid_written_languages'] = ["bad\nname"]
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_druid_advancement_and_random_spell_selection
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'druid')
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::DruidMagic.configure(character, disciplines: %w[air earth], random: FixedRandom.new(2))
    character = Fatal::DruidAdvancement.generate(character, random: FixedRandom.new(1))
    assert_equal 1, Fatal::DruidAdvancement.result(character)['level']
    assert_empty character['druid_advancement']
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    character = Fatal::DruidMagic.configure(character, disciplines: %w[air earth], random: FixedRandom.new(2))
    character = Fatal::DruidAdvancement.generate(character, random: FixedRandom.new(1))
    assert_equal 2, Fatal::DruidAdvancement.result(character)['level']
    assert_equal [[2, 2, 1, 20]], Fatal::DruidAdvancement.result(character)['attempts'].map { |e| e.values_at('occupation_level', 'spell_level', 'roll', 'chance') }
    generated = Fatal::SpellBook.generate_druid(character, random: Random.new(44))
    spells = Fatal::SpellBook.entries(generated)
    assert_equal 4, spells.length
    assert spells.all? { |entry| %w[air earth].include?(entry['discipline']) && entry['level'] <= 2 }
    assert Fatal::SpellBook.review(generated).all? { |entry| entry['catalog_status'] == 'met' && entry['advancement_status'] == 'met' }
    assert_equal spells, Fatal::SpellBook.entries(Fatal::SpellBook.generate_druid(generated, random: Random.new(45)))
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(generated)))
    character = Fatal::MagicPoints.set_level(character, level: 21, random: FixedRandom.new(1))
    character = Fatal::DruidAdvancement.generate(character, random: FixedRandom.new(100))
    assert_equal 19, character['druid_advancement'].length
    assert Fatal::DruidAdvancement.result(character)['beyond_table']
    assert_equal 1, character['druid_advancement'].first
    character['druid_advancement'][1] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_sorcerer_disciplines_and_spell_counts_are_rolled_once_per_level
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'sorcerer')
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    dice = [3, 1, 20, 21, 100, 2, 6]
    random = Object.new
    random.define_singleton_method(:rand) do |range|
      value = dice.shift
      raise 'invalid test roll' unless range.cover?(value)

      value
    end
    character = Fatal::Sorcery.generate(character, random: random)
    assert_empty dice
    assert_equal [1, 21, 100], character['sorcery']['discipline_rolls']
    assert_equal({ 'disciplines' => %w[air earth water], 'known_spells' => 8 }, Fatal::Sorcery.result(character))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Air, Earth, Water; known spells: 8'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Воздух, Земля, Вода'
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    assert_equal 2, Fatal::Sorcery.result(character)['known_spells']
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(1))
    assert_empty Fatal::Sorcery.result(character)
    character = Fatal::Sorcery.generate(character, random: FixedRandom.new(3))
    assert_equal 11, Fatal::Sorcery.result(character)['known_spells']
    assert_equal [2, 6, 3], character['sorcery']['spell_rolls']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['sorcery']['discipline_rolls'] = [1, 20, 100]
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_chaos_spell_components_are_rolled_once_and_saved
    character = human(age: 25, class_roll: 40)
    character['occupation'] = { 'roll' => 911, 'choice' => nil }
    spells = [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 },
              { 'name' => 'Ablation', 'discipline' => 'earth', 'level' => 5 },
              { 'name' => 'Unknown spell', 'discipline' => 'air', 'level' => 1 }]
    character = Fatal::SpellBook.replace(character, entries: spells)
    dice = [76, 50, 51, 10, 1, 10, 10, 10, 1, 85, 100, 50, 50, 2, 1000, 5, 1, 6, 51]
    random = Object.new
    random.define_singleton_method(:rand) do |range|
      value = dice.shift
      raise 'invalid test roll' unless range.cover?(value)

      value
    end
    character = Fatal::ChaosRequirements.generate(character, random: random)
    assert_empty dice
    assert_equal({ 'chant' => nil, 'ingredients' => [], 'ingredient_details' => [], 'ritual' => true }, Fatal::ChaosRequirements.for_spell(character, spells[0]))
    assert_equal({ 'chant' => 'A  ', 'ingredients' => [1000, 1001], 'ingredient_details' => [[], []], 'ritual' => false }, Fatal::ChaosRequirements.for_spell(character, spells[1]))
    assert_nil Fatal::ChaosRequirements.for_spell(character, spells[0].merge('discipline' => 'earth'))
    assert_nil Fatal::ChaosRequirements.for_spell(character, spells[2])
    assert_equal character, Fatal::ChaosRequirements.generate(character, random: FixedRandom.new(1))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'ingredient numbers 1000, 1001'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Ingredient 1000, p. 917 (original text):'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'ритуал требуется'
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    restored['chaos_requirements']['sorcerer'][1]['chant_sounds'].pop
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_minor_sheet_shows_ingredient_reference_without_original_description
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'sorcerer')
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 }])
    character = Fatal::ChaosRequirements.generate(character, random: FixedRandom.new(1))
    components = Fatal::ChaosRequirements.for_spell(character, Fatal::SpellBook.entries(character).first)
    number = components.fetch('ingredients').first
    ingredient = Fatal::ChaosRequirements.ingredient(number)
    original = JSON.generate(character)
    %i[en ru].each do |locale|
      sheet = Fatal::Sheet.render(character, locale: locale)
      assert_includes sheet, Fatal::I18n.t(locale, 'sheet.chaos_ingredient_reference', number: number, page: ingredient.fetch('page'))
      refute_includes sheet, ingredient.fetch('description')
    end
    assert_equal original, JSON.generate(character)
  end

  def test_ingredient_dice_are_saved_and_legacy_rolls_remain_stable
    minor = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'sorcerer')
    character = Fatal::Occupation.override(human(age: 20, class_roll: 40), 'sorcerer')
    spell = { 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 }
    character = Fatal::SpellBook.replace(character, entries: [spell])
    dice = [100, 100, 1, 1, 10, 1, 100, 7]
    random = Object.new
    random.define_singleton_method(:rand) do |range|
      value = dice.shift
      raise 'invalid test roll' unless range.cover?(value)

      value
    end
    character = Fatal::ChaosRequirements.generate(character, random: random)
    assert_empty dice
    details = Fatal::ChaosRequirements.for_spell(character, spell)['ingredient_details']
    assert_equal [[{ 'dice' => 1, 'sides' => 10, 'rolls' => [7] }]], details
    assert_includes Fatal::Sheet.render(character, locale: :en), '1d10: 7 = 7.'
    assert_equal character, Fatal::ChaosRequirements.generate(character, random: FixedRandom.new(1))
    legacy = JSON.parse(JSON.generate(character))
    old = legacy['chaos_requirements']['sorcerer'].first
    old.delete('ingredient_details')
    assert Fatal::Rules.validate!(legacy)
    assert_includes Fatal::Sheet.render(legacy, locale: :ru), 'Броски ингредиента не выполнены'
    minor_with_chaos = minor.merge('known_spells' => character['known_spells'], 'chaos_requirements' => character['chaos_requirements'])
    refute_includes Fatal::Sheet.render(minor_with_chaos, locale: :en), '1d10: 7 = 7.'
    migrated = Fatal::ChaosRequirements.generate(legacy, random: FixedRandom.new(1))
    assert_equal old['ingredient_dice'], migrated['chaos_requirements']['sorcerer'].first['ingredient_dice']
    assert_equal [1], migrated['chaos_requirements']['sorcerer'].first['ingredient_details'][0][0]['rolls']
    assert_nil old['ingredient_details']
    migrated['chaos_requirements']['sorcerer'].first['ingredient_details'][0][0]['rolls'][0] = 11
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(migrated) }
  end

  def test_ingredient_reference_covers_all_book_numbers
    ingredients = (1..2000).map { |number| Fatal::ChaosRequirements.ingredient(number) }
    assert ingredients.all? { |entry| entry.is_a?(Hash) && entry['description'].is_a?(String) && !entry['description'].empty? && (898..937).cover?(entry['page']) }
    assert_equal({ 'description' => 'Agate gemstone - reusable', 'page' => 898 }, ingredients.first)
    assert_match(/will die upon casting\.$/, ingredients[1538]['description'])
    assert_nil Fatal::ChaosRequirements.ingredient(0)
    assert_nil Fatal::ChaosRequirements.ingredient(2001)
  end

  def test_mage_spell_count_and_opposed_disciplines
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: nil)
    magic = Fatal::MageMagic.result(character)
    assert_equal Fatal::Rules.averages(character, adjusted: true)['Intelligence'] / 10, magic['known_spells']
    assert_equal 5, magic['disciplines'].length
    assert_includes Fatal::Sheet.render(character, locale: :en), 'current Intelligence'

    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(1))
    assert_empty Fatal::MageMagic.result(character)
    character = Fatal::MageMagic.configure(character, specialty: 'earth', random: FixedRandom.new(10))
    assert_equal 30, Fatal::MageMagic.result(character)['known_spells']
    assert_equal %w[air earth fire], Fatal::MageMagic.result(character)['disciplines']
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Книга противоречит сама себе'
    Fatal::MageMagic::OPPOSITES.each do |specialty, opposed|
      configured = Fatal::MageMagic.configure(character, specialty: specialty, random: FixedRandom.new(1))
      assert_equal Fatal::MageMagic::OPPOSITES.keys - opposed, Fatal::MageMagic.result(configured)['disciplines']
      assert_equal [10, 10, 10], configured['mage_magic']['spell_rolls']
    end
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['mage_magic']['spell_rolls'][0] = 11
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_mage_learning_chances_use_intelligence_and_book_table
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    assert_empty Fatal::MageMagic.learning_chances(character)
    character = Fatal::MagicPoints.set_level(character, level: 10, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'air', random: FixedRandom.new(1))
    result = Fatal::MageMagic.learning_chances(character)
    assert_equal [99, 98, 97, 96, 95, 90, 85, 80, 75, 70], result['chances'].map { |entry| entry['base'] }
    assert_equal Fatal::Rules.averages(character, adjusted: true)['Intelligence'], result['intelligence']
    assert_equal Fatal::SkillModifier.for(result['intelligence']), result['modifier']
    result['chances'].each do |entry|
      assert_equal [[entry['base'] + result['modifier'], 0].max, 100].min, entry['chance']
      assert_equal [[entry['base'] + result['modifier'] + 10, 0].max, 100].min, entry['with_bonus']
    end
    assert_includes Fatal::Sheet.render(character, locale: :en), "table 99%, adjusted #{result['chances'].first['chance']}%"
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'бонусом магистра +10% к изучению'
    character = Fatal::MagicPoints.set_level(character, level: 11, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: nil, random: FixedRandom.new(1))
    assert_equal 'outside_table', Fatal::MageMagic.learning_chances(character)['status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'no table row beyond occupational level 10'
    character = Fatal::Occupation.choose(character, 'sorcerer')
    assert_nil Fatal::MageMagic.learning_chances(character)
  end

  def test_mage_learning_records_failure_and_success_without_losing_history
    character = human(age: 20, class_roll: 81)
    character['occupation'] = { 'roll' => 406, 'choice' => nil }
    character['abilities'].each_value { |group| group.transform_values! { 115 } }
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'air')
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(1))
    failed = Fatal::MageLearning.attempt(character, name: 'Evil Sleep I', random: FixedRandom.new(100))
    assert_empty Fatal::SpellBook.entries(failed)
    assert_equal [100, 79], failed['mage_learning'].first.values_at('roll', 'chance')
    learned = Fatal::MageLearning.attempt(failed, name: 'Evil Sleep I', learning_bonus: true, random: FixedRandom.new(1))
    assert_equal ['Evil Sleep I'], Fatal::SpellBook.entries(learned).map { |entry| entry['name'] }
    assert_equal [1, 89], learned['mage_learning'].last.values_at('roll', 'chance')
    assert_includes Fatal::Sheet.render(learned, locale: :en), '100 against 79%: not learned'
    assert_includes Fatal::Sheet.render(learned, locale: :ru), 'против 89%: изучено'
    assert_raises(Fatal::Error) { Fatal::MageLearning.attempt(learned, name: 'Evil Sleep I') }
    assert_raises(Fatal::Error) { Fatal::MageLearning.attempt(character, name: 'Call Fog') }
    assert_raises(Fatal::Error) { Fatal::MageLearning.attempt(character, name: 'Against Evil Sleep') }
    restored = JSON.parse(JSON.generate(learned))
    restored['abilities']['Intelligence']['Language'] = 1
    assert Fatal::Rules.validate!(restored)
    restored['mage_learning'][0]['chance'] = 100
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_wizard_advancement_preserves_rolls_and_reports_magister_interpretations
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'air')
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(10))
    result = Fatal::WizardAdvancement.result(character)
    assert_equal 1, result['level']
    assert_equal [2], result['attempts'].map { |item| item['spell_level'] }
    assert_equal 3, result['with_bonus']['level']
    assert_equal [15, 11], result['with_bonus']['attempts'].map { |item| item['chance'] }
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Test spell', 'discipline' => 'air', 'level' => 3 }])
    assert_equal 'unknown', Fatal::SpellBook.review(character).first['advancement_status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'roll 10, chance 5%.'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'бонусом магистра +10%'
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    assert_empty Fatal::WizardAdvancement.result(character)
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(100))
    assert_equal Array.new(9, 10), character['wizard_advancement']['mage'][0]
    assert_equal Array.new(9, 100), character['wizard_advancement']['mage'][1]
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character = Fatal::MagicPoints.set_level(character, level: 21, random: FixedRandom.new(1))
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(100))
    assert_equal 20, character['wizard_advancement']['mage'].length
    assert Fatal::WizardAdvancement.result(character)['beyond_table']
    character['wizard_advancement']['mage'][0][0] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_spell_ability_requirements_use_spell_level_and_adjusted_scores
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character['abilities'].each_value { |group| group.transform_values! { 199 } }
    levels = Fatal::SpellRequirements.evaluate(character)
    assert_equal 10, levels.size
    assert_equal [110, 105, 100, 105, 100], levels.first['requirements'].map { |item| item['minimum'] }
    assert_equal [155, 150, 145, 150, 145], levels.last['requirements'].map { |item| item['minimum'] }
    assert levels.all? { |item| item['status'] == (item['requirements'].all? { |r| r['current'] >= r['minimum'] } ? 'met' : 'unmet') }
    scores = Fatal::Rules.adjusted_abilities(character).values.reduce({}, :merge)
    assert_equal scores['Language'], levels.first['requirements'].first['current']
    character['abilities']['Intelligence']['Language'] = 1
    assert Fatal::SpellRequirements.evaluate(character).all? { |item| item['status'] == 'unmet' }
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Spell level 10:'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Уровень заклинаний 10:'

    character = Fatal::Occupation.choose(character, 'sorcerer')
    levels = Fatal::SpellRequirements.evaluate(character)
    assert_equal [110, 100, 105], levels.first['requirements'].map { |item| item['minimum'] }
    assert_equal [155, 145, 150], levels.last['requirements'].map { |item| item['minimum'] }
    assert levels.all? { |item| item['status'] == (item['requirements'].all? { |r| r['current'] >= r['minimum'] } ? 'met' : 'unmet') }
    character = Fatal::Occupation.choose(character, 'farmer')
    assert_nil Fatal::SpellRequirements.evaluate(character)
  end

  def test_priestly_spell_requirements_and_piety_effects
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'druid')
    levels = Fatal::SpellRequirements.evaluate(character)
    assert_equal [90, 100], levels.first['requirements'].map { |item| item['minimum'] }
    assert_equal [135, 145], levels.last['requirements'].map { |item| item['minimum'] }
    assert_equal Fatal::Rules.averages(character, adjusted: true)['Wisdom'], levels.first['requirements'].last['current']
    priest = Fatal::Occupation.choose(character, 'hierophant')
    assert_equal levels, Fatal::SpellRequirements.evaluate(priest)
    assert_includes Fatal::Sheet.render(priest, locale: :ru), 'Текущие требования к применению жреческих заклинаний'
    { 1 => -100, 5 => -100, 6 => -75, 15 => -75, 16 => -50, 30 => -50, 31 => -25,
      70 => -25, 71 => 0, 85 => 0, 86 => 10, 95 => 10, 96 => 25, 100 => 25 }.each do |piety, expected|
      assert_equal expected, Fatal::PriestlyMagic.effect(piety), piety.to_s
    end
    assert_nil Fatal::PriestlyMagic.effect(Rational(11, 2))
    assert_equal(-75, Fatal::PriestlyMagic.effect(Rational(13, 2)))
    assert_nil Fatal::PriestlyMagic.effect(nil)
  end

  def test_hierophant_advancement_and_recorded_deity_spells
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'hierophant')
    character = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(1))
    character = Fatal::PriestAdvancement.generate(character, random: FixedRandom.new(1))
    advancement = Fatal::PriestAdvancement.result(character)
    assert_equal 3, advancement['level']
    assert_equal [[2, 2, 20], [3, 3, 16]], advancement['attempts'].map { |entry| entry.values_at('occupation_level', 'spell_level', 'chance') }
    assert_equal [1, 1], character['hierophant_advancement']
    assert_nil character['druid_advancement']
    assert Fatal::SpellBook.catalog_for(character).all? { |spell| spell['magic'] == 'chaos' }
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 }])
    review = Fatal::SpellBook.review(character).first
    assert_equal %w[met unknown met], review.values_at('catalog_status', 'discipline_status', 'advancement_status')
    assert_includes Fatal::Sheet.render(character, locale: :en), "deity's granted spells are not verified"
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Сгенерированный уровень жреческих заклинаний: 3'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    character['hierophant_advancement'][0] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_chancellor_manual_spells_preserve_unverified_deity_and_advancement
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'chancellor')
    assert Fatal::Domain::Character.from(character).grimoire.priest?
    assert_equal [90, 100], Fatal::SpellRequirements.evaluate(character).first['requirements'].map { |item| item['minimum'] }
    assert_empty Fatal::MagicPoints.result(character)
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 }])
    reloaded = JSON.parse(JSON.generate(character))
    review = Fatal::SpellBook.review(reloaded).first
    assert_equal %w[met unknown unknown], review.values_at('catalog_status', 'discipline_status', 'advancement_status')
    assert_equal 'Call Fog', Fatal::Domain::Character.from(reloaded).grimoire.known_spells.first['name']
    assert_includes Fatal::Sheet.render(reloaded, locale: :en), "deity's granted spells are not verified"
    assert_includes Fatal::Sheet.render(reloaded, locale: :ru), 'Заклинания, дарованные божеством, не проверяются'
    assert Fatal::Rules.validate!(reloaded)
  end

  def test_chancellor_priest_level_and_rolls_are_explicit_and_preserved
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'chancellor')
    refute character.key?('chancellor_advancement')
    leveled = Fatal::MagicPoints.set_level(character, level: 3, random: FixedRandom.new(1))
    assert_equal({ 'level' => 3, 'maximum' => 81, 'awake' => 3, 'asleep' => 3 }, Fatal::MagicPoints.result(leveled))
    assert_empty Fatal::PriestAdvancement.result(leveled)
    assert_includes Fatal::Domain::Character.from(leveled).pending_decisions.map(&:id), :priest_advancement_pending
    leveled = Fatal::PriestAdvancement.generate(leveled, random: FixedRandom.new(1))
    assert_equal [1, 1], leveled['chancellor_advancement']
    assert_equal 3, Fatal::PriestAdvancement.result(leveled)['level']
    assert_nil leveled['hierophant_advancement']
    reduced = Fatal::MagicPoints.set_level(leveled, level: 1, random: FixedRandom.new(12))
    assert_equal [1, 1, 1], reduced['magic_points']['chancellor']['rolls']
    assert_equal [1, 1], reduced['chancellor_advancement']
    restored = JSON.parse(JSON.generate(reduced))
    assert Fatal::Rules.validate!(restored)
    assert_equal 1, Fatal::PriestAdvancement.result(restored)['level']
    restored['chancellor_advancement'][0] = 101
    assert_equal 'errors.invalid_priest_advancement', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }.key
  end

  def test_chancellor_prerequisite_requires_level_and_matching_religion
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'chancellor')
    status = ->(value) { Fatal::OccupationRequirements.evaluate(value, id: 'chancellor').last['status'] }
    assert_equal 'unknown', status.call(character)
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :chancellor_priesthood_unresolved
    assert_includes Fatal::Sheet.render(character, locale: :en), 'hierophant level at least 1'
    absent = Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: 0, priest_religion: nil, led_religion: nil)
    assert_equal 'unmet', status.call(absent)
    decision = Fatal::Domain::Character.from(absent).pending_decisions.find { |item| item.id == :occupation_priesthood_unmet }
    refute_nil decision
    assert_equal :open_chancellor_priesthood, Fatal::Builder::DecisionGuide.route(decision).last
    incomplete = Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: 2, priest_religion: 'Ael', led_religion: nil)
    assert_equal 'unknown', status.call(incomplete)
    different = Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: 2, priest_religion: 'Ael', led_religion: 'Other')
    assert_equal 'unmet', status.call(different)
    matched = Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: 2, priest_religion: 'Ael', led_religion: 'ael')
    assert_equal 'met', status.call(matched)
    refute_includes Fatal::Domain::Character.from(matched).pending_decisions.map(&:id), :occupation_priesthood_unmet
    refute_includes Fatal::Domain::Character.from(matched).pending_decisions.map(&:id), :chancellor_priesthood_unresolved
    restored = JSON.parse(JSON.generate(matched))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'met', status.call(restored)
    magical = Fatal::MagicPoints.set_level(restored, level: 3, random: FixedRandom.new(1))
    assert_equal 'unknown', status.call(magical)
    assert_includes Fatal::Domain::Character.from(magical).pending_decisions.map(&:id), :chancellor_priesthood_unresolved
    error = assert_raises(Fatal::Error) do
      Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: -1, priest_religion: nil, led_religion: nil)
    end
    assert_equal 'errors.invalid_occupation', error.key
    refute character.key?('chancellor_priesthood')
  end

  def test_manual_spells_track_discipline_requirements_and_specific_training
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character['skill_point_rolls'][0] = 10
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'spellcasting_specific', specialization: 'call fog', points: 3)
    entries = [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 },
               { 'name' => 'Fire', 'discipline' => 'fire', 'level' => 2 }]
    character = Fatal::SpellBook.replace(character, entries: entries)
    assert_equal 'unknown', Fatal::SpellBook.review(character).first['discipline_status']
    assert_equal 3, Fatal::SpellBook.review(character).first['training_points']
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'air')
    assert_equal %w[met unmet], Fatal::SpellBook.review(character).map { |entry| entry['discipline_status'] }
    assert_includes Fatal::Sheet.render(character, locale: :en), 'specific-spell skill points: 3'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'каталог заклинаний неполный'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_raises(Fatal::Error) { Fatal::SpellBook.replace(character, entries: [entries.first, entries.first]) }
    assert_raises(Fatal::Error) { Fatal::SpellBook.replace(character, entries: [entries.first.merge('level' => 11)]) }
    sorcerer = Fatal::Occupation.choose(character, 'sorcerer')
    assert_empty Fatal::SpellBook.entries(sorcerer)
    sorcerer = Fatal::SpellBook.replace(sorcerer, entries: [entries.last])
    mage = Fatal::Occupation.choose(sorcerer, 'mage')
    assert_equal entries, Fatal::SpellBook.entries(mage)
    invalid = mage.merge('known_spells' => { 'mage' => [entries.first.merge('name' => "bad\nname")] })
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
  end

  def test_checked_spell_catalog_filters_magic_and_disciplines
    catalog = Fatal::SpellBook.catalog
    assert_equal 468, catalog.length
    assert_equal catalog.length, catalog.map { |entry| entry['name'].downcase }.uniq.length
    assert_equal ['earth', 5, 'chaos', 511, 843], catalog.find { |entry| entry['name'] == 'Ablation' }.values_at('discipline', 'level', 'magic', 'page', 'index_page')
    assert_equal 'ceremonial', catalog.find { |entry| entry['name'] == 'Evil Sleep I' }['magic']
    assert_equal ['ether', 1, 'chaos', 516, 839], catalog.find { |entry| entry['name'] == 'Ascertain Properties' }.values_at('discipline', 'level', 'magic', 'page', 'index_page')
    assert_equal ['fire', 6, 'chaos', 675, nil], catalog.find { |entry| entry['name'] == 'Rend Asunder' }.values_at('discipline', 'level', 'magic', 'page', 'index_page')
    assert_equal ['air', 3, 'chaos', 573, 841], catalog.find { |entry| entry['name'] == 'Evanescence' }.values_at('discipline', 'level', 'magic', 'page', 'index_page')
    assert catalog.all? { |entry| (1..10).cover?(entry['level']) && Fatal::Sorcery::DISCIPLINES.include?(entry['discipline']) && %w[ceremonial chaos].include?(entry['magic']) }
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'earth')
    candidates = Fatal::SpellBook.catalog_for(character)
    assert candidates.any?
    assert candidates.all? { |entry| entry['magic'] == 'ceremonial' && %w[air earth fire].include?(entry['discipline']) }
    entries = [{ 'name' => 'Call Fog', 'discipline' => 'air', 'level' => 1 },
               { 'name' => 'Evil Sleep I', 'discipline' => 'ether', 'level' => 1 },
               { 'name' => 'Not cataloged', 'discipline' => 'air', 'level' => 1 }]
    character = Fatal::SpellBook.replace(character, entries: entries)
    assert_equal %w[unmet met unknown], Fatal::SpellBook.review(character).map { |entry| entry['catalog_status'] }
    assert_equal 'unmet', Fatal::SpellBook.review(character)[1]['discipline_status']
    sorcerer = Fatal::Occupation.choose(character, 'sorcerer')
    assert Fatal::SpellBook.catalog_for(sorcerer).all? { |entry| entry['magic'] == 'chaos' }
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Love Spell III', 'discipline' => 'fire', 'level' => 3 }])
    assert_equal 'conflict', Fatal::SpellBook.review(character).first['catalog_status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Description p. 618: level 3, Fire; index p. 841: level 3, Ether'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'источники в книге противоречат друг другу'
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Hearing Voices', 'discipline' => 'ether', 'level' => 4 }])
    assert_equal 'conflict', Fatal::SpellBook.review(character).first['catalog_status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'description p. 600: chaos; by index p. 842: ceremonial'
    assert_empty Fatal::SpellBook.catalog.map { |item| item['name'].downcase } & Fatal::SpellBook.conflicts.map { |item| item['name'].downcase }
  end

  def test_random_mage_spells_are_unique_preserved_and_within_selected_advancement
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'mage')
    character = Fatal::MagicPoints.set_level(character, level: 1, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'earth')
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(1))
    assert_raises(Fatal::Error) { Fatal::SpellBook.generate_mage(character) }
    character = Fatal::MagicPoints.set_level(character, level: 2, random: FixedRandom.new(1))
    character = Fatal::MageMagic.configure(character, specialty: 'earth', random: FixedRandom.new(3))
    character = Fatal::WizardAdvancement.generate(character, random: FixedRandom.new(1))
    character = Fatal::SpellBook.replace(character, entries: [{ 'name' => 'Custom', 'discipline' => 'air', 'level' => 1 }])
    generated = Fatal::SpellBook.generate_mage(character, random: Random.new(42))
    spells = Fatal::SpellBook.entries(generated)
    assert_equal 6, spells.length
    assert_equal 'Custom', spells.first['name']
    assert_equal spells.length, spells.map { |entry| entry['name'].downcase }.uniq.length
    assert spells.drop(1).all? { |entry| %w[air earth fire].include?(entry['discipline']) && entry['level'] <= 3 }
    assert_equal spells, Fatal::SpellBook.entries(Fatal::SpellBook.generate_mage(generated, random: Random.new(99)))
    assert_equal spells, Fatal::SpellBook.entries(JSON.parse(JSON.generate(generated)))
    refute_equal Fatal::SpellBook.entries(Fatal::SpellBook.generate_mage(character, random: Random.new(43))), spells
  end

  def test_professional_skill_points_are_separate_from_annual_budget
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'blacksmith')
    skill = Fatal::SkillDefinition.catalog.fetch('blacksmithing')
    base = skill.base_modifier(character)
    refute_nil base
    assert_equal base + 5, Fatal::Skill.new(definition: skill).total_modifier(character)
    assert_empty character['skill_allocations']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Blacksmithing: 0 points; racial bonus +0; occupation points 5'
  end

  def test_occupation_quota_uses_saved_roll_and_known_allocations
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(201))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.choose_quota_rounding(character, 'up')
    quota = Fatal::SkillLedger.occupation_quota(character, 11)
    assert_equal ['pending', 50, 2], quota.values_at('status', 'percent', 'required')
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'blacksmithing', specialization: nil, points: 2)
    quota = Fatal::SkillLedger.occupation_quota(character, 11)
    assert_equal ['met', 2], quota.values_at('status', 'known')
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'balance', specialization: nil, points: 1)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'occupational roll 50%'
    assert_equal character, JSON.parse(JSON.generate(character))
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'blacksmithing', specialization: nil, points: 0)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'climb', specialization: nil, points: 2)
    assert_equal 'unmet', Fatal::SkillLedger.occupation_quota(character, 11)['status']
    assert_nil Fatal::SkillLedger.occupation_quota(character, 10)
  end

  def test_fractional_occupation_quota_requires_explicit_rounding_choice
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(201))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'blacksmithing', specialization: nil, points: 1)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'balance', specialization: nil, points: 2)
    quota = Fatal::SkillLedger.occupation_quota(character, 11)
    assert_equal ['unknown', nil, 1, 2], quota.values_at('status', 'required', 'min_required', 'max_required')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'minimum 1-2'
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :occupation_quota_rounding_unresolved
    down = Fatal::SkillLedger.choose_quota_rounding(character, 'down')
    assert_equal ['met', 1], Fatal::SkillLedger.occupation_quota(down, 11).values_at('status', 'required')
    up = Fatal::SkillLedger.choose_quota_rounding(character, 'up')
    assert_equal ['unmet', 2], Fatal::SkillLedger.occupation_quota(up, 11).values_at('status', 'required')
    nearest = Fatal::SkillLedger.choose_quota_rounding(character, 'nearest')
    assert_equal ['unmet', 2], Fatal::SkillLedger.occupation_quota(nearest, 11).values_at('status', 'required')
    assert_equal character['occupation_percent_rolls'], nearest['occupation_percent_rolls']
    assert_equal character['skill_allocations'], nearest['skill_allocations']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(nearest)))
    refute_includes Fatal::Domain::Character.from(nearest).pending_decisions.map(&:id), :occupation_quota_rounding_unresolved
    cleared = Fatal::SkillLedger.choose_quota_rounding(nearest, nil)
    assert_equal 'unknown', Fatal::SkillLedger.occupation_quota(cleared, 11)['status']
    assert_raises(Fatal::Error) { Fatal::SkillLedger.choose_quota_rounding(character, 'invalid') }
    refute character.key?('occupation_quota_rounding')
  end

  def test_occupation_quota_keeps_incomplete_profession_and_legacy_uncertain
    character = human(age: 11, class_roll: 81)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(1))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'haggling', specialization: nil, points: 1)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'cleaning', specialization: nil, points: 2)
    quota = Fatal::SkillLedger.occupation_quota(character, 11)
    assert_equal ['unknown', 0, 3], quota.values_at('status', 'known', 'uncertain')
    character['version'] = 16
    character.delete('occupation_percent_rolls')
    assert Fatal::Rules.validate!(character)
    assert_equal 'missing_roll', Fatal::SkillLedger.occupation_quota(character, 11)['status']
    assert_includes Fatal::Sheet.render(character, locale: :en), 'occupational percentage roll unavailable'
  end

  def test_occupation_percent_roll_validation
    character = human(age: 11, class_roll: 40)
    character['occupation_percent_rolls'] = Array.new(11, 1)
    assert Fatal::Rules.validate!(character)
    character['occupation_percent_rolls'][0] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_missing_occupation_rolls_can_be_generated_without_changing_existing_rolls
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(201))
    character['version'] = 16
    character['occupation_percent_rolls'] = [27, 99]
    updated = Fatal::SkillLedger.roll_missing_occupation_percentages(character, random: FixedRandom.new(42))
    assert_equal 16, updated['version']
    assert_equal [27, 99] + Array.new(9, 42), updated['occupation_percent_rolls']
    assert_equal [27, 99], character['occupation_percent_rolls']
    assert_equal 42, Fatal::SkillLedger.occupation_quota(updated, 11)['percent']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(updated)))
    assert_equal updated, Fatal::SkillLedger.roll_missing_occupation_percentages(updated, random: FixedRandom.new(7))
    updated['occupation_percent_rolls'][0] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(updated) }
  end

  def test_early_occupation_allocations_are_reported_without_breaking_existing_saves
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'blacksmith')
    character['skill_point_rolls'][0] = 3
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'blacksmithing', specialization: nil, points: 1)
    assert_equal [1], Fatal::SkillLedger.early_occupation_allocations(character).map { |entry| entry['year'] }
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Year 1: Blacksmithing, 1 points'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Год 1:'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    changed = Fatal::Occupation.choose(character, 'baker')
    assert_empty Fatal::SkillLedger.early_occupation_allocations(changed)
  end

  def test_occupation_weapon_is_checked_against_starting_age
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'carpenter')
    character['skill_point_rolls'][0] = 3
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'weapon_specific', specialization: 'Нож', points: 1)
    assert_equal 'weapon_specific', Fatal::SkillLedger.early_occupation_allocations(character).first['skill_id']
    refute Fatal::SkillLedger.early_occupation_allocations(character).any? { |entry| entry['specialization'] == 'Sword' }
  end

  def test_verified_occupation_skills_reference_existing_catalog_entries
    ids = Fatal::OccupationSkills::POINTS.keys
    assert_empty ids - Fatal::Occupation.data.fetch('names').keys
    skills = Fatal::OccupationSkills::POINTS.values.flat_map(&:keys).uniq
    assert_empty skills - Fatal::SkillDefinition.catalog.keys
    assert_equal({ 'architecture' => 5, 'math_geometry' => 5, 'math_trigonometry' => 5 },
                 Fatal::OccupationSkills::POINTS.fetch('engineer'))
    assert_equal({}, Fatal::OccupationSkills::POINTS.fetch('laborer'))
  end

  def test_additional_profession_skills_from_the_book
    expected = {
      'clerk' => { 'law' => 3 },
      'farmer' => { 'agriculture' => 5 },
      'glassblower' => { 'glassblowing' => 10, 'haggling' => 5 },
      'minter' => { 'blacksmithing' => 5, 'minting' => 5 },
      'mage' => { 'bookbinding' => 3, 'research_library' => 3, 'spellcasting_familiarity' => 3, 'symbology' => 3 },
      'pick_pocket_cutpurse' => { 'appraise' => 3, 'hide' => 5, 'pick_pocket' => 8, 'silence' => 3, 'sprint' => 5, 'touch' => 5 },
      'scribe' => { 'forgery' => 5, 'transcribing' => 5 },
      'sorcerer' => { 'divination_astrology' => 3, 'spellcasting_combat' => 3, 'cosmos_general_planes' => 3, 'constellations' => 3 }
    }
    expected.each do |id, skills|
      character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), id)
      assert_equal skills, Fatal::OccupationSkills.points(character), id
      assert Fatal::OccupationSkills.complete?(character), id
      assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    end
    farmer = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'farmer')
    assert_includes Fatal::Sheet.render(farmer, locale: :en), 'Agriculture: 0 points; racial bonus +0; occupation points 5'
  end

  def test_gladiator_known_skills_are_separate_from_unimplemented_choices
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'gladiator')
    assert_equal({ 'dismemberment' => 3, 'impaling' => 3, 'mangling' => 3 }, Fatal::OccupationSkills.points(character))
    refute Fatal::OccupationSkills.complete?(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Some occupational skills or choices have not yet been implemented'
  end

  def test_unverified_occupations_are_not_treated_as_having_no_skills
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'artist')
    assert_nil Fatal::OccupationSkills.points(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Some occupational skills or choices have not yet been implemented'
  end

  def test_professional_skills_show_their_current_requirements
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'armorer')
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Armorsmithing: 0 points; racial bonus +0; occupation points 5'
    assert_includes sheet, 'Blacksmithing known, modifier at least 8'
    assert_includes sheet, 'Current requirement:'
  end

  def test_mage_skills_and_annual_quota_use_book_profession
    character = human(age: 11, class_roll: 81)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(406))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'spellcasting_familiarity', specialization: nil, points: 2)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'jump', specialization: nil, points: 1)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Spellcasting, Familiarity: 2 points; racial bonus +0; occupation points 3'
    assert_includes sheet, 'occupation as a priest or wizard: met now'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_partial_profession_keeps_pending_choices_visible
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    assert_equal 8, Fatal::OccupationSkills.points(character)['balance']
    refute Fatal::OccupationSkills.complete?(character)
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Balance: 0 points; racial bonus +0; occupation points 8'
    assert_includes sheet, 'Some occupational skills or choices have not yet been implemented'
  end

  def test_fixed_occupation_weapon_matches_both_locales
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'carpenter')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'knife')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'Нож')
    assert_equal 0, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'sword')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Knife'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Нож'
  end

  def test_occupation_weapon_choice_roundtrip_and_change_of_occupation
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Choose the remaining occupation weapons'
    character = Fatal::OccupationSkills.choose_weapon(character, ' Sword ')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'sword')
    assert_equal character, JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Sword'
    changed = Fatal::Occupation.choose(character, 'carpenter')
    assert_equal 0, Fatal::OccupationSkills.weapon_points(changed, 'weapon_specific', 'sword')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(changed, 'weapon_specific', 'knife')
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_weapon(changed, 'Sword') }
    assert_nil Fatal::OccupationSkills.choose_weapon(character, '')['occupation_weapons']
    character['occupation_weapons']['weapons'][0] = "bad\nname"
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_professional_armor_and_general_weapon_specializations
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'knight')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Select the occupational skill specializations'
    character = Fatal::OccupationSkills.choose_specialties(character, 'armor_specific' => 'Chainmail',
                                                           'religion_specific' => 'Ael', 'weapon_general_type' => 'Swords')
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'armor_specific', 'chainmail')
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'weapon_general_type', 'SWORDS')
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'religion_specific', 'ael')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'religion_specific', 'Other')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'armor_specific', 'Plate')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Chainmail'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Swords'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Religion, Specific (Ael)'
    assert_equal character, JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(character)
    changed = Fatal::Occupation.choose(character, 'militiaman')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(changed, 'armor_specific', 'Chainmail')
    changed = Fatal::OccupationSkills.choose_specialties(changed, 'armor_specific' => 'Chainmail')
    assert Fatal::OccupationSkills.specialty_bonus_unknown?(changed, 'armor_specific', 'chainmail')
    character['version'] = 18
    assert Fatal::Rules.validate!(character)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'armor_specific', 'Chainmail')
    character['occupation_specialties']['choices']['armor_specific'] = "bad\nname"
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_musician_receives_points_for_selected_instrument
    character = human(age: 11, class_roll: 81)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(481))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    refute Fatal::OccupationSkills.complete?(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Select the occupational skill specializations'

    character = Fatal::OccupationSkills.choose_specialties(character, 'musical_instrument' => 'Lute')
    assert Fatal::OccupationSkills.complete?(character)
    assert_equal 5, Fatal::OccupationSkills.specialty_points(character, 'musical_instrument', 'lute')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'musical_instrument', 'Flute')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Musical Instrument (Lute)'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'musical_instrument', specialization: 'Lute', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_chancellor_religion_specialty_receives_professional_points
    character = human(age: 11, class_roll: 99)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(151))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'chancellor', Fatal::OccupationSkills.occupation_id(character)
    refute Fatal::OccupationSkills.complete?(character)
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :occupation_specialties_pending
    updated = Fatal::OccupationSkills.choose_specialties(character, 'religion_specific' => 'Ael')
    assert Fatal::OccupationSkills.complete?(updated)
    assert_equal 5, Fatal::OccupationSkills.specialty_points(updated, 'religion_specific', 'ael')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(updated, 'religion_specific', 'Other')
    assert_includes Fatal::Sheet.render(updated, locale: :en), 'Religion, Specific (Ael)'
    updated = Fatal::SkillLedger.replace(updated, year: 11, skill_id: 'religion_specific', specialization: 'Ael', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(updated, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(updated)))
    updated['occupation'] = Fatal::Occupation.generate(updated, random: FixedRandom.new(700))
    assert_equal 0, Fatal::OccupationSkills.specialty_points(updated, 'religion_specific', 'Ael')
  end

  def test_verified_sage_doctor_and_royal_skills_remain_partial
    { 'baron_baroness' => [100, 801, 'heraldry', 5], 'king_queen' => [100, 1000, 'law', 5],
      'doctor' => [99, 351, 'diagnosing', 3], 'sage' => [90, 596, 'math_fundamental', 8] }.each do |id, (social_roll, roll, skill, points)|
      character = human(age: 11, class_roll: social_roll)
      character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(roll))
      assert_equal id, Fatal::OccupationSkills.occupation_id(character)
      assert_equal points, Fatal::OccupationSkills.points(character)[skill]
      refute Fatal::OccupationSkills.complete?(character)
      assert_includes Fatal::Sheet.render(character, locale: :en), 'occupational skills or choices have not yet been implemented'
    end
    sage = human(age: 11, class_roll: 90)
    sage['occupation'] = Fatal::Occupation.generate(sage, random: FixedRandom.new(596))
    sage['occupation_percent_rolls'] = Array.new(11, 50)
    sage['skill_point_rolls'][10] = 4
    sage = Fatal::OccupationSkills.choose_specialties(sage, 'musical_instrument' => 'Lute')
    assert_equal 3, Fatal::OccupationSkills.specialty_points(sage, 'musical_instrument', 'lute')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(sage, 'musical_instrument', 'Flute')
    refute Fatal::OccupationSkills.complete?(sage)
    sage = Fatal::SkillLedger.replace(sage, year: 11, skill_id: 'musical_instrument', specialization: 'Lute', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(sage, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(sage)))
  end

  def test_cheesemaker_uses_common_sense_and_professional_points
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(150))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'cheesemaker', Fatal::OccupationSkills.occupation_id(character)
    assert Fatal::OccupationSkills.complete?(character)
    assert_equal({ 'cheesemaking' => 5, 'haggling' => 3 }, Fatal::OccupationSkills.points(character))
    definition = Fatal::SkillDefinition.catalog.fetch('cheesemaking')
    assert_equal 336, definition.source_page
    assert_equal ['Common Sense'], definition.abilities
    assert_nil definition.learning_curve
    assert_equal 9, Fatal::Skill.new(definition: definition).total_modifier(character, related_modifiers: { 'Common Sense' => 4 })
    nonprofessional = human(age: 11, class_roll: 40)
    assert_nil Fatal::Skill.new(definition: definition).total_modifier(nonprofessional, related_modifiers: { 'Common Sense' => 4 })
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Cheesemaking: 0 points; racial bonus +0; occupation points 5'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'cheesemaking', specialization: nil, points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_cutler_bladesmithing_bonus_keeps_unstated_mechanics_unknown
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(203))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'cutler', Fatal::OccupationSkills.occupation_id(character)
    assert_equal 5, Fatal::OccupationSkills.points(character).fetch('bladesmithing')
    definition = Fatal::SkillDefinition.catalog.fetch('bladesmithing')
    assert_equal 238, definition.source_page
    assert_nil definition.abilities
    assert_nil definition.learning_curve
    assert_nil Fatal::Skill.new(definition: definition).total_modifier(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Bladesmithing: 0 points; racial bonus +0; occupation points 5; modifier ?'
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'knife')
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'bladesmithing', specialization: nil, points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_dicemaker_carving_points_preserve_missing_skill_mechanics
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(213))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'dicemaker', Fatal::OccupationSkills.occupation_id(character)
    assert_equal({ 'carving' => 5 }, Fatal::OccupationSkills.points(character))
    definition = Fatal::SkillDefinition.catalog.fetch('carving')
    assert_equal 240, definition.source_page
    assert_nil definition.abilities
    assert_nil definition.learning_curve
    assert_nil Fatal::Skill.new(definition: definition).total_modifier(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Carving: 0 points; racial bonus +0; occupation points 5; modifier ?'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'характеристика и кривая обучения навыка не указаны'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'carving', specialization: nil, points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_interpreter_spoken_languages_count_for_quota_without_invented_bonus
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(356))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'interpreter', Fatal::OccupationSkills.occupation_id(character)
    refute Fatal::OccupationSkills.complete?(character)
    assert Fatal::OccupationSkills.occupational_skill?(character, 'language_speak', 'Elven')
    refute Fatal::OccupationSkills.occupational_skill?(character, 'language_speak', nil)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'language_speak', specialization: 'Elven', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('language_speak'), specialization: 'Elven').total_modifier(character)
    assert_includes Fatal::Languages.recorded(character), 'Elven'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Language, Speak (Elven): 2 points; racial bonus +0; occupation points ?; modifier ?'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_doctor_divination_skills_count_without_invented_bonus
    character = human(age: 11, class_roll: 99)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(351))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'doctor', Fatal::OccupationSkills.occupation_id(character)
    %w[divination_astrology divination_numerology].each do |id|
      assert Fatal::OccupationSkills.occupational_skill?(character, id, nil)
      assert Fatal::OccupationSkills.specialty_bonus_unknown?(character, id, nil)
      assert_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch(id)).total_modifier(character)
    end
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Divination, Astrology: 0 points; racial bonus +0; occupation points ?; modifier ?'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'divination_astrology', specialization: nil, points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    refute Fatal::OccupationSkills.complete?(character)
  end

  def test_doctor_surgical_weapons_receive_five_professional_points
    character = human(age: 11, class_roll: 99)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(351))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 6, Fatal::OccupationSkills.weapons(character).length
    %w[Scissors Speculum Razor Scalpel Needle Lancet].each do |name|
      assert Fatal::OccupationSkills.occupational_skill?(character, 'weapon_specific', name), name
      assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', name), name
      assert_equal 5, Fatal::WeaponTraining.specific_points(character, name), name
    end
    assert Fatal::OccupationSkills.occupational_skill?(character, 'weapon_specific', 'Скальпель')
    assert_equal 5, Fatal::WeaponTraining.specific_points(character, 'Скальпель')
    assert_equal 0, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'Sword')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Weapon, Specific (Scalpel): 0 points; racial bonus +0; occupation points 5'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Оружие: конкретный вид (Скальпель)'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'weapon_specific', specialization: 'Scalpel', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    requirement = Fatal::SkillRequirements.evaluate(character, id: 'weapon_mastery', specialization: 'Scalpel').find { |rule| rule['type'] == 'weapon_points' }
    assert_equal 'unknown', requirement['status']
    assert_equal 7, Fatal::WeaponTraining.specific_points(character, 'Scalpel')
    skill = Fatal::Domain::Character.from(character).skills.invested_entries.find { |entry| entry.id == 'weapon_specific' && entry.specialization == 'Scalpel' }
    refute skill.occupation_unknown
    refute_nil skill.weapon_effect
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_referee_bonus_rulings_preserve_unknowns_and_specializations
    doctor = human(age: 11, class_roll: 99)
    doctor['occupation'] = Fatal::Occupation.generate(doctor, random: FixedRandom.new(351))
    selected = Fatal::OccupationSkills.choose_bonus_ruling(doctor, id: 'weapon_specific', specialization: 'Скальпель', bonus: 7)
    refute doctor.key?('occupation_bonus_rulings')
    assert_equal 7, Fatal::OccupationSkills.weapon_points(selected, 'weapon_specific', 'Scalpel')
    assert_equal 7, Fatal::WeaponTraining.specific_points(selected, 'Скальпель')
    assert_equal 5, Fatal::WeaponTraining.specific_points(selected, 'Needle')
    assert_equal 'scalpel', selected['occupation_bonus_rulings'].first['specialization']
    selected = Fatal::OccupationSkills.choose_bonus_ruling(selected, id: 'divination_astrology', specialization: nil, bonus: 0)
    refute Fatal::OccupationSkills.specialty_bonus_unknown?(selected, 'divination_astrology', nil)
    refute_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('divination_astrology')).total_modifier(selected)
    assert_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('divination_numerology')).total_modifier(selected)
    restored = JSON.parse(JSON.generate(selected))
    assert Fatal::Rules.validate!(restored)
    assert_equal 1, Fatal::Domain::Character.from(restored).pending_decisions.count { |decision| decision.id == :occupation_bonus_unresolved }
    duplicate = JSON.parse(JSON.generate(restored))
    duplicate['occupation_bonus_rulings'] << { 'occupation' => 'doctor', 'skill_id' => 'weapon_specific', 'specialization' => 'Скальпель', 'bonus' => 2 }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(duplicate) }
    cleared = Fatal::OccupationSkills.choose_bonus_ruling(restored, id: 'weapon_specific', specialization: 'Scalpel', bonus: nil)
    assert_equal 5, Fatal::WeaponTraining.specific_points(cleared, 'Скальпель')
    assert_equal 2, restored['occupation_bonus_rulings'].length
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(doctor, id: 'weapon_specific', specialization: 'Sword', bonus: 5) }
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_bonus_ruling(doctor, id: 'divination_astrology', specialization: nil, bonus: -1) }

    interpreter = human(age: 11, class_roll: 90)
    interpreter['occupation'] = Fatal::Occupation.generate(interpreter, random: FixedRandom.new(356))
    interpreter = Fatal::OccupationSkills.choose_bonus_ruling(interpreter, id: 'language_speak', specialization: 'Elven', bonus: 3)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(interpreter, 'language_speak', 'elven')
    refute_nil Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('language_speak'), specialization: 'Elven').total_modifier(interpreter)
    refute Fatal::OccupationSkills.specialty_bonus_unknown?(interpreter, 'language_speak', 'ELVEN')
    assert Fatal::OccupationSkills.specialty_bonus_unknown?(interpreter, 'language_speak', 'Dwarven')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(interpreter)))

    druid = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'druid')
    druid = Fatal::OccupationSkills.choose_specialties(druid, 'musical_instrument' => 'Lute')
    druid = Fatal::OccupationSkills.choose_bonus_ruling(druid, id: 'musical_instrument', specialization: 'lute', bonus: 4)
    assert_equal 4, Fatal::OccupationSkills.specialty_points(druid, 'musical_instrument', 'Lute')
    refute Fatal::OccupationSkills.specialty_bonus_unknown?(druid, 'musical_instrument', 'Lute')
  end

  def test_artist_choice_controls_professional_skill_and_quota
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(21))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_equal 'artist', Fatal::OccupationSkills.occupation_id(character)
    assert_nil Fatal::OccupationSkills.points(character)
    refute Fatal::OccupationSkills.complete?(character)
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :artist_skill_pending
    selected = Fatal::OccupationSkills.choose_artist_skill(character, 'painting')
    refute character.key?('occupation_artist_skill')
    assert Fatal::OccupationSkills.complete?(selected)
    assert_equal({ 'painting' => 5 }, Fatal::OccupationSkills.points(selected))
    assert_includes Fatal::Sheet.render(selected, locale: :en), 'Painting: 0 points; racial bonus +0; occupation points 5'
    selected = Fatal::SkillLedger.replace(selected, year: 11, skill_id: 'painting', specialization: nil, points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(selected, 11).values_at('status', 'known')
    restored = JSON.parse(JSON.generate(selected))
    assert Fatal::Rules.validate!(restored)
    sculptor = Fatal::OccupationSkills.choose_artist_skill(restored, 'sculpture')
    assert_equal({ 'sculpture' => 5 }, Fatal::OccupationSkills.points(sculptor))
    assert_equal 'painting', restored['occupation_artist_skill']
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_artist_skill(restored, 'not_a_skill') }
    changed = restored.merge('occupation' => { 'roll' => 91, 'choice' => nil })
    assert_equal 0, Fatal::OccupationSkills.generic_points(changed, 'painting')
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_artist_skill(changed, 'sculpture') }
  end

  def test_artist_may_choose_a_specialized_art_with_referee
    character = human(age: 11, class_roll: 90)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(21))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][10] = 4
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_artist_skill(character, 'musical_instrument') }
    artist = Fatal::OccupationSkills.choose_artist_skill(character, 'musical_instrument', specialization: 'Lute')
    assert Fatal::OccupationSkills.complete?(artist)
    assert_equal 5, Fatal::OccupationSkills.specialty_points(artist, 'musical_instrument', 'lute')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(artist, 'musical_instrument', 'Flute')
    assert_includes Fatal::Sheet.render(artist, locale: :en), 'Musical Instrument (Lute)'
    artist = Fatal::SkillLedger.replace(artist, year: 11, skill_id: 'musical_instrument', specialization: 'Lute', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(artist, 11).values_at('status', 'known')
    restored = JSON.parse(JSON.generate(artist))
    assert Fatal::Rules.validate!(restored)
    assert_equal 'Lute', restored['occupation_artist_specialization']
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_artist_skill(character, 'sexual_adeptness') }
    child = character.merge('occupation_artist_skill' => 'sexual_adeptness')
    assert Fatal::Rules.validate!(child)
    assert_nil Fatal::OccupationSkills.points(child)
    refute_includes Fatal::Sheet.render(child, locale: :en), 'Sexual Adeptness'
  end

  def test_aim_quota_and_early_warning_match_only_the_selected_weapon
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(876))
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['skill_point_rolls'][0] = 4
    character['skill_point_rolls'][10] = 4
    character = Fatal::SkillLedger.choose_quota_rounding(character, 'up')
    assert_equal 'ranger', Fatal::OccupationSkills.occupation_id(character)
    character = Fatal::OccupationSkills.choose_weapons(character, %w[Bow Sword])
    character = Fatal::OccupationSkills.choose_specialties(character, 'aim' => 'Bow')
    assert Fatal::OccupationSkills.complete?(character)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'aim', specialization: 'Crossbow', points: 2)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'balance', specialization: nil, points: 1)
    assert_equal ['unmet', 0], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Crossbow', points: 1)
    assert_empty Fatal::SkillLedger.early_occupation_allocations(character)
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Bow', points: 1)
    assert_equal ['Bow'], Fatal::SkillLedger.early_occupation_allocations(character).map { |entry| entry['specialization'] }
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'aim', specialization: 'Crossbow', points: 0)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'aim', specialization: 'Bow', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'aim', specialization: 'Bow', practiced: false)
    allocation = character['skill_allocations'].find { |entry| entry['year'] == 11 && entry['skill_id'] == 'aim' }
    assert_equal 'met', Fatal::SkillLedger.practice_status(character, allocation)
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'aim', specialization: 'Bow', practiced: true)
    assert_equal 'met', Fatal::SkillLedger.practice_status(character, allocation)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'balance', specialization: nil, points: 0)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'animal_handling', specialization: nil, points: 1)
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'aim', specialization: 'Bow', practiced: false)
    character = Fatal::SkillLedger.set_practice(character, year: 10, id: 'animal_handling', specialization: nil, practiced: false)
    assert_equal 'unknown', Fatal::SkillLedger.practice_status(character, allocation)
    assert_equal({ 'points' => 3, 'required' => 2, 'overflow' => 1 }, Fatal::SkillLedger.unpracticed_occupation_overflow(character, 11))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'at least 1 need review'
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :skill_practice_quota_overflow
    character['occupation_percent_rolls'][10] = 20
    assert_equal 'unmet', Fatal::SkillLedger.practice_status(character, allocation)
    character['occupation_percent_rolls'][10] = 100
    assert_nil Fatal::SkillLedger.unpracticed_occupation_overflow(character, 11)
    character.delete('occupation_percent_rolls')
    assert_nil Fatal::SkillLedger.unpracticed_occupation_overflow(character, 11)
  end

  def test_bard_receives_points_for_one_instrument_or_voice
    character = human(age: 11, class_roll: 81)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(41))
    character['skill_point_rolls'][10] = 4
    character['occupation_percent_rolls'] = Array.new(11, 50)
    assert_equal 'bard', Fatal::OccupationSkills.occupation_id(character)
    refute Fatal::OccupationSkills.complete?(character)
    character = Fatal::OccupationSkills.choose_specialties(character, 'musical_instrument' => 'Singing')
    assert Fatal::OccupationSkills.complete?(character)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'musical_instrument', 'singing')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'musical_instrument', 'Lute')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Musical Instrument (Singing)'
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'musical_instrument', specialization: 'Singing', points: 2)
    assert_equal ['met', 2], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_fixed_weapon_professions_have_complete_skill_lists
    %w[butcher cabinetmaker carpenter cartwright carver cooper cutler fletcher hewer marbler mason public_executioner].each do |id|
      character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), id)
      assert Fatal::OccupationSkills.complete?(character), id
      assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific',
                                                            Fatal::I18n.t(:en, "specialties.#{Fatal::OccupationSkills::FIXED_WEAPONS.fetch(id)}"))
    end
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(291))
    character['skill_point_rolls'][10] = 4
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'haggling', specialization: nil, points: 2)
    character = Fatal::SkillLedger.replace(character, year: 11, skill_id: 'jump', specialization: nil, points: 1)
    assert_equal ['unmet', 0, 0], Fatal::SkillLedger.occupation_quota(character, 11).values_at('status', 'known', 'uncertain')
  end

  def test_professional_aim_bonus_applies_only_to_the_selected_weapon
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    character['vision_roll'] = 26
    character = Fatal::OccupationSkills.choose_specialties(character, 'aim' => 'Bow')
    definition = Fatal::SkillDefinition.catalog.fetch('aim')
    base = definition.base_modifier(character)
    refute_nil base
    bow = Fatal::Skill.new(definition: definition, initial_points: 2, specialization: 'bow')
    sling = Fatal::Skill.new(definition: definition, initial_points: 2, specialization: 'sling')
    assert_equal base, bow.total_modifier(character)
    assert_equal base - 13, sling.total_modifier(character)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'aim', 'Bow')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Aim (Bow)'
  end

  def test_professional_aim_recognizes_localized_weapon_names
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    character['skill_point_rolls'][0] = 2
    character = Fatal::OccupationSkills.choose_specialties(character, 'aim' => 'Broadsword')
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'aim', specialization: 'Широкий меч', points: 1)
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'aim', 'Широкий меч')
    assert_equal 0, Fatal::OccupationSkills.specialty_points(character, 'aim', 'Короткий меч')
    assert_equal 1, Fatal::Sheet.render(character, locale: :en).lines.count { |line| line.start_with?('  Aim (') }
    assert_equal 1, Fatal::SkillLedger.early_occupation_allocations(character).length
  end

  def test_professional_aim_recognizes_localized_shortbow
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'bandit')
    character = Fatal::OccupationSkills.choose_specialties(character, 'aim' => 'Shortbow')
    character = Fatal::OccupationSkills.choose_weapons(character, ['Shortbow', 'Dagger'])
    assert_equal 3, Fatal::OccupationSkills.specialty_points(character, 'aim', 'Короткий лук')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'Короткий лук')
  end

  def test_multiple_occupation_weapons_and_pending_selection
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'bandit')
    character = Fatal::OccupationSkills.choose_weapons(character, ['Sword'])
    assert Fatal::OccupationSkills.weapons_pending?(character)
    character = Fatal::OccupationSkills.choose_weapons(character, ['Sword', 'Bow'])
    refute Fatal::OccupationSkills.weapons_pending?(character)
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'sword')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(character, 'weapon_specific', 'bow')
    assert_equal character, JSON.parse(JSON.generate(character))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Sword'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Bow'
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_weapons(character, %w[Sword sword]) }
    assert_raises(Fatal::Error) { Fatal::OccupationSkills.choose_weapons(character, %w[Sword Bow Axe]) }
  end

  def test_fixed_weapon_set_and_legacy_weapon_choice
    barber = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'barber')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(barber, 'weapon_specific', 'Ножницы')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(barber, 'weapon_specific', 'Knife')
    legacy = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'acrobat')
    legacy['version'] = 15
    legacy.delete('occupation_weapons')
    legacy['occupation_weapon'] = { 'occupation' => 'acrobat', 'weapon' => 'Dagger' }
    assert Fatal::Rules.validate!(legacy)
    assert_equal 5, Fatal::OccupationSkills.weapon_points(legacy, 'weapon_specific', 'Dagger')
    legacy = Fatal::OccupationSkills.choose_weapons(legacy, ['Sword'])
    assert_equal 0, Fatal::OccupationSkills.weapon_points(legacy, 'weapon_specific', 'Dagger')
    assert_equal 5, Fatal::OccupationSkills.weapon_points(legacy, 'weapon_specific', 'Sword')
  end

  def test_ranger_fixed_skills_are_granted_but_weapon_choices_remain_pending
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'ranger')
    assert_equal 5, Fatal::OccupationSkills.points(character)['direction_sense']
    assert_equal 3, Fatal::OccupationSkills.points(character)['nature_trees']
    refute Fatal::OccupationSkills.complete?(character)
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Часть профессиональных навыков или выборов'
  end

  def test_verified_combat_occupations_remain_incomplete_until_choices_are_made
    %w[bandit berserker bounty_hunter hunter ranger ruffian spy].each do |id|
      character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), id)
      refute Fatal::OccupationSkills.complete?(character), id
      count = Fatal::OccupationSkills::WEAPON_COUNTS.fetch(id)
      character = Fatal::OccupationSkills.choose_weapons(character, %w[Sword Dagger].first(count))
      specialties = Fatal::OccupationSkills::SPECIALTY_POINTS[id]
      if specialties
        refute Fatal::OccupationSkills.complete?(character), id
        character = Fatal::OccupationSkills.choose_specialties(character, specialties.keys.to_h { |key| [key, 'Sword'] })
      end
      if id == 'militiaman'
        refute Fatal::OccupationSkills.complete?(character)
        character = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'armor_specific', specialization: 'Sword', bonus: 3)
      end
      assert Fatal::OccupationSkills.complete?(character), id
    end
  end

  def test_militiaman_armor_specialization_preserves_unknown_bonus_until_ruling
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'militiaman')
    character = Fatal::OccupationSkills.choose_specialties(character, 'armor_specific' => 'Chainmail')
    assert Fatal::OccupationSkills.occupational_skill?(character, 'armor_specific', 'chainmail')
    entry = Fatal::Domain::Character.from(character).skills.invested_entries.find { |item| item.id == 'armor_specific' }
    assert entry.occupation_unknown
    assert_nil entry.armor_effect
    decision = Fatal::Domain::Character.from(character).pending_decisions.find { |item| item.id == :occupation_bonus_unresolved }
    assert_equal 277, decision.source_page
    selected = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'armor_specific', specialization: 'CHAINMAIL', bonus: 5)
    restored = JSON.parse(JSON.generate(selected))
    assert Fatal::Rules.validate!(restored)
    entry = Fatal::Domain::Character.from(restored).skills.invested_entries.find { |item| item.id == 'armor_specific' }
    refute entry.occupation_unknown
    assert_equal 5, entry.occupational_points
    assert_equal 2, entry.armor_effect['armor']
    assert Fatal::OccupationSkills.specialty_bonus_unknown?(character, 'armor_specific', 'Chainmail')
  end

  def test_warrior_general_armor_bonus_requires_ruling
    { 'knight' => 268, 'mercenary' => 276, 'soldier' => 300 }.each do |occupation, page|
      character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), occupation)
      character = Fatal::OccupationSkills.choose_specialties(character, 'armor_general_type' => 'Light')
      assert Fatal::OccupationSkills.occupational_skill?(character, 'armor_general_type', 'light'), occupation
      entry = Fatal::Domain::Character.from(character).skills.invested_entries.find { |item| item.id == 'armor_general_type' }
      assert entry.occupation_unknown, occupation
      assert_nil entry.armor_effect, occupation
      decision = Fatal::Domain::Character.from(character).pending_decisions.find { |item| item.id == :occupation_bonus_unresolved && item.metadata[:skill_id] == 'armor_general_type' }
      assert_equal page, decision.source_page, occupation
      selected = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'armor_general_type', specialization: 'LIGHT', bonus: 5)
      restored = JSON.parse(JSON.generate(selected))
      assert Fatal::Rules.validate!(restored)
      entry = Fatal::Domain::Character.from(restored).skills.invested_entries.find { |item| item.id == 'armor_general_type' }
      refute entry.occupation_unknown, occupation
      assert_equal 1, entry.armor_effect['armor'], occupation
      assert Fatal::OccupationSkills.specialty_bonus_unknown?(character, 'armor_general_type', 'Light')
    end
  end

  def test_general_armor_choices_match_between_locales_without_duplicate_entries
    character = Fatal::Occupation.choose(human(age: 10, class_roll: 40), 'knight')
    character['skill_point_rolls'][0] = 3
    character = Fatal::OccupationSkills.choose_specialties(character, 'armor_general_type' => 'Light')
    character = Fatal::OccupationSkills.choose_bonus_ruling(character, id: 'armor_general_type', specialization: 'лёгкий', bonus: 5)
    character = Fatal::SkillLedger.replace(character, year: 1, skill_id: 'armor_general_type', specialization: 'лёгкий', points: 2)
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_equal 5, Fatal::OccupationSkills.specialty_points(restored, 'armor_general_type', 'Light')
    refute Fatal::OccupationSkills.specialty_bonus_unknown?(restored, 'armor_general_type', 'Light')
    entries = Fatal::Domain::Character.from(restored).skills.invested_entries.select { |entry| entry.id == 'armor_general_type' }
    assert_equal 1, entries.length
    assert_equal [2, 5, 1], [entries.first.invested_points, entries.first.occupational_points, entries.first.armor_effect['armor']]
    assert_equal 'лёгкий', restored['occupation_bonus_rulings'].first['specialization']
    changed = Fatal::OccupationSkills.choose_bonus_ruling(restored, id: 'armor_general_type', specialization: 'Light', bonus: 3)
    assert_equal 1, changed['occupation_bonus_rulings'].length
    assert_equal 3, Fatal::OccupationSkills.specialty_points(changed, 'armor_general_type', 'лёгкий')
    cleared = Fatal::OccupationSkills.choose_bonus_ruling(changed, id: 'armor_general_type', specialization: 'лёгкий', bonus: nil)
    assert_empty cleared['occupation_bonus_rulings']
  end

  def test_partial_occupation_skills_reference_existing_entries
    assert_empty Fatal::OccupationSkills::PARTIAL.keys - Fatal::Occupation.data.fetch('names').keys
    ids = Fatal::OccupationSkills::PARTIAL.values.flat_map(&:keys).uniq
    assert_empty ids - Fatal::SkillDefinition.catalog.keys
    assert_empty Fatal::OccupationSkills::PARTIAL.keys & Fatal::OccupationSkills::POINTS.keys
  end

  def test_restricted_random_result_is_left_unresolved_for_a_minor
    character = human(age: 11, class_roll: 40)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(951))
    assert_equal({ 'status' => 'pending_review' }, Fatal::Occupation.result(character))
    refute_includes Fatal::Sheet.render(character, locale: :en), 'Sex worker'
    young = human(age: 10, class_roll: 40)
    refute_includes Fatal::Occupation.options(young), 'whore'
  end

  def test_overlapping_serf_roll_requires_choice_without_reroll
    character = human(age: 20, class_roll: 81)
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(476))
    assert_equal 'ambiguous', Fatal::Occupation.result(character)['status']
    assert_equal %w[money_lender mountaineer], Fatal::Occupation.options(character).sort
    selected = Fatal::Occupation.choose(character, 'money_lender')
    assert_equal 476, selected['occupation']['roll']
    assert_equal 'money_lender', Fatal::Occupation.result(selected)['id']
    assert Fatal::Rules.validate!(selected)
  end

  def test_slave_and_royalty_rules_override_age
    slave = human(age: 20, class_roll: 10)
    assert_equal 'slave', Fatal::Occupation.result(slave)['id']
    assert_nil slave['occupation']['roll']
    royal = human(age: 1, class_roll: 100)
    royal['occupation'] = Fatal::Occupation.generate(royal, random: FixedRandom.new(1000))
    assert_equal 'king_queen', Fatal::Occupation.result(royal)['id']
  end

  def test_ogre_royalty_is_chieftain
    ogre = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Ogre', gender: 'Male')
    ogre['social'].merge!('class_roll' => 100, 'funds_rolls' => [1, 1, 1, 1, 1], 'birthplace_roll' => 1)
    ogre['occupation'] = Fatal::Occupation.generate(ogre, random: FixedRandom.new(1))
    assert_equal 'chieftain', Fatal::Occupation.result(ogre)['id']
    assert_nil ogre['occupation']['roll']
    assert Fatal::Rules.validate!(ogre)
  end

  def test_racial_occupation_tables_and_conflicts
    { 1 => 'bandit', 16 => 'bandit', 17 => 'berserker', 32 => 'berserker', 33 => 'chieftain',
      34 => 'gladiator', 50 => 'gladiator', 51 => 'mercenary', 67 => 'ruffian', 83 => 'slave' }.each do |roll, expected|
      assert_equal expected, Fatal::RacialOccupation.result(race: 'Ogre, Cliff', roll: roll)
    end
    assert_equal 'bandit', Fatal::RacialOccupation.result(race: 'Troll, Hill', roll: 25)
    assert_equal 'berserker', Fatal::RacialOccupation.result(race: 'Ogre, Kinder-fresser', roll: 26)
    assert_equal 'slave', Fatal::RacialOccupation.result(race: 'Troll, Borbytingarna', roll: 100)
    troll = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Troll, Hill', gender: 'Male')
    troll['racial_occupation_roll'] = 1
    assert_includes Fatal::Sheet.render(troll, locale: :en), 'Racial occupation table, roll 1: Bandit'
    assert_includes Fatal::Sheet.render(troll, locale: :en), 'Racial and social occupation rules differ'
    assert_equal troll, JSON.parse(JSON.generate(troll))
    selected = Fatal::Occupation.choose_source(troll, 'racial')
    assert_equal 'bandit', Fatal::Occupation.result(selected)['id']
    assert_includes Fatal::Sheet.render(selected, locale: :en), 'Social occupation table:'
    assert_equal 5, Fatal::OccupationSkills.points(selected)['tracking']
    assert_equal selected, JSON.parse(JSON.generate(selected))
    assert Fatal::Rules.validate!(selected)
    assert_equal 'unknown_class', Fatal::Occupation.result(Fatal::Occupation.choose_source(selected, 'social'))['status']
    assert_raises(Fatal::Error) { Fatal::Occupation.choose_source(human(age: 10, class_roll: 40), 'racial') }
    troll['racial_occupation_roll'] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(troll) }
  end

  def test_rule_result_gates_restricted_racial_occupation_and_social_result_handles_nil_roll
    young = human(age: 10, class_roll: 40).merge('occupation_source' => 'racial', 'racial_occupation_roll' => 1)
    original_result = Fatal::RacialOccupation.method(:result)
    Fatal::RacialOccupation.define_singleton_method(:result) { |**| 'whore' }
    begin
      assert_equal({ 'status' => 'pending_review' }, Fatal::Occupation.rule_result(young))
    ensure
      Fatal::RacialOccupation.define_singleton_method(:result, original_result)
    end
    no_roll = human(age: 20, class_roll: 81).merge('occupation' => { 'roll' => nil, 'choice' => nil })
    status = Fatal::Occupation.social_result(no_roll)['status']
    refute_equal 'ambiguous', status
    assert_includes %w[pending_choice no_eligible], status
  end

  def test_no_eligible_status_for_low_intellect_nonhuman_royalty
    dwarf = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Dwarf, White', gender: 'Male', age_years: 60)
    social = Fatal::Social.row(race: 'Dwarf, White', roll: 100, birth_status: dwarf['social']['birth_status'])
    dwarf['social'].merge!('class_roll' => 100, 'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    dwarf['abilities'].each_value { |scores| scores.each_key { |k| scores[k] = 1 } }
    dwarf['occupation'] = Fatal::Occupation.roll_eligible(dwarf, random: FixedRandom.new(1))
    assert_empty Fatal::Occupation.eligible_rolls(dwarf)
    assert_nil dwarf['occupation']['roll']
    assert_equal({ 'status' => 'no_eligible' }, Fatal::Occupation.social_result(dwarf))
  end

  def test_legacy_racial_occupation_roll_is_explicit_and_preserved
    character = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Troll, Hill', gender: 'Male')
    character['version'] = 26
    character.delete('racial_occupation_roll')
    character.delete('occupation_source')
    assert Fatal::Rules.validate!(character)
    rolled = Fatal::RacialOccupation.roll_missing(character, random: FixedRandom.new(33))
    assert_equal 33, rolled['racial_occupation_roll']
    refute character.key?('racial_occupation_roll')
    assert_equal rolled, Fatal::RacialOccupation.roll_missing(rolled, random: FixedRandom.new(1))
    selected = Fatal::Occupation.choose_source(rolled, 'racial')
    assert_equal 'berserker', Fatal::Occupation.result(selected)['id']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(selected)))
    selected['racial_occupation_roll'] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(selected) }
  end

  def test_selected_occupation_cannot_be_forged_for_an_unambiguous_roll
    character = human(age: 20, class_roll: 40)
    character['occupation'] = { 'roll' => 700, 'choice' => 'assassin' }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_elf_starts_at_puberty_and_unknown_troll_class_stays_unknown
    elf = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Elf, Light', gender: 'Male')
    first = Fatal::Occupation.start_age(elf)
    assert_equal 'puberty', Fatal::Age.category(elf['age'].merge('years' => first), race: elf['race'])
    assert_equal 'child', Fatal::Age.category(elf['age'].merge('years' => first - 1), race: elf['race'])
    troll = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Troll, Hill', gender: 'Male')
    assert_equal 'unknown_class', Fatal::Occupation.result(troll)['status']
  end

  def test_older_format_does_not_require_social_or_occupation
    character = human(age: 20, class_roll: 40)
    character['version'] = 6
    character.delete('social')
    character.delete('occupation')
    assert Fatal::Rules.validate!(character)
    refute_includes Fatal::Sheet.render(character, locale: :en), 'Occupation:'
  end

  def test_manual_occupation_override_preserves_rolls_and_respects_adulthood_gate
    slave_child = human(age: 5, class_roll: 10)
    assert_equal 'slave', Fatal::Occupation.mode(slave_child)
    assert_empty Fatal::Occupation.options(slave_child)
    refute_includes Fatal::Occupation.all_options(slave_child), 'whore'
    assert_includes Fatal::Occupation.all_options(slave_child), 'baker'

    err = assert_raises(Fatal::Error) { Fatal::Occupation.override(slave_child, 'whore') }
    assert_equal 'errors.invalid_occupation', err.key

    overridden = Fatal::Occupation.override(slave_child, 'baker')
    assert_equal 'baker', Fatal::Occupation.result(overridden)['id']
    assert_equal 'slave', Fatal::Occupation.rule_result(overridden)['id']
    assert_nil overridden['occupation']['choice']
    assert_nil overridden['occupation']['roll']
    assert Fatal::Occupation.overridden?(overridden)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(overridden)))
    assert_includes Fatal::Sheet.render(overridden, locale: :en), 'Manual Aedile selection (book rule: Slave).'
    assert_includes Fatal::Sheet.render(overridden, locale: :ru), 'Ручной выбор по решению Эдила (по правилу книги: Раб).'

    restored = Fatal::Occupation.override(overridden, nil)
    refute Fatal::Occupation.overridden?(restored)
    assert_equal 'slave', Fatal::Occupation.result(restored)['id']

    adult = human(age: 20, class_roll: 40)
    adult['occupation'] = Fatal::Occupation.generate(adult, random: FixedRandom.new(700))
    assert_equal 'farmer', Fatal::Occupation.result(adult)['id']
    adult_override = Fatal::Occupation.override(adult, 'knight')
    assert_equal 700, adult_override['occupation']['roll']
    assert_equal 'knight', Fatal::Occupation.result(adult_override)['id']
    assert_equal 'farmer', Fatal::Occupation.rule_result(adult_override)['id']
    assert Fatal::Rules.validate!(adult_override)

    tampered = slave_child.merge('occupation_override' => 'whore')
    assert_equal 'errors.invalid_occupation', assert_raises(Fatal::Error) { Fatal::Rules.validate!(tampered) }.key

    legacy = human(age: 20, class_roll: 40)
    legacy['version'] = 6
    legacy.delete('social')
    legacy.delete('occupation')
    legacy['occupation_override'] = 'baker'
    assert_equal 'errors.invalid_occupation', assert_raises(Fatal::Error) { Fatal::Rules.validate!(legacy) }.key
  end

  def test_occupation_restrictions_enforce_race_gender_disposition_age_and_caster_reqs
    female_human = human(age: 25, class_roll: 40)
    female_human['gender'] = 'Female'
    refute Fatal::Occupation.eligible?(female_human, 'bailiff')
    refute Fatal::Occupation.eligible?(female_human, 'barrister')
    refute Fatal::Occupation.eligible?(female_human, 'druid')
    female_human['abilities'].each_value { |g| g.transform_values! { 150 } }
    female_human['disposition'] = { 'Ethicality' => 50, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(female_human, 'chambermaid')
    assert Fatal::Occupation.eligible?(female_human, 'courtesan')

    ogre = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Ogre', gender: 'Male', age_years: 25)
    ogre['abilities'].each_value { |g| g.transform_values! { 190 } }
    ogre['disposition'] = { 'Ethicality' => 10, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(ogre, 'bandit')
    assert Fatal::Occupation.eligible?(ogre, 'hunter')
    assert Fatal::Occupation.eligible?(ogre, 'berserker')
    assert Fatal::Occupation.eligible?(ogre, 'chieftain')
    assert Fatal::Occupation.eligible?(ogre, 'mercenary')
    assert Fatal::Occupation.eligible?(ogre, 'ruffian')
    refute Fatal::Occupation.eligible?(ogre, 'baker')
    refute Fatal::Occupation.eligible?(ogre, 'mage')
    refute Fatal::Occupation.eligible?(ogre, 'sorcerer')
    ogre_royal = ogre.merge('social' => ogre['social'].merge('class_roll' => 100, 'funds_rolls' => [1, 1, 1, 1, 1], 'birthplace_roll' => 1), 'occupation' => { 'roll' => nil, 'choice' => nil })
    refute_includes Fatal::Domain::Character.from(ogre_royal).pending_decisions.map(&:id), :occupation_race_unmet

    kinder = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Ogre, Kinder-fresser', gender: 'Male', age_years: 25)
    kinder['abilities'].each_value { |g| g.transform_values! { 190 } }
    kinder['disposition'] = { 'Ethicality' => 10, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(kinder, 'berserker')
    refute Fatal::Occupation.eligible?(kinder, 'mercenary')
    refute Fatal::Occupation.eligible?(kinder, 'ruffian')
    refute Fatal::Occupation.eligible?(kinder, 'chieftain')

    hill_troll = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Troll, Hill', gender: 'Male', age_years: 25)
    hill_troll['abilities'].each_value { |g| g.transform_values! { 190 } }
    hill_troll['disposition'] = { 'Ethicality' => 10, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(hill_troll, 'berserker')
    refute Fatal::Occupation.eligible?(hill_troll, 'mercenary')
    refute Fatal::Occupation.eligible?(hill_troll, 'ruffian')
    refute Fatal::Occupation.eligible?(hill_troll, 'baker')

    sub_troll = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Troll, Subterranean', gender: 'Male', age_years: 25)
    sub_troll['abilities'].each_value { |g| g.transform_values! { 120 } }
    assert Fatal::Occupation.eligible?(sub_troll, 'armorer')
    assert Fatal::Occupation.eligible?(sub_troll, 'mage')
    refute Fatal::Occupation.eligible?(sub_troll, 'baker')
    refute Fatal::Occupation.eligible?(sub_troll, 'farmer')

    light_elf = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Elf, Light', gender: 'Male', age_years: 30)
    light_elf['abilities'].each_value { |g| g.transform_values! { 120 } }
    refute Fatal::Occupation.eligible?(light_elf, 'ruffian')
    refute Fatal::Occupation.eligible?(light_elf, 'skinner')
    refute Fatal::Occupation.eligible?(light_elf, 'tanner')
    refute Fatal::Occupation.eligible?(light_elf, 'fisherman')
    refute Fatal::Occupation.eligible?(light_elf, 'mountaineer')

    human_adult = human(age: 25, class_roll: 40)
    human_adult['abilities'].each_value { |g| g.transform_values! { 120 } }
    human_adult['disposition'] = { 'Ethicality' => 50, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(human_adult, 'druid')
    refute Fatal::Occupation.eligible?(human_adult, 'berserker')
    human_adult['disposition'] = { 'Ethicality' => 10, 'Morality' => 50 }
    assert Fatal::Occupation.eligible?(human_adult, 'berserker')
    refute Fatal::Occupation.eligible?(human_adult, 'druid')

    young_kobold = Fatal::Rules::Generator.new(random: Random.new(5)).generate(name: '', race: 'Kobold', gender: 'Male', age_years: 8)
    young_kobold['abilities'].each_value { |g| g.transform_values! { 130 } }
    refute Fatal::Occupation.eligible?(young_kobold, 'sage')

    low_int = human(age: 25, class_roll: 81)
    low_int['abilities']['Intelligence'].transform_values! { 80 }
    refute Fatal::Occupation.eligible?(low_int, 'mage')
    refute Fatal::Occupation.eligible?(low_int, 'hierophant')
    assert_nil Fatal::OccupationRequirements.evaluate(low_int, id: 'sorcerer')
  end

  def test_eligible_roll_and_reroll_filter_unmet_abilities_and_sheet_bans
    character = human(age: 25, class_roll: 81)
    character['abilities']['Intelligence'].transform_values! { 87 }
    character['occupation'] = Fatal::Occupation.generate(character, random: FixedRandom.new(272))
    assert_equal 'gilder', Fatal::Occupation.result(character)['id']
    assert Fatal::Domain::Character.from(character).pending_decisions.any? { |item| item.id == :occupation_ability_unmet }

    rolls = Fatal::Occupation.eligible_rolls(character)
    refute_empty rolls
    refute_includes rolls, 272
    rerolled = Fatal::Occupation.reroll_eligible(character, random: Random.new(7))
    occ_id = Fatal::Occupation.result(rerolled)['id']
    refute_nil occ_id
    assert Fatal::Occupation.eligible?(rerolled, occ_id)
    assert_equal character['abilities'], rerolled['abilities']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(rerolled)))
    refute Fatal::Domain::Character.from(rerolled).pending_decisions.any? { |item| item.id == :occupation_ability_unmet }

    # Sheet-recorded gladiator_culture ban excludes gladiator during reroll.
    young_man = human(age: 20, class_roll: 40)
    young_man['gladiator_culture'] = 'human'
    refute Fatal::Occupation.eligible?(young_man, 'gladiator')
    refute_includes Fatal::Occupation.eligible_rolls(young_man), 751

    # Overlap roll 476 resolves automatically when only one overlapping occupation is eligible.
    overlap_char = human(age: 25, class_roll: 81)
    overlap_char['abilities'].each_value { |g| g.transform_values! { 95 } }
    overlap_char['abilities']['Physique']['Physical Fitness'] = 50
    rolled_overlap = Fatal::Occupation.roll_eligible(overlap_char, random: FixedRandom.new(0), rolls: [476])
    assert_equal({ 'roll' => 476, 'choice' => 'money_lender' }, rolled_overlap)

    # Empty eligible pool remains explicitly unresolved without fabricating an occupation.
    dwarf_royal = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Dwarf, White', gender: 'Male', age_years: 30)
    dwarf_royal['social'].merge!('class_roll' => 100, 'funds_rolls' => [1, 1, 1, 1, 1], 'birthplace_roll' => 1)
    dwarf_royal['abilities'].each_value { |g| g.transform_values! { 50 } }
    assert_empty Fatal::Occupation.eligible_rolls(dwarf_royal)
    no_elig = Fatal::Occupation.roll_eligible(dwarf_royal, random: Random.new(1))
    assert_equal({ 'roll' => nil, 'choice' => nil }, no_elig)
    dwarf_royal['occupation'] = no_elig
    assert_equal({ 'status' => 'no_eligible' }, Fatal::Occupation.result(dwarf_royal))
    assert Fatal::Rules.validate!(dwarf_royal)
    decision = Fatal::Domain::Character.from(dwarf_royal).pending_decisions.find { |item| item.id == :occupation_no_eligible }
    refute_nil decision
    assert_equal :open_occupation, Fatal::Builder::DecisionGuide.route(decision).last
    assert_equal 'errors.no_eligible_occupation', assert_raises(Fatal::Error) { Fatal::Occupation.reroll_eligible(dwarf_royal) }.key
    assert_includes Fatal::Sheet.render(dwarf_royal, locale: :ru), 'Нет подходящей профессии'
    assert_includes Fatal::Sheet.render(dwarf_royal, locale: :en), 'No eligible occupation'
  end

  def test_generated_characters_receive_eligible_occupations_across_seeds
    %w[Human Elf,\ Light Dwarf,\ Black Bugbear Kobold Ogre,\ Cliff Troll,\ Subterranean].each do |race|
      (1..5).each do |seed|
        raw = Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: '', race: race, gender: 'Random', age_years: 25)
        assert Fatal::Rules.validate!(raw)
        result = Fatal::Occupation.result(raw)
        if result['status'] == 'selected'
          assert Fatal::Occupation.eligible?(raw, result['id']), "#{race} seed #{seed} got ineligible #{result['id']}"
        end
      end
    end
  end
end
