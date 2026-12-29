# frozen_string_literal: true
# pattern: Functional Core
# Reason: Audits year-by-year SP allocations against starting age, mandatory share, and prior-year practice (pp. 315-316).

require_relative 'skill_ledger'
require_relative 'skill_points'

module Fatal
  # Chronological year-by-year skill allocation verifier (pp. 315-316).
  module SkillChronology
    Issue = Data.define(:year, :code, :detail)

    def self.audit(character)
      domain = Rules.domain_for(character)
      raw = domain.snapshot.raw_data
      years = domain.anatomy.age_years
      return [Issue.new(year: 0, code: 'unknown_age', detail: nil)].freeze if years.nil?

      allocations = raw.fetch('skill_allocations', [])
      rolls = raw.fetch('skill_point_rolls', [])
      occ_start = Occupation.work_start_age(raw)
      issues = []

      SkillLedger.early_occupation_allocations(raw).each do |entry|
        issues << Issue.new(
          year: entry['year'],
          code: 'occupation_before_starting_age',
          detail: { 'starting_age' => occ_start, 'skill_id' => entry['skill_id'] }
        )
      end

      by_year = allocations.group_by { |a| a['year'] }

      race = raw.fetch('race')
      age = raw.fetch('age')

      (1..years).each do |y|
        rows = by_year.fetch(y, [])
        roll = rolls[y - 1]
        if roll.nil?
          issues << Issue.new(year: y, code: 'missing_roll', detail: nil)
        elsif rows.any? { |r| !r['points'].is_a?(Integer) }
          issues << Issue.new(year: y, code: 'invalid_points', detail: nil)
        else
          _, divisor = SkillPoints.rule_for(race: race, age: age, year: y)
          budget = SkillPoints.points(roll, divisor)
          spent = rows.sum { |r| r['points'] }

          if spent > budget
            issues << Issue.new(year: y, code: 'overspent_year_budget', detail: { 'spent' => spent, 'budget' => budget })
          end

          if budget >= 3 && spent == budget && rows.map { |r| [r['skill_id'], r['specialization']] }.uniq.size < 2
            issues << Issue.new(year: y, code: 'must_split_three_or_more_sp', detail: { 'budget' => budget })
          end
        end

        quota = SkillLedger.occupation_quota(raw, y)
        if quota && quota['status'] == 'unmet'
          issues << Issue.new(year: y, code: 'unmet_occupation_quota', detail: quota)
        end

        overflow = SkillLedger.unpracticed_occupation_overflow(raw, y)
        if overflow && overflow['overflow']&.positive?
          issues << Issue.new(year: y, code: 'unpracticed_occupation_overflow', detail: overflow)
        end
      end

      issues.freeze
    end
  end
end
