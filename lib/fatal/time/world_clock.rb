# frozen_string_literal: true
# pattern: Functional Core
# Reason: Advances relative elapsed rounds and coordinates EffectEngine with GameTime natural healing.

require_relative '../core/error'
require_relative '../core/rule_settings'
require_relative '../effects/effect_engine'
require_relative '../life/game_time'

module Fatal
  module Time
    # Game clock tracking rounds (3s, 20/min), minutes, hours, and days without inventing ambiguous lunar calendars (pp. 146, 471, 481-482).
    class WorldClock
      ROUNDS_PER_MINUTE = 20
      ROUNDS_PER_HOUR = ROUNDS_PER_MINUTE * 60
      ROUNDS_PER_DAY = ROUNDS_PER_HOUR * 24
      ROUNDS_PER_WEEK = ROUNDS_PER_DAY * 7
      DAYS_PER_YEAR_APPROX = 365
      ROUNDS_PER_YEAR = DAYS_PER_YEAR_APPROX * ROUNDS_PER_DAY
      FIXED_MONTH_DAYS = 28

      AdvanceResult = Data.define(:clock, :effects, :character, :effect_events, :days_crossed)

      attr_reader :elapsed_rounds, :months_elapsed, :years_elapsed

      def initialize(elapsed_rounds: 0, months_elapsed: 0, years_elapsed: 0)
        unless [elapsed_rounds, months_elapsed, years_elapsed].all? { |v| v.is_a?(Integer) && v >= 0 }
          raise Error.new('errors.invalid_game_time')
        end

        @elapsed_rounds = elapsed_rounds
        @months_elapsed = months_elapsed
        @years_elapsed = years_elapsed
      end

      def elapsed_minutes
        @elapsed_rounds / ROUNDS_PER_MINUTE
      end

      def elapsed_hours
        @elapsed_rounds / ROUNDS_PER_HOUR
      end

      def elapsed_days
        @elapsed_rounds / ROUNDS_PER_DAY
      end

      def elapsed_weeks
        @elapsed_rounds / ROUNDS_PER_WEEK
      end

      def advance(rounds: 0, minutes: 0, hours: 0, days: 0, weeks: 0, months: 0, years: 0, effects: [], character: nil, stabilized: false, rule_settings: Core::RuleSettings.default)
        inputs = [rounds, minutes, hours, days, weeks, months, years]
        raise Error.new('errors.invalid_game_time') unless inputs.all? { |v| v.is_a?(Integer) && v >= 0 }
        if months.positive? && rule_settings.calendar_month_days == :unresolved
          raise Error.new('errors.unresolved_calendar_month')
        end

        month_rounds = months * FIXED_MONTH_DAYS * ROUNDS_PER_DAY
        added_rounds = rounds +
                       (minutes * ROUNDS_PER_MINUTE) +
                       (hours * ROUNDS_PER_HOUR) +
                       (days * ROUNDS_PER_DAY) +
                       (weeks * ROUNDS_PER_WEEK) +
                       month_rounds +
                       (years * ROUNDS_PER_YEAR)

        new_rounds = @elapsed_rounds + added_rounds
        days_before = elapsed_days
        days_after = new_rounds / ROUNDS_PER_DAY
        days_crossed = days_after - days_before
        years_crossed = (new_rounds / ROUNDS_PER_YEAR) - (@elapsed_rounds / ROUNDS_PER_YEAR)

        updated_effects, effect_events = Effects::EffectEngine.advance(effects, rounds: added_rounds)

        updated_character = character
        if character && days_crossed.positive?
          ready_char = character.key?('game_time') ? character : GameTime.start(character)
          updated_character = GameTime.advance(ready_char, days: days_crossed, stabilized: stabilized)
        end

        next_clock = self.class.new(
          elapsed_rounds: new_rounds,
          months_elapsed: @months_elapsed + months,
          years_elapsed: @years_elapsed + years_crossed
        )
        AdvanceResult.new(
          clock: next_clock,
          effects: updated_effects,
          character: updated_character,
          effect_events: effect_events,
          days_crossed: days_crossed
        )
      end

      def to_h
        {
          'elapsed_rounds' => @elapsed_rounds,
          'months_elapsed' => @months_elapsed,
          'years_elapsed' => @years_elapsed
        }
      end

      def self.from_h(data)
        unless data.is_a?(Hash) && data.keys.sort == %w[elapsed_rounds months_elapsed years_elapsed]
          raise Error.new('errors.invalid_game_time')
        end

        new(
          elapsed_rounds: data.fetch('elapsed_rounds'),
          months_elapsed: data.fetch('months_elapsed'),
          years_elapsed: data.fetch('years_elapsed')
        )
      end

      def ==(other)
        other.is_a?(self.class) && to_h == other.to_h
      end

      alias eql? ==

      def hash
        to_h.hash
      end
    end
  end
end
