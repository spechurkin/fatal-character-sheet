# frozen_string_literal: true
# pattern: Functional Core
# Reason: Defines immutable character effect value objects and validation without side effects.

module Fatal
  module Effects
    SOURCE_TYPES = %i[
      race age occupation skill equipment wound disease poison condition
      mental_illness spell magic_item environment event aedile
    ].freeze
    OPERATIONS = %i[add percent override cap restrict periodic_damage periodic_heal].freeze
    STACKING_MODES = %i[stack highest replace unique].freeze
    SERIALIZED_KEYS = %w[
      active duration_rounds id name operation period_rounds priority
      remaining_rounds source_id source_page source_type stacking target value
    ].freeze
    OPTIONAL_KEYS = %w[elapsed_rounds].freeze

    def self.finite_numeric?(value)
      value.is_a?(Numeric) && !value.is_a?(Complex) && (!value.respond_to?(:finite?) || value.finite?)
    end

    # Immutable domain representation of a temporary or permanent mechanical effect.
    Effect = Data.define(
      :id, :name, :source_type, :source_id, :target, :operation, :value,
      :duration_rounds, :remaining_rounds, :period_rounds, :priority,
      :stacking, :source_page, :active, :elapsed_rounds
    ) do
      def initialize(
        id:,
        name:,
        source_type:,
        source_id: nil,
        target:,
        operation:,
        value:,
        duration_rounds: nil,
        remaining_rounds: duration_rounds,
        period_rounds: nil,
        priority: 0,
        stacking: :stack,
        source_page: nil,
        active: true,
        elapsed_rounds: 0
      )
        source_sym = source_type.is_a?(String) ? source_type.to_sym : source_type
        op_sym = operation.is_a?(String) ? operation.to_sym : operation
        stack_sym = stacking.is_a?(String) ? stacking.to_sym : stacking
        validate_fields!(id, name, source_sym, source_id, target, op_sym, value, duration_rounds, remaining_rounds, period_rounds, priority, stack_sym, source_page, active, elapsed_rounds)
        super(
          id: id.freeze,
          name: name.freeze,
          source_type: source_sym,
          source_id: source_id&.freeze,
          target: target.to_s.freeze,
          operation: op_sym,
          value: value,
          duration_rounds: duration_rounds,
          remaining_rounds: remaining_rounds,
          period_rounds: period_rounds,
          priority: priority,
          stacking: stack_sym,
          source_page: source_page,
          active: active,
          elapsed_rounds: elapsed_rounds
        )
      end

      def permanent?
        duration_rounds.nil?
      end

      def expired?
        !permanent? && remaining_rounds <= 0
      end

      def periodic?
        %i[periodic_damage periodic_heal].include?(operation)
      end

      def to_h
        {
          'id' => id,
          'name' => name,
          'source_type' => source_type.to_s,
          'source_id' => source_id,
          'target' => target,
          'operation' => operation.to_s,
          'value' => value,
          'duration_rounds' => duration_rounds,
          'remaining_rounds' => remaining_rounds,
          'period_rounds' => period_rounds,
          'priority' => priority,
          'stacking' => stacking.to_s,
          'source_page' => source_page,
          'active' => active,
          'elapsed_rounds' => elapsed_rounds
        }
      end

      def self.from_h(data)
        allowed = SERIALIZED_KEYS + OPTIONAL_KEYS
        unless data.is_a?(Hash) && data.keys.all? { |k| k.is_a?(String) } && (SERIALIZED_KEYS - data.keys).empty? && (data.keys - allowed).empty?
          raise Error.new('errors.invalid_effect')
        end

        new(
          id: data.fetch('id'),
          name: data.fetch('name'),
          source_type: data.fetch('source_type'),
          source_id: data.fetch('source_id'),
          target: data.fetch('target'),
          operation: data.fetch('operation'),
          value: data.fetch('value'),
          duration_rounds: data.fetch('duration_rounds'),
          remaining_rounds: data.fetch('remaining_rounds'),
          period_rounds: data.fetch('period_rounds'),
          priority: data.fetch('priority'),
          stacking: data.fetch('stacking'),
          source_page: data.fetch('source_page'),
          active: data.fetch('active'),
          elapsed_rounds: data.fetch('elapsed_rounds', 0)
        )
      end

      private

      def validate_fields!(id, name, source_sym, source_id, target, op_sym, value, duration_rounds, remaining_rounds, period_rounds, priority, stack_sym, source_page, active, elapsed_rounds)
        unless id.is_a?(String) && !id.strip.empty? && name.is_a?(String) && !name.strip.empty? &&
               SOURCE_TYPES.include?(source_sym) && (source_id.nil? || source_id.is_a?(String)) &&
               !target.to_s.strip.empty? &&
               OPERATIONS.include?(op_sym) && STACKING_MODES.include?(stack_sym) &&
               priority.is_a?(Integer) && [true, false].include?(active) &&
               elapsed_rounds.is_a?(Integer) && elapsed_rounds >= 0 &&
               (source_page.nil? || (source_page.is_a?(Integer) && source_page.positive?))
          raise Error.new('errors.invalid_effect')
        end
        unless duration_rounds.nil? || (duration_rounds.is_a?(Integer) && duration_rounds.positive?)
          raise Error.new('errors.invalid_effect')
        end
        if duration_rounds.nil?
          raise Error.new('errors.invalid_effect') unless remaining_rounds.nil?
        elsif !(remaining_rounds.is_a?(Integer) && (0..duration_rounds).cover?(remaining_rounds))
          raise Error.new('errors.invalid_effect')
        end
        if %i[periodic_damage periodic_heal].include?(op_sym)
          raise Error.new('errors.invalid_effect') unless period_rounds.is_a?(Integer) && period_rounds.positive? && value.is_a?(Integer) && value >= 0
        else
          raise Error.new('errors.invalid_effect') unless period_rounds.nil? || (period_rounds.is_a?(Integer) && period_rounds.positive?)
        end
        if %i[add percent override cap].include?(op_sym)
          raise Error.new('errors.invalid_effect') unless Effects.finite_numeric?(value)
        end
      end
    end
  end
end
