# frozen_string_literal: true
# pattern: Functional Core
# Reason: Validates and stores player-provided character sheet details.

module Fatal
  # Player-supplied identity and notes (character sheet p. 837).
  class CharacterDetails
    LIMITS = { 'player_name' => 100, 'homeland' => 100, 'religion' => 100, 'notes' => 4000 }.freeze

    def self.valid?(details)
      return false unless details.is_a?(Hash) && details.keys.all? { |key| LIMITS.key?(key) }

      details.all? do |key, value|
        value.is_a?(String) && value.valid_encoding? && !value.empty? && value == value.strip && value.length <= LIMITS.fetch(key) && (key == 'notes' ? !value.match?(/[[:cntrl:]&&[^\n]]/) : !value.match?(/[[:cntrl:]]/))
      end
    end

    def self.update(character, values)
      Rules.validate!(character)
      raise Error.new('errors.invalid_character_details') unless values.is_a?(Hash) && values.keys.all? { |key| LIMITS.key?(key) } && values.values.all? { |value| value.is_a?(String) && value.valid_encoding? }

      values = values.transform_values { |value| value.gsub("\r\n", "\n") }
      values.each do |key, value|
        invalid = key == 'notes' ? value.match?(/[[:cntrl:]&&[^\n]]/) : value.match?(/[[:cntrl:]]/)
        raise Error.new('errors.invalid_character_details') if invalid
      end
      details = values.transform_values(&:strip).reject { |_, value| value.empty? }
      raise Error.new('errors.invalid_character_details') unless valid?(details)

      character.merge('character_details' => details)
    end
  end
end
