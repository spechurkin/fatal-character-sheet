# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates allergy rolls, scopes, and distances purely from saved rolls.

module Fatal
  # Health-based allergy count and allergen rolls (pp. 58 and 82).
  class Allergies
    TYPES = %w[asthma bee_stings mammals dust eggs hay_fever milk wasp_stings].freeze

    def self.generate(random: Random.new)
      Array.new(6) do
        { 'type_roll' => random.rand(1..8), 'mammal_scope_roll' => random.rand(1..100),
          'distance_roll' => random.rand(1..20) }
      end
    end

    def self.valid?(rolls)
      rolls.is_a?(Array) && rolls.length == 6 && rolls.all? do |entry|
        entry.is_a?(Hash) && entry.keys.sort == %w[distance_roll mammal_scope_roll type_roll] &&
          entry['type_roll'].is_a?(Integer) && (1..8).cover?(entry['type_roll']) &&
          entry['mammal_scope_roll'].is_a?(Integer) && (1..100).cover?(entry['mammal_scope_roll']) &&
          entry['distance_roll'].is_a?(Integer) && (1..20).cover?(entry['distance_roll'])
      end
    end

    def self.count(health)
      return nil unless health.is_a?(Integer) && (1..300).cover?(health)
      return 6 if health <= 6
      return 0 if health >= 97

      6 - ((health - 7) / 18 + 1)
    end

    def self.valid_species?(character)
      choices = character['allergy_species']
      return true if choices.nil? || choices == {}
      return false unless choices.is_a?(Hash) && valid?(character['allergy_rolls'])

      choices.all? do |index, name|
        next false unless index.is_a?(String) && index.match?(/\A[0-5]\z/)

        roll = character['allergy_rolls'][index.to_i]
        roll['type_roll'] == 3 && roll['mammal_scope_roll'] <= 90 && name.is_a?(String) &&
          name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
      end
    end

    def self.choose_species(character, choices)
      Rules.validate!(character)
      raise Error.new('errors.allergy_choice_unavailable') if character['version'] < 20
      raise Error.new('errors.invalid_allergy_species') unless choices.is_a?(Hash) && choices.values.all? { |value| value.is_a?(String) }

      updated_choices = (character['allergy_species'] || {}).dup
      choices.each do |index, value|
        name = value.strip
        name.empty? ? updated_choices.delete(index) : updated_choices[index] = name
      end
      updated = character.merge('allergy_species' => updated_choices)
      raise Error.new('errors.invalid_allergy_species') unless valid_species?(updated)

      updated
    end

    def self.results(character)
      health = Rules.adjusted_abilities(character).fetch('Physique').fetch('Health')
      count = count(health)
      return nil unless count

      character.fetch('allergy_rolls').first(count).each_with_index.map do |entry, index|
        type = TYPES.fetch(entry.fetch('type_roll') - 1)
        { 'index' => index, 'type' => type, 'specific_species' => type == 'mammals' && entry.fetch('mammal_scope_roll') <= 90,
          'species' => (character['allergy_species'] || {})[index.to_s],
          'distance_feet' => type == 'mammals' ? entry.fetch('distance_roll') : nil }
      end
    end
  end
end
