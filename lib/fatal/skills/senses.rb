# frozen_string_literal: true
# pattern: Functional Core
# Reason: Preserves sense dice and computes their unspent skill points.

module Fatal
  # Initial sense points and the additional investment limit (pp. 379, 380, 387, 388).
  class Senses
    IDS = %w[smell sound taste touch].freeze
    PAGES = { 'smell' => 379, 'sound' => 380, 'taste' => 387, 'touch' => 388 }.freeze

    def self.generate(random: Random.new)
      IDS.to_h do |id|
        [id, { 'initial_rolls' => Array.new(3) { random.rand(1..10) }, 'investment_limit_roll' => random.rand(1..10) }]
      end
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == IDS

      data.values.all? do |entry|
        entry.is_a?(Hash) && entry.keys.sort == %w[initial_rolls investment_limit_roll] && entry['initial_rolls'].is_a?(Array) && entry['initial_rolls'].length == 3 && entry['initial_rolls'].all? { |roll| roll.is_a?(Integer) && (1..10).cover?(roll) } && entry['investment_limit_roll'].is_a?(Integer) && (1..10).cover?(entry['investment_limit_roll'])
      end
    end

    def self.points(character, id)
      character.dig('sense_rolls', id, 'initial_rolls')&.sum
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_skill_allocation') if character.key?('sense_rolls')

      character.merge('sense_rolls' => generate(random: random))
    end
  end
end
