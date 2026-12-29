# frozen_string_literal: true
# pattern: Functional Core
# Reason: Resolves alcohol, marijuana, and psychedelic mushroom intoxication rules and Effect emissions.

require_relative '../effects/effect'
require_relative '../core/skill_modifier'
require_relative '../time/world_clock'

module Fatal
  # Intoxication mechanics from Chapter 2: Body (pp. 59-63).
  module Intoxication
    BEVERAGES = %w[beer ale wine mead].freeze

    # Alcohol thresholds (B=Buzzing, I=Intoxication, V=Vomiting) per weight range (p. 59).
    # Note: weight 451-499 is omitted in the Corebook table and preserved as unresolved (nil).
    ALCOHOL_TABLE = [
      [41..50, { 'beer' => [nil, 1, 2], 'ale' => [nil, nil, 1], 'wine' => [nil, nil, 1], 'mead' => [nil, nil, 1] }],
      [51..60, { 'beer' => [nil, 1, 2], 'ale' => [nil, 1, 2], 'wine' => [nil, nil, 1], 'mead' => [nil, nil, 1] }],
      [61..70, { 'beer' => [nil, 1, 2], 'ale' => [nil, 1, 2], 'wine' => [nil, nil, 1], 'mead' => [nil, nil, 1] }],
      [71..80, { 'beer' => [1, 2, 3], 'ale' => [nil, 1, 2], 'wine' => [nil, 1, 2], 'mead' => [nil, nil, 1] }],
      [81..90, { 'beer' => [1, 2, 3], 'ale' => [nil, 1, 2], 'wine' => [nil, 1, 2], 'mead' => [nil, nil, 1] }],
      [91..100, { 'beer' => [1, 3, 4], 'ale' => [1, 2, 3], 'wine' => [nil, 1, 2], 'mead' => [nil, 1, 2] }],
      [101..110, { 'beer' => [2, 3, 4], 'ale' => [1, 2, 3], 'wine' => [nil, 1, 2], 'mead' => [nil, 1, 2] }],
      [111..120, { 'beer' => [2, 4, 5], 'ale' => [1, 2, 3], 'wine' => [1, 2, 3], 'mead' => [nil, 1, 2] }],
      [121..130, { 'beer' => [2, 4, 5], 'ale' => [2, 3, 4], 'wine' => [1, 2, 3], 'mead' => [nil, 1, 2] }],
      [131..140, { 'beer' => [2, 4, 6], 'ale' => [2, 3, 4], 'wine' => [1, 2, 3], 'mead' => [1, 2, 3] }],
      [141..150, { 'beer' => [2, 5, 6], 'ale' => [2, 4, 5], 'wine' => [2, 3, 4], 'mead' => [1, 2, 3] }],
      [151..160, { 'beer' => [3, 5, 7], 'ale' => [2, 4, 6], 'wine' => [2, 3, 4], 'mead' => [1, 2, 3] }],
      [161..170, { 'beer' => [3, 5, 7], 'ale' => [3, 5, 6], 'wine' => [2, 4, 5], 'mead' => [2, 3, 4] }],
      [171..180, { 'beer' => [3, 5, 7], 'ale' => [3, 5, 6], 'wine' => [2, 4, 6], 'mead' => [2, 3, 4] }],
      [181..190, { 'beer' => [4, 6, 8], 'ale' => [3, 5, 7], 'wine' => [3, 5, 6], 'mead' => [2, 4, 5] }],
      [191..200, { 'beer' => [4, 6, 8], 'ale' => [3, 5, 7], 'wine' => [3, 5, 6], 'mead' => [2, 4, 6] }],
      [201..210, { 'beer' => [4, 6, 8], 'ale' => [4, 5, 8], 'wine' => [3, 5, 7], 'mead' => [3, 5, 6] }],
      [211..220, { 'beer' => [4, 7, 10], 'ale' => [4, 6, 8], 'wine' => [3, 5, 7], 'mead' => [3, 5, 6] }],
      [221..230, { 'beer' => [5, 7, 10], 'ale' => [4, 6, 9], 'wine' => [4, 5, 8], 'mead' => [3, 5, 7] }],
      [231..240, { 'beer' => [5, 7, 10], 'ale' => [4, 7, 9], 'wine' => [4, 6, 8], 'mead' => [3, 5, 7] }],
      [241..250, { 'beer' => [5, 8, 12], 'ale' => [5, 7, 9], 'wine' => [4, 6, 9], 'mead' => [4, 5, 8] }],
      [251..260, { 'beer' => [5, 8, 12], 'ale' => [5, 7, 10], 'wine' => [4, 7, 9], 'mead' => [4, 6, 8] }],
      [261..270, { 'beer' => [6, 8, 12], 'ale' => [5, 7, 10], 'wine' => [5, 7, 9], 'mead' => [4, 6, 9] }],
      [271..280, { 'beer' => [6, 8, 12], 'ale' => [5, 8, 10], 'wine' => [5, 7, 10], 'mead' => [4, 7, 9] }],
      [281..290, { 'beer' => [6, 9, 14], 'ale' => [6, 8, 10], 'wine' => [5, 7, 10], 'mead' => [5, 7, 9] }],
      [291..300, { 'beer' => [6, 9, 14], 'ale' => [6, 8, 11], 'wine' => [5, 8, 10], 'mead' => [5, 7, 10] }],
      [301..350, { 'beer' => [7, 10, 16], 'ale' => [6, 9, 12], 'wine' => [6, 8, 10], 'mead' => [5, 7, 10] }],
      [351..400, { 'beer' => [8, 12, 16], 'ale' => [6, 9, 12], 'wine' => [6, 8, 11], 'mead' => [5, 8, 10] }],
      [401..450, { 'beer' => [9, 14, 18], 'ale' => [7, 11, 14], 'wine' => [6, 9, 12], 'mead' => [6, 8, 10] }],
      [500..600, { 'beer' => [10, 16, 20], 'ale' => [8, 12, 16], 'wine' => [6, 9, 12], 'mead' => [6, 8, 11] }],
      [601..700, { 'beer' => [12, 18, 24], 'ale' => [10, 15, 20], 'wine' => [7, 11, 14], 'mead' => [6, 9, 12] }],
      [701..800, { 'beer' => [24, 36, 48], 'ale' => [12, 18, 24], 'wine' => [8, 12, 16], 'mead' => [6, 9, 12] }],
      [801..900, { 'beer' => [36, 48, 72], 'ale' => [24, 36, 48], 'wine' => [10, 15, 20], 'mead' => [7, 11, 14] }],
      [901..Float::INFINITY, { 'beer' => [48, 72, 96], 'ale' => [36, 48, 72], 'wine' => [12, 18, 24], 'mead' => [8, 12, 16] }]
    ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

    # Alcohol check thresholds by race group and gender (p. 60).
    ALCOHOL_TH = {
      'Anakim' => { 'Male' => 17, 'Female' => 20 }.freeze,
      'Bugbear' => { 'Male' => 16, 'Female' => 18 }.freeze,
      'Dwarf' => { 'Male' => 16, 'Female' => 18 }.freeze,
      'Elf' => { 'Male' => 18, 'Female' => 21 }.freeze,
      'Human' => { 'Male' => 17, 'Female' => 20 }.freeze,
      'Kobold' => { 'Male' => 18, 'Female' => 21 }.freeze,
      'Ogre' => { 'Male' => 13, 'Female' => 14 }.freeze,
      'Troll' => { 'Male' => 14, 'Female' => 16 }.freeze
    }.freeze

    # Reduction to X% -> delta percent = -(100 - X) (p. 60).
    ALCOHOL_PENALTIES = {
      'buzzing' => {
        'Agility' => -5, 'Reaction Speed' => -10, 'Enunciation' => -5,
        'Intuition' => -10, 'Common Sense' => -10
      }.freeze,
      'intoxicated' => {
        'Hand-Eye Coordination' => -20, 'Agility' => -20, 'Reaction Speed' => -25,
        'Enunciation' => -25, 'Intuition' => -25, 'Common Sense' => -20
      }.freeze,
      'vomiting' => {
        'Hand-Eye Coordination' => -30, 'Agility' => -30, 'Reaction Speed' => -40,
        'Enunciation' => -40, 'Intuition' => -50, 'Common Sense' => -25
      }.freeze
    }.freeze

    # Euphoria Factor (EF) by inhalations/hr and elapsed time since last euphoria (p. 61).
    MARIJUANA_ELAPSED = %w[1h 6h 12h 1d 1w 1mo 1y first_time].freeze
    MARIJUANA_TABLE = {
      1 => [nil, Rational(1, 4), 1, 2, 5, 6, 7, 8].freeze,
      2 => [Rational(1, 4), Rational(1, 2), 2, 4, 10, 12, 14, 16].freeze,
      4 => [Rational(1, 2), 1, 4, 6, 15, 18, 21, 24].freeze,
      8 => [1, 2, 6, 8, 20, 24, 28, 32].freeze,
      16 => [2, 4, 8, 10, 23, 26, 30, 34].freeze,
      32 => [4, 6, 10, 12, 25, 29, 32, 36].freeze,
      64 => [6, 8, 12, 14, 28, 31, 34, 38].freeze,
      128 => [8, 10, 14, 16, 30, 33, 35, 40].freeze
    }.freeze

    BAD_TRIP_TABLE = [
      [11, 'lack_of_self_control'],
      [22, 'extreme_terror'],
      [33, 'drowsiness'],
      [44, 'dizziness'],
      [55, 'weakness'],
      [66, 'tremors'],
      [77, 'nausea'],
      [88, 'acute_paranoia'],
      [100, 'stop']
    ].freeze

    def self.alcohol_thresholds(weight_lbs:, beverage:, tolerant: true)
      return nil unless weight_lbs.is_a?(Numeric) && weight_lbs >= 41 && BEVERAGES.include?(beverage)

      row = ALCOHOL_TABLE.find { |range, _| range.cover?(weight_lbs.truncate) }
      return nil unless row

      b, i, v = row.last.fetch(beverage)
      scale = ->(val) { val.nil? ? nil : (tolerant ? val : (Rational(val, 2).truncate)) }
      { 'buzzing' => scale.call(b), 'intoxicated' => scale.call(i), 'vomiting' => scale.call(v), 'source_page' => 59 }.freeze
    end

    def self.alcohol_check_th(race:, gender:, health_score:)
      group = race.to_s.split(',').first
      base = ALCOHOL_TH.dig(group, gender)
      return nil unless base && health_score.is_a?(Integer)

      mod = -SkillModifier.for(health_score)
      (base + mod).clamp(11, 24)
    end

    def self.roll_alcohol_check(race:, gender:, health_score:, random: Random.new)
      th = alcohol_check_th(race: race, gender: gender, health_score: health_score)
      return nil unless th

      dice = Array.new(3) { random.rand(1..10) }
      total = dice.sum
      {
        'dice' => dice.freeze,
        'total' => total,
        'threshold' => th,
        'passed' => total > th,
        'source_page' => 60
      }.freeze
    end

    def self.alcohol_effects(state)
      penalties = ALCOHOL_PENALTIES[state]
      return [].freeze unless penalties

      penalties.map do |ability, pct|
        Effects::Effect.new(
          id: "intoxication_alcohol_#{state}_#{ability.downcase.gsub(/[^a-z0-9]+/, '_')}",
          name: "Alcohol (#{state})",
          source_type: :condition,
          source_id: "alcohol_#{state}",
          target: "sub_ability.#{ability}",
          operation: :percent,
          value: pct,
          source_page: 60
        )
      end.freeze
    end

    def self.marijuana_ef(inhalations:, elapsed:, quality: 1.0, second_hand_inhalations: 0)
      effective_inh = inhalations + (second_hand_inhalations / 10)
      col = MARIJUANA_ELAPSED.index(elapsed)
      return nil unless col && quality.is_a?(Numeric) && quality >= 0.1 && quality <= 2.0

      tier = MARIJUANA_TABLE.keys.select { |k| k <= effective_inh }.max
      return 0 unless tier

      base = MARIJUANA_TABLE.fetch(tier).fetch(col)
      return 0 if base.nil?

      (Rational(base) * Rational(quality.to_s)).truncate
    end

    def self.marijuana_effects(ef)
      return [].freeze unless ef.is_a?(Numeric) && ef.positive?

      specs = [
        ['sub_ability.Physical Fitness', -(ef / 4.0).truncate, 120],
        ['sub_ability.Strength', -(ef / 4.0).truncate, 120],
        ['sub_ability.Health', -Rational(1, 4).to_f, 20_160],
        ['sub_ability.Rhetorical', -(ef / 2.0).truncate, 120],
        ['sub_ability.Reaction Speed', -ef.truncate, 120],
        ['sub_ability.Enunciation', -ef.truncate, 120],
        ['sub_ability.Language', -(ef / 2.0).truncate, 120],
        ['sub_ability.Math', -ef.truncate, 120],
        ['sub_ability.Analytic', -ef.truncate, 120],
        ['sub_ability.Drive', -(2 * ef).truncate, 120],
        ['sub_ability.Intuition', ef.truncate, 120],
        ['sub_ability.Common Sense', -(ef / 2.0).truncate, 120],
        ['sub_ability.Reflection', -(2 * ef).truncate, 120]
      ]
      specs.each_with_index.map do |(target, val, minutes), idx|
        Effects::Effect.new(
          id: "intoxication_marijuana_#{idx}",
          name: 'Marijuana Euphoria',
          source_type: :condition,
          source_id: 'marijuana',
          target: target,
          operation: :add,
          value: val,
          duration_rounds: minutes * Time::WorldClock::ROUNDS_PER_MINUTE,
          remaining_rounds: minutes * Time::WorldClock::ROUNDS_PER_MINUTE,
          source_page: 62
        )
      end.freeze
    end

    # Psychedelic Mushrooms (pp. 62-63): 1 stem = 1 TP, 1 cap = 3 TP.
    def self.mushroom_trip(stems:, caps:, health_score:, random: Random.new)
      unless stems.is_a?(Integer) && stems >= 0 && caps.is_a?(Integer) && caps >= 0 && health_score.is_a?(Integer)
        raise Error.new('errors.invalid_effect')
      end

      tp = stems + (caps * 3)
      duration_rounds = tp * Time::WorldClock::ROUNDS_PER_HOUR # 1 hour per TP (1200 rounds/hour, 3s rounds).
      health_mod = SkillModifier.for(health_score)
      if health_mod.nil?
        return {
          'trip_points' => tp,
          'duration_hours' => tp,
          'duration_rounds' => duration_rounds,
          'check_dice' => nil,
          'check_total' => nil,
          'bad_trip' => nil,
          'permanent' => nil,
          'bad_effects' => nil,
          'status' => 'unresolved_health_modifier',
          'source_page' => 62
        }.freeze
      end

      check_dice = Array.new(3) { random.rand(1..10) }
      check_total = check_dice.sum + health_mod
      bad_trip = check_total <= tp
      permanent = check_total <= (tp - 25)
      bad_effects = []
      if bad_trip
        loop do
          r = random.rand(1..100)
          eff = BAD_TRIP_TABLE.find { |max, _| r <= max }.last
          break if eff == 'stop' && !bad_effects.empty?
          next if eff == 'stop'
          break if bad_effects.include?(eff)

          bad_effects << eff
        end
      end

      {
        'trip_points' => tp,
        'duration_hours' => tp,
        'duration_rounds' => duration_rounds,
        'check_dice' => check_dice.freeze,
        'check_total' => check_total,
        'bad_trip' => bad_trip,
        'permanent' => permanent,
        'bad_effects' => bad_effects.freeze,
        'source_page' => 62
      }.freeze
    end
  end
end
