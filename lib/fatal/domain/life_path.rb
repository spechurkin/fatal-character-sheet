# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives social and life-path details from a character snapshot.

module Fatal
  module Domain
    YearRecord = Data.define(:year, :budget, :spent, :remaining, :allocations, :occupation_quota)

    # Social background, piety, language profile, and annual timeline (pp. 89, 102, 146-149, 315).
    class LifePath
      NEVERIA_CURRENT_YEAR = 5100

      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def has_social?
        @snapshot.supports?(:social)
      end

      def sexuality
        return @sexuality if defined?(@sexuality)
        return @sexuality = nil unless @character.adult?

        @sexuality = Sexuality.result(@snapshot.raw_data)
      end

      def debauchery
        return @debauchery if defined?(@debauchery)
        return @debauchery = nil unless @character.adult?

        @debauchery = Debauchery.result(@snapshot.raw_data)
      end

      def marital_status
        return @marital_status if defined?(@marital_status)

        @marital_status = MaritalStatus.result(@snapshot.raw_data)
      end

      def mental_illnesses
        return @mental_illnesses if defined?(@mental_illnesses)
        return @mental_illnesses = nil unless @character.adult?

        @mental_illnesses = MentalIllnesses.result(@snapshot.raw_data)
      end

      def social_data
        @snapshot.roll(:social)
      end

      def birthday_year_ky
        return nil unless has_social? && @character.anatomy.has_age?

        NEVERIA_CURRENT_YEAR - @character.anatomy.age_years
      end

      def social_row
        return @social_row if defined?(@social_row)
        return @social_row = nil unless has_social? && social_data['class_roll']

        @social_row = Social.row(race: @snapshot.race, roll: social_data.fetch('class_roll'), birth_status: social_data.fetch('birth_status')
        )
      end

      def social_class
        social_row&.first
      end

      def literate?
        social_row ? social_row[3] : nil
      end

      def starting_funds_sp
        return nil unless social_row

        social_data.fetch('funds_rolls').sum
      end

      def starting_coin_weights
        return nil unless starting_funds_sp

        Currency.coin_weight_options(starting_funds_sp)
      end

      def birthplace
        return nil unless social_row

        Social.birthplace(social_data, race: @snapshot.race)
      end

      def piety
        return @piety if defined?(@piety)
        return @piety = nil unless @snapshot.supports?(:piety)

        @piety = Piety.result(@snapshot.raw_data)
      end

      def language_profile
        return @language_profile if defined?(@language_profile)

        @language_profile = Languages.profile(@snapshot.raw_data)
      end

      def native_language
        @snapshot.choice(:native_language)
      end

      def druid_written_languages
        Languages.druid_written(@snapshot.raw_data)
      end

      def druid_literacy_status
        Languages.druid_literacy_status(@snapshot.raw_data)
      end

      def trait_languages
        Languages.trait_languages(@snapshot.raw_data)
      end

      def year_records
        return @year_records if defined?(@year_records)
        return @year_records = [].freeze unless @snapshot.supports?(:skill_point_rolls)

        rolls = @snapshot.roll(:skill_point_rolls)
        allocations = @snapshot.supports?(:skill_allocations) ? @snapshot.choice(:skill_allocations, []) : []
        by_year = allocations.group_by { |entry| entry.fetch('year') }
        age = @character.anatomy.age_data
        @year_records = rolls.each_with_index.map do |roll, idx|
          year = idx + 1
          _, divisor = SkillPoints.rule_for(race: @snapshot.race, age: age, year: year)
          budget = SkillPoints.points(roll, divisor)
          entries = (by_year[year] || []).freeze
          spent = entries.sum { |entry| entry.fetch('points') }
          quota = @snapshot.supports?(:occupation) ? SkillLedger.occupation_quota(@snapshot.raw_data, year) : nil
          YearRecord.new(year: year, budget: budget, spent: spent, remaining: budget - spent, allocations: entries, occupation_quota: quota
          )
        end.freeze
      end

      def early_occupation_allocations
        return [].freeze unless @snapshot.supports?(:occupation) && @snapshot.supports?(:skill_allocations)

        SkillLedger.early_occupation_allocations(@snapshot.raw_data)
      end
    end
  end
end
