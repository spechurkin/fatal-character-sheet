# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult resistance from preserved dice.

module Fatal
  # Optional resistance roll and special result at 100 (p. 53).
  class HymenResistance
    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      Array.new(5) { random.rand(1..20) }
    end

    def self.valid?(rolls)
      rolls.is_a?(Array) && rolls.length == 5 && rolls.all? { |roll| roll.is_a?(Integer) && (1..20).cover?(roll) }
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_hymen_resistance') unless character['gender'] == 'Female' && !character.key?('hymen_resistance_rolls')

      character.merge('hymen_resistance_rolls' => generate(character, random: random))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      rolls = character['hymen_resistance_rolls']
      return { 'status' => 'missing_roll' }.freeze unless rolls

      value = rolls.sum
      { 'status' => 'resolved', 'value' => value, 'absent_at_birth' => value == 100 }.freeze
    end
  end
end
