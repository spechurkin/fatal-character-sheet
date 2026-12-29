# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates armor proficiency thresholds and bonuses purely.

require_relative '../core/i18n'

module Fatal
  # Armor proficiency effects are conditional on wearing the armor (pp. 325–326).
  class ArmorTraining
    GENERAL_TYPES = %w[light medium heavy].freeze

    def self.general_type(name)
      return nil unless name.is_a?(String)

      GENERAL_TYPES.find do |id|
        ([id] + I18n.locales.map { |locale| I18n.t(locale, "armor_types.#{id}") }).any? { |value| value.casecmp?(name) }
      end
    end

    def self.effect(id:, specialty:, points:)
      return nil unless %w[armor_general_type armor_specific].include?(id) && specialty.is_a?(String)
      raise ArgumentError, 'invalid armor skill points' unless points.is_a?(Integer) && points >= 0

      if id == 'armor_general_type'
        return { 'status' => 'unknown_type' } unless general_type(specialty)

        { 'status' => 'known', 'armor' => points >= 5 ? 1 : 0, 'seconds' => 0, 'over_limit' => points > 5 }
      else
        steps = points / 5
        { 'status' => 'known', 'armor' => steps * 2, 'seconds' => steps, 'over_limit' => false }
      end
    end
  end
end
