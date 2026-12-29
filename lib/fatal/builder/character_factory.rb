# frozen_string_literal: true
# pattern: Functional Core
# Reason: Orchestrates all six character creation workflows deterministically via seeded RNG.

require_relative 'character_session'

module Fatal
  module Builder
    # Supports random, guided, manual, hybrid, NPC, and batch character creation modes.
    class CharacterFactory
      SINGLE_MODES = %i[random guided manual hybrid npc].freeze
      BATCH_MODES = %i[random hybrid npc].freeze
      MODES = (SINGLE_MODES + [:batch]).freeze

      def self.create(mode:, seed: nil, name: '', race: 'Random', gender: 'Random', age_years: nil, abilities: nil, occupation_id: nil, overrides: {})
        mode_sym = mode.is_a?(String) ? mode.to_sym : mode
        raise Error.new('errors.invalid_creation_mode') unless SINGLE_MODES.include?(mode_sym)
        raise Error.new('errors.invalid_creation_mode') unless overrides.is_a?(Hash)
        if !%i[manual hybrid].include?(mode_sym) && (!abilities.nil? || !overrides.empty?)
          raise Error.new('errors.invalid_creation_mode')
        end

        used_seed = seed.nil? ? Random.new_seed : seed
        raise Error.new('errors.invalid_creation_mode') unless used_seed.is_a?(Integer)

        generator = Rules::Generator.new(random: Random.new(used_seed))
        raw = generator.generate(name: name, race: race, gender: gender, age_years: age_years)

        case mode_sym
        when :random
          raw = apply_occupation_pin_to_raw(raw, occupation_id) if occupation_id
          Domain::Character.from(raw)
        when :guided
          session = CharacterSession.new(raw, mode: :strict)
          session = apply_occupation_pin_to_session(session, occupation_id) if occupation_id
          session
        when :manual
          session = CharacterSession.new(raw, mode: :constructor)
          apply_subability_pins!(session, abilities) if abilities
          apply_subability_pins!(session, overrides) unless overrides.empty?
          session = apply_occupation_pin_to_session(session, occupation_id) if occupation_id
          session
        when :hybrid
          session = CharacterSession.new(raw, mode: :constructor)
          apply_subability_pins!(session, abilities) if abilities
          apply_subability_pins!(session, overrides) unless overrides.empty?
          session = apply_occupation_pin_to_session(session, occupation_id) if occupation_id
          session.character
        when :npc
          if occupation_id
            session = CharacterSession.new(raw, mode: :constructor)
            session = apply_occupation_pin_to_session(session, occupation_id)
            return session.character
          end
          Domain::Character.from(raw)
        end
      end

      def self.generate_batch(count:, seed: nil, mode: :random, **options)
        unless count.is_a?(Integer) && (1..1000).cover?(count)
          raise Error.new('errors.invalid_creation_mode')
        end

        used_seed = seed.nil? ? Random.new_seed : seed
        raise Error.new('errors.invalid_creation_mode') unless used_seed.is_a?(Integer)

        mode_sym = mode.is_a?(String) ? mode.to_sym : mode
        raise Error.new('errors.invalid_creation_mode') unless BATCH_MODES.include?(mode_sym)

        master_rng = Random.new(used_seed)
        Array.new(count) do
          item_seed = master_rng.rand(1..(2 ** 30))
          create(mode: mode_sym, seed: item_seed, **options)
        end.freeze
      end

      def self.apply_subability_pins!(session, pins)
        raise Error.new('errors.invalid_creation_mode') unless pins.is_a?(Hash)

        pins.each do |group, values|
          unless Rules::ABILITIES.key?(group) && values.is_a?(Hash)
            raise Error.new('errors.invalid_ability', ability: group.to_s)
          end

          values.each do |subability, value|
            session.override_subability(group, subability, value)
          end
        end
      end

      def self.apply_occupation_pin_to_raw(raw, occupation_id)
        if Occupation.options(raw).include?(occupation_id)
          Occupation.choose(raw, occupation_id)
        else
          Occupation.override(raw, occupation_id)
        end
      end

      def self.apply_occupation_pin_to_session(session, occupation_id)
        session.apply do |raw|
          if session.mode == :strict
            raise Error.new('errors.strict_mode_override') unless Occupation.options(raw).include?(occupation_id)

            Occupation.choose(raw, occupation_id)
          else
            apply_occupation_pin_to_raw(raw, occupation_id)
          end
        end
        session
      end

      private_class_method :apply_subability_pins!, :apply_occupation_pin_to_raw, :apply_occupation_pin_to_session
    end
  end
end
