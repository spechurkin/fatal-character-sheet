# frozen_string_literal: true
# pattern: Functional Core

require 'set'

module Fatal
  module Persistence
    CharacterSnapshot = Data.define(:schema_version, :raw_data, :raw_object_id, :raw_hash_code, :capabilities, :rolls, :choices, :overrides) do
      def name
        raw_data.fetch('name')
      end

      def race
        raw_data.fetch('race')
      end

      def gender
        raw_data.fetch('gender')
      end

      def male?
        gender == 'Male'
      end

      def supports?(capability)
        capabilities.include?(capability)
      end

      def roll(key)
        rolls[key]
      end

      def choice(key, default = nil)
        choices.fetch(key, default)
      end

      def matches_raw?(candidate)
        return true if raw_data.equal?(candidate)

        candidate.is_a?(Hash) && raw_object_id == candidate.object_id && raw_hash_code == candidate.hash && raw_data == candidate
      end

      def to_h
        SnapshotAdapter.deep_dup(raw_data)
      end
    end

    module SnapshotAdapter
      CURRENT_VERSION = 37

      STRICT_VERSION_CAPABILITIES = { disposition: 2, body: 3, age: 4, skill_point_rolls: 5, skill_allocations: 6, social: 7, occupation: 8, vision: 9, appearance: 10, hair_details: 11, eye_roll: 12, facial_feature: 13, piety: 18, allergies: 20, body_features: 29, tongue_roll: 30, anakim_traits: 31, anakim_trait_details: 32, anakim_physical_traits: 33, anakim_misc_traits: 34, anakim_eye_traits: 35, anakim_social_traits: 36, speech_variant: 37
      }.freeze

      BACKFILLABLE_CAPABILITIES = { racial_weapon: [14, 'racial_weapon'], occupation_weapon: [15, 'occupation_weapon'], occupation_weapons: [16, 'occupation_weapons'], occupation_percent_rolls: [17, 'occupation_percent_rolls'], occupation_specialties: [19, 'occupation_specialties'], allergy_species: [21, 'allergy_species'], head_face_percent: [22, 'head_face_percent'], native_language: [23, 'native_language'], racial_hurl_weapon: [24, 'racial_hurl_weapon'], weapon_attack_types: [25, 'weapon_attack_types'], weapon_general_types: [26, 'weapon_general_types'], racial_occupation_roll: [27, 'racial_occupation_roll'], occupation_source: [28, 'occupation_source']
      }.freeze

      OPTIONAL_KEY_CAPABILITIES = { ability_rolls: 'ability_rolls', age_rolls: 'age_rolls', body_rolls: 'body_rolls', skill_learning: 'skill_learning', occupation_override: 'occupation_override', druid_written_languages: 'druid_written_languages', magic_points: 'magic_points', sorcery: 'sorcery', mage_magic: 'mage_magic', known_spells: 'known_spells', wizard_advancement: 'wizard_advancement', mage_learning: 'mage_learning', druid_magic: 'druid_magic', druid_advancement: 'druid_advancement', hierophant_advancement: 'hierophant_advancement', chancellor_advancement: 'chancellor_advancement', chaos_requirements: 'chaos_requirements', inventory: 'inventory', carried_weight: 'carried_weight', purse: 'purse', advancement: 'advancement', sexuality: 'sexuality', cup_size_data: 'cup_size_data', debauchery: 'debauchery', sexual_measurements: 'sexual_measurements', vaginal_circumference: 'vaginal_circumference', anal_measurements: 'anal_measurements', hymen_resistance_rolls: 'hymen_resistance_rolls', chest_measurements: 'chest_measurements', marital_status: 'marital_status', mental_illnesses: 'mental_illnesses', phobias: 'phobias', diseases: 'diseases', racial_hatred: 'racial_hatred', low_intellect_strength: 'low_intellect_strength'
      }.freeze

      ROLL_KEY_MAP = { abilities: 'abilities', ability_rolls: 'ability_rolls', disposition: 'disposition', temperament: 'temperament', body: 'body', body_rolls: 'body_rolls', body_foot_roll: 'body_foot_roll', age: 'age', age_rolls: 'age_rolls', race_roll: 'race_roll', gender_roll: 'gender_roll', skill_point_rolls: 'skill_point_rolls', social: 'social', vision_roll: 'vision_roll', appearance: 'appearance', hair_details: 'hair_details', eye_roll: 'eye_roll', facial_feature: 'facial_feature', occupation_percent_rolls: 'occupation_percent_rolls', piety: 'piety', allergy_rolls: 'allergy_rolls', racial_occupation_roll: 'racial_occupation_roll', body_features: 'body_features', tongue_roll: 'tongue_roll', anakim_traits: 'anakim_traits', anakim_trait_details: 'anakim_trait_details', anakim_physical_traits: 'anakim_physical_traits', anakim_misc_traits: 'anakim_misc_traits', anakim_eye_traits: 'anakim_eye_traits', anakim_social_traits: 'anakim_social_traits', anakim_skill_traits: 'anakim_skill_traits', anakim_natural_weapon_traits: 'anakim_natural_weapon_traits', anakim_appearance_traits: 'anakim_appearance_traits', anakim_wisdom_traits: 'anakim_wisdom_traits', anakim_head_bpp_backfill: 'anakim_head_bpp_backfill', anakim_social_backfill: 'anakim_social_backfill', anakim_eye_backfill: 'anakim_eye_backfill', anakim_misc_backfill: 'anakim_misc_backfill', speech_variant: 'speech_variant', sense_rolls: 'sense_rolls', alternative_ability_attempts: 'alternative_ability_attempts', sexuality: 'sexuality', cup_size_data: 'cup_size_data', debauchery: 'debauchery', sexual_measurements: 'sexual_measurements', vaginal_circumference: 'vaginal_circumference', anal_measurements: 'anal_measurements', hymen_resistance_rolls: 'hymen_resistance_rolls', chest_measurements: 'chest_measurements', marital_status: 'marital_status', mental_illnesses: 'mental_illnesses', mental_temperament_rolls: 'mental_temperament_rolls', mental_anorexia_rolls: 'mental_anorexia_rolls', phobias: 'phobias', diseases: 'diseases', racial_hatred: 'racial_hatred', low_intellect_strength: 'low_intellect_strength', initiative_checks: 'initiative_checks', attack_checks: 'attack_checks', natural_healing: 'natural_healing'
      }.freeze

      CHOICE_KEY_MAP = { name_roll_history: 'name_roll_history', character_details: 'character_details', age_choice: 'age_choice', hair_type_choice: 'hair_type_choice', body_choices: 'body_choices', agility_order: 'agility_order', leg_agility_stacking: 'leg_agility_stacking', wounds: 'wounds', game_time: 'game_time', silence_rule: 'silence_rule', skill_allocations: 'skill_allocations', skill_learning: 'skill_learning', skill_practice: 'skill_practice', occupation: 'occupation', occupation_override: 'occupation_override', occupation_source: 'occupation_source', occupation_bonus_rulings: 'occupation_bonus_rulings', occupation_artist_skill: 'occupation_artist_skill', occupation_artist_specialization: 'occupation_artist_specialization', occupation_quota_rounding: 'occupation_quota_rounding', chancellor_priesthood: 'chancellor_priesthood', gladiator_culture: 'gladiator_culture', racial_weapon: 'racial_weapon', racial_hurl_weapon: 'racial_hurl_weapon', occupation_weapon: 'occupation_weapon', occupation_weapons: 'occupation_weapons', occupation_specialties: 'occupation_specialties', allergy_species: 'allergy_species', head_face_percent: 'head_face_percent', native_language: 'native_language', druid_written_languages: 'druid_written_languages', weapon_attack_types: 'weapon_attack_types', weapon_general_types: 'weapon_general_types', ability_override_history: 'ability_override_history', inventory: 'inventory', carried_weight: 'carried_weight', purse: 'purse', advancement: 'advancement', magic_points: 'magic_points', sorcery: 'sorcery', mage_magic: 'mage_magic', known_spells: 'known_spells', wizard_advancement: 'wizard_advancement', mage_learning: 'mage_learning', druid_magic: 'druid_magic', druid_advancement: 'druid_advancement', hierophant_advancement: 'hierophant_advancement', chancellor_advancement: 'chancellor_advancement', chaos_requirements: 'chaos_requirements'
      }.freeze

      def self.deep_freeze(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), copy|
            copy[deep_freeze(k)] = deep_freeze(v)
          end.freeze
        when Array
          value.map { |item| deep_freeze(item) }.freeze
        when String
          value.frozen? ? value : value.dup.freeze
        else
          value
        end
      end

      def self.deep_dup(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), copy|
            copy[deep_dup(k)] = deep_dup(v)
          end
        when Array
          value.map { |item| deep_dup(item) }
        when String
          value.dup
        else
          value
        end
      end

      def self.capabilities_for(raw)
        version = raw.fetch('version')
        caps = Set.new([:abilities, :temperament])
        STRICT_VERSION_CAPABILITIES.each do |cap, min_version|
          caps << cap if version >= min_version
        end
        BACKFILLABLE_CAPABILITIES.each do |cap, (min_version, key)|
          caps << cap if version >= min_version || raw.key?(key)
        end
        OPTIONAL_KEY_CAPABILITIES.each do |cap, key|
          caps << cap if raw.key?(key)
        end
        caps.freeze
      end

      def self.from_hash(raw, validate: true, overrides: [].freeze)
        validate!(raw) if validate
        frozen_raw = deep_freeze(raw)
        rolls = ROLL_KEY_MAP.each_with_object({}) do |(sym, str), acc|
          acc[sym] = frozen_raw[str] if frozen_raw.key?(str)
        end.freeze
        choices = CHOICE_KEY_MAP.each_with_object({}) do |(sym, str), acc|
          acc[sym] = frozen_raw[str] if frozen_raw.key?(str)
        end.freeze
        CharacterSnapshot.new(schema_version: frozen_raw.fetch('version'), raw_data: frozen_raw, raw_object_id: raw.object_id, raw_hash_code: raw.hash, capabilities: capabilities_for(frozen_raw), rolls: rolls, choices: choices, overrides: deep_freeze(overrides)
        )
      end

      def self.validate!(character)
        unless character.is_a?(Hash) && (1..CURRENT_VERSION).include?(character['version'])
          raise Error.new('errors.unsupported_format')
        end
        raise Error.new('errors.invalid_name') unless character['name'].is_a?(String)
        raise Error.new('errors.unknown_race') unless Rules::RACES.any? { |race| race.first == character['race'] }
        raise Error.new('errors.unknown_gender') unless %w[Male Female].include?(character['gender'])

        validate_core_scores!(character)
        validate_versioned_fields!(character)
        validate_optional_subsystems!(character)
        character
      end

      def self.sorted_string_keys?(hash, expected)
        hash.is_a?(Hash) && hash.keys.all?(String) && hash.keys.sort == expected
      end

      def self.validate_core_scores!(character)
        abilities = character['abilities']
        unless sorted_string_keys?(abilities, Rules::ABILITIES.keys.sort)
          raise Error.new('errors.invalid_abilities')
        end
        Rules::ABILITIES.each do |ability, names|
          scores = abilities[ability]
          valid = sorted_string_keys?(scores, names.sort) && scores.values.all? { |score| score.is_a?(Integer) && (1..199).cover?(score) }
          raise Error.new('errors.invalid_ability', ability: ability) unless valid
        end
        if character.key?('ability_rolls')
          rolls = character['ability_rolls']
          valid = sorted_string_keys?(rolls, Rules::ABILITIES.keys.sort) && Rules::ABILITIES.all? do |group, names|
            values = rolls[group]
            sorted_string_keys?(values, names.sort) && values.values.all? do |dice|
              dice.is_a?(Array) && dice.length == 10 && dice.all? { |die| die.is_a?(Integer) && (1..100).cover?(die) }
            end
          end
          raise Error.new('errors.invalid_abilities') unless valid
        end
        temperament = character['temperament']
        valid_temp = sorted_string_keys?(temperament, Rules::TEMPERAMENTS.sort) && temperament.values.all? { |score| score.is_a?(Integer) && (1..100).cover?(score) }
        raise Error.new('errors.invalid_temperament') unless valid_temp
      end

      def self.validate_versioned_fields!(character)
        v = character['version']
        if v >= 2
          disposition = character['disposition']
          valid = sorted_string_keys?(disposition, %w[Ethicality Morality].sort) && disposition.values.all? { |score| score.is_a?(Integer) && (1..100).cover?(score) }
          raise Error.new('errors.invalid_disposition') unless valid
        end
        if v >= 3
          body = character['body']
          valid = sorted_string_keys?(body, %w[foot_inches handedness head_inches height_inches weight_pounds].sort) && body['height_inches'].is_a?(Integer) && body['height_inches'].positive? && body['weight_pounds'].is_a?(Integer) && body['head_inches'].is_a?(Numeric) && body['head_inches'].finite? && body['head_inches'].positive? && body['foot_inches'].is_a?(Array) && body['foot_inches'].size == 2 && body['foot_inches'].all? { |n| n.is_a?(Integer) && n.positive? } && body['foot_inches'][1] == body['foot_inches'][0] + 1 && %w[left right].include?(body['handedness'])
          raise Error.new('errors.invalid_body') unless valid
        end
        if v >= 4
          age = character['age']
          valid = sorted_string_keys?(age, %w[elf_forest_roll lifespan_extension_percent years]) && age['years'].is_a?(Integer) && (0..10_000).cover?(age['years']) && age['lifespan_extension_percent'].is_a?(Integer) && (character['gender'] == 'Male' ? age['lifespan_extension_percent'] == 0 : (1..10).cover?(age['lifespan_extension_percent'])) && (character['race'].start_with?('Elf, ') ? (age['elf_forest_roll'].is_a?(Integer) && (1..8).cover?(age['elf_forest_roll'])) : age['elf_forest_roll'].nil?)
          raise Error.new('errors.invalid_age') unless valid
        end
        if v >= 5 && !SkillPoints.valid?(character['skill_point_rolls'], race: character['race'], age: character['age'])
          raise Error.new('errors.invalid_skill_points')
        end
        if v >= 6 && !SkillLedger.valid?(character)
          raise Error.new('errors.invalid_skill_allocation')
        end
        if v >= 7 && !Social.valid?(character['social'], race: character['race'])
          raise Error.new('errors.invalid_social')
        end
        if v >= 8 && !Occupation.valid?(character['occupation'], character: character)
          raise Error.new('errors.invalid_occupation')
        end
        if v >= 9 && !(character['vision_roll'].is_a?(Integer) && (1..100).cover?(character['vision_roll']))
          raise Error.new('errors.invalid_vision')
        end
        if v >= 10 && !Appearance.valid?(character['appearance'])
          raise Error.new('errors.invalid_appearance')
        end
        if v >= 11 && !Appearance.valid_hair_details?(character['hair_details'])
          raise Error.new('errors.invalid_hair_details')
        end
        if v >= 12 && !(character['eye_roll'].is_a?(Integer) && (1..100).cover?(character['eye_roll']))
          raise Error.new('errors.invalid_eye_roll')
        end
        if v >= 13 && !FacialFeature.valid?(character['facial_feature'])
          raise Error.new('errors.invalid_facial_feature')
        end
        if (v >= 14 && !character.key?('racial_weapon')) || !RacialSkills.valid_weapon_choice?(character)
          raise Error.new('errors.invalid_racial_weapon')
        end
        if (v >= 15 && !character.key?('occupation_weapon')) || !OccupationSkills.valid_weapon_choice?(character)
          raise Error.new('errors.invalid_occupation_weapon')
        end
        if (v >= 16 && !character.key?('occupation_weapons')) || !OccupationSkills.valid_weapon_choices?(character)
          raise Error.new('errors.invalid_occupation_weapon')
        end
        if v >= 17 || character.key?('occupation_percent_rolls')
          rolls = character['occupation_percent_rolls']
          valid = rolls.is_a?(Array) && rolls.length <= 10_000 && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
          raise Error.new('errors.invalid_occupation_percent_rolls') unless valid
        end
        if v >= 18 && !Piety.valid?(character['piety'])
          raise Error.new('errors.invalid_piety')
        end
        if (v >= 19 && !character.key?('occupation_specialties')) || !OccupationSkills.valid_specialties?(character)
          raise Error.new('errors.invalid_occupation_specialties')
        end
        if v >= 20 && !Allergies.valid?(character['allergy_rolls'])
          raise Error.new('errors.invalid_allergies')
        end
        if (v >= 21 && !character.key?('allergy_species')) || !Allergies.valid_species?(character)
          raise Error.new('errors.invalid_allergy_species')
        end
        percent = character['head_face_percent']
        if (v >= 22 && !character.key?('head_face_percent')) || !(percent.nil? || (v >= 3 && percent.is_a?(Integer) && (1..100).cover?(percent)))
          raise Error.new('errors.invalid_head_face_proportion')
        end
        if (v >= 23 && !character.key?('native_language')) || !Languages.valid_native?(character)
          raise Error.new('errors.invalid_native_language')
        end
        if (v >= 24 && !character.key?('racial_hurl_weapon')) || !RacialSkills.valid_hurl_weapon?(character)
          raise Error.new('errors.invalid_racial_weapon')
        end
        if (v >= 25 && !character.key?('weapon_attack_types')) || !WeaponTraining.valid_attack_types?(character)
          raise Error.new('errors.invalid_weapon_attack_type')
        end
        if (v >= 26 && !character.key?('weapon_general_types')) || !WeaponTraining.valid_general_types?(character)
          raise Error.new('errors.invalid_weapon_general_type')
        end
        if (v >= 27 && !character.key?('racial_occupation_roll')) || (character.key?('racial_occupation_roll') && !RacialOccupation.valid?(race: character['race'], roll: character['racial_occupation_roll']))
          raise Error.new('errors.invalid_racial_occupation')
        end
        if (v >= 28 && !character.key?('occupation_source')) || !Occupation.valid_source?(character)
          raise Error.new('errors.invalid_occupation_source')
        end
        if v >= 29 && !BodyFeature.valid?(character['body_features'])
          raise Error.new('errors.invalid_body_features')
        end
        if v >= 30 && !(character['tongue_roll'].is_a?(Integer) && (1..100).cover?(character['tongue_roll']))
          raise Error.new('errors.invalid_tongue_roll')
        end
        validate_anakim_fields!(character, v)
        if v >= 37 && !(character['speech_variant'].is_a?(Integer) && (1..2).cover?(character['speech_variant']))
          raise Error.new('errors.invalid_speech_variant')
        end
      end

      def self.validate_anakim_fields!(character, version)
        if version >= 31 && !AnakimTraits.valid?(race: character['race'], rolls: character['anakim_traits'])
          raise Error.new('errors.invalid_anakim_traits')
        end
        if version >= 32 && !AnakimTraits.valid_details?(character['anakim_traits'], character['anakim_trait_details'])
          raise Error.new('errors.invalid_anakim_traits')
        end
        if version >= 33 && !AnakimTraits.valid_physical?(character['anakim_traits'], character['anakim_physical_traits'])
          raise Error.new('errors.invalid_anakim_traits')
        end
        if version >= 34 && !AnakimTraits.valid_misc?(character['anakim_traits'], character['anakim_misc_traits'], gender: character['gender'])
          raise Error.new('errors.invalid_anakim_traits')
        end
        if version >= 35 && !AnakimTraits.valid_eyes?(character['anakim_traits'], character['anakim_eye_traits'])
          raise Error.new('errors.invalid_anakim_traits')
        end
        if version >= 36 && !AnakimTraits.valid_social?(character['anakim_traits'], character['anakim_social_traits'])
          raise Error.new('errors.invalid_anakim_traits')
        end
      end

      def self.validate_optional_subsystems!(character)
        if character.key?('name_roll_history') && !Names.valid_history?(character['name_roll_history'])
          raise Error.new('errors.invalid_name_roll')
        end
        if character.key?('race_roll') && Rules.race_for_roll(character['race_roll']) != character['race']
          raise Error.new('errors.invalid_race_roll')
        end
        if character.key?('gender_roll') && Rules.gender_for_roll(character['race'], character['gender_roll']) != character['gender']
          raise Error.new('errors.invalid_gender_roll')
        end
        if character.key?('occupation_override') && !Occupation.valid_override?(character)
          raise Error.new('errors.invalid_occupation')
        end
        if character.key?('character_details') && !CharacterDetails.valid?(character['character_details'])
          raise Error.new('errors.invalid_character_details')
        end
        if character.key?('initiative_checks') && !Initiative.valid?(character['initiative_checks'])
          raise Error.new('errors.invalid_initiative')
        end
        if character.key?('anakim_skill_traits') && !AnakimTraits.valid_skill_traits?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_natural_weapon_traits') && !AnakimTraits.valid_natural_weapons?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_appearance_traits') && !AnakimTraits.valid_appearance?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_wisdom_traits') && !AnakimTraits.valid_wisdom?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_head_bpp_backfill') && !AnakimTraits.valid_head_bpp_backfill?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_social_backfill') && !AnakimTraits.valid_social_backfill?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_eye_backfill') && !AnakimTraits.valid_eye_backfill?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('anakim_misc_backfill') && !AnakimTraits.valid_misc_backfill?(character)
          raise Error.new('errors.invalid_anakim_traits')
        end
        if character.key?('leg_agility_stacking') && !Wounds::AGILITY_STACKING.include?(character['leg_agility_stacking'])
          raise Error.new('errors.invalid_agility_stacking')
        end
        if character.key?('agility_order') && !Movement.valid_agility_order?(character['agility_order'])
          raise Error.new('errors.invalid_agility_order')
        end
        if character.key?('attack_checks') && !AttackCheck.valid_history?(character['attack_checks'])
          raise Error.new('errors.invalid_attack_check')
        end
        if character.key?('wounds') && (!Wounds.valid?(character['wounds']) || !Wounds.valid_links?(character))
          raise Error.new('errors.invalid_wounds')
        end
        if character.key?('natural_healing') && !Wounds.valid_healing?(character)
          raise Error.new('errors.invalid_healing')
        end
        if character.key?('game_time') && !GameTime.valid?(character)
          raise Error.new('errors.invalid_game_time')
        end
        if character.key?('silence_rule') && !SkillDefinition::SILENCE_RULES.include?(character['silence_rule'])
          raise Error.new('errors.invalid_skill_learning')
        end
        if character.key?('age_choice') && !(character['age_choice'].is_a?(Integer) && (0..10_000).cover?(character['age_choice']))
          raise Error.new('errors.invalid_age')
        end
        if character['age_rolls'].is_a?(Hash) && character['age_rolls']['source'] == 'chosen' && !character.key?('age_choice')
          raise Error.new('errors.invalid_age')
        end
        if character.key?('age_rolls') && !Age.valid_rolls?(character['age_rolls'])
          raise Error.new('errors.invalid_age')
        end
        if character.key?('hair_type_choice') && !(character['version'] >= 11 && Appearance::TYPES.any? { |_, id, *_| id == character['hair_type_choice'] })
          raise Error.new('errors.invalid_appearance')
        end
        if character.key?('body_foot_roll') && (!character['body'].is_a?(Hash) || !Body.valid_foot_backfill?(character))
          raise Error.new('errors.invalid_body_choice')
        end
        if character.key?('body_choices') && (!character['body'].is_a?(Hash) || !Body.valid_choices?(character, character['body_choices']))
          raise Error.new('errors.invalid_body_choice')
        end
        if character.key?('body_rolls') && !Body.valid_rolls?(character['body_rolls'])
          raise Error.new('errors.invalid_body')
        end
        if character.key?('sense_rolls') && !Senses.valid?(character['sense_rolls'])
          raise Error.new('errors.invalid_skill_allocation')
        end
        if character.key?('occupation_bonus_rulings') && !OccupationSkills.valid_bonus_rulings?(character['occupation_bonus_rulings'])
          raise Error.new('errors.invalid_occupation')
        end
        unless OccupationSkills.valid_artist_data?(character)
          raise Error.new('errors.invalid_occupation')
        end
        rounding = character['occupation_quota_rounding']
        if !rounding.nil? && !SkillLedger::QUOTA_ROUNDING.include?(rounding)
          raise Error.new('errors.invalid_skill_allocation')
        end
        if character.key?('chancellor_priesthood') && !OccupationRequirements.valid_chancellor_priesthood?(character['chancellor_priesthood'])
          raise Error.new('errors.invalid_occupation')
        end
        culture = character['gladiator_culture']
        if !culture.nil? && !OccupationRequirements::GLADIATOR_CULTURES.include?(culture)
          raise Error.new('errors.invalid_occupation')
        end
        if character.key?('mental_illnesses') && !MentalIllnesses.valid?(character['mental_illnesses'])
          raise Error.new('errors.invalid_mental_illness')
        end
        if character.key?('phobias') && !Phobias.valid?(character['phobias'])
          raise Error.new('errors.invalid_phobia')
        end
        if character.key?('diseases') && !Diseases.valid?(character['diseases'])
          raise Error.new('errors.invalid_disease')
        end
        if character.key?('advancement') && !valid_advancement?(character['advancement'])
          raise Error.new('errors.invalid_advancement')
        end
        if character.key?('racial_hatred') && !valid_racial_hatred?(character['racial_hatred'])
          raise Error.new('errors.invalid_racial_hatred')
        end
        if character.key?('low_intellect_strength') && !valid_low_intellect_strength?(character['low_intellect_strength'])
          raise Error.new('errors.invalid_low_intellect_strength')
        end
        if character.key?('purse') && !Currency.valid_purse?(character['purse'])
          raise Error.new('errors.invalid_currency')
        end
        if character.key?('alternative_ability_attempts') && !AlternativeAbilities.valid?(character)
          raise Error.new('errors.invalid_alternative_ability')
        end
        if character.key?('ability_override_history')
          history = character['ability_override_history']
          limit = character.fetch('alternative_ability_attempts', []).length
          valid = history.is_a?(Array) && history.all? do |entry|
            sorted_string_keys?(entry, %w[after_attempt group previous subability value]) && Rules::ABILITIES.fetch(entry['group'], []).include?(entry['subability']) && %w[previous value].all? { |key| entry[key].is_a?(Integer) && (1..199).cover?(entry[key]) } && entry['after_attempt'].is_a?(Integer) && (0..limit).cover?(entry['after_attempt'])
          end
          raise Error.new('errors.invalid_abilities') unless valid
        end
        if character.key?('mental_temperament_rolls') && !MentalIllnesses.valid_temperament_rolls?(character)
          raise Error.new('errors.invalid_mental_illness')
        end
        if character.key?('mental_anorexia_rolls') && !MentalIllnesses.valid_anorexia_rolls?(character)
          raise Error.new('errors.invalid_mental_illness')
        end
        if character.key?('marital_status') && !MaritalStatus.valid?(character['marital_status'])
          raise Error.new('errors.invalid_marital_status')
        end
        if character.key?('chest_measurements') && !ChestMeasurements.valid?(character['chest_measurements'])
          raise Error.new('errors.invalid_chest_measurements')
        end
        if character.key?('hymen_resistance_rolls') && !HymenResistance.valid?(character['hymen_resistance_rolls'])
          raise Error.new('errors.invalid_hymen_resistance')
        end
        if character.key?('anal_measurements') && !AnalMeasurements.valid?(character['anal_measurements'])
          raise Error.new('errors.invalid_anal_measurements')
        end
        if character.key?('vaginal_circumference') && !VaginalCircumference.valid?(character['vaginal_circumference'])
          raise Error.new('errors.invalid_vaginal_circumference')
        end
        if character.key?('sexual_measurements') && !SexualMeasurements.valid?(character['sexual_measurements'])
          raise Error.new('errors.invalid_sexual_measurements')
        end
        if character.key?('debauchery') && !Debauchery.valid?(character['debauchery'])
          raise Error.new('errors.invalid_debauchery')
        end
        if character.key?('cup_size_data') && !CupSize.valid?(character['cup_size_data'])
          raise Error.new('errors.invalid_cup_size')
        end
        if character.key?('sexuality') && !Sexuality.valid?(character['sexuality'])
          raise Error.new('errors.invalid_sexuality')
        end
        if character.key?('druid_written_languages') && !Languages.valid_druid_written?(character['druid_written_languages'])
          raise Error.new('errors.invalid_druid_languages')
        end
        if character.key?('magic_points') && !MagicPoints.valid?(character['magic_points'])
          raise Error.new('errors.invalid_magic_points')
        end
        if character.key?('sorcery') && !Sorcery.valid?(character['sorcery'])
          raise Error.new('errors.invalid_sorcery')
        end
        if character.key?('mage_magic') && !MageMagic.valid?(character['mage_magic'])
          raise Error.new('errors.invalid_mage_magic')
        end
        if character.key?('known_spells') && !SpellBook.valid?(character['known_spells'])
          raise Error.new('errors.invalid_spell_book')
        end
        if character.key?('wizard_advancement') && !WizardAdvancement.valid?(character['wizard_advancement'])
          raise Error.new('errors.invalid_wizard_advancement')
        end
        if character.key?('mage_learning') && !MageLearning.valid?(character['mage_learning'])
          raise Error.new('errors.invalid_mage_learning')
        end
        if character.key?('druid_magic') && !DruidMagic.valid?(character['druid_magic'])
          raise Error.new('errors.invalid_druid_magic')
        end
        if character.key?('druid_advancement') && !DruidAdvancement.valid?(character['druid_advancement'])
          raise Error.new('errors.invalid_druid_advancement')
        end
        if character.key?('hierophant_advancement') && !PriestAdvancement.valid?(character['hierophant_advancement'])
          raise Error.new('errors.invalid_priest_advancement')
        end
        if character.key?('chancellor_advancement') && !PriestAdvancement.valid?(character['chancellor_advancement'])
          raise Error.new('errors.invalid_priest_advancement')
        end
        if character.key?('chaos_requirements') && !ChaosRequirements.valid?(character['chaos_requirements'])
          raise Error.new('errors.invalid_chaos_requirements')
        end
        if character.key?('inventory') && !Inventory.valid?(character['inventory'])
          raise Error.new('errors.invalid_inventory')
        end
        load = character['carried_weight']
        unless load.nil? || (load.is_a?(Numeric) && load.finite? && load >= 0 && load <= 1_000_000)
          raise Error.new('errors.invalid_carried_weight')
        end
        raise Error.new('errors.invalid_skill_learning') unless SkillLedger.valid_learning?(character)
        if character.key?('skill_practice') && !SkillLedger.valid_practice?(character)
          raise Error.new('errors.invalid_skill_allocation')
        end
      end

      def self.valid_advancement?(data)
        return false unless data.is_a?(Hash) && data.keys.all?(String)
        return false unless (data.keys - %w[ap history level occupations unspent_sp]).empty?
        return false if data.key?('level') && !(data['level'].is_a?(Integer) && data['level'] >= 1)
        return false if data.key?('ap') && !(data['ap'].is_a?(Integer) && data['ap'] >= 0)
        return false if data.key?('unspent_sp') && !(data['unspent_sp'].is_a?(Integer) && data['unspent_sp'] >= 0)

        if data.key?('occupations')
          occs = data['occupations']
          valid_occs = occs.is_a?(Hash) && occs.keys.all?(String) && occs.all? do |id, level|
            Occupation.data.fetch('names').key?(id) && level.is_a?(Integer) && level >= 1
          end
          return false unless valid_occs
        end
        if data.key?('history')
          history = data['history']
          valid_hist = history.is_a?(Array) && history.all? do |entry|
            sorted_string_keys?(entry, %w[ap_gained from_level occupation_id sp_gained to_level]) &&
              entry['from_level'].is_a?(Integer) && entry['from_level'] >= 1 &&
              entry['to_level'].is_a?(Integer) && entry['to_level'] == entry['from_level'] + 1 &&
              (entry['occupation_id'].nil? || Occupation.data.fetch('names').key?(entry['occupation_id'])) &&
              entry['sp_gained'].is_a?(Integer) && entry['sp_gained'] >= 0 &&
              entry['ap_gained'].is_a?(Integer) && entry['ap_gained'] >= 0
          end
          return false unless valid_hist
        end
        true
      end

      def self.valid_racial_hatred?(data)
        entries = data.is_a?(Array) ? data : [data]
        return false if entries.empty?

        expected = %w[base_level dice individual_level label observer_race source_page target_race total]
        entries.all? do |entry|
          next false unless sorted_string_keys?(entry, expected)
          base = RacialHatred.base_level(entry['observer_race'], entry['target_race'])
          dice = entry['dice']
          next false unless base && base == entry['base_level']
          next false unless dice.is_a?(Array) && dice.length == 3 && dice.all? { |die| die.is_a?(Integer) && (1..10).cover?(die) }
          next false unless entry['total'] == dice.sum
          level = RacialHatred.individual_level(base, entry['total'])
          level == entry['individual_level'] && entry['label'] == RacialHatred.label(level) && entry['source_page'] == 35
        end
      end

      def self.valid_low_intellect_strength?(data)
        expected = %w[chance_percent roll source_page strength_bonus_percent triggered]
        return false unless sorted_string_keys?(data, expected)
        chance = data['chance_percent']
        roll = data['roll']
        triggered = data['triggered']
        bonus = data['strength_bonus_percent']
        return false unless chance.is_a?(Integer) && (0..100).cover?(chance)
        return false unless [true, false].include?(triggered) && bonus.is_a?(Integer) && data['source_page'] == 97
        return false unless roll.nil? || (roll.is_a?(Integer) && (1..100).cover?(roll))

        if chance.zero?
          roll.nil? && !triggered && bonus.zero?
        elsif triggered
          !roll.nil? && roll <= chance && (2..20).cover?(bonus)
        else
          !roll.nil? && roll > chance && bonus.zero?
        end
      end

      private_class_method :sorted_string_keys?, :validate_core_scores!, :validate_versioned_fields!, :validate_anakim_fields!, :validate_optional_subsystems!, :valid_advancement?, :valid_racial_hatred?, :valid_low_intellect_strength?
    end
  end
end
