# frozen_string_literal: true
# pattern: Functional Core
# Reason: Generates and interprets saved rolls using supplied randomness.

module Fatal
  # Sexuality table, racial and cup-size modifiers (p. 155).
  class Sexuality
    RACE_MODIFIERS = { 'Anakim' => 1, 'Bugbear' => 5, 'Dwarf' => 5, 'Elf' => -5, 'Human' => 0, 'Kobold' => 5, 'Ogre' => 5, 'Troll' => 5 }.freeze
    CUP_MODIFIERS = { 'aa' => -4, 'a' => -4, 'other' => 0, 'd' => 4, 'dd' => 4 }.freeze

    def self.adult?(character)
      age = character['age']
      character['version'].is_a?(Integer) && character['version'] >= 4 && age.is_a?(Hash) && age['years'].is_a?(Integer) && age['years'] >= 18 && !%w[infant child puberty].include?(Age.category(age, race: character.fetch('race')))
    end

    def self.generate(character, random: Random.new)
      return nil unless adult?(character)

      { 'roll' => random.rand(1..100), 'cup_size' => nil }
    end

    def self.valid?(data)
      data.is_a?(Hash) && data.keys.sort == %w[cup_size roll] && data['roll'].is_a?(Integer) && (1..100).cover?(data['roll']) && (data['cup_size'].nil? || CUP_MODIFIERS.key?(data['cup_size']))
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless adult?(character)
      raise Error.new('errors.invalid_sexuality') if character.key?('sexuality')

      character.merge('sexuality' => generate(character, random: random))
    end

    def self.choose_cup_size(character, cup_size)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless adult?(character)
      raise Error.new('errors.invalid_sexuality') unless character['gender'] == 'Female' && character.key?('sexuality') && CUP_MODIFIERS.key?(cup_size)

      character.merge('sexuality' => character.fetch('sexuality').merge('cup_size' => cup_size))
    end

    def self.result(character)
      return nil unless adult?(character)

      data = character['sexuality']
      return { 'status' => 'missing_roll' }.freeze unless data
      cup_size = data['cup_size']
      if character['gender'] == 'Female' && !cup_size
        cup = CupSize.result(character)
        if cup && cup['status'] == 'resolved'
          # p. 50 gives >D at adjusted 100; p. 155 lists D or DD as +4 with no row above DD.
          cup_size = { 'aa' => 'aa', 'a' => 'a', 'b' => 'other', 'c' => 'other', 'd' => 'd', 'over_d' => 'dd' }[cup['size']]
        end
        return { 'status' => 'missing_cup_size', 'roll' => data['roll'] }.freeze unless cup_size
      end

      adjusted = data['roll'] + RACE_MODIFIERS.fetch(character.fetch('race').split(',').first)
      adjusted += CUP_MODIFIERS.fetch(cup_size) if character['gender'] == 'Female'
      return { 'status' => 'outside_table', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze unless (1..100).cover?(adjusted)

      if character['race'] == 'Elf, Light' && (6..40).cover?(adjusted)
        return { 'status' => 'conflict', 'roll' => data['roll'], 'adjusted' => adjusted }.freeze
      end
      value = if adjusted < 2
                'asexual'
              elsif adjusted <= 3 then
                'homosexual'
              elsif adjusted <= 5 then
                'bisexual'
              else
                'heterosexual'
              end
      { 'status' => 'resolved', 'roll' => data['roll'], 'adjusted' => adjusted, 'value' => value }.freeze
    end
  end
end
