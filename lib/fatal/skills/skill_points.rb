# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes yearly skill-point rolls and quotas purely.

require_relative '../anatomy/age'

module Fatal
  # Annual skill-point rolls during character creation, pp. 315-316.
  class SkillPoints
    TABLE = { 'Anakim' => [[12, 1], [12, 1], [10, 1], [10, 1], [8, 1], [8, 1], [6, 1]], 'Bugbear' => [[10, 1], [10, 1], [8, 1], [6, 1], [10, 2], [4, 1], [6, 2]], 'Dwarf' => [[8, 1], [8, 1], [6, 1], [10, 2], [4, 1], [6, 2], [10, 5]], 'Elf' => [[8, 1], [8, 1], [6, 1], [10, 2], [4, 1], [6, 2], [10, 5]], 'Human' => [[10, 1], [10, 1], [8, 1], [6, 1], [10, 2], [4, 1], [6, 2]], 'Kobold' => [[8, 1], [8, 1], [6, 1], [10, 2], [4, 1], [6, 2], [10, 5]], 'Ogre' => [[6, 1], [6, 1], [10, 2], [10, 2], [4, 1], [6, 2], [10, 5]], 'Troll' => [[12, 1], [12, 1], [10, 1], [8, 1], [6, 1], [10, 2], [4, 1]]
    }.freeze

    def self.rule_for(race:, age:, year:)
      family = race.split(',').first
      category = Age.category(age.merge('years' => year), race: race)
      TABLE.fetch(family).fetch(Age::CATEGORIES.index(category))
    end

    def self.generate(race:, age:, random: Random.new)
      (1..age.fetch('years')).map do |year|
        sides, = rule_for(race: race, age: age, year: year)
        random.rand(1..sides)
      end
    end

    def self.points(roll, divisor)
      (roll.to_f / divisor - 1).truncate
    end

    def self.total(rolls, race:, age:)
      rolls.each_with_index.sum do |roll, index|
        _, divisor = rule_for(race: race, age: age, year: index + 1)
        points(roll, divisor)
      end
    end

    def self.valid?(rolls, race:, age:)
      rolls.is_a?(Array) && rolls.length == age.fetch('years') && rolls.each_with_index.all? do |roll, index|
        sides, = rule_for(race: race, age: age, year: index + 1)
        roll.is_a?(Integer) && (1..sides).cover?(roll)
      end
    end
  end
end
