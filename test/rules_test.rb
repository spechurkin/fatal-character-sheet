# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class RulesTest < Minitest::Test
  def test_anakim_traits_are_rolled_saved_and_keep_legacy_files_readable
    100.times do |seed|
      rolls = Fatal::AnakimTraits.generate(race: 'Anakim', random: Random.new(seed))
      assert Fatal::AnakimTraits.valid?(race: 'Anakim', rolls: rolls)
    end
    assert_equal [13, 13, 14, 14, 15, 15, 16], [1, 29, 30, 61, 62, 85, 86].map { |n| Fatal::AnakimTraits.page(n) }
    sheet = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(sheet)))
    rendered = Fatal::Sheet.render(sheet, locale: :en)
    assert_includes rendered, 'Some trait effects and further rolls require the book'
    sheet['anakim_traits'] = []
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(sheet) }
    sheet['version'] = 30
    sheet.delete('anakim_traits')
    assert Fatal::Rules.validate!(sheet)
    assert_empty Fatal::AnakimTraits.generate(race: 'Human', random: Random.new(1))
  end

  def test_anakim_adult_traits_are_not_generated_or_displayed_for_minors
    200.times do |seed|
      rolls = Fatal::AnakimTraits.generate(race: 'Anakim', adult: false, random: Random.new(seed))
      assert Fatal::AnakimTraits.valid?(race: 'Anakim', rolls: rolls)
      assert_empty rolls & Fatal::AnakimTraits::ADULT_TRAITS
    end
    assert_equal [1], Fatal::AnakimTraits.generate(race: 'Anakim', random: FixedRandom.new(1, 1))
    assert_equal [100], Fatal::AnakimTraits.generate(race: 'Anakim', random: FixedRandom.new(1, 100))
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['anakim_traits'] = Fatal::AnakimTraits::ADULT_TRAITS + [2]
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    rendered = Fatal::Sheet.render(restored, locale: :en)
    Fatal::AnakimTraits::ADULT_TRAITS.each do |roll|
      refute_includes rendered, "  Roll #{roll}: book page #{Fatal::AnakimTraits.page(roll)}"
    end
    assert_includes rendered, '  Roll 2: book page 13'
    assert_equal character, restored
    restored['age']['years'] = 25
    restored['skill_point_rolls'] = Array.new(25, 1)
    restored['occupation_percent_rolls'] = Array.new(25, 50)
    restored['occupation'] = Fatal::Occupation.generate(restored, random: Random.new(1))
    assert_includes Fatal::Sheet.render(restored, locale: :en), '  Roll 1: book page 13'
  end

  def test_anakim_generator_applies_adult_gate
    minors = 0
    30.times do |seed|
      character = Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: '', race: 'Anakim', gender: 'Male')
      next if Fatal::Sexuality.adult?(character)

      minors += 1
      assert_empty character['anakim_traits'] & Fatal::AnakimTraits::ADULT_TRAITS
    end
    assert_operator minors, :>, 0
  end

  def test_anakim_trait_ability_rolls_are_saved_and_applied
    sheet = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    sheet['version'] = 32
    sheet['age']['years'] = 25
    sheet['skill_point_rolls'] = Array.new(25, 1)
    sheet['occupation_percent_rolls'] = Array.new(25, 1)
    sheet['occupation'] = Fatal::Occupation.generate(sheet, random: Random.new(1))
    sheet['anakim_traits'] = [74, 78, 90, 93, 94, 5]
    sheet['anakim_trait_details'] = [{ 'Enunciation' => 10 },
                                     { 'Language' => 1, 'Math' => 2, 'Analytic' => 3, 'Spatial' => 4 },
                                     { 'Language' => 5 }, { 'Agility' => 8 }, { 'Language' => 6 }, nil]
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(sheet)))
    assert_equal 12, Fatal::AnakimTraits.ability_modifiers(sheet['anakim_trait_details'])['Language']
    newer = Fatal::Rules.adjusted_abilities(sheet)
    assert_includes Fatal::Sheet.render(sheet, locale: :en), 'Base Enunciation adjustment: +10'
    sheet['version'] = 31
    older = Fatal::Rules.adjusted_abilities(sheet)
    assert_equal older['Dexterity']['Enunciation'] + 10, newer['Dexterity']['Enunciation']
    assert_equal older['Dexterity']['Agility'] + 8, newer['Dexterity']['Agility']
    sheet['version'] = 32
    sheet['anakim_trait_details'][3]['Agility'] = 21
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(sheet) }
  end

  def test_anakim_wisdom_trait_rolls_are_explicit_and_legacy_safe
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [82, 82]
    character.delete('anakim_wisdom_traits')
    assert Fatal::Rules.validate!(character)
    assert Fatal::AnakimTraits.missing_wisdom?(character)
    abilities = Fatal::Rules.domain_for(character).abilities
    refute abilities.ability_resolved?('Wisdom')
    refute abilities.ability_resolved?('Drive')
    assert_nil Fatal::Vitality.life(character)
    assert_nil abilities.rest_hours
    assert_nil abilities.earliest_memory
    assert_nil abilities.common_sense_example
    assert_includes Fatal::Rules.domain_for(character).pending_decisions.map(&:id), :anakim_wisdom_missing
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Trait 82: Wisdom rolls are missing'
    values = [1, 2, 3, 4, 5, 6, 7, 8]
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..20); values.shift }
    saved = Fatal::AnakimTraits.roll_missing_wisdom(character, random: random)
    assert_equal [{ 'Drive' => 1, 'Intuition' => 2, 'Common Sense' => 3, 'Reflection' => 4 },
                  { 'Drive' => 5, 'Intuition' => 6, 'Common Sense' => 7, 'Reflection' => 8 }], saved['anakim_wisdom_traits']
    assert_equal character['abilities'], saved['abilities']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    refute Fatal::AnakimTraits.missing_wisdom?(saved)
    assert Fatal::Rules.domain_for(saved).abilities.ability_resolved?('Wisdom')
    before = Fatal::Rules.adjusted_abilities(character)['Wisdom']
    after = Fatal::Rules.adjusted_abilities(saved)['Wisdom']
    Fatal::AnakimTraits::WISDOM_ABILITIES.each do |name|
      assert_operator after[name], :>, before[name]
    end
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_wisdom(saved, random: random) }
    invalid = JSON.parse(JSON.generate(saved))
    invalid['anakim_wisdom_traits'][0]['Drive'] = 21
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
    refute character.key?('anakim_wisdom_traits')
  end

  def test_anakim_wisdom_is_rolled_when_character_is_generated
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Anakim', gender: 'Male')
    index = character['anakim_traits'].index(82)
    refute_nil index
    assert Fatal::AnakimTraits.valid_wisdom?(character)
    assert_equal Fatal::AnakimTraits::WISDOM_ABILITIES.sort, character['anakim_wisdom_traits'][index].keys.sort
    refute Fatal::AnakimTraits.missing_wisdom?(character)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_missing_anakim_wisdom_does_not_invent_spell_requirements
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [82]
    character.delete('anakim_wisdom_traits')
    character['age']['years'] = 10
    character['skill_point_rolls'] = Array.new(10, 1)
    character['occupation_percent_rolls'] = Array.new(10, 50)
    row = Fatal::Social.row(race: 'Anakim', roll: 90, birth_status: 'legitimate')
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 90,
                               'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character = Fatal::Occupation.choose(character, 'sorcerer')
    character['abilities'].each_value { |group| group.transform_values! { 199 } }
    level = Fatal::SpellRequirements.evaluate(character).first
    assert_equal 'unknown', level['status'], level.inspect
    assert_equal ['unknown', nil], level['requirements'].find { |item| item['ability'] == 'Drive' }.values_at('status', 'current')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Drive ?/110'
    character = Fatal::Occupation.choose(character, 'mage')
    character['abilities']['Intelligence']['Language'] = 1
    assert_equal 'unmet', Fatal::SpellRequirements.evaluate(character).first['status']
  end

  def test_anakim_appearance_penalties_preserve_dice_and_legacy_saves
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['hair_details']['type_roll'] = 80
    character['anakim_traits'] = [21, 81]
    character.delete('anakim_wisdom_traits')
    character.delete('anakim_appearance_traits')
    assert Fatal::Rules.validate!(character)
    abilities = Fatal::Rules.domain_for(character).abilities
    refute abilities.ability_resolved?('Facial')
    refute abilities.ability_resolved?('Kinetic')
    refute abilities.ability_resolved?('Charisma')
    assert_nil abilities.charisma_description('Facial')
    assert_includes Fatal::Rules.domain_for(character).pending_decisions.map(&:id), :anakim_appearance_missing
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Trait penalty dice are missing'
    assert_equal 'very_pale', Fatal::Rules.domain_for(character).anatomy.skin_color
    assert_includes Fatal::Sheet.render(character, locale: :en), 'The skin does not tan.'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'очень бледная'
    values = [3, 4, 5]
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..10); values.shift }
    saved = Fatal::AnakimTraits.roll_missing_appearance(character, random: random)
    assert_equal [[3], [4, 5]], saved['anakim_appearance_traits']
    assert_equal character['abilities'], saved['abilities']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    assert Fatal::Rules.domain_for(saved).abilities.ability_resolved?('Charisma')
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Trait penalty dice: 4, 5'
    before = Fatal::Rules.adjusted_abilities(character)['Charisma']
    after = Fatal::Rules.adjusted_abilities(saved)['Charisma']
    assert_operator after['Facial'], :<, before['Facial']
    assert_operator after['Kinetic'], :<, before['Kinetic']
    partial = character.merge('anakim_appearance_traits' => [[3], nil])
    partial_abilities = Fatal::Rules.domain_for(partial).abilities
    assert partial_abilities.ability_resolved?('Facial')
    refute partial_abilities.ability_resolved?('Kinetic')
    assert_equal 15, Fatal::Rules.domain_for(partial).pending_decisions.find { |d| d.id == :anakim_appearance_missing }.source_page
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_appearance(saved, random: random) }
    invalid = JSON.parse(JSON.generate(saved))
    invalid['anakim_appearance_traits'][1][0] = 11
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
    refute character.key?('anakim_appearance_traits')
  end

  def test_new_anakim_save_appearance_dice_when_trait_is_generated
    character = Fatal::Rules::Generator.new(random: Random.new(7)).generate(name: '', race: 'Anakim', gender: 'Male')
    index = character['anakim_traits'].index(21)
    refute_nil index
    assert_equal 1, character['anakim_appearance_traits'][index].size
    assert Fatal::AnakimTraits.valid_appearance?(character)
    refute Fatal::AnakimTraits.missing_appearance?(character)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_anakim_natural_weapon_lengths_preserve_dice_and_book_boundaries
    [3, 8].each { |value| assert_equal({ 'dice' => '1d12', 'type' => 'stabbing' }, Fatal::AnakimTraits.elbow_weapon_profile(value)) }
    [9, 16].each { |value| assert_equal({ 'dice' => '1d20', 'type' => 'stabbing' }, Fatal::AnakimTraits.elbow_weapon_profile(value)) }
    [17, 24].each { |value| assert_equal({ 'dice' => '2d12', 'type' => 'hacking' }, Fatal::AnakimTraits.elbow_weapon_profile(value)) }
    assert_nil Fatal::AnakimTraits.elbow_weapon_profile(2)
    assert_nil Fatal::AnakimTraits.elbow_weapon_profile(25)
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [65, 81]
    character.delete('anakim_wisdom_traits')
    character.delete('anakim_appearance_traits')
    character.delete('anakim_natural_weapon_traits')
    assert Fatal::Rules.validate!(character)
    assert Fatal::AnakimTraits.missing_natural_weapons?(character)
    assert_includes Fatal::Rules.domain_for(character).pending_decisions.map(&:id), :anakim_natural_weapons_missing
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Natural weapon length dice are missing'
    values = [3, 8, 8, 1]
    random = Object.new
    random.define_singleton_method(:rand) { |range| value = values.shift; raise unless range.cover?(value); value }
    saved = Fatal::AnakimTraits.roll_missing_natural_weapons(character, random: random)
    assert_equal [[3], [8, 8, 1]], saved['anakim_natural_weapon_traits']
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Fang length: 3 in'
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Elbow blade damage: 2d12 hacking'
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Длина локтевого выступа: 17'
    assert_equal character['body_rolls'], saved['body_rolls']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_natural_weapons(saved, random: random) }
    invalid = JSON.parse(JSON.generate(saved))
    invalid['anakim_natural_weapon_traits'][1][0] = 9
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
    refute character.key?('anakim_natural_weapon_traits')
  end

  def test_new_anakim_save_natural_weapon_dice
    character = Fatal::Rules::Generator.new(random: Random.new(17)).generate(name: '', race: 'Anakim', gender: 'Male')
    index = character['anakim_traits'].index(81)
    refute_nil index
    assert_equal 3, character['anakim_natural_weapon_traits'][index].size
    assert Fatal::AnakimTraits.valid_natural_weapons?(character)
    refute Fatal::AnakimTraits.missing_natural_weapons?(character)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_anakim_skill_traits_preserve_points_penalty_and_adult_gate
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [84, 25]
    %w[anakim_wisdom_traits anakim_appearance_traits anakim_natural_weapon_traits anakim_skill_traits].each { |key| character.delete(key) }
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    assert Fatal::Rules.validate!(character)
    assert Fatal::AnakimTraits.missing_skill_traits?(character, skill: 'hide')
    hide = Fatal::SkillDefinition.catalog.fetch('hide')
    assert_nil Fatal::Skill.new(definition: hide).total_modifier(character)
    pending_entry = Fatal::Rules.domain_for(character).skills.invested_entries.find { |entry| entry.id == 'hide' }
    assert_nil pending_entry.total_points
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Trait skill adjustment die is missing'
    values = [4, 7]
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..10); values.shift }
    saved = Fatal::AnakimTraits.roll_missing_skill_traits(character, random: random)
    assert_equal [4, 7], saved['anakim_skill_traits']
    assert_equal 4, Fatal::RacialSkills.positive_points(saved, 'hide')
    assert_equal 5, Fatal::RacialSkills.positive_points(saved, 'sexual_adeptness')
    assert_equal(-2, Fatal::RacialSkills.bonus(saved, 'sexual_adeptness'))
    skill = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('sexual_adeptness'))
    modifiers = { 'Bodily Attractiveness' => 0, 'Facial' => 0, 'Kinetic' => 0 }
    assert_equal(-2, skill.total_modifier(saved, related_modifiers: modifiers))
    entry = Fatal::Rules.domain_for(saved).skills.invested_entries.find { |item| item.id == 'sexual_adeptness' }
    assert_equal 5, entry.total_points
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Trait adjustment to Hide: +4'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    invalid = JSON.parse(JSON.generate(saved))
    invalid['anakim_skill_traits'][0] = 11
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }
    hidden = JSON.parse(JSON.generate(saved))
    hidden['age']['years'] = 17
    hidden['skill_point_rolls'] = Array.new(17, 1)
    hidden['occupation_percent_rolls'] = Array.new(17, 50)
    hidden['occupation'] = Fatal::Occupation.generate(hidden, random: Random.new(1))
    assert Fatal::Rules.validate!(hidden)
    assert_equal [4, 7], hidden['anakim_skill_traits']
    refute_includes Fatal::Sheet.render(hidden, locale: :en), 'Sexual Adeptness'
    assert_equal 0, Fatal::AnakimTraits.skill_trait_bonus(hidden, 'sexual_adeptness')
    minor = JSON.parse(JSON.generate(character))
    minor['age']['years'] = 17
    minor['skill_point_rolls'] = Array.new(17, 1)
    minor['occupation_percent_rolls'] = Array.new(17, 50)
    minor['occupation'] = Fatal::Occupation.generate(minor, random: Random.new(1))
    minor_random = Object.new
    minor_random.define_singleton_method(:rand) { |range| raise unless range == (1..10); 6 }
    minor = Fatal::AnakimTraits.roll_missing_skill_traits(minor, random: minor_random)
    assert_equal [6, nil], minor['anakim_skill_traits']
    refute Fatal::AnakimTraits.missing_skill_traits?(minor)
    refute_includes Fatal::Sheet.render(minor, locale: :en), 'Sexual Adeptness'
    assert_equal 0, Fatal::AnakimTraits.skill_trait_bonus(minor, 'sexual_adeptness')
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_skill_traits(minor, random: minor_random) }
    grown = JSON.parse(JSON.generate(minor))
    grown['age']['years'] = 25
    grown['skill_point_rolls'] = Array.new(25, 1)
    grown['occupation_percent_rolls'] = Array.new(25, 50)
    grown['occupation'] = Fatal::Occupation.generate(grown, random: Random.new(1))
    assert Fatal::AnakimTraits.missing_skill_traits?(grown, skill: 'sexual_adeptness')
    filled = Fatal::AnakimTraits.roll_missing_skill_traits(grown, random: minor_random)
    assert_equal [6, 6], filled['anakim_skill_traits']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(filled)))
    refute character.key?('anakim_skill_traits')
  end

  def test_new_anakim_save_skill_trait_die
    character = Fatal::Rules::Generator.new(random: Random.new(11)).generate(name: '', race: 'Anakim', gender: 'Male')
    index = character['anakim_traits'].index(84)
    refute_nil index
    assert_includes 1..10, character['anakim_skill_traits'][index]
    assert Fatal::AnakimTraits.valid_skill_traits?(character)
    refute Fatal::AnakimTraits.missing_skill_traits?(character)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
  end

  def test_anakim_physical_traits_are_saved_and_modify_tongue_length
    sheet = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    sheet['version'] = 33
    sheet['anakim_traits'] = [5, 45, 69, 97]
    sheet['anakim_trait_details'] = [nil, nil, nil, nil]
    sheet['anakim_physical_traits'] = [{ 'horn_inches' => 6 }, { 'tongue_bonus_percent' => 50 },
                                       { 'tail_inches' => 24, 'tail_strength' => 70 }, { 'wingspan_feet' => 12 }]
    sheet['tongue_roll'] = 1
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(sheet)))
    assert_equal Rational(7, 2), Fatal::AnakimTraits.tongue_multiplier(sheet['anakim_physical_traits'])
    rendered = Fatal::Sheet.render(sheet, locale: :en)
    assert_includes rendered, 'Horn length: 6 in'
    assert_includes rendered, 'Tail length: 24 in'
    assert_includes rendered, 'Tail body-part points before rounding: 2.00'
    assert_includes rendered, 'The tail is prehensile.'
    assert_includes rendered, 'Wingspan: 12 ft'
    assert_includes rendered, 'Wing weight: 144 lb'
    assert_includes rendered, 'Wing body-part points: 12'
    assert_includes rendered, 'Wings permit flight.'
    assert_includes rendered, 'Tongue length outside mouth: 3.50 in'
    assert_includes rendered, 'Tongue length increases by 200% plus 50%'
    refute_includes rendered, '200%%'
    sheet['anakim_physical_traits'][2]['tail_inches'] = 3
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(sheet) }
    sheet['version'] = 32
    sheet.delete('anakim_physical_traits')
    assert Fatal::Rules.validate!(sheet)
  end

  def test_anakim_passive_resistances_are_shown_as_book_rules
    sheet = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    sheet['version'] = 31
    sheet['anakim_traits'] = [67, 71, 75, 79, 92, 95]
    rendered = Fatal::Sheet.render(sheet, locale: :en)
    assert_includes rendered, 'Acid and base damage reduced by 50%.'
    assert_includes rendered, 'Fire damage reduced by 50%.'
    assert_includes rendered, 'heal at twice the daily rate'
    assert_includes rendered, 'Nonmagical weapons cannot harm the character'
  end

  def test_anakim_penalties_natural_armor_and_skull_points
    sheet = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    sheet['version'] = 34
    sheet['age']['years'] = 25
    sheet['skill_point_rolls'] = Array.new(25, 1)
    sheet['occupation_percent_rolls'] = Array.new(25, 1)
    sheet['occupation'] = Fatal::Occupation.generate(sheet, random: Random.new(1))
    sheet['anakim_traits'] = [2, 9, 12, 17, 29, 33, 53, 73, 88]
    sheet['anakim_trait_details'] = Array.new(9)
    sheet['anakim_physical_traits'] = Array.new(9)
    sheet['anakim_misc_traits'] = [{ 'ability_penalty' => 4 }, { 'ability_penalty' => 6 },
                                   { 'ability_penalty' => 3 }, { 'ability_penalty' => 4 },
                                   { 'ability_penalty' => 5 }, { 'ability_penalty' => 2 },
                                   { 'ability_penalty' => 4 }, { 'ability_penalty' => 3, 'head_bpp' => 2 },
                                   { 'armor_bonus' => 7 }]
    sheet['head_face_percent'] = 8
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(sheet)))
    newer = Fatal::Rules.adjusted_abilities(sheet)
    armor = Fatal::CombatProfile.unarmored(sheet)
    head = Fatal::Vitality.body_parts(sheet)['head_face']
    rendered = Fatal::Sheet.render(sheet, locale: :en)
    assert_includes rendered, 'Natural armor bonus: +7'
    assert_includes rendered, 'Additional head body-part points: +2'
    sheet['version'] = 33
    older = Fatal::Rules.adjusted_abilities(sheet)
    assert_equal older['Dexterity']['Agility'], newer['Dexterity']['Agility']
    assert_nil Fatal::CombatProfile.unarmored(sheet)
    refute Fatal::Domain::Character.from(sheet).abilities.ability_resolved?('Analytic')
    assert_nil Fatal::Vitality.body_parts(sheet)['head_face']
    filled = Fatal::AnakimTraits.roll_missing_head_bpp(sheet, random: FixedRandom.new(2))
    assert_equal head, Fatal::Vitality.body_parts(filled)['head_face']
    refute_nil armor
    assert_operator newer['Intelligence']['Analytic'], :<, older['Intelligence']['Analytic']
    sheet['version'] = 34
    sheet['anakim_misc_traits'].last['armor_bonus'] = 11
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(sheet) }
    assert Fatal::AnakimTraits.valid_misc?([53], [{ 'ability_penalty' => 20 }], gender: 'Female')
    refute Fatal::AnakimTraits.valid_misc?([53], [{ 'ability_penalty' => 20 }], gender: 'Male')
  end

  def test_missing_anakim_penalty_and_armor_rolls_are_backfilled_without_touching_head_bpp
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 33
    character['anakim_traits'] = [2, 73, 88]
    character['anakim_trait_details'] = [nil, nil, nil]
    character['anakim_physical_traits'] = [nil, nil, nil]
    character['anakim_head_bpp_backfill'] = [nil, 3, nil]
    character['anakim_misc_backfill'] = [{ 'ability_penalty' => 4 }, nil, nil]
    assert Fatal::Rules.validate!(character)
    domain = Fatal::Domain::Character.from(character)
    assert domain.abilities.ability_resolved?('Common Sense')
    refute domain.abilities.ability_resolved?('Language')
    refute domain.abilities.ability_resolved?('Intelligence')
    assert_nil Fatal::CombatProfile.unarmored(character)
    assert_includes domain.pending_decisions.map(&:id), :anakim_misc_missing
    filled = Fatal::AnakimTraits.roll_missing_misc(character, random: FixedRandom.new(2, 2))
    assert_equal [{ 'ability_penalty' => 4 }, { 'ability_penalty' => 2 }, { 'armor_bonus' => 2 }], filled['anakim_misc_backfill']
    assert_equal [nil, 3, nil], filled['anakim_head_bpp_backfill']
    assert_equal [{ 'ability_penalty' => 4 }, nil, nil], character['anakim_misc_backfill']
    assert_equal 3, Fatal::AnakimTraits.head_bpp_at(filled, 1)
    assert Fatal::Domain::Character.from(filled).abilities.ability_resolved?('Language')
    refute_nil Fatal::CombatProfile.unarmored(filled)
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(filled)))
    assert_raises(Fatal::Error) { Fatal::AnakimTraits.roll_missing_misc(filled, random: FixedRandom.new(2)) }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(filled.merge('anakim_misc_backfill' => [nil, nil, { 'armor_bonus' => 11 }])) }
  end

  class FixedRandom
    def initialize(*values)
      @values = values
    end

    def rand(range)
      value = @values.shift || range.begin
      raise 'out of range' unless range.cover?(value)
      value
    end
  end

  def character(random = FixedRandom.new)
    Fatal::Rules::Generator.new(random: random).generate(name: ' Ada ', race: 'Human', gender: 'Female')
  end

  def test_random_race_roll_is_saved_and_matches_every_table_boundary
    previous = 0
    Fatal::Rules::RACES.each do |race, maximum|
      assert_equal race, Fatal::Rules.race_for_roll(previous + 1)
      assert_equal race, Fatal::Rules.race_for_roll(maximum)
      previous = maximum
    end
    assert_nil Fatal::Rules.race_for_roll(0)
    assert_nil Fatal::Rules.race_for_roll(101)
    assert_nil Fatal::Rules.race_for_roll('24')
    random = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Random', gender: 'Female')
    assert_equal Fatal::Rules.race_for_roll(random['race_roll']), random['race']
    restored = JSON.parse(JSON.generate(random))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Race roll (1d100):'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Бросок расы (1d100):'
    manual = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Female')
    refute manual.key?('race_roll')
    bad = restored.merge('race_roll' => 0)
    assert_equal 'errors.invalid_race_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }.key
    bad = restored.merge('race_roll' => restored['race_roll'] == 1 ? 2 : 1)
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }
  end

  def test_random_gender_uses_racial_modifier_and_preserves_roll
    assert_equal 'Female', Fatal::Rules.gender_for_roll('Human', 52)
    assert_equal 'Male', Fatal::Rules.gender_for_roll('Human', 53)
    %w[Anakim Ogre Troll,\ Hill].each do |race|
      assert_equal 'Female', Fatal::Rules.gender_for_roll(race, 42)
      assert_equal 'Male', Fatal::Rules.gender_for_roll(race, 43)
    end
    assert_nil Fatal::Rules.gender_for_roll('Human', 0)
    assert_nil Fatal::Rules.gender_for_roll('Human', 101)
    assert_nil Fatal::Rules.gender_for_roll('Unknown', 50)
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Random', gender: 'Random')
    assert_equal Fatal::Rules.gender_for_roll(character['race'], character['gender_roll']), character['gender']
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Gender roll (1d100):'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Бросок пола (1d100):'
    manual = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male')
    refute manual.key?('gender_roll')
    assert_equal 'errors.invalid_gender_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored.merge('gender_roll' => 0)) }.key
    opposite_roll = restored['gender'] == 'Male' ? 1 : 100
    assert_equal 'errors.invalid_gender_roll', assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored.merge('gender_roll' => opposite_roll)) }.key
  end

  def test_chosen_age_precedes_skill_rolls_and_never_rolls_a_random_age
    no_random = Object.new
    no_random.define_singleton_method(:rand) { |_range| raise 'unexpected age roll' }
    age, rolls = Fatal::Age.generate_with_rolls(race: 'Human', gender: 'Male', years: 7, random: no_random)
    assert_equal 7, age['years']
    assert_equal [], rolls['age_dice']
    assert_equal 'chosen', rolls['source']
    assert Fatal::Age.valid_rolls?(rolls)
    character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Female', age_years: 7)
    assert_equal 7, character['age']['years']
    assert_equal 7, character['age_choice']
    assert_equal 7, character['skill_point_rolls'].size
    assert_equal 7, character['occupation_percent_rolls'].size
    refute Fatal::Sexuality.adult?(character)
    refute character.key?('sexuality')
    refute character.key?('sexual_measurements')
    elf = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Elf, Light', gender: 'Female', age_years: 25)
    refute Fatal::Sexuality.adult?(elf)
    refute elf.key?('sexual_measurements')
    adult = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    assert Fatal::Sexuality.adult?(adult)
    assert adult.key?('sexual_measurements')
    restored = JSON.parse(JSON.generate(character))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Starting age selected: 7 years'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Выбран начальный возраст: 7 лет'
    missing_choice = restored.reject { |key, _| key == 'age_choice' }
    assert_equal 'errors.invalid_age', assert_raises(Fatal::Error) { Fatal::Rules.validate!(missing_choice) }.key
    error = assert_raises(Fatal::Error) do
      Fatal::Rules::Generator.new(random: no_random).generate(name: '', race: 'Human', gender: 'Male', age_years: -1)
    end
    assert_equal 'errors.invalid_age', error.key
  end

  def test_minimum_and_maximum_ability_rolls
    low = character
    high = character(FixedRandom.new(*Array.new(204, 100)))
    assert_equal 1, low['abilities']['Physique']['Strength']
    assert_equal 199, high['abilities']['Physique']['Strength']
    assert_equal 199, Fatal::Rules.averages(high)['Physique']
  end

  def test_each_ability_has_four_named_subabilities
    assert_equal 20, Fatal::Rules::ABILITIES.values.flatten.size
    assert_equal ['Hand-Eye Coordination', 'Agility', 'Reaction Speed', 'Enunciation'],
                 Fatal::Rules::ABILITIES.fetch('Dexterity')
  end

  def test_physical_fitness_changes_bodily_attractiveness_and_physique
    sheet = character
    sheet['version'] = 2
    sheet['race'] = 'Human'
    sheet['gender'] = 'Male'
    sheet['abilities']['Physique']['Bodily Attractiveness'] = 100
    sheet['abilities']['Physique']['Physical Fitness'] = 80
    low = Fatal::Rules.adjusted_abilities(sheet)
    assert_equal 84, low['Physique']['Physical Fitness']
    assert_equal 87, low['Physique']['Bodily Attractiveness']
    assert_equal low['Physique'].values.sum / 4, Fatal::Rules.averages(sheet, adjusted: true)['Physique']
    sheet['abilities']['Physique']['Physical Fitness'] = 100
    assert_equal 100, Fatal::Rules.adjusted_abilities(sheet)['Physique']['Bodily Attractiveness']
    assert_equal 100, sheet['abilities']['Physique']['Bodily Attractiveness']
  end

  def test_unknown_fitness_does_not_produce_a_false_skill_modifier
    sheet = character
    sheet['version'] = 2
    sheet['race'] = 'Troll, Hill'
    sheet['abilities']['Physique']['Physical Fitness'] = 1
    assert_operator Fatal::Rules.adjusted_abilities(sheet)['Physique']['Physical Fitness'], :<=, 0
    definition = Fatal::SkillDefinition.catalog.fetch('intimidation')
    assert_nil definition.base_modifier(sheet)
    requirements = Fatal::OccupationRequirements.evaluate(sheet, id: 'dancer')
    attractiveness = requirements.find { |entry| entry['ability'] == 'Bodily Attractiveness' }
    assert_equal 'unknown', attractiveness['status']
  end

  def test_race_table_boundaries
    { 1 => 'Anakim', 2 => 'Bugbear', 23 => 'Elf, Light', 24 => 'Human',
      53 => 'Human', 54 => 'Kobold', 100 => 'Troll, Subterranean' }.each do |roll, expected|
      result = Fatal::Rules::Generator.new(random: FixedRandom.new(roll))
                                      .generate(name: '', race: 'Random', gender: 'Male')
      assert_equal expected, result['race']
    end
  end

  def test_racial_and_gender_adjustments_are_applied_to_base_rolls
    sheet = character
    sheet['version'] = 2
    sheet.delete('body')
    sheet['race'] = 'Bugbear'
    sheet['abilities']['Physique']['Strength'] = 100
    sheet['disposition'] = { 'Ethicality' => 90, 'Morality' => 20 }
    sheet['temperament']['Sanguine'] = 40

    assert_equal 105, Fatal::Rules.adjusted_abilities(sheet)['Physique']['Strength']
    assert_equal({ 'Ethicality' => 100, 'Morality' => 1 }, Fatal::Rules.adjusted_disposition(sheet))
    assert_equal 17, Fatal::Rules.adjusted_temperament(sheet)['Sanguine']
    assert_equal 100, sheet['abilities']['Physique']['Strength']
  end

  def test_race_data_covers_every_option
    names = Fatal::Rules::RACES.map(&:first).sort
    assert_equal names, Fatal::RACE_MODIFIERS.keys.sort
    assert_equal names, Fatal::RACE_DISPOSITION.keys.sort
    assert_equal names, Fatal::RACE_TEMPERAMENT.keys.sort
  end

  def test_round_trip_and_reject_invalid_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'character.json')
      original = character
      Fatal::Sheet.write(path, original)
      assert_equal original, Fatal::Sheet.read(path)
      assert_includes Fatal::Sheet.render(original, locale: :ru), 'поправки расы и пола'
      assert_includes Fatal::Sheet.render(original, locale: :en), 'Hand-Eye Coordination'
      assert_includes Fatal::Sheet.render(original, locale: :ru), 'Координация рук и глаз'
      original['abilities']['Physique']['Strength'] = 200
      assert_raises(ArgumentError) { Fatal::Sheet.write(path, original) }
    end
  end

  def test_body_measurements_follow_height_and_tables
    random = FixedRandom.new(*([4] * 6 + [10] * 6 + [50, 32, 50, 25, 10]))
    body = Fatal::Body.generate(race: 'Human', gender: 'Male', random: random)
    assert_equal 73, body['height_inches']
    assert_equal 177, body['weight_pounds']
    assert_equal [11, 12], body['foot_inches']
    assert_in_delta 22.55, body['head_inches'], 0.001
    assert_equal 'left', body['handedness']
    assert_in_delta 177 * 705.0 / (73 * 73), Fatal::Body.bmi(body), 0.0001
    assert_equal({ 'Strength' => 43, 'Bodily Attractiveness' => 6 },
                 Fatal::Body.ability_modifiers(body, race: 'Human', gender: 'Male'))
  end

  def test_body_rolls_remain_individual_and_match_generated_dimensions
    Fatal::Rules::RACES.each do |race, _|
      %w[Male Female].each do |gender|
        body, rolls = Fatal::Body.generate_with_rolls(race: race, gender: gender, random: Random.new(41))
        assert_equal Fatal::Body.generate(race: race, gender: gender, random: Random.new(41)), body
        assert Fatal::Body.valid_rolls?(rolls), "#{race} #{gender}"
        rule = Fatal::Body::HEIGHT.fetch(race.split(',').first)[gender == 'Male' ? 0 : 1]
        assert_equal rule[2] + rolls['height_dice'].sum, body['height_inches']
      end
    end
    result = character
    assert_equal result['body_rolls'], JSON.parse(JSON.generate(result))['body_rolls']
    assert_equal result['body_rolls'], Fatal::Domain::Character.from(result).anatomy.original_rolls
    assert_includes Fatal::Sheet.render(result, locale: :en), 'Original body dice ('
    result['body_rolls']['weight_dice'][0] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(result) }
    result.delete('body_rolls')
    assert_nil Fatal::Domain::Character.from(result).anatomy.original_rolls
  end

  def test_female_human_underweight_modifier_uses_complete_tenths
    body = { 'height_inches' => 100, 'weight_pounds' => 251 }
    modifiers = Fatal::Body.ability_modifiers(body, race: 'Human', gender: 'Female')
    assert_equal 15, modifiers['Bodily Attractiveness']
  end

  def test_body_modifiers_affect_adjusted_scores_without_changing_base
    sheet = character
    sheet['gender'] = 'Male'
    sheet['age']['lifespan_extension_percent'] = 0
    sheet['abilities']['Physique']['Strength'] = 100
    sheet['body']['height_inches'] = 73
    sheet['body']['weight_pounds'] = 177
    assert_equal 173, Fatal::Rules.adjusted_abilities(sheet)['Physique']['Strength']
    assert_equal 100, sheet['abilities']['Physique']['Strength']
    sheet['body']['head_inches'] = 22.55
    assert_includes Fatal::Sheet.render(sheet, locale: :en), '22.55 in'
    assert_includes Fatal::Sheet.render(sheet, locale: :ru), '22,55 дюйм.'
  end

  def test_body_generation_covers_all_races_and_genders
    Fatal::Rules::RACES.each do |race, _|
      %w[Male Female].each do |gender|
        result = Fatal::Rules::Generator.new(random: FixedRandom.new).generate(name: '', race: race, gender: gender)
        assert Fatal::Rules.validate!(result)
      end
    end
  end

  def test_older_character_files_remain_readable
    older = character
    older['version'] = 2
    older['body'] = 'ignored extra field'
    assert Fatal::Rules.validate!(older)
    refute_includes Fatal::Sheet.render(older), 'BODY MEASUREMENTS FOR A YOUNG ADULT'
  end

  def test_version_three_keeps_young_adult_body_without_age
    older = character
    older['version'] = 3
    older.delete('age')
    assert Fatal::Rules.validate!(older)
    assert_includes Fatal::Sheet.render(older), 'BODY MEASUREMENTS FOR A YOUNG ADULT'
  end

  def test_age_rolls_and_categories
    age = Fatal::Age.generate(race: 'Human', gender: 'Female', random: FixedRandom.new(4, 40, 60, 80, 100))
    assert_equal({ 'years' => 40, 'lifespan_extension_percent' => 4, 'elf_forest_roll' => nil }, age)
    assert_equal 'middle_age', Fatal::Age.category(age, race: 'Human')
    age['years'] = 15
    assert_equal 'puberty', Fatal::Age.category(age, race: 'Human')
    age['years'] = 16
    assert_equal 'young_adult', Fatal::Age.category(age, race: 'Human')
    low = Fatal::Age.generate(race: 'Human', gender: 'Male', random: FixedRandom.new(1, 1, 1, 1))
    assert_equal 29, low['years']
  end

  def test_original_age_rolls_are_preserved_for_all_races
    Fatal::Rules::RACES.each do |race, _|
      %w[Male Female].each do |gender|
        age, rolls = Fatal::Age.generate_with_rolls(race: race, gender: gender, random: Random.new(41))
        assert_equal Fatal::Age.generate(race: race, gender: gender, random: Random.new(41)), age
        assert Fatal::Age.valid_rolls?(rolls), "#{race} #{gender}"
        family = race.split(',').first
        if Fatal::Age::ROLLS.key?(family)
          numerator, denominator, offset = Fatal::Age::ROLLS.fetch(family)
          assert_equal ((rolls['age_dice'].sum * numerator - offset * denominator).abs / denominator), age['years']
        else
          assert_equal rolls['age_dice'].first, age['years']
        end
      end
    end
    result = character
    assert_equal result['age_rolls'], Fatal::Domain::Character.from(result).anatomy.original_age_rolls
    assert_equal result['age_rolls'], JSON.parse(JSON.generate(result))['age_rolls']
    assert_includes Fatal::Sheet.render(result, locale: :en), 'Original age rolls ('
    result['age_rolls']['age_dice'][0] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(result) }
    result.delete('age_rolls')
    assert_nil Fatal::Domain::Character.from(result).anatomy.original_age_rolls
  end

  def test_age_category_boundaries_for_each_race
    Fatal::Age::LIMITS.each do |race, limits|
      limits.each_with_index do |limit, index|
        age = { 'years' => limit }
        assert_equal Fatal::Age::CATEGORIES[index], Fatal::Age.category(age, race: race), "#{race} at #{limit}"
        age['years'] += 1
        assert_equal Fatal::Age::CATEGORIES[index + 1], Fatal::Age.category(age, race: race), "#{race} after #{limit}"
      end
    end
  end

  def test_age_effects_match_examples_and_cover_all_subabilities
    assert_equal Fatal::Rules::ABILITIES.values.flatten.sort, Fatal::Age::ABILITY_PERCENT.keys.sort
    assert_equal 10, Fatal::Age.adjust_score('Reflection', 100, 'infant')
    assert_equal 125, Fatal::Age.adjust_score('Reflection', 100, 'old_age')
    assert_equal 40, Fatal::Age.adjust_score('Physical Fitness', 100, 'venerable')
  end

  def test_elf_age_uses_forest_lifespan_and_young_adult_interval
    age = Fatal::Age.generate(race: 'Elf, Light', gender: 'Female', random: FixedRandom.new(10, 1, 72))
    assert_equal 275, Fatal::Age.elf_lifespan(age)
    assert_equal 72, age['years']
    assert_equal 'young_adult', Fatal::Age.category(age, race: 'Elf, Light')
  end

  def test_age_adjusts_body_from_the_saved_young_adult_roll
    adult = { 'height_inches' => 70, 'weight_pounds' => 150, 'foot_inches' => [9, 10],
              'head_inches' => 22.0, 'handedness' => 'right' }
    infant = Fatal::Body.at_age(adult, category: 'infant', years: 0)
    assert_equal 14, infant['height_inches']
    assert_equal Rational(15, 2), infant['weight_pounds']
    assert_equal [Rational(9, 5), 2], infant['foot_inches']
    assert_in_delta 12.1, infant['head_inches'], 0.001
    assert_equal 70, adult['height_inches']
  end

  def test_age_adjusts_ability_scores_and_is_rendered
    result = character
    result['version'] = 4
    result.delete('skill_point_rolls')
    result['gender'] = 'Male'
    result['age'] = { 'years' => 40, 'lifespan_extension_percent' => 0, 'elf_forest_roll' => nil }
    result['abilities']['Physique']['Health'] = 100
    result['body']['height_inches'] = 70
    result['body']['weight_pounds'] = 150
    assert_equal 90, Fatal::Rules.adjusted_abilities(result)['Physique']['Health']
    assert_includes Fatal::Sheet.render(result, locale: :en), 'Age (years): 40 | Middle age'
    assert_includes Fatal::Sheet.render(result, locale: :ru), 'Возраст (лет): 40 | Средний возраст'
  end

  def test_invalid_age_is_rejected
    result = character
    result['age']['years'] = -1
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(result) }
    assert_equal 'errors.invalid_age', error.key
  end

  def test_annual_skill_points_follow_each_years_age_category
    age = { 'years' => 16, 'lifespan_extension_percent' => 0, 'elf_forest_roll' => nil }
    rolls = Fatal::SkillPoints.generate(race: 'Human', age: age,
                                        random: FixedRandom.new(*([10] * 11 + [8] * 4 + [6])))
    assert_equal 16, rolls.length
    assert_equal 132, Fatal::SkillPoints.total(rolls, race: 'Human', age: age)
    assert Fatal::SkillPoints.valid?(rolls, race: 'Human', age: age)
    rolls[11] = 9
    refute Fatal::SkillPoints.valid?(rolls, race: 'Human', age: age)
  end

  def test_fractional_skill_point_rolls_are_truncated_after_subtraction
    assert_equal 0, Fatal::SkillPoints.points(1, 2)
    assert_equal 0, Fatal::SkillPoints.points(3, 2)
    assert_equal 4, Fatal::SkillPoints.points(10, 2)
    assert_equal 0, Fatal::SkillPoints.points(4, 5)
    assert_equal 1, Fatal::SkillPoints.points(10, 5)
  end

  def test_skill_point_rolls_are_saved_and_invalid_history_is_rejected
    result = character
    assert_equal result['age']['years'], result['skill_point_rolls'].length
    assert_includes Fatal::Sheet.render(result, locale: :ru), 'Очки навыков по возрасту:'
    result['skill_point_rolls'].pop
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(result) }
    assert_equal 'errors.invalid_skill_points', error.key
  end

  def test_version_four_remains_readable_without_skill_rolls
    older = character
    older['version'] = 4
    older.delete('skill_point_rolls')
    assert Fatal::Rules.validate!(older)
    refute_includes Fatal::Sheet.render(older), 'Age-based skill points:'
  end

  def test_invalid_body_is_rejected
    result = character
    result['body']['height_inches'] = 0
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(result) }
    assert_equal 'errors.invalid_body', error.key
  end

  def test_nonpositive_weight_from_book_tables_is_shown_as_unresolved
    result = Fatal::Rules::Generator.new(random: FixedRandom.new).generate(name: '', race: 'Anakim', gender: 'Female')
    assert_operator result['body']['weight_pounds'], :<=, 0
    assert_nil Fatal::Body.bmi(result['body'])
    assert_includes Fatal::Sheet.render(result), 'roll again'
  end

  def test_skill_modifiers_follow_table_boundaries
    { 1 => -99, 6 => -99, 7 => -74, 96 => -3, 97 => 0,
      102 => 0, 103 => 3, 115 => 9, 121 => 12, 300 => 74 }.each do |score, expected|
      assert_equal expected, Fatal::SkillModifier.for(score), "score #{score}"
    end
    assert_nil Fatal::SkillModifier.for(0)
    assert_nil Fatal::SkillModifier.for(301)
    assert_equal 76, Fatal::SkillModifier.for(301, strength: true)
    assert_equal 148, Fatal::SkillModifier.for(601, strength: true)
    assert_equal 250, Fatal::SkillModifier.for(1200, strength: true)
    assert_nil Fatal::SkillModifier.for(1201, strength: true)
  end
end
