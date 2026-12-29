# frozen_string_literal: true
# pattern: Functional Core
# Reason: Maps sub-ability scores to skill modifiers purely.

module Fatal
  # F.A.T.A.L. Second Edition, p. 96. Strength extends to 1,200 (p. 78).
  class SkillModifier
    VALUES = [-99, -74, -64, -56, -50, -44, -38, -34, -29, -25, -21, -17, -13, -10, -6, -3, 0, 3, 6, 9, 12, 14, 17, 20, 22, 25, 27, 30, 32, 34, 37, 39, 41, 43, 45, 47, 49, 52, 54, 56, 58, 59, 61, 63, 65, 67, 69, 71, 72, 74
    ].freeze

    def self.for(score, strength: false)
      return nil unless score.is_a?(Integer) && score.positive?

      category = (score - 1) / 6
      return VALUES[category] if category < VALUES.length
      return nil unless strength && category < 200

      (Math.sqrt(612.56 * category) - 99).round
    end
  end
end
