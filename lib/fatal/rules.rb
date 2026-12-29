# frozen_string_literal: true
# pattern: Functional Core

require_relative 'core/race_data'
require_relative 'core/skill_modifier'
require_relative 'core/dice_engine'
require_relative 'core/rule_settings'
require_relative 'anatomy/movement'
require_relative 'combat/inventory'
require_relative 'anatomy/strength'
require_relative 'core/error'
require_relative 'anatomy/body'
require_relative 'anatomy/age'
require_relative 'skills/skill_points'
require_relative 'life/social'
require_relative 'life/sexuality'
require_relative 'life/debauchery'
require_relative 'life/marital_status'
require_relative 'life/mental_illnesses'
require_relative 'anatomy/alternative_abilities'
require_relative 'anatomy/cup_size'
require_relative 'anatomy/sexual_measurements'
require_relative 'skills/senses'
require_relative 'anatomy/vaginal_circumference'
require_relative 'anatomy/anal_measurements'
require_relative 'anatomy/hymen_resistance'
require_relative 'anatomy/chest_measurements'
require_relative 'life/occupation'
require_relative 'magic/magic_points'
require_relative 'magic/sorcery'
require_relative 'magic/mage_magic'
require_relative 'magic/spell_book'
require_relative 'magic/wizard_advancement'
require_relative 'magic/mage_learning'
require_relative 'magic/druid_magic'
require_relative 'magic/druid_advancement'
require_relative 'magic/chaos_requirements'
require_relative 'anatomy/vision'
require_relative 'anatomy/appearance'
require_relative 'anatomy/facial_feature'
require_relative 'anatomy/body_feature'
require_relative 'anatomy/tongue'
require_relative 'anatomy/anakim_traits'
require_relative 'life/piety'
require_relative 'anatomy/allergies'
require_relative 'life/languages'
require_relative 'life/names'
require_relative 'combat/weapon_training'
require_relative 'life/racial_occupation'

