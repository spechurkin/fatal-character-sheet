# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes skill values from supplied character data and catalogs.

require 'json'
require_relative '../rules'
require_relative '../core/skill_modifier'
require_relative 'racial_skills'
require_relative '../life/occupation_skills'
require_relative '../combat/weapon_training'

module Fatal
  class SkillDefinition
    SILENCE_RULES = %w[overview stationary moving].freeze
    DATA_PATH = File.expand_path('../../../data/skills.json', __dir__)
    attr_reader :id, :name, :abilities, :prerequisite, :source_page, :requirements, :learning_practice_unit, :curve_decrease_secondary, :practice_secondary_bonus

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).to_h do |id, data|
        [id, new(id, data)]
      end.freeze
    end

    def initialize(id, data)
      @id = id.freeze
      @name = data.fetch('name').freeze
      @abilities = data['abilities']&.map { |name| name.freeze }&.freeze
      @learning_curve = data['learning_curve']
      @curve_decrease = data.fetch('learning_curve_decrease', 0)
      @curve_decrease_secondary = data.fetch('learning_curve_decrease_secondary', 0)
      @practice_bonus = data.fetch('practice_bonus', 0)
      @practice_secondary_bonus = data.fetch('practice_secondary_bonus', 0)
      @learning_practice_unit = data['learning_practice_unit']&.freeze
      @has_check = data.fetch('check', true)
      @prerequisite = data['prerequisite']&.freeze
      @requirements = data.fetch('requirements', []).map { |item| item.freeze }.freeze
      @source_page = data.fetch('source_page')
      freeze
    end

    def base_modifier(character, related_modifiers: {})
      return nil unless @has_check
      return Senses.points(character, @id) ? 0 : nil if Senses::IDS.include?(@id)
      names = effective_abilities(character)
      return nil if names.nil? || names.empty?
      return 0 if @id == 'sprint' # Fitness sets speed, not the Sprint check (p. 382).

      adjusted = Rules.adjusted_abilities(character)
      abilities = Rules.domain_for(character).abilities
      return nil if names.any? { |name| !related_modifiers.key?(name) && !abilities.ability_resolved?(name) }
      if (names & ['Bodily Attractiveness', 'Physique']).any? && SkillModifier.for(adjusted.fetch('Physique').fetch('Physical Fitness')).nil?
        return nil
      end
      scores = adjusted.values.reduce({}, :merge).merge(Rules.averages(character, adjusted: true))
      agility = Rules.effective_agility(character, adjusted: adjusted)
      scores['Agility'] = agility
      scores['Dexterity'] = agility && ((adjusted.fetch('Dexterity').values.sum - adjusted['Dexterity']['Agility'] + agility) / 4.0).truncate
      modifiers = names.map do |name|
        if related_modifiers.key?(name)
          related_modifiers.fetch(name)
        elsif name == 'Vision' && character['version'] >= 9
          roll = Vision.effective_roll(character)
          next nil unless roll

          vision = Vision.for_roll(roll)
          if vision['condition'] != 'near'
            :excluded
          elsif Vision::AFFECTED_SKILLS.include?(@id)
            vision['modifier']
          end
        elsif scores.key?(name)
          SkillModifier.for(scores.fetch(name), strength: name == 'Strength')
        end
      end
      modifiers.reject! { |modifier| modifier == :excluded }
      return nil unless modifiers.all? { |value| value.is_a?(Integer) }
      return 0 if modifiers.empty?

      average = (modifiers.sum / modifiers.size.to_f).truncate
      @id == 'silence' && character['silence_rule'] == 'moving' ? average + modifiers[names.index('Health')] : average
    end

    # The overview and description disagree; moving also adds the Health modifier (pp. 321, 378).
    def effective_abilities(character)
      return @abilities unless @id == 'silence'

      case character['silence_rule']
      when 'overview' then @abilities
      when 'stationary' then ['Health']
      when 'moving' then %w[Agility Health]
      else # type code here
      end
    end

    def check?
      @has_check
    end

    def learning_variants
      @learning_curve.is_a?(Hash) ? @learning_curve.keys : []
    end

    def learning_curve(variant: nil, attempts: 0, secondary_attempts: 0)
      initial = @learning_curve.is_a?(Hash) ? @learning_curve[variant.to_s] : @learning_curve
      return nil unless initial.is_a?(Integer)

      [initial - @curve_decrease * attempts - @curve_decrease_secondary * secondary_attempts, 0].max
    end

    def practice_bonus(attempts:, secondary_attempts:)
      @practice_bonus * attempts + @practice_secondary_bonus * secondary_attempts
    end
  end

  # A separate skill instance retains its own invested points and learning history.
  class Skill
    def initialize(definition:, initial_points: 0, advancement_points: 0, bonus: 0, learning_curve_variant: nil, learning_attempts: 0, learning_secondary_attempts: 0, specialization: nil)
      unless [initial_points, advancement_points, learning_attempts, learning_secondary_attempts].all? { |n| n.is_a?(Integer) && n >= 0 } && bonus.is_a?(Integer)
        raise ArgumentError, 'invalid skill investment'
      end

      @definition = definition
      @initial_points = initial_points
      @advancement_points = advancement_points
      @bonus = bonus
      @variant = learning_curve_variant
      @attempts = learning_attempts
      @secondary_attempts = learning_secondary_attempts
      @specialization = specialization
    end

    def total_modifier(character, related_modifiers: {}, armor_applicable: false)
      unless [true, false].include?(armor_applicable) && (!armor_applicable || %w[hide silence].include?(@definition.id))
        raise ArgumentError, 'invalid armor context'
      end
      return nil if native_speech?(character)
      return nil if AnakimTraits.missing_skill_traits?(character, skill: @definition.id)
      social_modifier = AnakimTraits.social_skill_modifier(character, @definition.id)
      return nil if social_modifier.nil?
      return nil if OccupationSkills.specialty_bonus_unknown?(character, @definition.id, @specialization)
      return nil if %w[aim hurl].include?(@definition.id) && @specialization.nil?

      base = @definition.base_modifier(character, related_modifiers: related_modifiers)
      generic_points = OccupationSkills.generic_points(character, @definition.id)
      occupational = generic_points + OccupationSkills.weapon_points(character, @definition.id, @specialization) + OccupationSkills.specialty_points(character, @definition.id, @specialization)
      racial_weapon = RacialSkills.weapon_points(character, @definition.id, @specialization)
      racial = RacialSkills.bonus(character, @definition.id, specialization: @specialization)
      racial_points = RacialSkills.positive_points(character, @definition.id, specialization: @specialization)
      sense_points = Senses.points(character, @definition.id) || 0
      creation_points = @initial_points + occupational + racial_weapon + racial_points + sense_points
      if %w[aim hurl].include?(@definition.id)
        return nil if base.nil?

        invested = creation_points + @advancement_points
        threshold = @definition.id == 'aim' ? 5 : 3
        penalty = @definition.id == 'aim' ? [13 - 5 * @attempts, 0].max : 10
        weapon_points = WeaponTraining.specific_points(character, @specialization)
        return nil if weapon_points.nil?
        adjustment = (invested >= threshold ? 0 : -penalty) + [weapon_points - 5, 0].max / 2
        return base + adjustment + @bonus + [racial, 0].min
      end
      curve = creation_points >= 5 ? 0 : @definition.learning_curve(variant: @variant, attempts: @attempts, secondary_attempts: @secondary_attempts)
      return nil if base.nil? || curve.nil?

      armor = armor_applicable ? Armor.worn_modifier(character, @definition.id) : 0
      armor += Armor.worn_modifier(character, 'vision_sound_penalty') if @definition.id == 'sound'
      base + @initial_points + occupational + racial_weapon + @advancement_points + @bonus + racial + sense_points + armor - curve + @definition.practice_bonus(attempts: @attempts, secondary_attempts: @secondary_attempts) + social_modifier
    end

    def native_speech?(character)
      Languages.native_speech?(character, @definition.id, @specialization)
    end
  end
end
