# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes racial and individual hatred levels from verified Corebook tables without side effects.

module Fatal
  # Inter-racial attitudes and 3d10 individual racial hatred rolls (pp. 35-36).
  module RacialHatred
    LEVELS = {
      1 => 'preference',
      2 => 'acceptance',
      3 => 'indifference',
      4 => 'dislike',
      5 => 'hatred'
    }.freeze

    RACE_ORDER = [
      'Anakim', 'Bugbear', 'Dwarf, Black', 'Dwarf, Brown', 'Dwarf, White',
      'Elf, Dark', 'Elf, Light', 'Human', 'Kobold', 'Ogre',
      'Ogre, Cliff', 'Ogre, Gruagach', 'Ogre, Kinder-fresser',
      'Troll, Borbytingarna', 'Troll, Hill', 'Troll, Subterranean'
    ].freeze

    # Verified directly from Corebook p. 35 image (rows = observer race, cols = target race).
    MATRIX = {
      'Anakim' => [1, 5, 5, 5, 5, 5, 5, 4, 5, 4, 4, 4, 4, 5, 5, 5].freeze,
      'Bugbear' => [5, 1, 5, 5, 5, 5, 5, 5, 4, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Dwarf, Black' => [5, 5, 1, 5, 5, 5, 5, 5, 5, 5, 4, 5, 5, 5, 5, 5].freeze,
      'Dwarf, Brown' => [5, 5, 5, 1, 3, 5, 3, 2, 5, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Dwarf, White' => [5, 5, 5, 3, 1, 5, 4, 3, 5, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Elf, Dark' => [5, 5, 5, 5, 5, 1, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Elf, Light' => [5, 5, 5, 3, 4, 5, 1, 2, 5, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Human' => [4, 5, 5, 2, 3, 5, 2, 1, 5, 5, 5, 5, 5, 5, 5, 5].freeze,
      'Kobold' => [5, 4, 5, 5, 5, 5, 5, 5, 1, 4, 5, 4, 5, 5, 5, 5].freeze,
      'Ogre' => [4, 5, 5, 5, 5, 5, 5, 5, 4, 1, 4, 4, 4, 5, 5, 5].freeze,
      'Ogre, Cliff' => [4, 5, 4, 5, 5, 5, 5, 5, 5, 4, 1, 4, 4, 5, 5, 5].freeze,
      'Ogre, Gruagach' => [4, 5, 5, 5, 5, 5, 5, 5, 4, 4, 4, 1, 4, 5, 5, 5].freeze,
      'Ogre, Kinder-fresser' => [4, 5, 5, 5, 5, 5, 5, 5, 5, 4, 4, 4, 1, 5, 5, 5].freeze,
      'Troll, Borbytingarna' => [5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 4, 5, 5].freeze,
      'Troll, Hill' => [5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 4, 5].freeze,
      'Troll, Subterranean' => [5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 1].freeze
    }.freeze

    # Individual Racial Hatred table (3d10, p. 35).
    INDIVIDUAL_TABLE = {
      1 => [[21, 1], [26, 2], [28, 3], [29, 4], [30, 5]].freeze,
      2 => [[11, 1], [21, 2], [25, 3], [28, 4], [30, 5]].freeze,
      3 => [[4, 1], [11, 2], [21, 3], [28, 4], [30, 5]].freeze,
      4 => [[4, 1], [7, 2], [11, 3], [21, 4], [30, 5]].freeze,
      5 => [[3, 1], [4, 2], [6, 3], [11, 4], [30, 5]].freeze
    }.freeze

    def self.base_level(observer_race, target_race)
      row = MATRIX[observer_race]
      col = RACE_ORDER.index(target_race)
      return nil unless row && col

      row.fetch(col)
    end

    def self.label(level)
      LEVELS[level]
    end

    def self.individual_level(base, roll_total)
      ranges = INDIVIDUAL_TABLE[base]
      return nil unless ranges && roll_total.is_a?(Integer) && (3..30).cover?(roll_total)

      ranges.find { |max, _| roll_total <= max }.last
    end

    def self.roll_individual(observer_race, target_race, random: Random.new)
      base = base_level(observer_race, target_race)
      raise Error.new('errors.unknown_race') unless base

      dice = Array.new(3) { random.rand(1..10) }
      total = dice.sum
      level = individual_level(base, total)
      {
        'observer_race' => observer_race,
        'target_race' => target_race,
        'base_level' => base,
        'dice' => dice.freeze,
        'total' => total,
        'individual_level' => level,
        'label' => LEVELS.fetch(level),
        'source_page' => 35
      }.freeze
    end
  end
end
