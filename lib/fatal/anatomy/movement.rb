# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static sprint catalog from JSON and computes movement speeds purely.

require 'json'

module Fatal
  # Unencumbered movement from the Physical Fitness tables (pp. 75–76, 382).
  class Movement
    DATA_PATH = File.expand_path('../../../data/sprint.json', __dir__)
    AGILITY_STAGES = %w[armor injury load].freeze
    SPEEDS = { 'sprint' => Rational(1), 'run' => Rational(3, 4), 'brisk_jog' => Rational(13, 20),
               'jog' => Rational(1, 2), 'walk' => Rational(1, 4),
               'hands_knees' => Rational(1, 10), 'prone' => Rational(1, 20) }.freeze

    def self.table
      @table ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8'))
    end

    def self.sprint(physical_fitness:, height_inches:)
      return nil unless physical_fitness.is_a?(Integer) && (1..300).cover?(physical_fitness)
      return nil unless height_inches.is_a?(Numeric) && height_inches.finite? && height_inches >= 12 && height_inches < 168

      height_band = (height_inches.floor - 12) / 12
      table.fetch('feet_per_round').fetch((physical_fitness - 1) / 6).fetch(height_band)
    end

    # The book leaves gaps between percentage ranges and overlaps at 95%.
    def self.encumbrance(load:, dead_lift:)
      return nil unless load.is_a?(Numeric) && load.finite? && load >= 0 && dead_lift.is_a?(Numeric) && dead_lift.positive?

      percent = Rational(load.to_s) * 100 / dead_lift.to_r
      return nil if (percent >= 25 && percent < 26) || (percent > 50 && percent < 51) ||
                    (percent > 75 && percent < 76) || percent == 95
      return Rational(1) if percent < 25
      return Rational(3, 4) if percent <= 50
      return Rational(1, 2) if percent <= 75
      return Rational(1, 4) if percent < 95

      Rational(0)
    end

    def self.encumbered_agility(agility:, movement_factor:)
      factors = { Rational(1) => Rational(1), Rational(3, 4) => Rational(95, 100),
                  Rational(1, 2) => Rational(85, 100), Rational(1, 4) => Rational(75, 100) }
      factor = factors[movement_factor.to_r] if movement_factor.is_a?(Numeric)
      factor && agility * factor
    end

    def self.valid_agility_order?(order)
      order.is_a?(Array) && order.length == 3 && order.all? { |item| item.is_a?(String) } && order.sort == AGILITY_STAGES
    end

    def self.choose_agility_order(character, order)
      Rules.validate!(character)
      raise Error.new('errors.invalid_agility_order') unless order.nil? || valid_agility_order?(order)

      order ? character.merge('agility_order' => order.dup) : character.reject { |key, _| key == 'agility_order' }
    end

    # The order of armor, load, and injury adjustments is not specified (pp. 455, 473, 840).
    def self.effective_agility(agility:, load:, dead_lift:, armor_penalty:, injury_factor: Rational(1), order: nil)
      return nil unless injury_factor
      if order
        raise Error.new('errors.invalid_agility_order') unless valid_agility_order?(order)

        factor = load.nil? ? Rational(1) : encumbrance(load: load, dead_lift: dead_lift)
        return nil unless factor && encumbered_agility(agility: 1, movement_factor: factor)

        return order.reduce(agility) do |value, stage|
          case stage
          when 'armor' then value + armor_penalty
          when 'injury' then (value * injury_factor).truncate
          when 'load' then encumbered_agility(agility: value, movement_factor: factor).truncate
          else
            # type code here
          end
        end
      end
      if injury_factor != 1
        return nil unless armor_penalty.zero?
        return nil if !load.nil? && encumbrance(load: load, dead_lift: dead_lift) != Rational(1)

        return (agility * injury_factor).truncate
      end

      adjusted = agility + armor_penalty
      return adjusted if load.nil?

      factor = encumbrance(load: load, dead_lift: dead_lift)
      return nil if armor_penalty != 0 && factor != Rational(1)

      encumbered_agility(agility: adjusted, movement_factor: factor)&.truncate
    end

    def self.profile(physical_fitness:, height_inches:)
      value = sprint(physical_fitness: physical_fitness, height_inches: height_inches)
      return nil unless value

      SPEEDS.transform_values { |factor| factor * value }
    end
  end
end

