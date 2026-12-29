# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates attractive and repulsive body-feature rolls and modifiers purely.

module Fatal
  # Most attractive and repulsive features, F.A.T.A.L. Second Edition, p. 45.
  class BodyFeature
    ADULT_FEATURES = %w[crotch chest].freeze
    TABLE = [[15, 'hair', 'Facial'], [25, 'eyes', 'Facial'], [30, 'lips', 'Facial'], [35, 'voice', 'Vocal'], [50, 'face', 'Facial'], [55, 'crotch', 'Bodily Attractiveness'], [65, 'chest', 'Bodily Attractiveness'], [75, 'waist', 'Bodily Attractiveness'], [85, 'rump', 'Bodily Attractiveness'], [90, 'legs', 'Bodily Attractiveness'], [95, 'hands_feet', 'Bodily Attractiveness'], [100, 'mannerisms', 'Kinetic']
    ].freeze

    def self.feature(roll)
      TABLE.find { |maximum, _id, _ability| roll <= maximum }
    end

    def self.generate(random: Random.new, adult: true)
      allowed = (1..100).reject { |roll| !adult && ADULT_FEATURES.include?(feature(roll)[1]) }
      attractive = allowed.fetch(random.rand(1..allowed.length) - 1)
      index = TABLE.index(feature(attractive))
      lower = index.zero? ? 1 : TABLE[index - 1][0] + 1
      upper = TABLE[index][0]
      remaining = allowed.reject { |roll| (lower..upper).cover?(roll) }
      repulsive = remaining.fetch(random.rand(1..remaining.length) - 1)
      { 'attractive_roll' => attractive, 'repulsive_roll' => repulsive, 'attractive_modifier' => random.rand(1..10), 'repulsive_modifier' => random.rand(1..10), 'attractive_extra' => random.rand(1..10), 'repulsive_extra' => random.rand(1..10) }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == %w[attractive_extra attractive_modifier attractive_roll repulsive_extra repulsive_modifier repulsive_roll]
      return false unless %w[attractive_roll repulsive_roll].all? { |key| data[key].is_a?(Integer) && (1..100).cover?(data[key]) }
      return false unless %w[attractive_modifier repulsive_modifier attractive_extra repulsive_extra].all? { |key| data[key].is_a?(Integer) && (1..10).cover?(data[key]) }

      feature(data['attractive_roll'])[1] != feature(data['repulsive_roll'])[1]
    end

    def self.modifier(data, ability, adult: true)
      [[data['attractive_roll'], data['attractive_modifier']], [data['repulsive_roll'], -data['repulsive_modifier']]].sum do |roll, value|
        _, id, related = feature(roll)
        related == ability && (adult || !ADULT_FEATURES.include?(id)) ? value : 0
      end
    end
  end
end
