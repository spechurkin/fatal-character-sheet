# frozen_string_literal: true
# pattern: Functional Core

module Fatal
  module Domain
    # Initial occupation determination, racial conflicts, requirements, and choices (pp. 200-313).
    class OccupationProfile
      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def supported?
        @snapshot.supports?(:occupation)
      end

      def result
        return @result if defined?(@result)
        return @result = nil unless supported?

        @result = Occupation.result(@snapshot.raw_data)
      end

      def status
        result&.fetch('status')
      end

      def id
        status == 'selected' ? result.fetch('id') : nil
      end

      def mode
        supported? ? Occupation.mode(@snapshot.raw_data) : nil
      end

      def options
        supported? ? Occupation.options(@snapshot.raw_data) : [].freeze
      end

      def manual_options
        supported? ? Occupation.all_options(@snapshot.raw_data) : [].freeze
      end

      def override_id
        supported? ? Occupation.override_id(@snapshot.raw_data) : nil
      end

      def overridden?
        !override_id.nil?
      end

      def rule_result
        supported? ? Occupation.rule_result(@snapshot.raw_data) : nil
      end

      def source
        @snapshot.choice(:occupation_source) || 'social'
      end

      def social_result
        supported? ? Occupation.social_result(@snapshot.raw_data) : nil
      end

      def racial_roll
        @snapshot.roll(:racial_occupation_roll)
      end

      def racial_id
        return nil unless racial_roll

        RacialOccupation.result(race: @snapshot.race, roll: racial_roll)
      end

      def racial_conflict?
        return false if overridden?
        return false unless racial_id && supported?

        social = social_result
        social['status'] != 'selected' || social['id'] != racial_id
      end

      def start_age
        @character.anatomy.has_age? ? Occupation.start_age(@snapshot.raw_data) : nil
      end

      def work_start_age
        @character.anatomy.has_age? ? Occupation.work_start_age(@snapshot.raw_data) : nil
      end

      def experience_years
        return nil unless work_start_age

        @character.anatomy.age_years - work_start_age
      end

      def estimated_level
        return nil unless id && id != 'slave' && experience_years&.positive?

        Integer.sqrt(experience_years)
      end

      def requirements
        return @requirements if defined?(@requirements)
        return @requirements = nil unless id

        @requirements = OccupationRequirements.evaluate(@snapshot.raw_data, id: id)
      end

      def skills_complete?
        supported? && OccupationSkills.complete?(@snapshot.raw_data)
      end

      def weapons_pending?
        supported? && OccupationSkills.weapons_pending?(@snapshot.raw_data)
      end

      def pending_specialty_keys
        return [].freeze unless id

        available = OccupationSkills::SPECIALTY_POINTS[id] || {}
        (available.keys - OccupationSkills.specialties(@snapshot.raw_data).keys).freeze
      end

      def specialties_pending?
        pending_specialty_keys.any?
      end
    end
  end
end
