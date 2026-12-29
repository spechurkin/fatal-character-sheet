# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes eye, skin, hair, and breadth derivations purely from saved rolls.

module Fatal
  # Skin and hair colour tables, F.A.T.A.L. Second Edition, p. 45.
  class Appearance
    SKIN_FIXED = { 'Bugbear' => 'fur', 'Dwarf, Black' => 'black', 'Elf, Dark' => 'black', 'Kobold' => 'silvery_white', 'Ogre, Gruagach' => 'dark_brown'
    }.freeze
    SKIN_MODIFIERS = { 'Anakim' => -20, 'Dwarf, White' => -50, 'Elf, Light' => -80 }.freeze
    HAIR_COMMON = [[5, 'albino_blond'], [15, 'blond'], [25, 'dirty_blond'], [30, 'red'], [40, 'auburn'], [65, 'light_brown'], [85, 'brunette'], [100, 'black']].freeze
    HAIR_DARK = [[5, 'red'], [15, 'auburn'], [40, 'light_brown'], [85, 'brunette'], [100, 'black']].freeze
    HAIR_ELF = [[5, 'dirty_blond'], [15, 'blond'], [40, 'golden_blond'], [85, 'golden'], [100, 'white']].freeze
    LENGTH = [[10, 'neck'], [29, 'shoulder'], [50, 'upper_back'], [80, 'middle_back'], [97, 'lower_back'], [99, 'rump'], [100, 'thigh']].freeze
    # Maximum roll, description, signed number of dice, sides.
    TYPES = [[2, 'thin_balding_frizzy', -4, 20], [4, 'thin_balding_curly', -3, 20], [6, 'thin_balding_straight', -2, 20], [8, 'thin_balding_wavy', -1, 20], [11, 'thin_frizzy', -1, 12], [14, 'thin_curly', -1, 10], [22, 'thin_straight', -1, 8], [26, 'thin_wavy', -1, 6], [32, 'thick_kinky_oily', -2, 10], [35, 'thick_kinky', -1, 10], [42, 'thick_curly_oily', -1, 8], [50, 'thick_wavy_oily', -1, 6], [55, 'thick_straight_oily', -1, 4], [60, 'medium_curly_oily', 1, 6], [65, 'medium_wavy_oily', 1, 8], [70, 'medium_straight_oily', 1, 10], [75, 'thick_curly', 1, 8], [80, 'thick_straight', 1, 10], [85, 'thick_wavy', 1, 12], [90, 'medium_curly', 1, 10], [95, 'medium_straight', 1, 12], [100, 'medium_wavy', 1, 20]].freeze
    EYES = { 'Anakim' => %w[black brown reddish_brown gray blue_gray], 'Bugbear' => %w[brown brown dark_brown dark_brown black], 'Dwarf' => %w[gray gray light_brown light_brown dark_brown], 'Elf, Dark' => %w[black black black black black], 'Elf, Light' => %w[blue blue blue blue_green green], 'Human' => %w[black brown blue_gray blue green], 'Kobold' => %w[brown brown gray blue_gray blue], 'Ogre' => %w[dark_brown brown dark_gray gray black], 'Troll' => %w[black brown bloody_brown human_blood bright_red]
    }.freeze

    def self.generate(random: Random.new)
      { 'skin_roll' => random.rand(1..100), 'hair_roll' => random.rand(1..100) }
    end

    def self.valid?(rolls)
      rolls.is_a?(Hash) && rolls.keys.sort == %w[hair_roll skin_roll] && rolls.values.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
    end

    def self.generate_hair_details(random: Random.new)
      { 'length_roll' => random.rand(1..100), 'fur_roll' => random.rand(1..6), 'type_roll' => random.rand(1..100), 'modifier_rolls' => Array.new(4) { random.rand(1..120) } }
    end

    def self.valid_hair_details?(details)
      details.is_a?(Hash) && details.keys.sort == %w[fur_roll length_roll modifier_rolls type_roll] && details['length_roll'].is_a?(Integer) && (1..100).cover?(details['length_roll']) && details['fur_roll'].is_a?(Integer) && (1..6).cover?(details['fur_roll']) && details['type_roll'].is_a?(Integer) && (1..100).cover?(details['type_roll']) && details['modifier_rolls'].is_a?(Array) && details['modifier_rolls'].size == 4 && details['modifier_rolls'].all? { |roll| roll.is_a?(Integer) && (1..120).cover?(roll) }
    end

    def self.length(details, race:, age:, category:)
      return ['fur', details.fetch('fur_roll')] if race == 'Bugbear'

      adjustment = age.zero? ? -90 : { 'infant' => -70, 'child' => -50 }.fetch(category, 0)
      roll = details.fetch('length_roll') + adjustment
      return ['unknown', roll] unless (1..100).cover?(roll)

      [LENGTH.find { |maximum, _| roll <= maximum }.last, roll]
    end

    def self.hair_type(details, race:, gender:, category:, choice: nil)
      family = race.split(',').first
      racial = { 'Bugbear' => 10, 'Dwarf' => 10, 'Kobold' => 10, 'Ogre' => 10, 'Troll' => 30 }.fetch(family, 0)
      roll = details.fetch('type_roll') + racial + (gender == 'Female' ? 8 : 0) + (category == 'infant' ? -74 : 0)
      row = if (1..100).cover?(roll)
              TYPES.find { |maximum, *_| roll <= maximum }
            else
              TYPES.find { |_, id, *_| id == choice } if choice
            end
      return nil unless row

      _, id, count, sides = row
      value = details.fetch('modifier_rolls').first(count.abs).sum { |die| (die - 1) % sides + 1 }
      { 'type' => id, 'modifier' => count.negative? ? -value : value, 'roll' => roll }
    end

    def self.choose_hair_type(character, choice)
      Rules.validate!(character)
      unless character['version'] >= 11 && TYPES.any? { |_, id, *_| id == choice }
        raise Error.new('errors.invalid_appearance')
      end
      category = Age.category(character.fetch('age'), race: character.fetch('race'))
      natural = hair_type(character.fetch('hair_details'), race: character.fetch('race'), gender: character.fetch('gender'), category: category)
      raise Error.new('errors.invalid_appearance') if natural

      character.merge('hair_type_choice' => choice)
    end

    def self.age_hair_color(category)
      { 'middle_age' => 'some_gray', 'old_age' => 'gray', 'venerable' => 'white' }[category]
    end

    def self.eyes(race:, roll:)
      family = race.start_with?('Elf, ') ? race : race.split(',').first
      index = [5, 70, 80, 99, 100].index { |maximum| roll <= maximum }
      EYES.fetch(family).fetch(index)
    end

    def self.skin(race:, roll:)
      return SKIN_FIXED[race] if SKIN_FIXED.key?(race)
      return 'greenish' if race.start_with?('Troll, ')

      adjustment = race.start_with?('Ogre') ? 30 : SKIN_MODIFIERS.fetch(race, 0)
      value = roll + adjustment
      return 'deathly_pale' if value < 6
      return 'pale' if value <= 15
      return 'fair' if value <= 35
      return 'medium' if value <= 60

      'tan'
    end

    def self.hair(race:, roll:)
      return 'blond' if race == 'Ogre, Gruagach'

      table = if race == 'Elf, Light'
                HAIR_ELF
              elsif race == 'Bugbear' || race.start_with?('Dwarf, ', 'Troll, ') || race == 'Elf, Dark'
                HAIR_DARK
              else
                HAIR_COMMON
              end
      table.find { |maximum, _| roll <= maximum }.last
    end
  end
end
