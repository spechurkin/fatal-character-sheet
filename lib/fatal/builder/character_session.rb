# frozen_string_literal: true
# pattern: Functional Core

require_relative 'pending_decisions'

module Fatal
  module Builder
    OverrideEntry = Data.define(:field, :previous_value, :new_value)

    # Immutable character editing session with Strict/Constructor policy and Undo/Redo history.
    class CharacterSession
      MODES = %i[strict constructor].freeze
      MAX_HISTORY = 100

      attr_reader :character, :mode

      def initialize(character_or_hash, mode: :strict)
        raise ArgumentError, "Unsupported mode: #{mode}" unless MODES.include?(mode)

        @mode = mode
        @character = Domain::Character.from(character_or_hash)
        @undo_stack = []
        @redo_stack = []
      end

      def switch_mode(new_mode)
        raise ArgumentError, "Unsupported mode: #{new_mode}" unless MODES.include?(new_mode)

        @mode = new_mode
        self
      end

      def can_undo?
        !@undo_stack.empty?
      end

      def can_redo?
        !@redo_stack.empty?
      end

      def overrides
        @character.snapshot.overrides
      end

      def overridden?
        !overrides.empty?
      end

      def pending_decisions
        @character.pending_decisions
      end

      # Applies a standard rule-compliant state transition (callable in both :strict and :constructor modes).
      def apply(&block)
        raise ArgumentError, 'Transition block required' unless block

        next_character = @character.apply_transition(overrides: overrides, &block)
        commit(next_character)
      end

      # Overrides a raw base sub-ability roll (requires :constructor mode).
      def override_subability(group, subability, value)
        ensure_constructor_mode!
        unless Rules::ABILITIES.fetch(group, []).include?(subability) && value.is_a?(Integer) && (1..199).cover?(value)
          raise Error.new('errors.invalid_ability', ability: group)
        end

        previous = @character.abilities.base_scores.fetch(group).fetch(subability)
        return @character if previous == value

        entry = OverrideEntry.new(field: "abilities.#{group}.#{subability}", previous_value: previous, new_value: value)
        next_overrides = (overrides.to_a + [entry]).freeze
        next_character = @character.apply_transition(overrides: next_overrides) do |raw|
          history = raw.fetch('ability_override_history', [])
          raw['ability_override_history'] = history + [{ 'group' => group, 'subability' => subability, 'previous' => previous, 'value' => value, 'after_attempt' => raw.fetch('alternative_ability_attempts', []).length }]
          raw
        end
        commit(next_character)
      end

      def undo
        raise Error.new('errors.nothing_to_undo') unless can_undo?

        @redo_stack.push(@character)
        @character = @undo_stack.pop
      end

      def redo
        raise Error.new('errors.nothing_to_redo') unless can_redo?

        @undo_stack.push(@character)
        @character = @redo_stack.pop
      end

      def to_h
        @character.to_h
      end

      private

      def ensure_constructor_mode!
        raise Error.new('errors.strict_mode_override') unless @mode == :constructor
      end

      def commit(next_character)
        return @character if next_character == @character && next_character.snapshot.overrides == @character.snapshot.overrides

        @undo_stack.push(@character)
        @undo_stack.shift if @undo_stack.size > MAX_HISTORY
        @redo_stack.clear
        @character = next_character
      end
    end
  end
end
