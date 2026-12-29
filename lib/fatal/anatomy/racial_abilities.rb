# frozen_string_literal: true
# pattern: Functional Core
# Reason: Models racial special abilities, shape-shifting, sunlight/distance rules, and Effect emissions.

require_relative '../effects/effect'

module Fatal
  # Race-specific abilities, weaknesses, and transformations (pp. 12-34).
  module RacialAbilities
    SHAPESHIFT_CREATURES = {
      'Dwarf, Black' => %w[butterfly chipmunk owl].freeze,
      'Dwarf, Brown' => %w[butterfly chipmunk owl].freeze,
      'Dwarf, White' => %w[butterfly chipmunk owl].freeze,
      'Elf, Dark' => %w[cat dog fox rabbit].freeze,
      'Elf, Light' => %w[cat dog fox rabbit].freeze
    }.freeze

    SHAPESHIFT_UNITS = {
      'child' => 'seconds',
      'puberty' => 'minutes',
      'young_adult' => 'hours',
      'middle_age' => 'days',
      'old_age' => 'weeks',
      'venerable' => 'months'
    }.freeze

    LOW_LIGHT_VISION_RACES = [
      'Dwarf, Black', 'Dwarf, Brown', 'Dwarf, White',
      'Kobold', 'Troll, Subterranean'
    ].freeze

    SUNLIGHT_PETRIFICATION_RACES = [
      'Dwarf, Black', 'Dwarf, Brown', 'Dwarf, White',
      'Troll, Subterranean'
    ].freeze

    def self.low_light_vision?(race)
      LOW_LIGHT_VISION_RACES.include?(race)
    end

    def self.sunlight_petrifies?(race)
      SUNLIGHT_PETRIFICATION_RACES.include?(race)
    end

    def self.aging_immune?(race)
      race.to_s.start_with?('Dwarf')
    end

    def self.shapeshift_forms(race)
      SHAPESHIFT_CREATURES.fetch(race, [].freeze)
    end

    def self.shapeshift_unit(age_category)
      SHAPESHIFT_UNITS[age_category]
    end

    # Shape-shift max duration per 24 hours by age category (pp. 19, 23).
    def self.roll_shapeshift_duration(race:, age_category:, random: Random.new)
      forms = shapeshift_forms(race)
      return nil if forms.empty?
      unit = shapeshift_unit(age_category)
      return nil unless unit

      {
        'race' => race,
        'age_category' => age_category,
        'duration' => random.rand(1..10),
        'unit' => unit,
        'forms' => forms,
        'source_page' => race.start_with?('Dwarf') ? 19 : 23
      }.freeze
    end

    # Each unit maintained temporarily reduces Strength by 1d10 for 1d4x duration; 0 Strength kills (pp. 19, 23).
    def self.shapeshift_cost(units_maintained:, current_strength:, random: Random.new)
      unless units_maintained.is_a?(Integer) && units_maintained >= 0 && current_strength.is_a?(Integer)
        raise Error.new('errors.invalid_ability', ability: 'Strength')
      end

      loss_dice = Array.new(units_maintained) { random.rand(1..10) }
      total_loss = loss_dice.sum
      recovery_mult = units_maintained.positive? ? random.rand(1..4) : 0
      remaining = current_strength - total_loss
      {
        'units' => units_maintained,
        'loss_dice' => loss_dice.freeze,
        'strength_loss' => total_loss,
        'remaining_strength' => remaining,
        'fatal' => remaining <= 0,
        'recovery_units' => units_maintained * recovery_mult,
        'recovery_multiplier' => recovery_mult,
        'source_page' => 19
      }.freeze
    end

    # Elves lose 1 Strength and 1 Health per mile from their forest; 0 in either kills (p. 23).
    def self.elf_forest_penalty(race:, miles_from_forest:, current_strength:, current_health:)
      return nil unless race.to_s.start_with?('Elf')
      return nil unless miles_from_forest.is_a?(Integer) && miles_from_forest >= 0

      new_str = current_strength - miles_from_forest
      new_hp = current_health - miles_from_forest
      {
        'miles' => miles_from_forest,
        'strength_penalty' => -miles_from_forest,
        'health_penalty' => -miles_from_forest,
        'fatal' => new_str <= 0 || new_hp <= 0,
        'source_page' => 23
      }.freeze
    end

    # Bugbears have a 20% chance of OCD (01-10) or OCPD (11-20) (p. 17).
    def self.roll_bugbear_disorder(race:, random: Random.new)
      return nil unless race == 'Bugbear'

      roll = random.rand(1..100)
      disorder = if roll <= 10
                   'obsessive_compulsive_disorder'
                 elsif roll <= 20
                   'obsessive_compulsive_personality'
                 end
      { 'roll' => roll, 'disorder' => disorder, 'source_page' => 17 }.freeze
    end

    # Collects mechanical racial Effects (e.g., Kobold half non-magical fire damage, Kinder-fresser feeding bonus).
    def self.effects_for(race:, miles_from_forest: 0, feeding: false)
      list = []
      if race == 'Kobold'
        list << Effects::Effect.new(
          id: 'racial_kobold_fire_resistance',
          name: 'Kobold Heat Resistance',
          source_type: :race,
          source_id: race,
          target: 'damage_multiplier_nonmagical_fire',
          operation: :percent,
          value: -50,
          source_page: 27
        )
      end
      if race.to_s.start_with?('Elf') && miles_from_forest.is_a?(Integer) && miles_from_forest.positive?
        %w[Strength Health].each do |ability|
          list << Effects::Effect.new(
            id: "racial_elf_forest_distance_#{ability.downcase}",
            name: 'Forest Separation Penalty',
            source_type: :race,
            source_id: race,
            target: "sub_ability.#{ability}",
            operation: :add,
            value: -miles_from_forest,
            source_page: 23
          )
        end
      end
      if race == 'Ogre, Kinder-fresser' && feeding
        list << Effects::Effect.new(
          id: 'racial_kinder_fresser_sanguine',
          name: 'Feeding Sanguine Bonus',
          source_type: :race,
          source_id: race,
          target: 'temperament.Sanguine',
          operation: :add,
          value: 50,
          source_page: 31
        )
      end
      list.freeze
    end
  end
end
