# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult measurements and modifiers from preserved dice.

module Fatal
  # Areola and nipple tables with gender modifiers (pp. 50-51).
  class ChestMeasurements
    AREOLA_BOUNDS = [25, 65, 85, 95, 100].freeze
    NIPPLE_BOUNDS = [65, 80, 97, 99, 100].freeze
    AREOLA = { 'Anakim' => [2, 3, 4, 6, 8], 'Bugbear' => [1, 2, 3, 4, 5], 'Dwarf' => [Rational(1, 2), 1, 1, Rational(3, 2), 2], 'Elf' => [Rational(1, 2), 1, 1, Rational(3, 2), 2], 'Human' => [1, Rational(3, 2), 2, 3, 4], 'Kobold' => [Rational(1, 2), 1, Rational(3, 2), 2, 3], 'Ogre' => [4, 5, 6, 7, 8], 'Troll' => [2, 3, 4, 5, 6]
    }.transform_values(&:freeze).freeze
    NIPPLE = { 'Anakim' => [Rational(1, 2), 1, Rational(3, 2), 2, 3], 'Bugbear' => [Rational(1, 2), Rational(3, 4), 1, Rational(3, 2), 2], 'Dwarf' => [Rational(1, 4), Rational(1, 4), Rational(1, 2), Rational(1, 2), Rational(3, 4)], 'Elf' => [Rational(1, 4), Rational(1, 4), Rational(1, 2), Rational(1, 2), Rational(3, 4)], 'Human' => [Rational(1, 4), Rational(1, 2), Rational(3, 4), 1, Rational(5, 4)], 'Kobold' => [Rational(1, 4), Rational(1, 2), Rational(3, 4), 1, Rational(5, 4)], 'Ogre' => [1, 2, 3, 4, 5], 'Troll' => [Rational(1, 2), 1, Rational(3, 2), 2, 3]
    }.transform_values(&:freeze).freeze
    KEYS = %w[areola_d4 areola_d6 areola_roll hue_d4 hue_d6 hue_roll inversion_roll inversion_side_roll nipple_d4 nipple_d6 nipple_roll].freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character)

      inversion = random.rand(1..100)
      { 'areola_roll' => random.rand(1..100), 'areola_d4' => random.rand(1..4), 'areola_d6' => random.rand(1..6), 'hue_roll' => random.rand(1..100), 'hue_d4' => random.rand(1..4), 'hue_d6' => random.rand(1..6), 'inversion_roll' => inversion, 'inversion_side_roll' => inversion == 1 ? random.rand(1..100) : nil, 'nipple_roll' => random.rand(1..100), 'nipple_d4' => random.rand(1..4), 'nipple_d6' => random.rand(1..6) }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == KEYS
      limits = { 'areola_roll' => 100, 'areola_d4' => 4, 'areola_d6' => 6, 'hue_roll' => 100, 'hue_d4' => 4, 'hue_d6' => 6, 'inversion_roll' => 100, 'nipple_roll' => 100, 'nipple_d4' => 4, 'nipple_d6' => 6 }
      return false unless limits.all? { |key, max| data[key].is_a?(Integer) && (1..max).cover?(data[key]) }

      side = data['inversion_side_roll']
      data['inversion_roll'] == 1 ? side.is_a?(Integer) && (1..100).cover?(side) : side.nil?
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_chest_measurements') if character.key?('chest_measurements')

      character.merge('chest_measurements' => generate(character, random: random))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character)

      data = character['chest_measurements']
      return { 'status' => 'missing_roll' }.freeze unless data

      male = character['gender'] == 'Male'
      family = character.fetch('race').split(',').first
      areola_roll = data['areola_roll'] - (male ? 15 : 0)
      nipple_roll = data['nipple_roll'] - (male ? 15 : 0)
      areola_index = areola_roll < 26 ? 0 : index_for(areola_roll, AREOLA_BOUNDS)
      nipple_index = index_for(nipple_roll, NIPPLE_BOUNDS)
      hue_roll = data['hue_roll']
      hue = if hue_roll <= 10
              'indistinct'
            elsif hue_roll <= 50 then
              'light'
            elsif hue_roll <= 85 then
              'medium'
            else
              'dark'
            end
      modifier = areola_index && (
        if areola_index == 3
          -data['areola_d4']
        else
          areola_index == 4 ? -data['areola_d6'] : 0
        end)
      if modifier && !male
        modifier += case hue
                    when 'indistinct' then -data['hue_d6']
                    when 'medium' then data['hue_d4']
                    when 'dark' then -data['hue_d4']
                    else 0
                    end
        modifier += case nipple_index
                    when 0 then -data['nipple_d4']
                    when 2 then data['nipple_d4']
                    when 3, 4 then -data['nipple_d6']
                    else 0
                    end if nipple_index
        modifier = nil unless nipple_index
      end
      side = data['inversion_side_roll']
      inversion = if !side
                    'none'
                  elsif side <= 80 then
                    'both'
                  elsif side <= 90 then
                    'left'
                  else
                    'right'
                  end
      { 'status' => areola_index && nipple_index ? 'resolved' : 'outside_table', 'areola_inches' => areola_index && AREOLA.fetch(family).fetch(areola_index), 'areola_adjusted' => areola_roll, 'hue' => hue, 'nipple_inches' => nipple_index && NIPPLE.fetch(family).fetch(nipple_index), 'nipple_adjusted' => nipple_roll, 'inversion' => inversion, 'attractiveness_modifier' => modifier }.freeze
    end

    def self.index_for(roll, bounds)
      return nil unless (1..100).cover?(roll)

      bounds.index { |maximum| roll <= maximum }
    end

    private_class_method :index_for
  end
end
