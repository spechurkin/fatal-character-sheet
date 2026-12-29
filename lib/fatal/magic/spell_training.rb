# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes spell-point investment modifiers and cast-time adjustments purely.

module Fatal
  # Specific-spell investment, p. 381. Applicable spell parameters are referee decisions.
  class SpellTraining
    def self.effect(specialty:, points:)
      return nil unless specialty.is_a?(String) && !specialty.empty?
      return nil unless points.is_a?(Integer) && points >= 0

      { 'parameter_percent' => points, 'casting_time_percent' => -points }
    end
  end
end
