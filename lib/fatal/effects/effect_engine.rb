# frozen_string_literal: true
# pattern: Functional Core
# Reason: Resolves stacking, priority order, calculation traces, and round-based expiration purely.

require_relative 'effect'
require_relative '../core/dice_engine'

module Fatal
  module Effects
    TickEvent = Data.define(:type, :effect_id, :effect_name, :target, :amount, :round_offset, :source_page)

    # Pure engine evaluating active effects, conflicts, calculation traces, and time progression.
    module EffectEngine
      OPERATION_ORDER = { add: 0, percent: 1, cap: 2, override: 3 }.freeze
      # Guards against unbounded TickEvent array allocation on multi-year per-round effects.
      MAX_TICK_EVENTS_PER_EFFECT = 100_000

      def self.apply_to(target:, base_value:, effects:)
        raise Error.new('errors.invalid_effect') unless Effects.finite_numeric?(base_value) && effects.is_a?(Array)

        target_key = target.to_s
        matching = effects.select { |effect| effect.active && !effect.expired? && effect.target == target_key && OPERATION_ORDER.key?(effect.operation) }
        resolved = resolve_conflicts(matching)
        sorted = resolved.sort_by { |effect| [effect.priority, OPERATION_ORDER.fetch(effect.operation), effect.id] }

        current = base_value
        steps = []
        sorted.each do |effect|
          before = current
          case effect.operation
          when :add
            current += effect.value
            formula = "#{before} + #{effect.value}"
          when :percent
            current = Rational(current * (100 + effect.value), 100).truncate
            formula = "trunc(#{before} * (100 + #{effect.value}) / 100)"
          when :cap
            current = [current, effect.value].min
            formula = "min(#{before}, #{effect.value})"
          when :override
            current = effect.value
            formula = "override(#{effect.value})"
          end
          steps << Core::DiceEngine::TraceStep.new(
            label: effect.name,
            source: "#{effect.source_type}:#{effect.source_id || effect.id}",
            operation: effect.operation,
            value: effect.value,
            formula: formula
          )
        end

        Core::DiceEngine::CalculationTrace.new(
          target: target_key,
          base: base_value,
          steps: steps.freeze,
          total: current,
          source_page: sorted.filter_map(&:source_page).uniq.freeze
        )
      end

      def self.restricted?(target:, effects:)
        target_key = target.to_s
        effects.any? { |effect| effect.active && !effect.expired? && effect.target == target_key && effect.operation == :restrict }
      end

      def self.advance(effects, rounds:)
        raise Error.new('errors.invalid_effect') unless effects.is_a?(Array) && rounds.is_a?(Integer) && rounds >= 0
        return [effects.dup.freeze, [].freeze] if rounds.zero?

        updated = []
        events = []

        effects.each do |effect|
          if effect.expired?
            next
          elsif !effect.active
            updated << effect
          elsif effect.permanent?
            elapsed_before = effect.elapsed_rounds
            if effect.periodic?
              collect_period_ticks(events, effect, elapsed_before, rounds)
              updated << effect.with(elapsed_rounds: elapsed_before + rounds)
            else
              updated << effect
            end
          else
            effective_rounds = [rounds, effect.remaining_rounds].min
            if effect.periodic?
              elapsed_before = effect.duration_rounds - effect.remaining_rounds
              collect_period_ticks(events, effect, elapsed_before, effective_rounds)
            end
            new_remaining = effect.remaining_rounds - rounds
            if new_remaining <= 0
              events << TickEvent.new(
                type: :expired,
                effect_id: effect.id,
                effect_name: effect.name,
                target: effect.target,
                amount: 0,
                round_offset: effect.remaining_rounds,
                source_page: effect.source_page
              )
            else
              updated << effect.with(remaining_rounds: new_remaining)
            end
          end
        end

        [updated.freeze, events.freeze]
      end

      def self.valid_list?(raw_effects)
        return false unless raw_effects.is_a?(Array)

        raw_effects.all? do |item|
          Effect.from_h(item)
          true
        rescue Error
          false
        end
      end

      def self.serialize(effects)
        effects.map(&:to_h)
      end

      def self.deserialize(raw_effects)
        raise Error.new('errors.invalid_effect') unless raw_effects.is_a?(Array)

        raw_effects.map { |entry| Effect.from_h(entry) }.freeze
      end

      # Steps directly across period boundaries and caps allocation on huge tick storms.
      def self.collect_period_ticks(events, effect, elapsed_before, limit)
        period = effect.period_rounds
        first = period - (elapsed_before % period)
        return if first > limit

        tick_count = ((limit - first) / period) + 1
        if tick_count > MAX_TICK_EVENTS_PER_EFFECT
          raise Error.new('errors.invalid_effect', tick_count: tick_count, max_ticks: MAX_TICK_EVENTS_PER_EFFECT)
        end

        first.step(by: period, to: limit) do |offset|
          events << TickEvent.new(
            type: effect.operation,
            effect_id: effect.id,
            effect_name: effect.name,
            target: effect.target,
            amount: effect.value,
            round_offset: offset,
            source_page: effect.source_page
          )
        end
      end

      def self.resolve_conflicts(effects)
        grouped = effects.group_by(&:operation)
        selected = []
        grouped.each do |operation, group|
          replacements = group.select { |effect| effect.stacking == :replace }
          if replacements.any?
            selected << replacements.each_with_index.max_by { |effect, index| [effect.priority, index] }.first
            next
          end

          if group.any? { |effect| effect.stacking == :highest }
            winner = if operation == :cap
                       group.min_by { |effect| [effect.value, -effect.priority, effect.id] }
                     else
                       group.max_by { |effect| [effect.value, effect.priority, effect.id] }
                     end
            selected << winner
            next
          end

          seen = {}
          group.each do |effect|
            if effect.stacking == :unique
              key = [effect.source_type, effect.source_id || effect.id]
              next if seen[key]

              seen[key] = true
            end
            selected << effect
          end
        end
        selected
      end

      private_class_method :collect_period_ticks, :resolve_conflicts
    end
  end
end
