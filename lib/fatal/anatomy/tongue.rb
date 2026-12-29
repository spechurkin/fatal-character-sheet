# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes tongue length table lookups purely from race, age, and roll.

module Fatal
  # Length that can be extended outside the mouth, p. 52.
  class Tongue
    TABLE = [
      [10, 1, 0.5, 3], [20, 2, 1, 4], [60, 3, 2, 5],
      [90, 4, 2.5, 6], [98, 5, 3, 7], [100, 6, 4, 8]
    ].freeze

    def self.length(race:, category:, roll:)
      adjusted = roll + { 'infant' => -80, 'child' => -60 }.fetch(category, 0)
      family = race.split(',').first
      column = if family == 'Ogre'
                 3
               else
                 %w[Dwarf Elf Human Kobold].include?(family) ? 2 : 1
               end
      TABLE.find { |row| adjusted <= row[0] }.fetch(column)
    end
  end
end
