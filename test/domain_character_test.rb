# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class DomainCharacterTest < Minitest::Test
  def generated(seed: 11, race: 'Human', gender: 'Male')
    Fatal::Rules::Generator.new(random: Random.new(seed)).generate(name: 'Aldric', race: race, gender: gender)
  end

  def test_domain_classes_contain_no_schema_version_branches
    files = Dir.glob(File.expand_path('../lib/fatal/domain/*.rb', __dir__))
    refute_empty files
    files.each do |file|
      source = File.read(file, encoding: 'UTF-8')
      refute_match(/['"]version['"]|schema_version/, source, "Version check leaked into #{File.basename(file)}")
    end
  end

  def test_sheet_render_computes_adjusted_abilities_at_most_once_per_snapshot
    raw = generated(seed: 42, race: 'Anakim', gender: 'Female')
    domain = Fatal::Rules.domain_for(raw, validate: true)
    assert_equal 0, domain.abilities.adjusted_computations

    en_text = Fatal::Sheet.render(domain, locale: :en)
    ru_text = Fatal::Sheet.render(domain, locale: :ru)

    assert_equal 1, domain.abilities.adjusted_computations
    assert_equal en_text, Fatal::Sheet.render(raw, locale: :en)
    assert_equal ru_text, Fatal::Sheet.render(raw, locale: :ru)
    assert_equal 1, domain.abilities.adjusted_computations
  end

  def test_original_ability_dice_survive_save_and_constructor_override
    raw = generated(seed: 42)
    Fatal::Rules::ABILITIES.each do |group, names|
      names.each do |name|
        dice = raw.fetch('ability_rolls').fetch(group).fetch(name)
        assert_equal 10, dice.length
        assert_equal dice.sum / 5 - 1, raw['abilities'][group][name]
      end
    end
    session = Fatal::Builder::CharacterSession.new(raw, mode: :constructor)
    original_dice = raw['ability_rolls']['Physique']['Strength'].dup
    current = session.character.abilities.base_scores['Physique']['Strength']
    session.override_subability('Physique', 'Strength', current == 100 ? 101 : 100)
    assert_equal raw['abilities'], session.to_h['abilities']
    assert_equal original_dice, session.character.abilities.original_rolls['Physique']['Strength']
    restored = JSON.parse(JSON.generate(session.to_h))
    assert_equal original_dice, restored['ability_rolls']['Physique']['Strength']
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Original dice:'
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Manual choice:'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Ручной выбор:'
    old_style = JSON.parse(JSON.generate(restored))
    old_style['abilities']['Physique']['Strength'] = old_style['ability_override_history'].last['value']
    assert Fatal::Rules.validate!(old_style)
    assert_equal session.character.abilities.base_scores['Physique']['Strength'],
                 Fatal::Domain::Character.from(old_style).abilities.base_scores['Physique']['Strength']
    legacy = restored.reject { |key, _| key == 'ability_rolls' }
    assert_nil Fatal::Domain::Character.from(legacy).abilities.original_rolls
    refute legacy.key?('ability_rolls')
    restored['ability_rolls']['Physique']['Strength'][0] = 101
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(restored) }
  end

  def test_mutating_raw_hash_invalidates_cached_domain_snapshot
    raw = generated(seed: 7, race: 'Human', gender: 'Male')
    before = Fatal::Rules.adjusted_abilities(raw).fetch('Physique').fetch('Strength')
    raw['abilities']['Physique']['Strength'] = 199
    after = Fatal::Rules.adjusted_abilities(raw).fetch('Physique').fetch('Strength')

    refute_equal before, after
  end

  def test_snapshot_adapter_preserves_legacy_v1_and_v4_without_backfilling_rolls
    v1 = {
      'version' => 1,
      'name' => 'Legacy',
      'race' => 'Human',
      'gender' => 'Female',
      'abilities' => Fatal::Rules::ABILITIES.transform_values { |names| names.to_h { |n| [n, 100] } },
      'temperament' => Fatal::Rules::TEMPERAMENTS.to_h { |n| [n, 50] }
    }
    domain = Fatal::Domain::Character.from(v1)
    refute domain.supports?(:disposition)
    refute domain.supports?(:body)
    refute domain.supports?(:age)
    refute domain.adult?
    assert_nil domain.abilities.adjusted_disposition
    assert_equal v1, domain.to_h
    assert_includes Fatal::Sheet.render(domain, locale: :en), 'Legacy'
  end

  def test_adulthood_gate_enforces_age_and_non_child_category
    raw = generated(seed: 19, race: 'Elf, Light', gender: 'Female')
    raw['age'] = { 'years' => 25, 'lifespan_extension_percent' => 5, 'elf_forest_roll' => 8 }
    raw['skill_point_rolls'] = Array.new(25, 2)
    raw['occupation_percent_rolls'] = Array.new(25, 50)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    young_elf = Fatal::Domain::Character.from(raw)

    assert_equal 'infant', young_elf.anatomy.age_category
    refute young_elf.adult?
    refute_includes young_elf.skills.unlisted_definitions.keys, 'seduction'
    refute_includes young_elf.skills.unlisted_definitions.keys, 'sexual_adeptness'

    adult_human = generated(seed: 19, race: 'Human', gender: 'Female')
    adult_human['age']['years'] = 22
    adult_human['skill_point_rolls'] = Array.new(22, 2)
    adult_human['occupation_percent_rolls'] = Array.new(22, 50)
    adult_human['occupation'] = Fatal::Occupation.generate(adult_human, random: Random.new(1))
    adult_domain = Fatal::Domain::Character.from(adult_human)

    assert adult_domain.adult?
    assert_includes adult_domain.skills.unlisted_definitions.keys, 'seduction'
    assert_includes adult_domain.skills.unlisted_definitions.keys, 'sexual_adeptness'
  end

  def test_pending_decisions_surfaces_overlaps_conflicts_and_pending_choices
    raw = generated(seed: 5, race: 'Ogre, Cliff', gender: 'Male')
    raw['age']['years'] = 25
    raw['skill_point_rolls'] = Array.new(25, 4)
    raw['occupation_percent_rolls'] = Array.new(25, 50)
    raw['social'].merge!('birth_status' => 'not_applicable', 'class_roll' => 50, 'funds_rolls' => [5], 'birthplace_roll' => 20)
    raw['occupation'] = { 'roll' => 10, 'choice' => nil }
    raw['racial_hurl_weapon'] = nil
    raw['head_face_percent'] = nil
    raw['body']['weight_pounds'] = 0

    ids = Fatal::Domain::Character.from(raw).pending_decisions.map(&:id)
    assert_includes ids, :nonpositive_weight
    assert_includes ids, :head_face_proportion_pending
    assert_includes ids, :racial_hurl_pending
    assert_includes ids, :unallocated_skill_points

    decision = Fatal::Domain::Character.from(raw).pending_decisions.find { |item| item.id == :nonpositive_weight }
    assert_equal :open_body_constructor, Fatal::Builder::DecisionGuide.route(decision).last
    original_body = raw.fetch('body').dup
    resolved = Fatal::Body.choose_measurements(raw, weight_pounds: 100)
    refute_includes Fatal::Domain::Character.from(resolved).pending_decisions.map(&:id), :nonpositive_weight
    assert_equal original_body, resolved.fetch('body')

    serf = generated(seed: 9, race: 'Human', gender: 'Male')
    serf['age']['years'] = 20
    serf['skill_point_rolls'] = Array.new(20, 1)
    serf['occupation_percent_rolls'] = Array.new(20, 50)
    serf['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 85, 'funds_rolls' => [10], 'birthplace_roll' => 50)
    serf['occupation'] = { 'roll' => 476, 'choice' => nil }

    overlap = Fatal::Domain::Character.from(serf).pending_decisions.find { |d| d.id == :occupation_roll_overlap }
    refute_nil overlap
    assert_equal 476, overlap.metadata[:roll]
    assert_equal 2, overlap.metadata[:options].size
  end

  def test_character_session_enforces_strict_mode_and_supports_undo_redo
    raw = generated(seed: 12, race: 'Bugbear', gender: 'Male')
    session = Fatal::Builder::CharacterSession.new(raw, mode: :strict)
    refute session.can_undo?
    refute session.can_redo?

    err = assert_raises(Fatal::Error) { session.override_subability('Physique', 'Strength', 150) }
    assert_equal 'errors.strict_mode_override', err.key

    session.apply { |h| Fatal::RacialSkills.choose_weapon(h, 'Broadsword') }
    assert_equal 'Broadsword', session.character.snapshot.choice(:racial_weapon)
    assert session.can_undo?
    refute session.overridden?

    session.switch_mode(:constructor)
    original_str = session.character.abilities.base_scores.fetch('Physique').fetch('Strength')
    target_str = original_str == 160 ? 161 : 160
    session.override_subability('Physique', 'Strength', target_str)
    assert_equal target_str, session.character.abilities.base_scores.fetch('Physique').fetch('Strength')
    assert session.overridden?
    assert_equal 1, session.overrides.size

    session.undo
    assert_equal original_str, session.character.abilities.base_scores.fetch('Physique').fetch('Strength')
    refute session.overridden?
    assert session.can_redo?

    session.redo
    assert_equal target_str, session.character.abilities.base_scores.fetch('Physique').fetch('Strength')
    assert session.overridden?

    session.undo
    session.undo
    assert_nil session.character.snapshot.choice(:racial_weapon)
    assert_raises(Fatal::Error) { session.undo }
  end

  def test_missing_spell_advancement_is_pending_until_rolls_are_recorded
    raw = generated(seed: 31)
    raw['age']['years'] = 10
    raw['skill_point_rolls'] = Array.new(10, 1)
    raw['occupation_percent_rolls'] = Array.new(10, 50)
    row = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40,
                         'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))

    { 'mage' => [:wizard_advancement_pending, 272], 'sorcerer' => [:wizard_advancement_pending, 301],
      'druid' => [:priest_advancement_pending, 244], 'hierophant' => [:priest_advancement_pending, 262] }.each do |occupation, (id, page)|
      character = Fatal::Occupation.choose(raw, occupation)
      refute_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), id
      character = Fatal::MagicPoints.set_level(character, level: 2, random: Random.new(2))
      before = JSON.generate(character)
      decision = Fatal::Domain::Character.from(character).pending_decisions.find { |entry| entry.id == id }
      refute_nil decision, occupation
      assert_equal page, decision.source_page
      assert_equal occupation, decision.metadata[:occupation_id]
      assert_equal before, JSON.generate(character)

      generator = id == :priest_advancement_pending ? Fatal::PriestAdvancement : Fatal::WizardAdvancement
      character = generator.generate(character, random: Random.new(3))
      restored = JSON.parse(JSON.generate(character))
      refute_includes Fatal::Domain::Character.from(restored).pending_decisions.map(&:id), id
      character = Fatal::MagicPoints.set_level(restored, level: 3, random: Random.new(4))
      assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), id
    end
  end

  def test_skill_portfolio_uses_canonical_specialty_for_ru_lookups_and_gates_missing_traits
    elf = generated(seed: 13, race: 'Elf, Light', gender: 'Female')
    elf['age']['years'] = 200
    elf['skill_point_rolls'] = Array.new(200, 1)
    elf['occupation_percent_rolls'] = Array.new(200, 50)
    elf['occupation'] = Fatal::Occupation.generate(elf, random: Random.new(1))
    domain = Fatal::Domain::Character.from(elf)
    en_entry = domain.skills.build_invested_entries(locale: :en).find { |e| e.id == 'musical_instrument' }
    ru_entry = domain.skills.build_invested_entries(locale: :ru).find { |e| e.id == 'musical_instrument' }

    assert_equal 'Singing', en_entry.specialization
    assert_equal 'Пение', ru_entry.specialization
    assert_equal en_entry.racial_bonus, ru_entry.racial_bonus
    assert_equal en_entry.total_modifier, ru_entry.total_modifier
    assert_equal en_entry.total_points, ru_entry.total_points
    assert_equal en_entry.requirements, ru_entry.requirements

    butcher = generated(seed: 14, race: 'Human', gender: 'Male')
    butcher['age']['years'] = 25
    butcher['skill_point_rolls'] = Array.new(25, 1)
    butcher['occupation_percent_rolls'] = Array.new(25, 50)
    b_row = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    butcher['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => Array.new(b_row[1], 1), 'birthplace_roll' => 1)
    butcher['occupation'] = Fatal::Occupation.generate(butcher, random: Random.new(1))
    butcher = Fatal::Occupation.override(butcher, 'butcher')
    butcher = Fatal::WeaponTraining.choose_attack_type(butcher, 'Cleaver', 'A')
    butcher = Fatal::WeaponTraining.choose_general_type(butcher, 'Cleaver', 'axes_clubs_hammers')
    b_domain = Fatal::Domain::Character.from(butcher)
    b_en = b_domain.skills.build_invested_entries(locale: :en).find { |e| e.id == 'weapon_specific' }
    b_ru = b_domain.skills.build_invested_entries(locale: :ru).find { |e| e.id == 'weapon_specific' }
    assert_equal 'Cleaver', b_en.specialization
    assert_equal 'Тесак', b_ru.specialization
    refute_nil b_en.attack_profile
    assert_equal b_en.attack_profile, b_ru.attack_profile
    assert_equal b_en.occupational_points, b_ru.occupational_points
    assert_nil b_en.total_modifier
    assert_nil b_ru.total_modifier
    assert_equal b_en.requirements, b_ru.requirements

    v1 = {
      'version' => 1,
      'name' => 'NoSkills',
      'race' => 'Human',
      'gender' => 'Male',
      'abilities' => Fatal::Rules::ABILITIES.transform_values { |names| names.to_h { |n| [n, 100] } },
      'temperament' => Fatal::Rules::TEMPERAMENTS.to_h { |n| [n, 50] }
    }
    assert_nil Fatal::Domain::Character.from(v1).skills.unspent_points

    anakim = generated(seed: 9, race: 'Anakim', gender: 'Male')
    anakim['version'] = 31
    anakim['anakim_traits'] = [25]
    %w[anakim_wisdom_traits anakim_appearance_traits anakim_natural_weapon_traits anakim_skill_traits].each { |k| anakim.delete(k) }
    anakim['age']['years'] = 25
    anakim['skill_point_rolls'] = Array.new(25, 1)
    anakim['occupation_percent_rolls'] = Array.new(25, 50)
    anakim['occupation'] = Fatal::Occupation.generate(anakim, random: Random.new(1))
    sex_entry = Fatal::Domain::Character.from(anakim).skills.invested_entries.find { |e| e.id == 'sexual_adeptness' }
    assert_nil sex_entry.total_points
    assert_nil sex_entry.total_modifier

    orig_missing = Fatal::AnakimTraits.method(:missing_skill_traits?)
    Fatal::AnakimTraits.define_singleton_method(:missing_skill_traits?) { |_c, skill: nil| %w[armor_specific weapon_specific spellcasting_specific].include?(skill) }
    begin
      gated = generated(seed: 12, race: 'Human', gender: 'Male')
      gated['age']['years'] = 25
      gated['skill_point_rolls'] = [10, 10, 10] + Array.new(22, 1)
      gated['occupation_percent_rolls'] = Array.new(25, 50)
      gated['occupation'] = Fatal::Occupation.generate(gated, random: Random.new(1))
      gated = Fatal::SkillLedger.replace(gated, year: 1, skill_id: 'armor_specific', specialization: 'Chainmail', points: 5)
      gated = Fatal::SkillLedger.replace(gated, year: 2, skill_id: 'weapon_specific', specialization: 'Sword', points: 5)
      gated = Fatal::SkillLedger.replace(gated, year: 3, skill_id: 'spellcasting_specific', specialization: 'Fireball', points: 5)
      gated = Fatal::WeaponTraining.choose_attack_type(gated, 'Sword', 'A')
      entries = Fatal::Domain::Character.from(gated).skills.invested_entries
      armor_entry = entries.find { |e| e.id == 'armor_specific' }
      weapon_entry = entries.find { |e| e.id == 'weapon_specific' }
      spell_entry = entries.find { |e| e.id == 'spellcasting_specific' }
      assert_nil armor_entry.armor_effect
      assert_nil weapon_entry.weapon_effect
      assert_nil weapon_entry.attack_profile
      assert_nil spell_entry.spell_effect
    ensure
      Fatal::AnakimTraits.define_singleton_method(:missing_skill_traits?, orig_missing)
    end

    orig = Fatal::OccupationSkills.method(:weapon_points)
    Fatal::OccupationSkills.define_singleton_method(:weapon_points) { |_c, id, _s| id == 'weapon_specific' ? nil : 0 }
    begin
      bugbear = generated(seed: 8, race: 'Bugbear', gender: 'Male')
      bugbear['age']['years'] = 20
      bugbear['skill_point_rolls'] = Array.new(20, 1)
      bugbear['occupation_percent_rolls'] = Array.new(20, 50)
      bugbear['occupation'] = Fatal::Occupation.generate(bugbear, random: Random.new(1))
      bugbear = Fatal::RacialSkills.choose_weapon(bugbear, 'Broadsword')
      entry = Fatal::Domain::Character.from(bugbear).skills.invested_entries.find { |e| e.id == 'weapon_specific' }
      assert entry.occupation_unknown
    ensure
      Fatal::OccupationSkills.define_singleton_method(:weapon_points, orig)
    end
  end

  def test_sheet_gates_chaos_ingredient_details_and_phobias_and_renders_rule_settings
    adult = generated(seed: 20, race: 'Human', gender: 'Female')
    adult['age']['years'] = 25
    adult['skill_point_rolls'] = Array.new(25, 1)
    adult['occupation_percent_rolls'] = Array.new(25, 50)
    a_row = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    adult['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => Array.new(a_row[1], 1), 'birthplace_roll' => 1)
    adult['occupation'] = Fatal::Occupation.generate(adult, random: Random.new(1))
    adult = Fatal::Occupation.override(adult, 'sorcerer')
    adult = Fatal::MagicPoints.set_level(adult, level: 1, random: Random.new(1))
    chaos_spell = Fatal::SpellBook.catalog.find { |s| s['magic'] == 'chaos' && s['level'] == 1 }
    adult_spell = Fatal::SpellBook.catalog.find { |s| s['adult'] }
    adult = Fatal::SpellBook.replace(adult, entries: [
      { 'name' => chaos_spell['name'], 'discipline' => chaos_spell['discipline'], 'level' => chaos_spell['level'] },
      { 'name' => adult_spell['name'], 'discipline' => adult_spell['discipline'], 'level' => adult_spell['level'] }
    ])
    adult['chaos_requirements'] = {
      'sorcerer' => [{
                       'name' => chaos_spell['name'], 'level' => 1, 'chant_check' => 90, 'chant_dice' => [], 'chant_sounds' => [],
                       'ingredient_threshold' => 100, 'ingredient_check' => 1, 'ingredient_count' => 1, 'ingredient_dice' => [[1, 1]],
                       'ritual_check' => 90, 'ingredient_details' => [[{ 'dice' => 1, 'sides' => 6, 'rolls' => [4] }]]
                     }]
    }
    adult = Fatal::Phobias.add(adult, random: Random.new(12))
    adult_phobia_id = adult['phobias'].first['primary']['id']
    adult_phobia_name = Fatal::Phobias.catalog.fetch(adult_phobia_id).fetch('name')
    adult_only_id, adult_only_spec = Fatal::Phobias.catalog.find { |_id, s| s['adult'] && !s['out_of_scope'] }
    adult['phobias'] << { 'primary' => { 'roll' => adult_only_spec['roll'], 'id' => adult_only_id, 'history' => [adult_only_spec['roll']], 'source_page' => adult_only_spec['source_page'] }, 'extra_count' => 0, 'extras' => [] }

    adult_sheet = Fatal::Sheet.render(adult, locale: :en)
    assert_includes adult_sheet, '1d6: 4 = 4.'
    assert_includes adult_sheet, adult_spell['name']
    assert_includes adult_sheet, 'PHOBIAS'
    assert_includes adult_sheet, adult_phobia_name
    assert_includes adult_sheet, adult_only_spec.fetch('name')

    minor = JSON.parse(JSON.generate(adult))
    minor['age']['years'] = 10
    minor['skill_point_rolls'] = Array.new(10, 1)
    minor['occupation_percent_rolls'] = Array.new(10, 50)
    minor['occupation'] = Fatal::Occupation.generate(minor, random: Random.new(1))
    minor['occupation_override'] = 'sorcerer'
    minor_sheet = Fatal::Sheet.render(minor, locale: :en)
    refute_includes minor_sheet, '1d6: 4 = 4.'
    refute_includes minor_sheet, adult_spell['name']
    refute_includes minor_sheet, 'Quantity roll pending'
    assert_includes minor_sheet, adult_phobia_name
    refute_includes minor_sheet, adult_only_spec.fetch('name')

    custom_settings = Fatal::Core::RuleSettings.new(calendar_month_days: :fixed_28)
    assert_includes Fatal::Sheet.render(adult, locale: :en, rule_settings: custom_settings), 'calendar_month_days=fixed_28'
    refute_includes Fatal::Sheet.render(adult, locale: :en), 'Active Aedile overrides:'
  end

  def test_snapshot_adapter_validates_optional_subsystems_string_keys_and_key_maps
    raw = generated(seed: 15)
    sym_abilities = raw.merge('abilities' => raw['abilities'].merge(Physique: raw['abilities']['Physique']))
    sym_abilities['abilities'].delete('Physique')
    assert_equal 'errors.invalid_abilities', assert_raises(Fatal::Error) { Fatal::Rules.validate!(sym_abilities) }.key

    sym_temp = raw.merge('temperament' => raw['temperament'].reject { |k, _| k == 'Sanguine' }.merge(Sanguine: 50))
    assert_equal 'errors.invalid_temperament', assert_raises(Fatal::Error) { Fatal::Rules.validate!(sym_temp) }.key

    valid_adv = raw.merge('advancement' => { 'level' => 2, 'ap' => 100, 'unspent_sp' => 5, 'occupations' => { 'farmer' => 2 }, 'history' => [{ 'from_level' => 1, 'to_level' => 2, 'occupation_id' => 'farmer', 'sp_gained' => 5, 'ap_gained' => 100 }] })
    assert Fatal::Rules.validate!(valid_adv)
    bad_adv = raw.merge('advancement' => { 'level' => 0 })
    assert_equal 'errors.invalid_advancement', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_adv) }.key

    hatred = Fatal::RacialHatred.roll_individual('Human', 'Elf, Light', random: Random.new(5))
    valid_hatred = raw.merge('racial_hatred' => hatred)
    assert Fatal::Rules.validate!(valid_hatred)
    assert_equal hatred, Fatal::Domain::Character.from(valid_hatred).snapshot.roll(:racial_hatred)
    bad_hatred = raw.merge('racial_hatred' => hatred.merge('total' => 99))
    assert_equal 'errors.invalid_racial_hatred', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_hatred) }.key

    low_int = { 'chance_percent' => 30, 'roll' => 15, 'triggered' => true, 'strength_bonus_percent' => 8, 'source_page' => 97 }
    valid_low = raw.merge('low_intellect_strength' => low_int)
    assert Fatal::Rules.validate!(valid_low)
    assert_equal low_int, Fatal::Domain::Character.from(valid_low).snapshot.roll(:low_intellect_strength)
    bad_low = raw.merge('low_intellect_strength' => low_int.merge('strength_bonus_percent' => 0))
    assert_equal 'errors.invalid_low_intellect_strength', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_low) }.key

    with_choice = raw.merge('age_choice' => raw['age']['years'], 'age_rolls' => raw['age_rolls'].merge('source' => 'chosen', 'age_dice' => []))
    snap = Fatal::Domain::Character.from(with_choice).snapshot
    assert_equal raw['age']['years'], snap.choice(:age_choice)
    random_race = generated(seed: 15, race: 'Random', gender: 'Random')
    rand_snap = Fatal::Domain::Character.from(random_race).snapshot
    assert_equal random_race['race_roll'], rand_snap.roll(:race_roll)
    assert_equal random_race['gender_roll'], rand_snap.roll(:gender_roll)
  end

  def test_ability_set_and_combat_loadout_guard_unresolved_abilities_and_rules_validate_domain
    raw = generated(seed: 22)
    domain = Fatal::Domain::Character.from(raw)
    abilities = domain.abilities
    abilities.define_singleton_method(:ability_resolved?) { |_name| false }

    assert_nil abilities.bench_press
    assert_nil abilities.melee_damage_percent
    assert_nil abilities.lifting
    refute abilities.bench_press_anomaly?
    assert_nil abilities.health_details
    assert_nil abilities.finger_precision
    assert_nil abilities.agility_details
    assert_nil abilities.sleep_recovery
    assert_nil abilities.enunciation_details
    assert_nil abilities.average_speech
    assert_nil domain.combat.movement_profile

    invalid = raw.merge('name' => nil)
    unvalidated = Fatal::Domain::Character.from(invalid, validate: false)
    assert_equal 'errors.invalid_name', assert_raises(Fatal::Error) { Fatal::Rules.validate!(unvalidated) }.key
    assert_equal 'errors.invalid_name', assert_raises(Fatal::Error) { Fatal::Rules.domain_for(unvalidated, validate: true) }.key

    effect = Fatal::Effects::Effect.new(id: 'buff', name: 'Buff', source_type: :spell, source_id: 's1', target: 'sub_ability.Strength', operation: :add, value: 5)
    clock = Fatal::Time::WorldClock.new(elapsed_rounds: 20)
    wired = Fatal::Domain::Character.from(raw, effects: [effect], world_clock: clock)
    assert_equal 105, wired.apply_effects(target: 'sub_ability.Strength', base_value: 100).total
    assert_equal 20, wired.world_clock.elapsed_rounds
    assert_equal raw, wired.to_h

    orig_gen = Fatal::Age.method(:generate_with_rolls)
    Fatal::Age.define_singleton_method(:generate_with_rolls) { |**| [{ 'years' => 10_001, 'lifespan_extension_percent' => 0, 'elf_forest_roll' => nil }, {}] }
    begin
      err = assert_raises(Fatal::Error) { Fatal::Rules::Generator.new(random: Random.new(1)).generate(name: 'Old', race: 'Human', gender: 'Male') }
      assert_equal 'errors.invalid_age', err.key
    ensure
      Fatal::Age.define_singleton_method(:generate_with_rolls, orig_gen)
    end
  end

  def test_legacy_versions_nested_symbol_keys_nonfinite_floats_age_bounds_and_extreme_anakim
    base = generated(seed: 33, race: 'Human', gender: 'Female')
    v1_fields = %w[version name race gender abilities temperament]
    v3_fields = v1_fields + %w[disposition body]
    v4_fields = v3_fields + %w[age]
    v5_fields = v4_fields + %w[skill_point_rolls]
    v10_fields = v5_fields + %w[skill_allocations social occupation vision_roll appearance]
    v20_fields = v10_fields + %w[hair_details eye_roll facial_feature racial_weapon occupation_weapon occupation_weapons occupation_percent_rolls piety occupation_specialties allergy_rolls]
    {
      1 => v1_fields,
      3 => v3_fields,
      4 => v4_fields,
      5 => v5_fields,
      10 => v10_fields,
      20 => v20_fields,
      Fatal::Persistence::SnapshotAdapter::CURRENT_VERSION => base.keys
    }.each do |version, keys|
      legacy = JSON.parse(JSON.generate(base.slice(*keys).merge('version' => version)))
      assert Fatal::Rules.validate!(legacy), "v#{version} should validate"
      assert_equal legacy, Fatal::Domain::Character.from(legacy).to_h
      %i[en ru].each { |loc| refute_empty Fatal::Sheet.render(legacy, locale: loc) }
    end

    bad_nested_rolls = JSON.parse(JSON.generate(base))
    bad_nested_rolls['ability_rolls']['Physique'] = bad_nested_rolls['ability_rolls']['Physique'].reject { |k, _| k == 'Strength' }.merge(Strength: Array.new(10, 50))
    assert_equal 'errors.invalid_abilities', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_nested_rolls) }.key

    bad_disp = JSON.parse(JSON.generate(base))
    bad_disp['disposition'] = { Ethicality: 50, 'Morality' => 50 }
    assert_equal 'errors.invalid_disposition', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_disp) }.key

    bad_body = JSON.parse(JSON.generate(base))
    bad_body['body'] = bad_body['body'].reject { |k, _| k == 'height_inches' }.merge(height_inches: 70)
    assert_equal 'errors.invalid_body', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_body) }.key

    bad_age_keys = JSON.parse(JSON.generate(base))
    bad_age_keys['age'] = bad_age_keys['age'].reject { |k, _| k == 'years' }.merge(years: 20)
    assert_equal 'errors.invalid_age', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_age_keys) }.key

    bad_override = base.merge('ability_override_history' => [{ after_attempt: 0, 'group' => 'Physique', 'previous' => 100, 'subability' => 'Strength', 'value' => 101 }])
    assert_equal 'errors.invalid_abilities', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_override) }.key

    bad_adv_occ = base.merge('advancement' => { 'level' => 2, 'occupations' => { farmer: 2 } })
    assert_equal 'errors.invalid_advancement', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_adv_occ) }.key

    [Float::NAN, Float::INFINITY, -Float::INFINITY].each do |nonfinite|
      bad_head = JSON.parse(JSON.generate(base))
      bad_head['body']['head_inches'] = nonfinite
      assert_equal 'errors.invalid_body', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_head) }.key

      bad_load = JSON.parse(JSON.generate(base))
      bad_load['carried_weight'] = nonfinite
      assert_equal 'errors.invalid_carried_weight', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad_load) }.key
    end

    [0, 17, 18, 10_000].each do |yrs|
      v4_age = base.slice(*v4_fields).merge('version' => 4, 'age' => base['age'].merge('years' => yrs))
      assert Fatal::Rules.validate!(v4_age), "age #{yrs} should validate"
    end
    over_age = base.slice(*v4_fields).merge('version' => 4, 'age' => base['age'].merge('years' => 10_001))
    assert_equal 'errors.invalid_age', assert_raises(Fatal::Error) { Fatal::Rules.validate!(over_age) }.key

    [0, -10].each do |wt|
      neg_wt = JSON.parse(JSON.generate(base))
      neg_wt['body']['weight_pounds'] = wt
      assert Fatal::Rules.validate!(neg_wt)
      domain = Fatal::Domain::Character.from(neg_wt)
      assert domain.anatomy.nonpositive_weight?
      assert_nil domain.anatomy.bmi
    end

    [[21, 25, 37, 62, 73, 81, 82, 84, 88, 92], [95]].each do |trait_set|
      anakim = generated(seed: 11, race: 'Anakim', gender: 'Female')
      anakim['version'] = 31
      anakim['anakim_traits'] = trait_set
      %w[anakim_trait_details anakim_physical_traits anakim_misc_traits anakim_eye_traits anakim_social_traits
         anakim_skill_traits anakim_natural_weapon_traits anakim_appearance_traits anakim_wisdom_traits].each { |k| anakim.delete(k) }
      assert Fatal::Rules.validate!(anakim)
      a_dom = Fatal::Domain::Character.from(anakim)
      if trait_set.include?(82)
        refute a_dom.abilities.ability_resolved?('Wisdom')
        refute a_dom.abilities.ability_resolved?('Facial')
        assert_nil a_dom.abilities.enunciation_details if !a_dom.abilities.ability_resolved?('Enunciation')
      end
      %i[en ru].each { |loc| refute_empty Fatal::Sheet.render(anakim, locale: loc) }
    end
  end

  def test_all_ru_specialties_extreme_scores_unknown_age_adult_gating_and_rule_settings_isolation
    cases = [
      ['Troll, Hill', nil, 'weapon_specific', 'Claws', 'Когти'],
      ['Elf, Light', nil, 'musical_instrument', 'Singing', 'Пение'],
      ['Human', 'butcher', 'weapon_specific', 'Cleaver', 'Тесак'],
      ['Human', 'carpenter', 'weapon_specific', 'Knife', 'Нож'],
      ['Human', 'hewer', 'weapon_specific', 'Shovel', 'Лопата'],
      ['Human', 'miner', 'weapon_specific', 'Pick', 'Кирка'],
      ['Human', 'public_executioner', 'weapon_specific', 'Berdeesh', 'Бердыш'],
      ['Human', 'doctor', 'weapon_specific', 'Scissors', 'Ножницы'],
      ['Human', 'doctor', 'weapon_specific', 'Speculum', 'Зеркало для осмотра'],
      ['Human', 'doctor', 'weapon_specific', 'Razor', 'Бритва'],
      ['Human', 'doctor', 'weapon_specific', 'Scalpel', 'Скальпель'],
      ['Human', 'doctor', 'weapon_specific', 'Needle', 'Игла'],
      ['Human', 'doctor', 'weapon_specific', 'Lancet', 'Ланцет']
    ]
    cases.each do |race, occ_id, skill_id, en_label, ru_label|
      char = generated(seed: 14, race: race, gender: 'Male')
      char['age']['years'] = race == 'Elf, Light' ? 200 : 25
      char['skill_point_rolls'] = Array.new(char['age']['years'], 1)
      char['occupation_percent_rolls'] = Array.new(char['age']['years'], 50)
      row = Fatal::Social.row(race: race, roll: 40, birth_status: 'legitimate')
      char['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => Array.new(row[1], 1), 'birthplace_roll' => 1) if row
      char['occupation'] = Fatal::Occupation.generate(char, random: Random.new(1))
      char = Fatal::Occupation.override(char, occ_id) if occ_id
      dom = Fatal::Domain::Character.from(char)
      en_entry = dom.skills.build_invested_entries(locale: :en).find { |e| e.id == skill_id && e.specialization == en_label }
      ru_entry = dom.skills.build_invested_entries(locale: :ru).find { |e| e.id == skill_id && e.specialization == ru_label }
      refute_nil en_entry, "#{race}/#{occ_id}/#{en_label}"
      refute_nil ru_entry, "#{race}/#{occ_id}/#{ru_label}"
      assert_equal en_entry.racial_bonus, ru_entry.racial_bonus
      assert_equal en_entry.occupational_points, ru_entry.occupational_points
      assert_equal en_entry.total_points, ru_entry.total_points
      if en_entry.total_modifier.nil?
        assert_nil ru_entry.total_modifier
      else
        assert_equal en_entry.total_modifier, ru_entry.total_modifier
      end
      assert_equal en_entry.requirements, ru_entry.requirements
    end

    assert Fatal::Strength.bench_press_anomaly?(871)
    assert Fatal::Strength.bench_press_anomaly?(876)
    refute Fatal::Strength.bench_press_anomaly?(870)
    assert_nil Fatal::Strength.bench_press(0)
    assert_nil Fatal::Strength.bench_press(1201)
    assert_nil Fatal::SkillModifier.for(0)
    assert_nil Fatal::SkillModifier.for(1201, strength: true)
    assert_nil Fatal::Movement.sprint(physical_fitness: 0, height_inches: 70)
    assert_nil Fatal::Movement.sprint(physical_fitness: 301, height_inches: 70)

    adult = generated(seed: 20, race: 'Human', gender: 'Female')
    adult['age']['years'] = 25
    adult['skill_point_rolls'] = Array.new(25, 1)
    adult['occupation_percent_rolls'] = Array.new(25, 50)
    a_row = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    adult['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => Array.new(a_row[1], 1), 'birthplace_roll' => 1)
    adult['occupation'] = Fatal::Occupation.generate(adult, random: Random.new(1))
    adult = Fatal::Occupation.override(adult, 'sorcerer')
    adult = Fatal::MagicPoints.set_level(adult, level: 1, random: Random.new(1))
    adult_spell = Fatal::SpellBook.catalog.find { |s| s['adult'] }
    adult = Fatal::SpellBook.replace(adult, entries: [{ 'name' => adult_spell['name'], 'discipline' => adult_spell['discipline'], 'level' => adult_spell['level'] }])
    adult = Fatal::MentalIllnesses.add(adult, random: Random.new(3))
    adult_only_id, adult_only_spec = Fatal::Phobias.catalog.find { |_id, s| s['adult'] && !s['out_of_scope'] }
    adult['phobias'] = [{ 'primary' => { 'roll' => adult_only_spec['roll'], 'id' => adult_only_id, 'history' => [adult_only_spec['roll']], 'source_page' => adult_only_spec['source_page'] }, 'extra_count' => 0, 'extras' => [] }]

    unknown_age = adult.reject { |k, _| %w[age age_rolls skill_point_rolls skill_allocations skill_learning occupation_percent_rolls occupation occupation_override occupation_source racial_occupation_roll].include?(k) }.merge('version' => 3)
    assert Fatal::Rules.validate!(unknown_age)
    unknown_dom = Fatal::Domain::Character.from(unknown_age)
    refute unknown_dom.adult?
    assert_nil unknown_dom.anatomy.sexual_measurements
    assert_nil unknown_dom.anatomy.cup_size
    assert_nil unknown_dom.anatomy.chest_measurements
    assert_nil unknown_dom.anatomy.vaginal_circumference
    assert_nil unknown_dom.anatomy.anal_measurements
    assert_nil unknown_dom.anatomy.hymen_resistance
    assert_nil unknown_dom.life_path.sexuality
    assert_nil unknown_dom.life_path.debauchery
    assert_nil unknown_dom.life_path.mental_illnesses
    unknown_sheet = Fatal::Sheet.render(unknown_age, locale: :en)
    [adult_spell['name'], adult_only_spec.fetch('name'), 'Vaginal depth', 'Areola diameter', 'Hymen resistance', 'Anal depth', 'Cup size', 'Debauchery', 'MENTAL ILLNESSES', 'Sexual Adeptness', 'Seduction'].each do |term|
      refute_includes unknown_sheet, term
    end

    orig_racial = Fatal::RacialOccupation.method(:result)
    Fatal::RacialOccupation.define_singleton_method(:result) { |**| 'whore' }
    begin
      minor_occ = JSON.parse(JSON.generate(adult))
      minor_occ['age']['years'] = 10
      minor_occ['skill_point_rolls'] = Array.new(10, 1)
      minor_occ['occupation_percent_rolls'] = Array.new(10, 50)
      minor_occ['occupation_override'] = nil
      minor_occ.delete('occupation_override')
      minor_occ['occupation'] = Fatal::Occupation.generate(minor_occ, random: Random.new(1))
      minor_occ['occupation_source'] = 'racial'
      minor_occ_sheet = Fatal::Sheet.render(minor_occ, locale: :en)
      refute_includes minor_occ_sheet, 'Whore'
      refute_includes minor_occ_sheet, 'Racial occupation roll'
    ensure
      Fatal::RacialOccupation.define_singleton_method(:result, orig_racial)
    end

    before_json = JSON.generate(adult)
    settings = Fatal::Core::RuleSettings.new(falling_human_terminal: :example_8d20, coin_weight_policy: :eighth_ounce_128_per_lb, calendar_month_days: :fixed_28)
    rendered_override = Fatal::Sheet.render(adult, locale: :en, rule_settings: settings)
    assert_includes rendered_override, 'falling_human_terminal=example_8d20'
    assert_includes rendered_override, 'coin_weight_policy=eighth_ounce_128_per_lb'
    assert_includes rendered_override, 'calendar_month_days=fixed_28'
    assert_equal before_json, JSON.generate(adult)
  end
end
