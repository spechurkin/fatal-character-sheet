# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives weapon handling from explicit measurements and ability scores.

module Fatal
  # Melee weapon delivery penalty (pp. 433-434).
  class MeleeDelivery
    KEYS = %w[distribution_percent fulcrum hands motion preferred_hands rounding size_inches weapon_class weight_hundredths].freeze
    Result = Data.define(:delivery, :required_strength, :effective_strength, :attack_penalty, :reach_penalty_unknown, :status)

    def self.valid?(input)
      return false unless input.is_a?(Hash) && input.keys.all? { |key| key.is_a?(String) } && input.keys.sort == KEYS
      return false unless %w[swing stabbing].include?(input['motion']) && %w[A SA S].include?(input['weapon_class'])
      return false unless [1, 2].include?(input['hands']) && [nil, 1, 2].include?(input['preferred_hands'])
      return false unless [nil, 'truncate', 'ceil'].include?(input['rounding'])
      return false unless %w[size_inches weight_hundredths].all? { |key| input[key].is_a?(Integer) && input[key].positive? }

      %w[distribution_percent fulcrum].all? do |key|
        input[key].nil? || (input[key].is_a?(Integer) && (0..100).cover?(input[key]))
      end
    end

    def self.calculate(input, strength:, agility:, height_inches:)
      return nil unless valid?(input)
      modifier = if input['motion'] == 'stabbing' || input['weapon_class'] == 'A'
                   SkillModifier.for(agility)
                 elsif input['weapon_class'] == 'S'
                   SkillModifier.for(strength, strength: true)
                 else
                   values = [SkillModifier.for(strength, strength: true), SkillModifier.for(agility)]
                   Rational(values.sum, 2) unless values.any?(&:nil?)
                 end
      return Result.new(nil, nil, nil, nil, nil, 'unresolved') unless strength.is_a?(Integer) && strength.positive? && modifier

      hands = input['hands']
      weight = Rational(input['weight_hundredths'], 100)
      if input['motion'] == 'swing'
        return Result.new(nil, nil, nil, nil, nil, 'unresolved') if input['distribution_percent'].nil? || input['fulcrum'].nil?

        one = input['size_inches'] * weight * Rational(input['distribution_percent'], 100) * Rational(100 - input['fulcrum'], 100) / 2
        required = hands == 1 ? one : one * Rational(3, 4)
        effective = required * Rational(3, 2)
        return Result.new(nil, required, effective, nil, false, 'cannot_wield') if strength < required

        attack_penalty = strength < effective ? (strength / effective * 10).truncate : 0
        base = hands == 2 && strength >= one * 4 ? required * Rational(5, 4) : required
        reach_unknown = false
      else
        return Result.new(nil, nil, nil, nil, nil, 'unresolved') unless height_inches.is_a?(Numeric) && height_inches.positive?

        one = weight * 10
        required = hands == 1 ? one : one * Rational(3, 4)
        return Result.new(nil, required, nil, nil, false, 'cannot_wield') if strength < required

        long = input['size_inches'] > height_inches / Rational(2, 1)
        reach_unknown = long && hands == 1
        preferred = long ? 2 : input['preferred_hands']
        if hands == 2 && preferred.nil? && weight * 100 >= strength
          return Result.new(nil, required, nil, nil, reach_unknown, 'hand_choice_required')
        end
        base = if weight * 100 < strength
                 0
               elsif hands == 1
                 one
               elsif preferred == 1
                 one * Rational(5, 4)
               else
                 required
               end
        effective = nil
        attack_penalty = reach_unknown ? nil : 0
      end
      exact = base - modifier
      delivery = if exact.denominator == 1
                   exact.to_i
                 elsif input['rounding'] == 'truncate'
                   exact.truncate
                 elsif input['rounding'] == 'ceil'
                   exact.ceil
                 end
      Result.new(delivery, required, effective, attack_penalty, reach_unknown, delivery.nil? ? 'rounding_required' : 'resolved')
    end
  end
end
