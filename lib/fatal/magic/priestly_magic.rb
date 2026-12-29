# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates hierophant and chancellor priestly spell rules purely.

module Fatal
  # Piety's effect on priestly spells, p. 262.
  class PriestlyMagic
    TABLE = [[1, 5, -100], [6, 15, -75], [16, 30, -50], [31, 70, -25], [71, 85, 0], [86, 95, 10], [96, 100, 25]].freeze

    def self.effect(value)
      return nil unless value.is_a?(Numeric) && value.finite?

      row = TABLE.find { |low, high, _| value >= low && value <= high }
      row && row[2]
    end

    def self.for_character(character)
      return nil unless character['version'] >= 18

      effect(Piety.result(character)['value'])
    end
  end
end
