# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult measurements from preserved dice and explicit rulings.

module Fatal
  # Genital measurements and body-feature adjustment (pp. 45, 51, 54).
  class SexualMeasurements
    SIZE_MODIFIERS = [-70, -68, -66, -64, -62, -59, -56, -52, -48, -43, -38, -33, -27, -21, -14, -7,
                      0, 7, 16, 24, 33, 43, 53, 63, 74, 85, 97, 109, 121, 134, 147, 160, 175].freeze
    SCOPES = %w[length circumference both].freeze
    CONFLICT_RULINGS = %w[table example].freeze
    KEYS = %w[circumference_rolls crotch_scope depth_rolls length_rolls].freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character)

      data = { 'length_rolls' => nil, 'circumference_rolls' => nil, 'depth_rolls' => nil, 'crotch_scope' => nil }
      fill_missing(data, character['gender'], random)
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && (data.keys.sort == KEYS || data.keys.sort == (KEYS + ['size_modifier_115']).sort)
      return false unless data['crotch_scope'].nil? || SCOPES.include?(data['crotch_scope'])
      return false unless data['size_modifier_115'].nil? || CONFLICT_RULINGS.include?(data['size_modifier_115'])

      { 'length_rolls' => [10, 100], 'circumference_rolls' => [10, 100], 'depth_rolls' => [2, 20] }.all? do |key, (count, sides)|
        rolls = data[key]
        rolls.nil? || (rolls.is_a?(Array) && rolls.length == count && rolls.all? { |roll| roll.is_a?(Integer) && (1..sides).cover?(roll) })
      end
    end

    def self.missing?(character)
      data = character['sexual_measurements']
      return true unless data

      character['gender'] == 'Male' ? data['length_rolls'].nil? || data['circumference_rolls'].nil? : data['depth_rolls'].nil?
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_sexual_measurements') unless missing?(character)

      data = character['sexual_measurements'] || { 'length_rolls' => nil, 'circumference_rolls' => nil, 'depth_rolls' => nil, 'crotch_scope' => nil }
      character.merge('sexual_measurements' => fill_missing(data.dup, character['gender'], random))
    end

    def self.choose_crotch_scope(character, scope)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_sexual_measurements') unless character['gender'] == 'Male' && character['sexual_measurements'] && SCOPES.include?(scope)

      character.merge('sexual_measurements' => character['sexual_measurements'].merge('crotch_scope' => scope))
    end

    def self.choose_size_modifier(character, ruling)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_sexual_measurements') unless character['gender'] == 'Male' && character['sexual_measurements'] && CONFLICT_RULINGS.include?(ruling)

      character.merge('sexual_measurements' => character['sexual_measurements'].merge('size_modifier_115' => ruling))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character)
      return { 'status' => 'missing_roll' }.freeze if missing?(character)

      data = character.fetch('sexual_measurements')
      age = character.fetch('age')
      body = Body.at_age(Body.with_choices(character), category: Age.category(age, race: character.fetch('race')), years: age.fetch('years'))
      base = body.fetch('height_inches') / Rational(12, 1)
      if character['gender'] == 'Female'
        return { 'status' => 'resolved', 'depth_inches' => base * Rational(100 + data['depth_rolls'].sum, 100) }.freeze
      end
      length_roll = data['length_rolls'].sum / 5 - 1
      circumference_roll = data['circumference_rolls'].sum / 5 - 1
      length_modifier = modifier(length_roll, data['size_modifier_115'])
      circumference_modifier = modifier(circumference_roll, data['size_modifier_115'])
      length = base * Rational(100 + length_modifier, 100) if length_modifier
      circumference = base * Rational(85, 100) * Rational(100 + circumference_modifier, 100) if circumference_modifier
      features = character['body_features']
      status = if !features
                 'missing_body_features'
               elsif length.nil? || circumference.nil?
                 'table_conflict'
               else
                 'resolved'
               end
      percent = crotch_modifier(features) if features
      if features && percent && data['crotch_scope'].nil?
        status = 'crotch_scope_pending' if status == 'resolved'
        length = circumference = nil
      elsif features && percent
        factor = Rational(100 + percent, 100)
        length *= factor if length && %w[length both].include?(data['crotch_scope'])
        circumference *= factor if circumference && %w[circumference both].include?(data['crotch_scope'])
      end
      { 'status' => status, 'length_inches' => features ? length : nil,
        'circumference_inches' => features ? circumference : nil,
        'length_roll' => length_roll, 'circumference_roll' => circumference_roll, 'crotch_percent' => percent }.freeze
    end

    def self.modifier(roll, ruling)
      return nil if roll == 115 && ruling.nil?
      return 28 if roll == 115 && ruling == 'example'

      SIZE_MODIFIERS.fetch([(roll - 1) / 6, SIZE_MODIFIERS.length - 1].min)
    end

    def self.crotch_modifier(features)
      return features.fetch('attractive_extra') if BodyFeature.feature(features.fetch('attractive_roll'))[1] == 'crotch'
      return -features.fetch('repulsive_extra') if BodyFeature.feature(features.fetch('repulsive_roll'))[1] == 'crotch'

      nil
    end

    def self.fill_missing(data, gender, random)
      if gender == 'Male'
        data['length_rolls'] ||= Array.new(10) { random.rand(1..100) }
        data['circumference_rolls'] ||= Array.new(10) { random.rand(1..100) }
      else
        data['depth_rolls'] ||= Array.new(2) { random.rand(1..20) }
      end
      data
    end

    private_class_method :modifier, :crotch_modifier, :fill_missing
  end
end
