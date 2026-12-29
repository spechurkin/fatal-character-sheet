# frozen_string_literal: true
# pattern: Functional Core
# Reason: Provides read-only access to all 164 Corebook occupation profiles and wage calculations.

require 'json'

module Fatal
  # Structured occupation profiles from Chapter 7 (pp. 200-313).
  module OccupationProfiles
    DATA_PATH = File.expand_path('../../../data/occupation_profiles.json', __dir__)
    ADULT_OCCUPATIONS = %w[whore brotheler courtesan wench].freeze

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).each_with_object({}) do |(id, spec), acc|
        acc[id] = spec.freeze
      end.freeze
    end

    def self.for(id)
      catalog[id]
    end

    def self.adult?(id)
      ADULT_OCCUPATIONS.include?(id)
    end

    def self.estimate_level(years_worked)
      return 0 unless years_worked.is_a?(Integer) && years_worked >= 0

      Integer.sqrt(years_worked)
    end

    def self.daily_wages(id)
      catalog.dig(id, 'daily_wages')
    end
  end
end
