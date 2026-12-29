# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates wizard spell-level advancement rolls purely.

module Fatal
  # Wizard spell-level advancement, pp. 272 and 301.
  class WizardAdvancement
    TABLE = [[5, 1, nil, nil, nil, nil, nil, nil, nil], [40, 5, nil, nil, nil, nil, nil, nil, nil], [55, 32, 5, nil, nil, nil, nil, nil, nil], [70, 47, 25, 5, nil, nil, nil, nil, nil], [85, 61, 37, 19, 4, nil, nil, nil, nil], [100, 74, 50, 30, 14, 3, nil, nil, nil], [nil, 87, 63, 42, 25, 10, 2, nil, nil], [nil, 100, 75, 53, 36, 20, 7, 1, nil], [nil, nil, 88, 65, 47, 30, 24, 5, 1], [nil, nil, 100, 76, 57, 40, 32, 20, 4], [nil, nil, nil, 88, 68, 50, 41, 28, 23], [nil, nil, nil, 100, 79, 60, 49, 36, 31], [nil, nil, nil, nil, 90, 70, 58, 44, 39], [nil, nil, nil, nil, 100, 80, 66, 52, 47], [nil, nil, nil, nil, nil, 90, 75, 60, 55], [nil, nil, nil, nil, nil, 100, 83, 68, 63], [nil, nil, nil, nil, nil, nil, 92, 76, 71], [nil, nil, nil, nil, nil, nil, 100, 84, 79], [nil, nil, nil, nil, nil, nil, nil, 92, 87], [nil, nil, nil, nil, nil, nil, nil, 99, 95]
    ].freeze

    def self.valid?(data)
      data.is_a?(Hash) && (data.keys - MagicPoints::CASTERS).empty? && data.values.all? do |rows|
        rows.is_a?(Array) && (1..TABLE.length).cover?(rows.length) && rows.all? do |rolls|
          rolls.is_a?(Array) && rolls.length == 9 && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
        end
      end
    end

    def self.generate(character, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      raise Error.new('errors.invalid_wizard_advancement') unless MagicPoints::CASTERS.include?(id) && magic && magic['level']

      data = character.fetch('wizard_advancement', {}).dup
      rows = data.fetch(id, []).map(&:dup)
      rows << Array.new(9) { random.rand(1..100) } while rows.length < [magic['level'], TABLE.length].min
      data[id] = rows
      raise Error.new('errors.invalid_wizard_advancement') unless valid?(data)

      character.merge('wizard_advancement' => data)
    end

    def self.result(character)
      return nil if character['version'] < 8

      id = Occupation.result(character)['id']
      return nil unless MagicPoints::CASTERS.include?(id)

      magic = MagicPoints.result(character)
      rows = character.fetch('wizard_advancement', {})[id]
      return {} unless magic && magic['level'] && rows && rows.length >= [magic['level'], TABLE.length].min

      base = calculate(rows, occupational_level: magic['level'], bonus: 0)
      if id == 'mage' && character.dig('mage_magic', 'specialty')
        base['with_bonus'] = calculate(rows, occupational_level: magic['level'], bonus: 10)
      end
      base
    end

    def self.calculate(rows, occupational_level:, bonus:)
      level = 1
      attempts = []
      rows.first([occupational_level, TABLE.length].min).each_with_index do |rolls, index|
        while level < 10
          chance = TABLE[index][level - 1]
          break unless chance

          chance = [chance + bonus, 100].min
          roll = rolls[level - 1]
          attempts << { 'occupation_level' => index + 1, 'spell_level' => level + 1, 'roll' => roll, 'chance' => chance }
          break if roll > chance

          level += 1
        end
      end
      { 'level' => level, 'attempts' => attempts, 'beyond_table' => occupational_level > TABLE.length && level < 10 }
    end

    private_class_method :calculate
  end
end
