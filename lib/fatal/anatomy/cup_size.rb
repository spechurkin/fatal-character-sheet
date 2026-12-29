# frozen_string_literal: true
# pattern: Functional Core
# Reason: Interprets preserved adult anatomy rolls and explicit player choices.

module Fatal
  # Cup-size table and its body-feature ambiguity (pp. 45, 50).
  class CupSize
    BUILDS = { 'skinny' => -25, 'average' => 0, 'fat' => 25 }.freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      { 'roll' => random.rand(1..100), 'attractiveness_rolls' => Array.new(2) { random.rand(1..10) }, 'build' => nil, 'pregnant' => nil }
    end

    def self.valid?(data)
      data.is_a?(Hash) && data.keys.sort == %w[attractiveness_rolls build pregnant roll] && data['roll'].is_a?(Integer) && (1..100).cover?(data['roll']) && data['attractiveness_rolls'].is_a?(Array) && data['attractiveness_rolls'].length == 2 && data['attractiveness_rolls'].all? { |roll| roll.is_a?(Integer) && (1..10).cover?(roll) } && (data['build'].nil? || BUILDS.key?(data['build'])) && [nil, true, false].include?(data['pregnant'])
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_cup_size') unless character['gender'] == 'Female' && !character.key?('cup_size_data')

      character.merge('cup_size_data' => generate(character, random: random))
    end

    def self.choose_factors(character, build:, pregnant:)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      unless character['gender'] == 'Female' && character.key?('cup_size_data') && BUILDS.key?(build) && [true, false].include?(pregnant)
        raise Error.new('errors.invalid_cup_size')
      end

      character.merge('cup_size_data' => character.fetch('cup_size_data').merge('build' => build, 'pregnant' => pregnant))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character) && character['gender'] == 'Female'

      data = character['cup_size_data']
      return { 'status' => 'missing_roll' }.freeze unless data
      return { 'status' => 'missing_factors', 'roll' => data['roll'] }.freeze if data['build'].nil? || data['pregnant'].nil?

      adjusted = data['roll'] + BUILDS.fetch(data['build']) + (data['pregnant'] ? 25 : 0)
      return { 'status' => 'outside_table', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze if adjusted > 100

      features = character['body_features']
      return { 'status' => 'missing_body_features', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze unless features
      if %w[attractive_roll repulsive_roll].any? { |key| BodyFeature.feature(features.fetch(key))[1] == 'chest' }
        return { 'status' => 'chest_ambiguous', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze
      end
      size, sign, count = if adjusted <= 10
                            ['aa', -1, 2]
                          elsif adjusted <= 25 then
                            ['a', -1, 1]
                          elsif adjusted <= 70 then
                            ['b', 0, 0]
                          elsif adjusted <= 92 then
                            ['c', 1, 1]
                          elsif adjusted <= 99 then
                            ['d', 1, 2]
                          else
                            ['over_d', 0, 0]
                          end
      { 'status' => 'resolved', 'roll' => data['roll'], 'adjusted' => adjusted, 'size' => size, 'attractiveness_modifier' => sign * data['attractiveness_rolls'].first(count).sum }.freeze
    end
  end
end
