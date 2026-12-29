# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class VisionTest < Minitest::Test
  def test_third_eye_improves_vision_toward_fifty_and_affects_skills
    character = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 35
    character['anakim_traits'] = [37]
    character['anakim_trait_details'] = [nil]
    character['anakim_physical_traits'] = [nil]
    character['anakim_misc_traits'] = [nil]
    character['anakim_eye_traits'] = [{ 'facial_penalty' => 6, 'vision_improvement' => 20 }]
    character['vision_roll'] = 1
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_equal 21, Fatal::Vision.effective_roll(character)
    assert_equal(-3, Fatal::SkillDefinition.catalog.fetch('sight').base_modifier(character))
    rendered = Fatal::Sheet.render(character, locale: :en)
    assert_includes rendered, 'Vision roll moves 20 points toward 50'
    character['vision_roll'] = 90
    assert_equal 70, Fatal::Vision.effective_roll(character)
    character['vision_roll'] = 55
    assert_equal 50, Fatal::Vision.effective_roll(character)
    character['vision_roll'] = 1
    scores = Fatal::Rules.adjusted_abilities(character)
    character['version'] = 34
    assert_nil Fatal::Vision.effective_roll(character)
    assert_nil Fatal::SkillDefinition.catalog.fetch('sight').base_modifier(character)
    refute Fatal::Domain::Character.from(character).abilities.ability_resolved?('Facial')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Vision is unresolved: third-eye rolls are missing.'
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :anakim_eyes_missing
    random = Object.new
    random.define_singleton_method(:rand) { |range| range.end == 10 ? 2 : 20 }
    filled = Fatal::AnakimTraits.roll_missing_eyes(character, random: random)
    assert_nil character['anakim_eye_backfill']
    assert_equal [{ 'facial_penalty' => 6, 'vision_improvement' => 20 }], filled['anakim_eye_backfill']
    assert_equal 21, Fatal::Vision.effective_roll(JSON.parse(JSON.generate(filled)))
    assert Fatal::Domain::Character.from(filled).abilities.ability_resolved?('Facial')
    assert_equal scores['Charisma']['Facial'], Fatal::Rules.adjusted_abilities(filled)['Charisma']['Facial']
    assert Fatal::Rules.validate!(filled)
    assert_operator scores['Charisma']['Facial'], :<, Fatal::Rules.adjusted_abilities(character)['Charisma']['Facial']
    character['version'] = 35
    character['anakim_eye_traits'][0]['vision_improvement'] = 21
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_anakim_supernatural_sight_is_reported_without_changing_vision_roll
    character = Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['anakim_traits'] = [96]
    character['vision_roll'] = 1
    assert Fatal::Vision.supernatural?(character)
    assert_includes Fatal::Sheet.render(character, locale: :en), 'lighting does not affect sight'
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Sees equally in darkness and bright light'
    assert_equal(-27, Fatal::Vision.for_roll(character['vision_roll'])['modifier'])
    character['version'] = 30
    refute Fatal::Vision.supernatural?(character)
  end

  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 20
    @character['skill_point_rolls'] = Array.new(20, 1)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
    @character['abilities'].each_value { |scores| scores.each_key { |name| scores[name] = 100 } }
  end

  def test_vision_table_boundaries
    { 1 => ['near', -27, 5], 2 => ['near', -24, 50], 25 => ['near', -3, 700],
      26 => ['normal', nil, 750], 75 => ['normal', nil, 750], 76 => ['far', nil, 1],
      100 => ['far', nil, 100] }.each do |roll, expected|
      assert_equal expected, Fatal::Vision.for_roll(roll).values_at('condition', 'modifier', 'distance_feet')
    end
  end

  def test_closed_helms_apply_sound_penalty_without_changing_vision_roll
    sound = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('sound'))
    baseline = sound.total_modifier(@character)
    original_roll = @character['vision_roll']
    %w[armor_helm_great armor_helm_gladiatorial].each do |id|
      item = { 'name' => id, 'catalog_id' => id, 'quantity' => 1,
               'weight' => Fatal::Armor.weight_for(id, race: 'Human'), 'equipped' => true }
      worn = Fatal::Inventory.replace(@character, [item])
      assert_equal baseline - 10, sound.total_modifier(worn)
      assert_equal baseline - 10, Fatal::Domain::Character.from(worn).skills.invested_entries.find { |entry| entry.id == 'sound' }.total_modifier
      assert_equal original_roll, Fatal::Vision.effective_roll(worn)
      assert_includes Fatal::Sheet.render(worn, locale: :en), 'Sound penalty applies when worn; Vision application unresolved'
      assert_includes Fatal::Sheet.render(worn, locale: :ru), 'Штраф Sound применяется при ношении'
      assert_nil sound.total_modifier(worn.reject { |key, _| key == 'sense_rolls' })
      removed = Fatal::Inventory.replace(worn, [item.merge('equipped' => false)])
      assert_equal baseline, sound.total_modifier(removed)
      assert_equal @character['sense_rolls'], worn['sense_rolls']
    end
  end

  def test_lighting_and_nearsightedness_are_independent_limits
    assert_equal 375, Fatal::Vision.recognition_distance(roll: 10, light_percent: 50)
    assert_equal 400, Fatal::Vision.recognition_distance(roll: 10, light_percent: 100)
    assert_equal Rational(375, 2), Fatal::Vision.recognition_distance(roll: 26, light_percent: 25)
    assert_equal 0, Fatal::Vision.recognition_distance(roll: 26, light_percent: 0)
    assert_equal 750, Fatal::Vision.recognition_distance(roll: 100, light_percent: 100)
    assert_raises(ArgumentError) { Fatal::Vision.recognition_distance(roll: 26, light_percent: 101) }
  end

  def test_vision_included_only_for_nearsightedness
    search = Fatal::SkillDefinition.catalog.fetch('search')
    sight = Fatal::SkillDefinition.catalog.fetch('sight')
    @character['vision_roll'] = 1
    assert_equal(-10, search.base_modifier(@character))
    assert_equal(-27, sight.base_modifier(@character))
    @character['vision_roll'] = 26
    assert_equal(-1, search.base_modifier(@character))
    assert_equal 0, sight.base_modifier(@character)
    @character['vision_roll'] = 100
    assert_equal(-1, search.base_modifier(@character))
  end

  def test_unresolved_vision_conflict_does_not_invent_a_penalty
    hunting = Fatal::SkillDefinition.catalog.fetch('hunting')
    @character['vision_roll'] = 1
    assert_nil hunting.base_modifier(@character)
    @character['vision_roll'] = 26
    assert_equal 0, hunting.base_modifier(@character)
    assert_nil Fatal::SkillDefinition.catalog.fetch('mounted_archery').base_modifier(@character)
  end

  def test_low_light_and_validation
    assert Fatal::Vision.low_light?('Dwarf, White')
    assert Fatal::Vision.low_light?('Kobold')
    refute Fatal::Vision.low_light?('Troll, Hill')
    @character['vision_roll'] = 0
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(@character) }
  end

  def test_legacy_files_remain_readable_without_vision_roll
    @character['version'] = 8
    @character.delete('vision_roll')
    assert Fatal::Rules.validate!(@character)
    assert_nil Fatal::SkillDefinition.catalog.fetch('sight').base_modifier(@character)
  end
end
