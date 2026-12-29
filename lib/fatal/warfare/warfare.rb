# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 18 mass warfare, siege targets, logistics, terrain, aerial flight, and naval mechanics purely.

require_relative '../core/dice_engine'
require_relative '../core/error'

module Fatal
  # Chapter 18 End-Focused Warfare, Military Organization, Terrain, Aerial & Naval Warfare (pp. 803-819).
  module Warfare
    UNIT_SIZES = { 'squad' => 10, 'century' => 100, 'cohort' => 1_000, 'legion' => 10_000 }.freeze
    WARFARE_ROUND_MINUTES = 30

    # Pay per 90 days of service (p. 810).
    WAGES_90_DAYS_SP = {
      'untrained_peasant' => 400,
      'infantry_light' => 900,
      'infantry_heavy' => 1_100,
      'cavalry_light' => 1_400,
      'cavalry_heavy' => 2_200,
      'charioteer' => 2_700,
      'knight' => 4_500,
      'noble_lesser' => 10_800,
      'noble_greater' => 22_500,
      'slinger' => 900,
      'shield_bearer' => 900,
      'archer_shortbow' => 900,
      'archer_longbow' => 1_100,
      'archer_crossbow' => 1_400,
      'siegeworks_artisan' => 900,
      'siegeworks_master' => 9_000
    }.freeze

    FORTIFICATION_BONUSES = {
      'none' => 0,
      'town_wall' => 5,
      'town_wall_siege' => 10,
      'castle' => 15,
      'mountaintop_castle_moat_siege' => 20
    }.freeze

    LEADER_AGE_BONUSES = {
      'puberty' => -5,
      'young_adult' => 0,
      'middle_age' => 10,
      'old_age' => 5,
      'venerable' => -5
    }.freeze

    SIEGE_TARGET_CA = {
      'humanoid' => 10,
      'carriage' => 15,
      'building_20' => 20,
      'small_keep_100' => 25,
      'castle_1000' => 30,
      'large_city' => 35
    }.freeze

    TERRAIN_MOVEMENT = {
      'city_blocks' => Rational(100, 100),
      'plains_road' => Rational(100, 100),
      'plains_trail' => Rational(95, 100),
      'plains' => Rational(90, 100),
      'forest_road' => Rational(95, 100),
      'forest_trail' => Rational(90, 100),
      'forest' => Rational(80, 100),
      'hills_road' => Rational(80, 100),
      'hills_trail' => Rational(75, 100),
      'hills' => Rational(70, 100),
      'forested_hills_road' => Rational(75, 100),
      'forested_hills_trail' => Rational(70, 100),
      'forested_hills' => Rational(65, 100),
      'mountains_road' => Rational(40, 100),
      'mountains_trail' => Rational(35, 100),
      'mountains' => Rational(30, 100),
      'forested_mountains_road' => Rational(35, 100),
      'forested_mountains_trail' => Rational(30, 100),
      'forested_mountains' => Rational(25, 100)
    }.freeze

    VESSEL_MOVEMENT = {
      'barge' => { 'rowing' => 0, 'wind_pct' => 0 },
      'bireme' => { 'rowing' => 35, 'wind_pct' => 0 },
      'cog' => { 'rowing' => 0, 'wind_pct' => 40 },
      'deceres' => { 'rowing' => 55, 'wind_pct' => 0 },
      'fishing_boat' => { 'rowing' => 12, 'wind_pct' => 0 },
      'karve' => { 'rowing' => 15, 'wind_pct' => 0 },
      'knarr' => { 'rowing' => 6, 'wind_pct' => 30 },
      'log' => { 'rowing' => 0, 'wind_pct' => 0 },
      'longship' => { 'rowing' => 50, 'wind_pct' => 20 },
      'quinquereme' => { 'rowing' => 50, 'wind_pct' => 10 },
      'raft' => { 'rowing' => 0, 'wind_pct' => 0 },
      'septireme' => { 'rowing' => 55, 'wind_pct' => 0 },
      'trireme' => { 'rowing' => 45, 'wind_pct' => 10 },
      'unireme' => { 'rowing' => 30, 'wind_pct' => 0 }
    }.transform_values(&:freeze).freeze

    FLIGHT_TABLE = [
      [Rational(75, 100)..Rational(79, 100), 100, 500],
      [Rational(80, 100)..Rational(84, 100), 120, 1_000],
      [Rational(85, 100)..Rational(89, 100), 140, 1_500],
      [Rational(90, 100)..Rational(94, 100), 160, 2_000],
      [Rational(95, 100)..Rational(99, 100), 180, 2_500],
      [Rational(100, 100)..Rational(124, 100), 200, 3_000],
      [Rational(125, 100)..Rational(149, 100), 220, 3_500],
      [Rational(150, 100)..Rational(174, 100), 240, 4_000],
      [Rational(175, 100)..Rational(199, 100), 260, 4_500],
      [Rational(200, 100)..Rational(399, 100), 280, 5_000],
      [Rational(400, 100)..Rational(799, 100), 300, 5_500],
      [Rational(800, 100)..Rational(1599, 100), 320, 6_000],
      [Rational(1600, 100)..Rational(3199, 100), 340, 6_500],
      [Rational(3200, 100)..Rational(6399, 100), 360, 7_000],
      [Rational(6400, 100)..Rational(12_799, 100), 380, 7_500],
      [Rational(12_800, 100)..Rational(25_599, 100), 400, 8_000],
      [Rational(256, 1).., 500, 10_000]
    ].map(&:freeze).freeze

    def self.size_and_power(own_lp:, foe_lp:)
      return nil unless finite_positive?(own_lp) && finite_positive?(foe_lp)

      ratio = Rational(own_lp.to_s) / Rational(foe_lp.to_s)
      return Rational(0) if ratio <= 1

      (((1 - (1 / ratio)) ** 2) * 100).round(2)
    end

    def self.force_bonus(own_lp:, foe_lp:, home_advantage: false, leader_age_category: 'young_adult', leader_victories: 0, fortification: 'none', misc: 0)
      sp = size_and_power(own_lp: own_lp, foe_lp: foe_lp)
      raise Error.new('errors.invalid_encounter') unless sp && leader_victories.is_a?(Integer) && leader_victories >= 0 && finite_number?(misc)
      raise Error.new('errors.invalid_encounter') unless LEADER_AGE_BONUSES.key?(leader_age_category.to_s)
      raise Error.new('errors.invalid_encounter') unless FORTIFICATION_BONUSES.key?(fortification.to_s)

      ha = home_advantage ? 5 : 0
      age = LEADER_AGE_BONUSES.fetch(leader_age_category.to_s)
      comp = leader_victories * 3
      fort = FORTIFICATION_BONUSES.fetch(fortification.to_s)
      (sp + ha + age + comp + fort + Rational(misc.to_s)).round(2)
    end

    def self.resolve_battle(attacker:, defender:, dice_engine: Core::DiceEngine.new)
      atk_bonus = force_bonus(**attacker)
      def_bonus = force_bonus(**defender)
      atk_roll = dice_engine.roll('1d100').total
      def_roll = dice_engine.roll('1d100').total
      atk_total = atk_roll + atk_bonus
      def_total = def_roll + def_bonus
      winner = atk_total >= def_total ? 'attacker' : 'defender'
      {
        'winner' => winner,
        'attacker_total' => atk_total,
        'defender_total' => def_total,
        'attacker_roll' => atk_roll,
        'defender_roll' => def_roll,
        'source_page' => 804
      }.freeze
    end

    def self.daily_food_pounds(humans:, horses: 0)
      return nil unless humans.is_a?(Integer) && humans >= 0 && horses.is_a?(Integer) && horses >= 0

      (humans * 3) + (horses * 20)
    end

    # Aerial Flight Factor FF = (wingspan/height) * (mean(PF, Str)/weight) (p. 813).
    def self.aerial_profile(wingspan_ft:, height_ft:, physical_fitness:, strength:, weight_lbs:, agility:)
      return nil unless finite_number?(wingspan_ft) && wingspan_ft >= 0 &&
                        finite_positive?(height_ft) && finite_number?(physical_fitness) &&
                        finite_number?(strength) && finite_positive?(weight_lbs) && finite_positive?(agility)

      ff = (Rational(wingspan_ft.to_s) / Rational(height_ft.to_s)) *
           (((Rational(physical_fitness.to_s) + Rational(strength.to_s)) / 2) / Rational(weight_lbs.to_s))
      ff_round = ff.round(2)
      row = FLIGHT_TABLE.find { |rng, *| rng.cover?(ff_round) }
      mf = (Rational(weight_lbs.to_s) / Rational(agility.to_s)).round(2)
      {
        'flight_factor' => ff_round,
        'flight_speed_ft_per_round' => row ? row[1] : nil,
        'ceiling_ft' => row ? row[2] : nil,
        'maneuverability_factor' => mf,
        'source_page' => 813
      }.freeze
    end

    def self.naval_sinking_status(remaining_ip:, initial_ip:)
      return nil unless finite_number?(remaining_ip) && finite_positive?(initial_ip)

      pct = (Rational(remaining_ip.to_s) * 100) / Rational(initial_ip.to_s)
      if pct <= 25
        { 'status' => 'sunk_immediately', 'dice' => nil }.freeze
      elsif pct <= 30
        { 'status' => 'sinking', 'dice' => '1d10' }.freeze
      elsif pct <= 40
        { 'status' => 'sinking', 'dice' => '1d100' }.freeze
      elsif pct <= 50
        { 'status' => 'sinking', 'dice' => '5d100' }.freeze
      else
        { 'status' => 'afloat', 'dice' => nil }.freeze
      end
    end

    def self.finite_number?(value)
      value.is_a?(Numeric) && !value.is_a?(Complex) && value.finite?
    end

    def self.finite_positive?(value)
      finite_number?(value) && value.positive?
    end
  end
end
