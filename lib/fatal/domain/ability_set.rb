# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes ability adjustments from an immutable character snapshot.

require_relative '../life/disposition'

module Fatal
  module Domain
    # Sub-ability adjustment pipeline, group averages, and derived ability tables (pp. 68-98).
    class AbilitySet
      attr_reader :adjusted_computations

      def initialize(character)
        @character = character
        @snapshot = character.snapshot
        @adjusted_computations = 0
      end

      def base_scores
        return @base_scores if defined?(@base_scores)

        scores = @snapshot.roll(:abilities)
        attempts = @snapshot.raw_data.fetch('alternative_ability_attempts', [])
        return @base_scores = scores if attempts.empty? && @snapshot.raw_data.fetch('ability_override_history', []).empty?

        scores = scores.transform_values(&:dup)
        attempts.each { |entry| scores.fetch(entry['group'])[entry['subability']] = AlternativeAbilities.score(entry) }
        @snapshot.raw_data.fetch('ability_override_history', []).each do |entry|
          latest = attempts.rindex { |attempt| attempt['group'] == entry['group'] && attempt['subability'] == entry['subability'] }
          next if latest && latest + 1 > entry['after_attempt']

          scores.fetch(entry['group'])[entry['subability']] = entry['value']
        end
        @base_scores = scores.transform_values(&:freeze).freeze
      end

      def original_rolls
        @snapshot.roll(:ability_rolls)
      end

      def adjusted_scores
        return @adjusted_scores if defined?(@adjusted_scores)

        @adjusted_computations += 1
        @adjusted_scores = compute_adjusted_scores
      end

      def base_averages
        @base_averages ||= compute_averages(base_scores)
      end

      def adjusted_averages
        @adjusted_averages ||= compute_averages(adjusted_scores)
      end

      def score(group, subability)
        adjusted_scores.fetch(group).fetch(subability)
      end

      def ability_resolved?(name)
        related = Rules::ABILITIES.fetch(name, [name])
        return false if related.any? { |ability| AnakimTraits.missing_misc?(@snapshot.raw_data, ability: ability) }
        if %w[Facial Charisma].include?(name)
          return false if @snapshot.supports?(:hair_details) && @character.anatomy.hair_type.nil?
          feature = @character.anatomy.facial_feature
          return false if feature && feature['modifier'].nil?
        end
        return false if %w[Facial Charisma].include?(name) && AnakimTraits.missing_eyes?(@snapshot.raw_data)

        if name == 'Charisma' && AnakimTraits.missing_appearance?(@snapshot.raw_data)
          return false
        end
        if %w[Facial Kinetic].include?(name) && AnakimTraits.missing_appearance?(@snapshot.raw_data, ability: name)
          return false
        end
        if (AnakimTraits::WISDOM_ABILITIES.include?(name) || name == 'Wisdom') && AnakimTraits.missing_wisdom?(@snapshot.raw_data)
          return false
        end

        return true unless ['Bodily Attractiveness', 'Physique'].include?(name)

        cup = @character.anatomy.cup_size
        return false if cup && cup['status'] != 'resolved'
        chest = @character.anatomy.chest_measurements
        return false if chest && chest['attractiveness_modifier'].nil?

        !SkillModifier.for(adjusted_scores.fetch('Physique').fetch('Physical Fitness')).nil?
      end

      def skill_modifier(group, subability)
        return nil unless ability_resolved?(subability)

        SkillModifier.for(score(group, subability), strength: subability == 'Strength')
      end

      def group_modifier(group)
        return nil unless ability_resolved?(group)

        SkillModifier.for(adjusted_averages.fetch(group))
      end

      def effective_agility
        return @effective_agility if defined?(@effective_agility)
        load = @snapshot.choice(:carried_weight)
        lift = Strength.lifting(score('Physique', 'Strength'))&.fetch('dead_lift') unless load.nil?
        @effective_agility = Movement.effective_agility(agility: score('Dexterity', 'Agility'), load: load, dead_lift: lift, armor_penalty: Armor.worn_modifier(@snapshot.raw_data, 'agility'), injury_factor: Wounds.agility_factor(@snapshot.raw_data), order: @snapshot.choice(:agility_order))
      end

      def base_disposition
        @snapshot.roll(:disposition)
      end

      def adjusted_disposition
        return @adjusted_disposition if defined?(@adjusted_disposition)
        return @adjusted_disposition = nil unless @snapshot.supports?(:disposition)

        raw = base_disposition
        modifiers = RACE_DISPOSITION.fetch(@snapshot.race)
        @adjusted_disposition = %w[Ethicality Morality].each_with_index.to_h do |name, index|
          [name, (raw.fetch(name) + modifiers[index]).clamp(1, 100)]
        end.freeze
      end

      def disposition_profile
        return @disposition_profile if defined?(@disposition_profile)

        @disposition_profile = Disposition.result(adjusted_disposition)
      end

      def base_temperament
        @snapshot.roll(:temperament)
      end

      def adjusted_temperament
        @adjusted_temperament ||= begin
                                    racial = RACE_TEMPERAMENT.fetch(@snapshot.race)
                                    gender = @snapshot.male? ? [-2, 2, 0, 0] : [2, -2, 0, 0]
                                    mental = MentalIllnesses.temperament_modifiers(@snapshot.raw_data)
                                    Rules::TEMPERAMENTS.each_with_index.to_h do |name, index|
                                      modifier = mental[name]
                                      [name, modifier && base_temperament.fetch(name) + racial[index] + gender[index] + modifier]
                                    end.freeze
                                  end
      end

      def temperament_ranking
        return @temperament_ranking if defined?(@temperament_ranking)

        @temperament_ranking = Temperament.ranking(adjusted_temperament) unless adjusted_temperament.value?(nil)
      end

      def bench_press
        return @bench_press if defined?(@bench_press)
        return @bench_press = nil unless ability_resolved?('Strength')

        @bench_press = Strength.bench_press(score('Physique', 'Strength'))
      end

      def melee_damage_percent
        return @melee_damage_percent if defined?(@melee_damage_percent)
        return @melee_damage_percent = nil unless ability_resolved?('Strength')

        @melee_damage_percent = Strength.melee_damage_percent(score('Physique', 'Strength'))
      end

      def lifting
        return @lifting if defined?(@lifting)
        return @lifting = nil unless ability_resolved?('Strength')

        @lifting = Strength.lifting(score('Physique', 'Strength'))
      end

      def bench_press_anomaly?
        return false unless ability_resolved?('Strength')

        Strength.bench_press_anomaly?(score('Physique', 'Strength'))
      end

      def health_details
        return @health_details if defined?(@health_details)
        return @health_details = nil unless ability_resolved?('Health')

        @health_details = AbilityDetails.health(score('Physique', 'Health'))
      end

      def finger_precision
        return @finger_precision if defined?(@finger_precision)
        return @finger_precision = nil unless ability_resolved?('Hand-Eye Coordination')

        @finger_precision = AbilityDetails.finger_precision(score('Dexterity', 'Hand-Eye Coordination'))
      end

      def agility_details
        return @agility_details if defined?(@agility_details)
        return @agility_details = nil unless ability_resolved?('Agility')

        @agility_details = AbilityDetails.agility_details(effective_agility)
      end

      def sleep_recovery
        return @sleep_recovery if defined?(@sleep_recovery)
        return @sleep_recovery = nil unless ability_resolved?('Reaction Speed')

        @sleep_recovery = AbilityDetails.sleep_recovery(score('Dexterity', 'Reaction Speed'))
      end

      def enunciation_details
        return @enunciation_details if defined?(@enunciation_details)
        return @enunciation_details = nil unless ability_resolved?('Enunciation')

        @enunciation_details = AbilityDetails.enunciation(score('Dexterity', 'Enunciation'))
      end

      def average_speech
        return @average_speech if defined?(@average_speech)
        return @average_speech = nil unless ability_resolved?('Rhetorical') && ability_resolved?('Enunciation')

        variant = @snapshot.supports?(:speech_variant) ? @snapshot.roll(:speech_variant) : nil
        @average_speech = AbilityDetails.average_speech(rhetorical: score('Charisma', 'Rhetorical'), enunciation: score('Dexterity', 'Enunciation'), variant: variant
        )
      end

      def charisma_description(type)
        AbilityDetails.charisma_description(type, score('Charisma', type), adult: @character.adult?) if ability_resolved?(type)
      end

      def math_level
        return @math_level if defined?(@math_level)

        @math_level = AbilityDetails.math_level(score('Intelligence', 'Math')) if ability_resolved?('Math')
      end

      def vocabulary_limit
        return @vocabulary_limit if defined?(@vocabulary_limit)

        @vocabulary_limit = AbilityDetails.vocabulary_limit(score('Intelligence', 'Language')) if ability_resolved?('Language')
      end

      def object_assembly
        return @object_assembly if defined?(@object_assembly)

        @object_assembly = AbilityDetails.object_assembly(score('Intelligence', 'Spatial')) if ability_resolved?('Spatial')
      end

      def rest_hours
        return @rest_hours if defined?(@rest_hours)

        @rest_hours = AbilityDetails.rest_hours(score('Wisdom', 'Drive')) if ability_resolved?('Drive')
      end

      def earliest_memory
        return @earliest_memory if defined?(@earliest_memory)

        @earliest_memory = AbilityDetails.earliest_memory(score('Wisdom', 'Reflection')) if ability_resolved?('Reflection')
      end

      def common_sense_example
        return @common_sense_example if defined?(@common_sense_example)

        @common_sense_example = AbilityDetails.common_sense_example(score('Wisdom', 'Common Sense'), adult: @character.adult?) if ability_resolved?('Common Sense')
      end

      private

      def compute_averages(scores)
        scores.transform_values { |group| Rational(group.values.sum, group.size).truncate }.freeze
      end

      def compute_adjusted_scores
        race = @snapshot.race
        male = @snapshot.male?
        modifiers = collect_racial_and_trait_modifiers(race, male)
        category = @character.anatomy.age_category
        body_modifiers = compute_body_modifiers(race)

        result = base_scores.transform_values do |scores|
          scores.transform_keys(&:itself).to_h do |name, base|
            percent = Rules::GENDER_PERCENT.fetch(name, 0) * (male ? 1 : -1)
            adjusted = Rational((base + modifiers.fetch(name, 0)) * (100 + percent), 100).truncate
            adjusted += body_modifiers.fetch(name, 0)
            adjusted = Age.adjust_score(name, adjusted, category) if category
            if name == 'Facial' && @snapshot.supports?(:hair_details)
              hair = @character.anatomy.hair_type
              adjusted += hair['modifier'] if hair
            end
            if name == 'Facial' && @snapshot.supports?(:facial_feature)
              feature = FacialFeature.result(@snapshot.roll(:facial_feature), gender: @snapshot.gender)
              adjusted += feature['modifier'] if feature['modifier']
            end
            if @snapshot.supports?(:body_features)
              adjusted += BodyFeature.modifier(@snapshot.roll(:body_features), name, adult: @character.anatomy.adult?)
            end
            [name, adjusted]
          end
        end

        physique = result.fetch('Physique')
        cup = @character.anatomy.cup_size
        physique['Bodily Attractiveness'] += cup['attractiveness_modifier'] if cup && cup['status'] == 'resolved'
        chest = @character.anatomy.chest_measurements
        physique['Bodily Attractiveness'] += chest['attractiveness_modifier'] if chest && chest['attractiveness_modifier']
        anorexia = MentalIllnesses.anorexia?(@snapshot.raw_data)
        if anorexia
          { 'Physical Fitness' => 90, 'Strength' => 75, 'Health' => 75 }.each do |name, percent|
            physique[name] = (physique.fetch(name) * Rational(percent, 100)).truncate
          end
        end
        fitness_modifier = SkillModifier.for(physique.fetch('Physical Fitness'))
        physique['Bodily Attractiveness'] += fitness_modifier if fitness_modifier
        if anorexia
          physique['Bodily Attractiveness'] = (physique.fetch('Bodily Attractiveness') * Rational(90, 100)).truncate
          wisdom = result.fetch('Wisdom')
          wisdom['Drive'] = (wisdom.fetch('Drive') * Rational(110, 100)).truncate
        end
        result.transform_values(&:freeze).freeze
      end

      def collect_racial_and_trait_modifiers(race, male)
        modifiers = RACE_MODIFIERS.fetch(race).dup
        if @snapshot.supports?(:anakim_trait_details)
          AnakimTraits.ability_modifiers(@snapshot.roll(:anakim_trait_details)).each do |name, value|
            modifiers[name] = modifiers.fetch(name, 0) + value
          end
        end
        (@snapshot.raw_data['anakim_wisdom_traits'] || []).compact.each do |values|
          values.each { |name, value| modifiers[name] = modifiers.fetch(name, 0) + value }
        end
        (@snapshot.raw_data['anakim_appearance_traits'] || []).each_with_index do |dice, index|
          next unless dice

          name = AnakimTraits::APPEARANCE_DICE.fetch(@snapshot.raw_data.fetch('anakim_traits')[index])[0]
          modifiers[name] = modifiers.fetch(name, 0) - dice.sum
        end
        if @snapshot.supports?(:anakim_traits)
          rolls = @snapshot.roll(:anakim_traits)
          details = rolls.each_index.map { |index| AnakimTraits.misc_roll_at(@snapshot.raw_data, index) }
          AnakimTraits.penalty_modifiers(rolls, details).each do |name, value|
            modifiers[name] = modifiers.fetch(name, 0) + value
          end
        end
        if @snapshot.supports?(:anakim_traits)
          penalty = @snapshot.roll(:anakim_traits).each_index.sum do |index|
            values = AnakimTraits.eye_roll_at(@snapshot.raw_data, index)
            values ? values.fetch('facial_penalty') : 0
          end
          modifiers['Facial'] = modifiers.fetch('Facial', 0) - penalty
        end
        if race == 'Troll, Subterranean' && male
          modifiers['Bodily Attractiveness'] = -50
          modifiers['Facial'] = -40
        end
        modifiers
      end

      def compute_body_modifiers(race)
        return {} unless @snapshot.supports?(:body)

        young_body = @character.anatomy.young_adult_body
        Body.ability_modifiers(young_body, race: race, gender: @snapshot.gender, bmi_body: @character.anatomy.current_body)
      end
    end
  end
end
