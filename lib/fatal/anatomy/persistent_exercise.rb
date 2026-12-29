# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes Persistent Exercise gains, detraining losses, and fat accumulation purely (pp. 98-99).

require_relative '../core/skill_modifier'

module Fatal
  # Persistent Exercise rules for Physical Fitness, Strength, and Intelligence sub-abilities (pp. 98-99).
  module PersistentExercise
    PHYSICAL_ABILITIES = ['Physical Fitness', 'Strength'].freeze
    MENTAL_ABILITIES = %w[Language Math Analytic Spatial].freeze
    ELIGIBLE_ABILITIES = (PHYSICAL_ABILITIES + MENTAL_ABILITIES).freeze

    INTERVALS = {
      '3_months' => { 'th' => 7, 'gain_sides' => 20 }.freeze,
      '6_months' => { 'th' => 11, 'gain_sides' => 20 }.freeze,
      '1_year' => { 'th' => 13, 'gain_sides' => 12 }.freeze,
      '2_years' => { 'th' => 18, 'gain_sides' => 10 }.freeze,
      '4_years' => { 'th' => 21, 'gain_sides' => 8 }.freeze,
      '8_years' => { 'th' => 24, 'gain_sides' => 6 }.freeze,
      '16_years' => { 'th' => 25, 'gain_sides' => 4 }.freeze
    }.freeze

    FAT_LOCATIONS = [
      [20, 'waist'],
      [40, 'buttocks'],
      [60, 'buttocks_and_thighs'],
      [80, 'buttocks_and_waist'],
      [100, 'evenly_distributed']
    ].freeze

    def self.eligible?(subability)
      ELIGIBLE_ABILITIES.include?(subability)
    end

    # Must pass Common Sense TH 18 to exercise effectively (p. 99).
    def self.roll_method_check(common_sense_score:, random: Random.new)
      mod = SkillModifier.for(common_sense_score)
      return nil unless mod

      dice = Array.new(3) { random.rand(1..10) }
      total = dice.sum + mod
      {
        'dice' => dice.freeze,
        'modifier' => mod,
        'total' => total,
        'threshold' => 18,
        'passed' => total >= 18,
        'source_page' => 99
      }.freeze
    end

    # Physical exercise interval check: unmodified 3d10 > TH grants (1dN)% (p. 99).
    def self.roll_physical_interval(interval_key:, current_score:, random: Random.new)
      rule = INTERVALS[interval_key]
      return nil unless rule && current_score.is_a?(Integer)

      dice = Array.new(3) { random.rand(1..10) }
      total = dice.sum
      passed = total > rule.fetch('th')
      gain_percent = passed ? random.rand(1..rule.fetch('gain_sides')) : 0
      points_gained = passed ? Rational(current_score * gain_percent, 100).truncate : 0
      {
        'interval' => interval_key,
        'dice' => dice.freeze,
        'total' => total,
        'threshold' => rule.fetch('th'),
        'passed' => passed,
        'gain_percent' => gain_percent,
        'points_gained' => points_gained,
        'source_page' => 99
      }.freeze
    end

    # Detraining when stopping physical exercise (p. 99).
    def self.roll_detraining(years_exercised:, gains:, random: Random.new)
      unless years_exercised.is_a?(Numeric) && years_exercised >= 0 && gains.is_a?(Integer) && gains >= 0
        raise Error.new('errors.invalid_ability', ability: 'Physical Fitness')
      end

      loss_pct = if years_exercised <= 1
                   random.rand(1..100)
                 else
                   (random.rand(1..100) - Array.new(3) { random.rand(1..20) }.sum).abs
                 end
      days = if years_exercised <= 1
               20 + random.rand(1..100)
             else
               20 + Array.new(2) { random.rand(1..100) }.sum
             end
      fat_check = random.rand(1..100)
      fat_percent = fat_check <= 90 ? Array.new(3) { random.rand(1..6) }.sum : 0
      loc_roll = fat_percent.positive? ? random.rand(1..100) : nil
      fat_location = loc_roll && FAT_LOCATIONS.find { |max, _| loc_roll <= max }.last
      {
        'loss_percent' => loss_pct,
        'points_lost' => Rational(gains * loss_pct, 100).truncate,
        'duration_days' => days,
        'fat_check' => fat_check,
        'fat_percent' => fat_percent,
        'fat_location' => fat_location,
        'source_page' => 99
      }.freeze
    end

    # Mental decade challenge/disuse: 50% chance to gain or lose 1d4 points (p. 99).
    def self.roll_mental_decade(challenged:, random: Random.new)
      roll = random.rand(1..100)
      delta = roll <= 50 ? random.rand(1..4) * (challenged ? 1 : -1) : 0
      { 'roll' => roll, 'challenged' => challenged, 'delta' => delta, 'source_page' => 99 }.freeze
    end
  end
end
