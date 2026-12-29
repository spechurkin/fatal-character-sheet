# frozen_string_literal: true
# pattern: Functional Core
# Reason: Interprets saved marital-status rolls without implicit rerolls.

module Fatal
  # Marital-status table and cultural and age qualifications (p. 149).
  class MaritalStatus
    NONRECOGNIZING = %w[Kobold Ogre Troll].freeze

    def self.applicable?(character)
      !NONRECOGNIZING.include?(character.fetch('race').split(',').first)
    end

    def self.generate(character, random: Random.new)
      return nil unless applicable?(character)

      { 'rolls' => [random.rand(1..100)] }
    end

    def self.valid?(data)
      data.is_a?(Hash) && data.keys == ['rolls'] && data['rolls'].is_a?(Array) && !data['rolls'].empty? && data['rolls'].all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_marital_status') unless applicable?(character) && character['version'] >= 4 && !character.key?('marital_status')

      character.merge('marital_status' => generate(character, random: random))
    end

    def self.reroll(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_marital_status') unless result(character)['status'] == 'reroll_required'

      rolls = character.fetch('marital_status').fetch('rolls') + [random.rand(1..100)]
      character.merge('marital_status' => { 'rolls' => rolls })
    end

    def self.result(character)
      return { 'status' => 'not_applicable' }.freeze unless applicable?(character)
      return { 'status' => 'age_unknown' }.freeze if character['version'] < 4

      data = character['marital_status']
      return { 'status' => 'missing_roll' }.freeze unless data

      rolls = data.fetch('rolls')
      rolls.each_with_index do |roll, index|
        value = table_value(roll)
        if value == 'happily_married'
          sexuality = Sexuality.result(character)
          return { 'status' => 'sexuality_unknown', 'roll' => roll }.freeze unless sexuality && %w[resolved conflict].include?(sexuality['status'])

          if sexuality['value'] == 'homosexual'
            next if index < rolls.length - 1

            return { 'status' => 'reroll_required', 'roll' => roll }.freeze
          end
        end
        return { 'status' => 'resolved', 'value' => value, 'roll' => roll, 'age_conflict' => age_conflict?(character, value) }.freeze
      end
    end

    def self.table_value(roll)
      return 'divorced' if roll == 1
      return 'separated' if roll <= 3
      return 'unhappily_married' if roll <= 43
      return 'single' if roll <= 83

      'happily_married'
    end

    def self.age_conflict?(character, value)
      return false if value == 'single'

      family = character.fetch('race').split(',').first
      age = character.fetch('age')
      return age.fetch('years') < (character['gender'] == 'Female' ? 12 : 14) if family == 'Human'
      return false unless %w[Dwarf Elf].include?(family)

      category = Age.category(age, race: character.fetch('race'))
      prohibited = character['gender'] == 'Female' ? %w[infant child] : %w[infant child puberty]
      prohibited.include?(category)
    end

    private_class_method :table_value, :age_conflict?
  end
end
