# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates sorcerer known-spell limits and casting rules purely.

module Fatal
  # Sorcerer disciplines and known-spell count, p. 302.
  class Sorcery
    DISCIPLINES = %w[air earth ether fire water].freeze

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == %w[discipline_rolls discipline_total spell_rolls]

      total = data['discipline_total']
      rolls = data['discipline_rolls']
      spells = data['spell_rolls']
      total.is_a?(Integer) && (1..4).cover?(total) && rolls.is_a?(Array) && rolls.length == total && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) } && rolls.map { |roll| (roll - 1) / 20 }.uniq.length == total && spells.is_a?(Array) && (1..MagicPoints::MAX_LEVEL).cover?(spells.length) && spells.all? { |roll| roll.is_a?(Integer) && (1..6).cover?(roll) }
    end

    def self.generate(character, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      raise Error.new('errors.invalid_sorcery') unless id == 'sorcerer' && magic && magic['level']

      data = character['sorcery']
      unless data
        total = random.rand(1..4)
        rolls = []
        attempts = 0
        while rolls.length < total
          roll = random.rand(1..100)
          attempts += 1
          raise Error.new('errors.invalid_sorcery') if attempts > 10_000

          rolls << roll unless rolls.any? { |previous| (previous - 1) / 20 == (roll - 1) / 20 }
        end
        data = { 'discipline_total' => total, 'discipline_rolls' => rolls, 'spell_rolls' => [] }
      end
      data = data.merge('spell_rolls' => data.fetch('spell_rolls').dup)
      data['spell_rolls'] << random.rand(1..6) while data['spell_rolls'].length < magic['level']
      raise Error.new('errors.invalid_sorcery') unless valid?(data)

      character.merge('sorcery' => data)
    end

    def self.result(character)
      return nil unless character['version'] >= 8 && Occupation.result(character)['id'] == 'sorcerer'

      magic = MagicPoints.result(character)
      data = character['sorcery']
      return {} unless magic && magic['level'] && data && data['spell_rolls'].length >= magic['level']

      { 'disciplines' => data['discipline_rolls'].map { |roll| DISCIPLINES[(roll - 1) / 20] }, 'known_spells' => data['spell_rolls'].first(magic['level']).sum }
    end
  end
end
