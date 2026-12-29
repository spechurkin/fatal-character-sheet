# frozen_string_literal: true
# pattern: Functional Core

module Fatal
  module Domain
    # Defenses, initiative modifier, movement speeds, and encumbrance scaling (pp. 44, 472-475).
    class CombatLoadout
      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def base_armor
        CombatProfile::BASE_ARMOR.fetch(@snapshot.race)
      end

      def head_protection
        zonal_protection
      end

      def zonal_protection
        return @zonal_protection if defined?(@zonal_protection)

        @zonal_protection = Armor.zonal_protection(@snapshot.raw_data)
      end

      def unarmored_defense
        return @unarmored_defense if defined?(@unarmored_defense)

        @unarmored_defense = CombatProfile.unarmored(@snapshot.raw_data)
      end

      def reaction_initiative_modifier
        return @reaction_initiative_modifier if defined?(@reaction_initiative_modifier)

        @reaction_initiative_modifier = CombatProfile.reaction_modifier(@snapshot.raw_data)
      end

      def movement_profile
        return @movement_profile if defined?(@movement_profile)
        return @movement_profile = nil unless @character.anatomy.has_body? && @character.abilities.ability_resolved?('Physical Fitness')

        fitness = @character.abilities.score('Physique', 'Physical Fitness')
        height = @character.anatomy.current_body.fetch('height_inches')
        @movement_profile = Movement.profile(physical_fitness: fitness, height_inches: height)
      end

      def encumbrance_factor
        return @encumbrance_factor if defined?(@encumbrance_factor)

        load = @character.wealth.carried_weight
        return @encumbrance_factor = nil if load.nil?

        dead_lift = @character.abilities.lifting&.fetch('dead_lift')
        @encumbrance_factor = Movement.encumbrance(load: load, dead_lift: dead_lift)
      end

      def injury_mobility
        raw = @snapshot.raw_data
        return 'none' if raw.fetch('wounds', []).empty?

        Wounds.state(raw)&.fetch('mobility') || 'unresolved'
      end

      def injury_speed_limit(loaded: false, walking_stick: false, crawl_style: 'hands_knees')
        unless [true, false].include?(loaded) && [true, false].include?(walking_stick) && %w[hands_knees prone].include?(crawl_style)
          raise ArgumentError, 'invalid movement context'
        end
        return nil unless movement_profile

        limit = injury_mobility
        return nil if limit == 'unresolved'

        mode = if limit == 'none'
                 'sprint'
               elsif limit == 'walk' || walking_stick
                 'walk'
               else
                 crawl_style
               end
        factor = loaded ? encumbrance_factor : Rational(1)
        factor && movement_profile.fetch(mode) * factor
      end

      def loaded_sprint
        return nil unless encumbrance_factor && movement_profile

        movement_profile.fetch('sprint') * encumbrance_factor
      end

      def loaded_agility
        return nil unless encumbrance_factor

        @character.abilities.effective_agility
      end
    end
  end
end
