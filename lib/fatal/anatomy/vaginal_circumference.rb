# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult measurements from preserved rolls and explicit choices.

module Fatal
  # Racial ranges and modifiers for vaginal circumference potential (p. 51).
  class VaginalCircumference
    AGE_MODIFIERS = { 'young_adult' => 0, 'middle_age' => 10, 'old_age' => 5, 'venerable' => 5 }.freeze
    GROUPS = { 'Anakim' => 0, 'Bugbear' => 0, 'Troll' => 0, 'Dwarf' => 1, 'Elf' => 1,
               'Human' => 1, 'Kobold' => 1, 'Ogre' => 2 }.freeze
    RANGES = [
      [(..5), [[5, 6], [3, 4], [6, 7]]], [6..15, [[6, 7], [4, 5], [7, 9]]],
      [17..50, [[7, 9], [5, 6], [9, 12]]], [51..85, [[9, 12], [6, 8], [12, 15]]],
      [86..95, [[12, 15], [8, 10], [15, 20]]], [(96..), [[15, 20], [10, 15], [21, 30]]]
    ].map { |range, groups| [range, groups.map(&:freeze).freeze].freeze }.freeze
    KEYS = %w[additional_bonus condition condition_roll mother mother_roll optional_roll roll].freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      { 'roll' => random.rand(1..100), 'mother_roll' => random.rand(1..20), 'condition_roll' => random.rand(1..20),
        'optional_roll' => random.rand(1..20), 'mother' => nil, 'condition' => nil, 'additional_bonus' => nil }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == KEYS
      return false unless data['roll'].is_a?(Integer) && (1..100).cover?(data['roll'])
      return false unless %w[mother_roll condition_roll optional_roll].all? { |key| data[key].is_a?(Integer) && (1..20).cover?(data[key]) }

      %w[mother condition].all? { |key| [nil, true, false].include?(data[key]) } &&
        (data['additional_bonus'].nil? || (data['additional_bonus'].is_a?(Integer) && (0..20).cover?(data['additional_bonus'])))
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_vaginal_circumference') unless character['gender'] == 'Female' && !character.key?('vaginal_circumference')

      character.merge('vaginal_circumference' => generate(character, random: random))
    end

    def self.choose_factors(character, mother:, condition:, additional_bonus:)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      unless character['gender'] == 'Female' && character.key?('vaginal_circumference') &&
             [true, false].include?(mother) && [true, false].include?(condition) &&
             additional_bonus.is_a?(Integer) && (0..20).cover?(additional_bonus)
        raise Error.new('errors.invalid_vaginal_circumference')
      end

      data = character.fetch('vaginal_circumference').merge('mother' => mother, 'condition' => condition, 'additional_bonus' => additional_bonus)
      character.merge('vaginal_circumference' => data)
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      data = character['vaginal_circumference']
      return { 'status' => 'missing_roll' }.freeze unless data
      return { 'status' => 'missing_factors', 'roll' => data['roll'] }.freeze if %w[mother condition additional_bonus].any? { |key| data[key].nil? }

      category = Age.category(character.fetch('age'), race: character.fetch('race'))
      age_modifier = AGE_MODIFIERS[category]
      return { 'status' => 'unresolved_age_category', 'roll' => data['roll'] }.freeze if age_modifier.nil?

      adjusted = data['roll'] + age_modifier + data['additional_bonus']
      adjusted += data['mother_roll'] + 5 if data['mother']
      adjusted += data['condition_roll'] + 10 if data['condition']
      row = RANGES.find { |range, _| range.cover?(adjusted) }
      return { 'status' => 'missing_table_entry', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze unless row

      family = character.fetch('race').split(',').first
      { 'status' => 'resolved', 'roll' => data['roll'], 'adjusted' => adjusted,
        'range_inches' => row.last.fetch(GROUPS.fetch(family)) }.freeze
    end
  end
end