module Fatal
  module Rules
    # F.A.T.A.L. Second Edition, pp. 9, 68 and 125.
    RACES = [['Anakim', 1], ['Bugbear', 16], ['Dwarf, Black', 19], ['Dwarf, Brown', 20], ['Dwarf, White', 21], ['Elf, Dark', 22], ['Elf, Light', 23], ['Human', 53], ['Kobold', 73], ['Ogre', 79], ['Ogre, Cliff', 81], ['Ogre, Gruagach', 84], ['Ogre, Kinder-fresser', 85], ['Troll, Borbytingarna', 87], ['Troll, Hill', 90], ['Troll, Subterranean', 100]
    ].freeze

    ABILITIES = { 'Physique' => ['Physical Fitness', 'Strength', 'Bodily Attractiveness', 'Health'], 'Charisma' => %w[Facial Vocal Kinetic Rhetorical], 'Dexterity' => ['Hand-Eye Coordination', 'Agility', 'Reaction Speed', 'Enunciation'], 'Intelligence' => %w[Language Math Analytic Spatial], 'Wisdom' => ['Drive', 'Intuition', 'Common Sense', 'Reflection']
    }.freeze

    TEMPERAMENTS = %w[Sanguine Choleric Melancholic Phlegmatic].freeze
    GENDER_PERCENT = { 'Physical Fitness' => 5, 'Strength' => 30, 'Bodily Attractiveness' => -3, 'Facial' => -3, 'Language' => -2, 'Math' => 3, 'Spatial' => 3, 'Drive' => 2, 'Intuition' => -5, 'Reflection' => -4
    }.freeze

    DOMAIN_CACHE_LIMIT = 4

    def self.race_for_roll(roll)
      return nil unless roll.is_a?(Integer) && (1..100).cover?(roll)

      RACES.find { |_, maximum| roll <= maximum }.first
    end

    # Random gender uses the offspring table and racial modifiers (pp. 37, 156).
    def self.gender_for_roll(race, roll)
      return nil unless RACES.any? { |name, _| name == race } && roll.is_a?(Integer) && (1..100).cover?(roll)

      bonus = %w[Anakim Ogre Troll].include?(race.split(',').first) ? 10 : 0
      roll + bonus < 53 ? 'Female' : 'Male'
    end

    class Generator
      def initialize(random: Random.new)
        @random = random
      end

      def generate(name:, race:, gender:, age_years: nil)
        unless age_years.nil? || (age_years.is_a?(Integer) && (0..10_000).cover?(age_years))
          raise Error.new('errors.invalid_age')
        end
        unless race == 'Random' || RACES.any? { |item| item.first == race }
          raise Error.new('errors.unknown_race')
        end
        raise Error.new('errors.unknown_gender') unless %w[Male Female Random].include?(gender)

        race_roll = die(100) if race == 'Random'
        race = Rules.race_for_roll(race_roll) if race_roll
        gender_roll = die(100) if gender == 'Random'
        gender = Rules.gender_for_roll(race, gender_roll) if gender_roll
        rolls = ABILITIES.transform_values do |names|
          names.to_h { |subability| [subability, Array.new(10) { die(100) }] }
        end
        scores = rolls.transform_values { |group| group.transform_values { |dice| dice.sum / 5 - 1 } }
        disposition = { 'Ethicality' => die(100), 'Morality' => die(100) }
        temperament = TEMPERAMENTS.to_h { |type| [type, die(100)] }
        body, body_rolls = Body.generate_with_rolls(race: race, gender: gender, random: @random)
        age, age_rolls = Age.generate_with_rolls(race: race, gender: gender, years: age_years, random: @random)
        unless age['years'].is_a?(Integer) && (0..10_000).cover?(age['years'])
          raise Error.new('errors.invalid_age')
        end
        skill_rolls = SkillPoints.generate(race: race, age: age, random: @random)
        social = Social.generate(race: race, random: @random)
        character = { 'version' => Persistence::SnapshotAdapter::CURRENT_VERSION, 'name' => name.to_s.strip, 'race' => race, 'gender' => gender, 'abilities' => scores, 'ability_rolls' => rolls, 'disposition' => disposition, 'temperament' => temperament, 'body' => body, 'body_rolls' => body_rolls, 'age' => age, 'age_rolls' => age_rolls, 'skill_point_rolls' => skill_rolls, 'skill_allocations' => [], 'skill_learning' => [], 'social' => social }
        character['race_roll'] = race_roll if race_roll
        character['gender_roll'] = gender_roll if gender_roll
        character['age_choice'] = age_years unless age_years.nil?
        occupation_seed = Occupation.mode(character) == 'random' ? die(1000) : nil
        character['vision_roll'] = die(100)
        character['appearance'] = Appearance.generate(random: @random)
        character['hair_details'] = Appearance.generate_hair_details(random: @random)
        character['eye_roll'] = die(100)
        character['facial_feature'] = FacialFeature.generate(random: @random)
        character['racial_weapon'] = nil
        character['occupation_weapon'] = nil
        character['occupation_weapons'] = nil
        character['occupation_percent_rolls'] = Array.new(age['years']) { die(100) }
        character['piety'] = Piety.generate(random: @random)
        character['occupation_specialties'] = nil
        character['allergy_rolls'] = Allergies.generate(random: @random)
        character['allergy_species'] = {}
        character['head_face_percent'] = nil
        character['native_language'] = nil
        character['racial_hurl_weapon'] = nil
        character['weapon_attack_types'] = {}
        character['weapon_general_types'] = {}
        character['racial_occupation_roll'] = RacialOccupation.generate(race: race, random: @random)
        character['occupation_source'] = 'social'
        character['body_features'] = BodyFeature.generate(random: @random, adult: Sexuality.adult?(character))
        character['tongue_roll'] = die(100)
        character['anakim_traits'] = AnakimTraits.generate(race: race, random: @random, adult: Sexuality.adult?(character))
        character['anakim_trait_details'] = AnakimTraits.generate_details(character['anakim_traits'], random: @random)
        if character['anakim_traits'].include?(82)
          character['anakim_wisdom_traits'] = AnakimTraits.generate_wisdom(character['anakim_traits'], random: @random)
        end
        if character['anakim_traits'].any? { |roll| AnakimTraits::APPEARANCE_DICE.key?(roll) }
          character['anakim_appearance_traits'] = AnakimTraits.generate_appearance(character['anakim_traits'], random: @random)
        end
        if character['anakim_traits'].any? { |roll| AnakimTraits::NATURAL_WEAPON_DICE.key?(roll) }
          character['anakim_natural_weapon_traits'] = AnakimTraits.generate_natural_weapons(character['anakim_traits'], random: @random)
        end
        if character['anakim_traits'].any? { |roll| AnakimTraits::SKILL_TRAITS.key?(roll) && (roll != 25 || Sexuality.adult?(character)) }
          character['anakim_skill_traits'] = AnakimTraits.generate_skill_traits(character['anakim_traits'], adult: Sexuality.adult?(character), random: @random)
        end
        character['anakim_physical_traits'] = AnakimTraits.generate_physical(character['anakim_traits'], random: @random)
        character['anakim_misc_traits'] = AnakimTraits.generate_misc(character['anakim_traits'], gender: gender, random: @random)
        character['anakim_eye_traits'] = AnakimTraits.generate_eyes(character['anakim_traits'], random: @random)
        character['anakim_social_traits'] = AnakimTraits.generate_social(character['anakim_traits'], random: @random)
        character['speech_variant'] = die(2)
        sexuality = Sexuality.generate(character, random: @random)
        character['sexuality'] = sexuality if sexuality
        cup_size = CupSize.generate(character, random: @random)
        character['cup_size_data'] = cup_size if cup_size
        debauchery = Debauchery.generate(character, random: @random)
        character['debauchery'] = debauchery if debauchery
        measurements = SexualMeasurements.generate(character, random: @random)
        character['sexual_measurements'] = measurements if measurements
        vaginal = VaginalCircumference.generate(character, random: @random)
        character['vaginal_circumference'] = vaginal if vaginal
        anal = AnalMeasurements.generate(character, random: @random)
        character['anal_measurements'] = anal if anal
        hymen = HymenResistance.generate(character, random: @random)
        character['hymen_resistance_rolls'] = hymen if hymen
        chest = ChestMeasurements.generate(character, random: @random)
        character['chest_measurements'] = chest if chest
        marital = MaritalStatus.generate(character, random: @random)
        character['marital_status'] = marital if marital
        character['sense_rolls'] = Senses.generate(random: @random)
        occ_rolls = Occupation.eligible_rolls(character)
        character['occupation'] = if occupation_seed && occ_rolls.include?(occupation_seed)
                                    Occupation.roll_eligible(character, random: @random, rolls: [occupation_seed])
                                  else
                                    Occupation.roll_eligible(character, random: @random, rolls: occ_rolls)
                                  end
        character
      end

      def generate_domain(name:, race:, gender:, age_years: nil)
        Domain::Character.from(generate(name: name, race: race, gender: gender, age_years: age_years))
      end

      private

      def die(sides)
        @random.rand(1..sides)
      end

    end

    def self.domain_for(character, validate: false, rule_settings: nil)
      if character.is_a?(Domain::Character)
        Persistence::SnapshotAdapter.validate!(character.snapshot.raw_data) if validate
        return Domain::Character.from(character, rule_settings: rule_settings) if rule_settings && character.rule_settings != rule_settings

        cache_domain_instance(character)
        return character
      end

      cache = (Thread.current[:fatal_domain_cache] ||= [])
      hit = cache.find { |entry| entry.snapshot.matches_raw?(character) }
      if hit
        Persistence::SnapshotAdapter.validate!(character) if validate
        return Domain::Character.from(hit, rule_settings: rule_settings) if rule_settings && hit.rule_settings != rule_settings

        return hit
      end

      built = Domain::Character.from(character, validate: validate, rule_settings: rule_settings)
      cache_domain_instance(built) if rule_settings.nil? || rule_settings == Core::RuleSettings.default
      built
    end

    def self.cache_domain_instance(domain_character)
      cache = (Thread.current[:fatal_domain_cache] ||= [])
      return if cache.first.equal?(domain_character)

      cache.reject! { |entry| entry.snapshot.raw_data.equal?(domain_character.snapshot.raw_data) }
      cache.unshift(domain_character)
      cache.pop while cache.size > DOMAIN_CACHE_LIMIT
    end

    private_class_method :cache_domain_instance

    def self.adjusted_abilities(character)
      domain_for(character).abilities.adjusted_scores
    end

    def self.averages(character, adjusted: false)
      abilities = domain_for(character).abilities
      adjusted ? abilities.adjusted_averages : abilities.base_averages
    end

    def self.effective_agility(character, adjusted: nil)
      return domain_for(character).abilities.effective_agility if adjusted.nil?

      agility = adjusted.fetch('Dexterity').fetch('Agility')
      raw = character.is_a?(Domain::Character) ? character.snapshot.raw_data : character
      load = raw['carried_weight']
      lift = Strength.lifting(adjusted.fetch('Physique').fetch('Strength'))&.fetch('dead_lift') unless load.nil?
      Movement.effective_agility(agility: agility, load: load, dead_lift: lift, armor_penalty: Armor.worn_modifier(raw, 'agility'), injury_factor: Wounds.agility_factor(raw), order: raw['agility_order'])
    end

    def self.adjusted_temperament(character)
      domain_for(character).abilities.adjusted_temperament
    end

    def self.adjusted_disposition(character)
      domain_for(character).abilities.adjusted_disposition
    end

    def self.validate!(character)
      if character.is_a?(Domain::Character)
        Persistence::SnapshotAdapter.validate!(character.snapshot.raw_data)
        return character
      end

      Persistence::SnapshotAdapter.validate!(character)
    end
  end
