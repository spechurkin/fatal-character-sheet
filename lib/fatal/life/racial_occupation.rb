# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates racial occupation tables and conflict choices purely.

module Fatal
  # Racial occupation rolls, pp. 28–33; class-based tables are separate (p. 200).
  class RacialOccupation
    OGRE = [[16, 'bandit'], [32, 'berserker'], [33, 'chieftain'], [50, 'gladiator'], [66, 'mercenary'], [82, 'ruffian'], [100, 'slave']].freeze
    OTHER = [[25, 'bandit'], [50, 'berserker'], [75, 'gladiator'], [100, 'slave']].freeze
    RACES = ['Ogre', 'Ogre, Cliff', 'Ogre, Gruagach', 'Ogre, Kinder-fresser', 'Troll, Borbytingarna', 'Troll, Hill'].freeze

    def self.generate(race:, random: Random.new)
      RACES.include?(race) ? random.rand(1..100) : nil
    end

    def self.valid?(race:, roll:)
      RACES.include?(race) ? roll.is_a?(Integer) && (1..100).cover?(roll) : roll.nil?
    end

    def self.occupation_ids(race)
      return [].freeze unless RACES.include?(race)

      table = ['Ogre', 'Ogre, Cliff', 'Ogre, Gruagach'].include?(race) ? OGRE : OTHER
      table.map(&:last).uniq.freeze
    end

    def self.includes?(race, id)
      occupation_ids(race).include?(id)
    end

    def self.result(race:, roll:)
      return nil unless valid?(race: race, roll: roll) && roll

      table = ['Ogre', 'Ogre, Cliff', 'Ogre, Gruagach'].include?(race) ? OGRE : OTHER
      table.find { |maximum, _| roll <= maximum }.last
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_racial_occupation') unless character['version'] >= 8 && RACES.include?(character['race'])
      return character if character['racial_occupation_roll']

      character.merge('racial_occupation_roll' => generate(race: character['race'], random: random))
    end
  end
end
