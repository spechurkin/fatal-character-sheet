# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult measurements from saved rolls and explicit choices.

module Fatal
  # Anal circumference and depth potential (p. 52).
  class AnalMeasurements
    BOUNDS = [10, 20, 60, 90, 98].freeze
    KEYS = %w[additional_bonus condition condition_roll depth_rolls optional_roll roll].freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character)

      { 'roll' => random.rand(1..100), 'condition_roll' => random.rand(1..20), 'optional_roll' => random.rand(1..20), 'depth_rolls' => Array.new(3) { random.rand(1..20) }, 'condition' => nil, 'additional_bonus' => nil }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == KEYS
      return false unless data['roll'].is_a?(Integer) && (1..100).cover?(data['roll'])
      return false unless %w[condition_roll optional_roll].all? { |key| data[key].is_a?(Integer) && (1..20).cover?(data[key]) }

      depth = data['depth_rolls']
      depth.is_a?(Array) && depth.length == 3 && depth.all? { |roll| roll.is_a?(Integer) && (1..20).cover?(roll) } && [nil, true, false].include?(data['condition']) && (data['additional_bonus'].nil? || (data['additional_bonus'].is_a?(Integer) && (0..20).cover?(data['additional_bonus'])))
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_anal_measurements') if character.key?('anal_measurements')

      character.merge('anal_measurements' => generate(character, random: random))
    end

    def self.choose_factors(character, condition:, additional_bonus:)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      unless character.key?('anal_measurements') && [true, false].include?(condition) && additional_bonus.is_a?(Integer) && (0..20).cover?(additional_bonus)
        raise Error.new('errors.invalid_anal_measurements')
      end

      character.merge('anal_measurements' => character.fetch('anal_measurements').merge('condition' => condition, 'additional_bonus' => additional_bonus))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character)

      data = character['anal_measurements']
      return { 'status' => 'missing_roll' }.freeze unless data

      age = character.fetch('age')
      category = Age.category(age, race: character.fetch('race'))
      age_modifier = VaginalCircumference::AGE_MODIFIERS[category]
      return { 'status' => 'unresolved_age_category', 'roll' => data['roll'] }.freeze if age_modifier.nil?

      body = Body.at_age(Body.with_choices(character), category: category, years: age.fetch('years'))
      depth = body.fetch('height_inches') / Rational(12, 1) * Rational(100 + data['depth_rolls'].sum, 100)
      base = { 'roll' => data['roll'], 'depth_inches' => depth }
      return base.merge('status' => 'missing_factors').freeze if data['condition'].nil? || data['additional_bonus'].nil?

      adjusted = data['roll'] + age_modifier + data['additional_bonus']
      adjusted += 5 if character['gender'] == 'Male'
      adjusted += data['condition_roll'] + 10 if data['condition']
      base['adjusted'] = adjusted
      index = BOUNDS.index { |maximum| adjusted <= maximum } || BOUNDS.length
      family = character.fetch('race').split(',').first
      range = VaginalCircumference::RANGES.fetch(index).last.fetch(VaginalCircumference::GROUPS.fetch(family))
      base.merge('status' => 'resolved', 'range_inches' => range).freeze
    end
  end
end
