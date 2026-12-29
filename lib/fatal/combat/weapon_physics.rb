# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes hurled/missile range bands, fulcrum/dull damage scaling, and armor penetration modifiers purely.

require_relative 'armor'
require_relative 'melee_delivery'

module Fatal
  module Combat
    # Chapter 9 weapon physics: hurled range, projectile range increments, fulcrum damage, armor penetration (pp. 432-434).
    module WeaponPhysics
      TIERS = %i[light medium heavy].freeze

      # Reads penetration tier from data/armor.json; shields and open/ribbed helms are nil (absent on p. 434).
      def self.armor_tier(catalog_id)
        return :light if catalog_id == 'naked'
        return nil unless catalog_id.is_a?(String)

        tier = Armor.catalog[catalog_id]&.fetch('penetration_tier', nil)
        tier ? tier.to_sym : nil
      end

      def self.penetration_modifier(penetration_hash, tier:)
        return nil unless penetration_hash.is_a?(Hash) && TIERS.include?(tier)

        key = { light: 'L', medium: 'M', heavy: 'H' }.fetch(tier)
        return nil unless penetration_hash.key?(key)

        val = penetration_hash[key]
        val.is_a?(Integer) ? val : nil
      end

      # Hurled max range = (Strength^(1/3) / Weight) * 50 ft; effective range = (75% + 1%/SP capped at 100%) (p. 432).
      def self.hurled_range(strength:, weight:, weapon_specific_sp: 0)
        return nil unless strength.is_a?(Numeric) && !strength.is_a?(Complex) && strength.finite? && strength.positive? &&
                          weight.is_a?(Numeric) && !weight.is_a?(Complex) && weight.finite? && weight.positive? &&
                          weapon_specific_sp.is_a?(Integer) && weapon_specific_sp >= 0

        max_r = (Math.cbrt(strength.to_f) / weight.to_f) * 50.0
        eff_pct = [Rational(75 + weapon_specific_sp, 100), Rational(1)].min
        {
          'max_range_ft' => max_r,
          'max_effective_range_ft' => max_r * eff_pct.to_f,
          'source_page' => 432
        }.freeze
      end

      # Projectile max range = 10 * increment; -3 penalty per increment after the 1st (p. 432).
      def self.missile_range_result(distance_feet:, range_increment:, max_range: nil, max_effective_range: nil)
        return nil unless distance_feet.is_a?(Numeric) && !distance_feet.is_a?(Complex) && distance_feet.finite? && distance_feet >= 0 &&
                          range_increment.is_a?(Numeric) && !range_increment.is_a?(Complex) && range_increment.finite? && range_increment.positive? &&
                          (max_range.nil? || (max_range.is_a?(Numeric) && !max_range.is_a?(Complex) && max_range.finite? && max_range.positive?)) &&
                          (max_effective_range.nil? || (max_effective_range.is_a?(Numeric) && !max_effective_range.is_a?(Complex) && max_effective_range.finite? && max_effective_range >= 0))

        dist = Rational(distance_feet.to_s)
        inc = Rational(range_increment.to_s)
        effective_max_range = max_range.nil? ? (inc * 10) : Rational(max_range.to_s)
        return { 'status' => 'out_of_range', 'penalty' => nil, 'increment' => nil } if dist > effective_max_range

        beyond_effective = !max_effective_range.nil? && dist > Rational(max_effective_range.to_s)
        increments = dist.zero? ? 1 : (dist / inc).ceil
        penalty = -3 * [increments - 1, 0].max
        {
          'status' => beyond_effective ? 'natural_30_only' : 'in_range',
          'increment' => increments,
          'penalty' => penalty,
          'source_page' => 432
        }.freeze
      end

      # Fulcrum damage multiplier = (100 - fulcrum) / 100; dull edged weapons deal 50% damage (p. 433).
      def self.fulcrum_damage_multiplier(fulcrum:, dull: false)
        return nil unless fulcrum.is_a?(Integer) && (0..100).cover?(fulcrum)

        base = Rational(100 - fulcrum, 100)
        dull ? base * Rational(1, 2) : base
      end

      def self.delivery_profile(input, strength:, agility:, height_inches:)
        MeleeDelivery.calculate(input, strength: strength, agility: agility, height_inches: height_inches)
      end
    end
  end
end
