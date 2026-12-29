# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates druid spell-level advancement rolls purely.

module Fatal
  # One spell-level advancement roll per occupational level, pp. 244 and 262.
  class PriestAdvancement
    FIELDS = { 'druid' => 'druid_advancement', 'hierophant' => 'hierophant_advancement', 'chancellor' => 'chancellor_advancement' }.freeze
    TABLE = [[20, nil, nil, nil, nil, nil, nil, nil, nil], [28, 16, nil, nil, nil, nil, nil, nil, nil], [35, 24, 13, nil, nil, nil, nil, nil, nil], [43, 32, 19, 10, nil, nil, nil, nil, nil], [50, 37, 25, 15, 7, nil, nil, nil, nil], [60, 44, 32, 21, 13, 5, nil, nil, nil], [70, 50, 38, 27, 18, 10, 4, nil, nil], [80, 60, 44, 33, 24, 15, 12, 3, nil], [90, 70, 50, 38, 29, 20, 16, 10, 2], [100, 80, 60, 44, 34, 25, 22, 14, 12], [nil, 90, 70, 50, 40, 30, 25, 18, 16], [nil, 100, 80, 60, 45, 35, 29, 22, 20], [nil, nil, 90, 70, 50, 40, 33, 26, 24], [nil, nil, 100, 80, 60, 45, 38, 30, 28], [nil, nil, nil, 90, 70, 50, 42, 34, 32], [nil, nil, nil, 100, 80, 60, 46, 38, 36], [nil, nil, nil, nil, 90, 70, 50, 42, 40], [nil, nil, nil, nil, 100, 80, 60, 46, 44], [nil, nil, nil, nil, nil, 90, 70, 50, 48]
    ].freeze

    def self.valid?(rolls)
      rolls.is_a?(Array) && rolls.length <= TABLE.length && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
    end

    def self.generate(character, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      raise Error.new('errors.invalid_priest_advancement') unless FIELDS.key?(id) && magic && magic['level']

      field = FIELDS.fetch(id)
      rolls = character.fetch(field, []).dup
      count = [magic['level'] - 1, TABLE.length].min
      rolls << random.rand(1..100) while rolls.length < count
      raise Error.new('errors.invalid_priest_advancement') unless valid?(rolls)

      character.merge(field => rolls)
    end

    def self.result(character)
      return nil if character['version'] < 8

      id = Occupation.result(character)['id']
      return nil unless FIELDS.key?(id)

      magic = MagicPoints.result(character)
      rolls = character[FIELDS.fetch(id)]
      return {} unless magic && magic['level'] && rolls && rolls.length >= [magic['level'] - 1, TABLE.length].min

      level = 1
      attempts = []
      rolls.first([magic['level'] - 1, TABLE.length].min).each_with_index do |roll, index|
        break if level == 10

        chance = TABLE[index][level - 1]
        next unless chance

        attempts << { 'occupation_level' => index + 2, 'spell_level' => level + 1, 'roll' => roll, 'chance' => chance }
        level += 1 if roll <= chance
      end
      { 'level' => level, 'attempts' => attempts, 'beyond_table' => magic['level'] > 20 && level < 10 }
    end
  end

  DruidAdvancement = PriestAdvancement
end
