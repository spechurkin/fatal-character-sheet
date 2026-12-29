# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates social class, funds, birthplace, and birth-date rolls purely.

module Fatal
  # F.A.T.A.L. Second Edition, pp. 146-149. Funds are in silver pieces.
  class Social
    LIMITS = [10, 20, 30, 40, 50, 60, 70, 80, 94, 97, 99, 100].freeze
    # Each row: social class, dice count, dice sides, literate.
    TABLE = { 'Bugbear' => [['slave', 0, 0, false], ['slave', 1, 4, true], ['peasant', 1, 6, false], ['peasant', 1, 8, false], ['peasant', 0, 0, true], ['peasant', 1, 4, true], ['peasant', 1, 6, true], ['serf', 1, 8, true], ['serf', 1, 10, true], ['serf', 1, 20, true], ['nobility', 1, 100, true], ['royalty', 2, 100, true]
    ], 'Dwarf' => [['serf', 0, 0, true], ['serf', 1, 6, true], ['serf', 1, 8, true], ['serf', 1, 10, true], ['serf', 1, 12, true], ['serf', 1, 20, true], ['serf', 1, 100, true], ['serf', 1, 1000, true], ['serf', 2, 1000, true], ['serf', 3, 1000, true], ['nobility', 4, 1000, true], ['royalty', 5, 1000, true]
    ], 'Elf' => [['serf', 0, 0, true], ['serf', 1, 4, true], ['serf', 1, 6, true], ['serf', 1, 8, true], ['serf', 1, 10, true], ['serf', 1, 12, true], ['serf', 1, 20, true], ['serf', 1, 100, true], ['serf', 2, 100, true], ['serf', 3, 100, true], ['nobility', 5, 100, true], ['royalty', 1, 1000, true]
    ], 'Human' => [['slave', 0, 0, false], ['slave', 1, 4, false], ['slave', 1, 6, false], ['peasant', 0, 0, false], ['peasant', 1, 10, false], ['peasant', 1, 12, false], ['peasant', 1, 20, false], ['peasant', 2, 20, true], ['serf', 1, 100, false], ['serf', 2, 100, true], ['nobility', 3, 100, true], ['royalty', 5, 100, true]
    ], 'Kobold' => [['slave', 0, 0, false], ['slave', 1, 4, false], ['slave', 1, 6, false], ['slave', 1, 8, false], ['slave', 0, 0, false], ['slave', 1, 4, false], ['peasant', 1, 6, false], ['peasant', 1, 8, false], ['peasant', 1, 10, false], ['peasant', 1, 20, true], ['serf', 1, 100, false], ['royalty', 3, 100, true]
    ], 'Ogre' => [['slave', 0, 0, false], ['peasant', 1, 4, false], ['peasant', 1, 6, false], ['peasant', 1, 8, false], ['peasant', 1, 10, false], ['peasant', 1, 12, false], ['peasant', 1, 20, false], ['peasant', 1, 100, false], ['peasant', 2, 100, false], ['peasant', 3, 100, false], ['peasant', 4, 100, false], ['royalty', 5, 100, false]
    ], 'Troll, Subterranean' => [['slave', 1, 4, false], ['slave', 1, 6, true], ['slave', 1, 8, true], ['slave', 1, 10, true], ['peasant', 1, 12, true], ['peasant', 1, 20, true], ['peasant', 1, 100, true], ['peasant', 1, 1000, true], ['peasant', 2, 1000, true], ['serf', 3, 1000, true], ['serf', 4, 1000, true], ['royalty', 5, 1000, true]
    ]
    }.freeze
    NO_CLASS_TABLE = ['Troll, Borbytingarna', 'Troll, Hill'].freeze
    NO_MARRIAGE = %w[Kobold Ogre Troll].freeze
    SIBLING_MODIFIERS = { 'Bugbear' => -10, 'Dwarf' => -25, 'Elf' => -25, 'Human' => 0, 'Kobold' => 5, 'Ogre' => -20, 'Troll' => -15 }.freeze

    def self.row(race:, roll:, birth_status:)
      return nil if NO_CLASS_TABLE.include?(race)

      family = race.split(',').first
      table = if race == 'Troll, Subterranean'
                race
              else
                family == 'Anakim' ? 'Human' : family
              end
      modifier = (birth_status == 'illegitimate' ? -2 : 0) + (family == 'Anakim' ? -20 : 0)
      index = LIMITS.index { |limit| roll + modifier <= limit }
      TABLE.fetch(table).fetch(index)
    end

    def self.birthplace(social, race:)
      return nil unless social['birthplace_roll']

      class_name = row(race: race, roll: social['class_roll'], birth_status: social['birth_status']).first
      roll = social['birthplace_roll']
      if race.start_with?('Ogre') && %w[slave peasant].include?(class_name)
        return roll <= 90 ? 'hamlet' : 'village'
      end
      ranges = case class_name
               when 'slave' then [[20, 'hamlet'], [40, 'village'], [60, 'town'], [90, 'city'], [100, 'capital']]
               when 'peasant' then [[33, 'hamlet'], [66, 'village'], [100, 'town']]
               when 'serf' then [[1, 'hamlet'], [2, 'village'], [3, 'town'], [80, 'city'], [100, 'capital']]
               when 'nobility' then [[70, 'city'], [100, 'capital']]
               when 'royalty' then [[20, 'hamlet'], [40, 'village'], [60, 'town'], [80, 'city'], [100, 'capital']]
               else # type code here
               end
      ranges.find { |maximum, _| roll <= maximum }.last
    end

    def self.generate(race:, random: Random.new)
      family = race.split(',').first
      month = random.rand(1..13)
      day = random.rand(1..12) + random.rand(1..20) - 1
      birth_status = if NO_MARRIAGE.include?(family)
                       'not_applicable'
                     else
                       random.rand(1..100) <= 20 ? 'illegitimate' : 'legitimate'
                     end
      class_roll = if NO_CLASS_TABLE.include?(race)
                     nil
                   elsif race == 'Ogre, Kinder-fresser'
                     random.rand(1..99)
                   else
                     random.rand(1..100)
                   end
      class_row = class_roll && row(race: race, roll: class_roll, birth_status: birth_status)
      dice = class_row && race != 'Dwarf, Brown' ? class_row[1] : 0
      funds = Array.new(dice) { random.rand(1..class_row[2]) }
      birthplace_roll = class_row ? random.rand(1..100) : nil
      brothers, sisters = siblings(family, random)
      count = brothers + sisters + 1
      rank = count == 1 ? 1 : random.rand(1..count)
      { 'birthday_month' => month, 'birthday_day' => day, 'birth_status' => birth_status, 'class_roll' => class_roll, 'funds_rolls' => funds, 'birthplace_roll' => birthplace_roll, 'brothers' => brothers, 'sisters' => sisters, 'birth_rank' => rank }
    end

    def self.siblings(family, random)
      return [0, 0] if family == 'Anakim'

      result = random.rand(1..100) + SIBLING_MODIFIERS.fetch(family)
      return [0, 0] if result <= 10

      case result
      when 11..30 then [random.rand(1..6), 0]
      when 31..65 then [0, random.rand(1..6)]
      when 66..86 then [random.rand(1..4), random.rand(1..4)]
      when 87..95 then [random.rand(1..6), random.rand(1..6)]
      else [random.rand(1..8), random.rand(1..8)]
      end
    end

    def self.valid?(social, race:)
      keys = %w[birthday_day birthday_month birthplace_roll birth_rank birth_status brothers class_roll funds_rolls sisters]
      return false unless social.is_a?(Hash) && social.keys.sort == keys.sort
      return false unless social['birthday_month'].is_a?(Integer) && (1..13).cover?(social['birthday_month']) && social['birthday_day'].is_a?(Integer) && (1..31).cover?(social['birthday_day'])
      family = race.split(',').first
      statuses = NO_MARRIAGE.include?(family) ? ['not_applicable'] : %w[legitimate illegitimate]
      return false unless statuses.include?(social['birth_status'])
      return false unless %w[brothers sisters].all? { |key| social[key].is_a?(Integer) && (0..8).cover?(social[key]) }
      return false if family == 'Anakim' && (social['brothers'] != 0 || social['sisters'] != 0)
      count = social['brothers'] + social['sisters'] + 1
      return false unless social['birth_rank'].is_a?(Integer) && (1..count).cover?(social['birth_rank'])
      return social['class_roll'].nil? && social['birthplace_roll'].nil? && social['funds_rolls'] == [] if NO_CLASS_TABLE.include?(race)
      limit = race == 'Ogre, Kinder-fresser' ? 99 : 100
      return false unless social['class_roll'].is_a?(Integer) && (1..limit).cover?(social['class_roll']) && social['birthplace_roll'].is_a?(Integer) && (1..100).cover?(social['birthplace_roll'])
      data = row(race: race, roll: social['class_roll'], birth_status: social['birth_status'])
      dice = race == 'Dwarf, Brown' ? 0 : data[1]
      rolls = social['funds_rolls']
      rolls.is_a?(Array) && rolls.size == dice && rolls.all? { |number| number.is_a?(Integer) && (1..data[2]).cover?(number) }
    end
  end
end
