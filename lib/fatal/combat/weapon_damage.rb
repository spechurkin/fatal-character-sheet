# frozen_string_literal: true
# pattern: Functional Core
# Reason: Records dice and derives weapon damage from the attack-time profile.

module Fatal
  # Weapon damage, fulcrum, and Strength (pp. 77-80, 433, 435-437).
  class WeaponDamage
    PROFILE_KEYS = %w[bonus count fulcrum sides strength_percent weapon_id].freeze

    def self.profile(attacker, initiative, type)
      id = initiative['melee_weapon_id']
      return nil unless id

      weapon = WeaponTraining.melee_catalog.fetch(id)
      formula = weapon.fetch('damage_dice')[type]
      return nil unless formula

      match = /\A(\d+)d(\d+)(?:\+(\d+))?\z/.match(formula)
      return nil unless match

      strength = Rules.domain_for(attacker).abilities.score('Physique', 'Strength')
      percent = weapon['attack_type'] == 'A' ? 0 : Strength.melee_damage_percent(strength)
      return nil if percent.nil?

      params = initiative.fetch('melee_parameters')
      fulcrum = params['motion'] == 'swing' ? params['fulcrum'] : nil
      return nil if params['motion'] == 'swing' && fulcrum.nil?

      { 'weapon_id' => id, 'count' => match[1].to_i, 'sides' => match[2].to_i, 'bonus' => (match[3] || '0').to_i, 'fulcrum' => fulcrum, 'strength_percent' => percent }
    end

    def self.valid_profile?(profile)
      profile.is_a?(Hash) && profile.keys.all? { |key| key.is_a?(String) } && profile.keys.sort == PROFILE_KEYS && profile['weapon_id'].is_a?(String) && WeaponTraining.melee_catalog.key?(profile['weapon_id']) && profile['count'].is_a?(Integer) && (1..10).cover?(profile['count']) && profile['sides'].is_a?(Integer) && (2..100).cover?(profile['sides']) && profile['bonus'].is_a?(Integer) && (0..100).cover?(profile['bonus']) && (profile['fulcrum'].nil? || (profile['fulcrum'].is_a?(Integer) && (0..100).cover?(profile['fulcrum']))) && profile['strength_percent'].is_a?(Integer) && (-100..1000).cover?(profile['strength_percent'])
    end

    def self.valid_roll?(profile, dice)
      valid_profile?(profile) && dice.is_a?(Array) && dice.length == profile['count'] && dice.all? { |die| die.is_a?(Integer) && (1..profile['sides']).cover?(die) }
    end

    def self.exact(profile, dice, edge: nil)
      return nil unless valid_roll?(profile, dice) && [nil, 'dull'].include?(edge)

      base = dice.sum + profile['bonus']
      fulcrum = profile['fulcrum'] ? Rational(100 - profile['fulcrum'], 100) : 1
      sharpness = edge == 'dull' ? Rational(1, 2) : 1
      base * sharpness * fulcrum * Rational(100 + profile['strength_percent'], 100)
    end

    def self.rounded(profile, dice, rounding: nil, edge: nil)
      value = exact(profile, dice, edge: edge)
      return nil unless value && (rounding.nil? || ArmorDamage::ROUNDING.include?(rounding))
      return value.to_i if value.denominator == 1
      return nil unless rounding

      rounding == 'ceil' ? value.ceil : value.truncate
    end
  end
end