end

require_relative 'skills/skill_ledger'
require_relative 'skills/racial_skills'
require_relative 'life/occupation_skills'
require_relative 'skills/skill_requirements'
require_relative 'life/occupation_requirements'
require_relative 'anatomy/vitality'
require_relative 'combat/wounds'
require_relative 'life/game_time'
require_relative 'combat/attack_check'
require_relative 'combat/melee_delivery'
require_relative 'combat/initiative'
require_relative 'combat/weapon_damage'
require_relative 'combat/armor_damage'
require_relative 'combat/armor_integrity'
require_relative 'combat/combat_profile'
require_relative 'anatomy/temperament'
require_relative 'combat/armor_training'
require_relative 'combat/currency'
require_relative 'anatomy/ability_details'
require_relative 'magic/spell_training'
require_relative 'magic/spell_requirements'
require_relative 'magic/priestly_magic'
require_relative 'persistence/snapshot_adapter'
require_relative 'domain/character_details'
require_relative 'domain/character'
require_relative 'builder/character_session'
require_relative 'builder/character_factory'
require_relative 'builder/decision_guide'
require_relative 'effects/effect'
require_relative 'effects/effect_engine'
require_relative 'time/world_clock'
require_relative 'combat/combat_tracker'
require_relative 'life/racial_hatred'
require_relative 'anatomy/racial_abilities'
require_relative 'anatomy/intoxication'
require_relative 'anatomy/diseases'
require_relative 'anatomy/persistent_exercise'
require_relative 'life/phobias'
require_relative 'life/social_rules'
require_relative 'life/occupation_profiles'
require_relative 'skills/skill_check'
require_relative 'skills/skill_chronology'
require_relative 'combat/economy'
require_relative 'combat/equipment_catalogs'
require_relative 'combat/weapon_physics'
require_relative 'combat/combat_rules'
require_relative 'combat/treasure'
require_relative 'alchemy/natural_substances'
require_relative 'advancement/advancement'
require_relative 'warfare/warfare'
require_relative 'aedile/aedile_tools'
require_relative 'campaign/campaign'
require_relative 'persistence/workspace_store'
require_relative 'magic/random_magical_effects'
require_relative 'magic/magical_items'
require_relative 'magic/spell_caster'
require_relative 'compendium/index'
