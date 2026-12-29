# frozen_string_literal: true
# pattern: Functional Core
# Reason: Validates and computes caster magic point maximums and recovery purely.

module Fatal
  # Priest and wizard magic points, pp. 229, 246, 262, 274 and 302.
  class MagicPoints
    CASTERS = %w[mage sorcerer].freeze
    RULES = { 'mage' => [38, 20, 2, 3], 'sorcerer' => [38, 20, 2, 3], 'druid' => [18, 12, 1, 1], 'hierophant' => [26, 12, 1, 1], 'chancellor' => [26, 12, 1, 1]
    }.freeze
    MAX_LEVEL = 10_000

    def self.valid?(data)
      data.is_a?(Hash) && (data.keys - RULES.keys).empty? && data.all? do |id, entry|
        entry.is_a?(Hash) && entry.keys.sort == %w[level rolls] && entry['level'].is_a?(Integer) && (1..MAX_LEVEL).cover?(entry['level']) && entry['rolls'].is_a?(Array) && (entry['level']..MAX_LEVEL).cover?(entry['rolls'].length) && entry['rolls'].all? { |roll| roll.is_a?(Integer) && (1..RULES.fetch(id)[1]).cover?(roll) }
      end
    end

    def self.set_level(character, level:, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      raise Error.new('errors.invalid_magic_points') unless RULES.key?(id) && level.is_a?(Integer) && (1..MAX_LEVEL).cover?(level)

      data = character.fetch('magic_points', {}).dup
      rolls = data.fetch(id, {}).fetch('rolls', []).dup
      rolls << random.rand(1..RULES.fetch(id)[1]) while rolls.length < level
      data[id] = { 'level' => level, 'rolls' => rolls }
      character.merge('magic_points' => data)
    end

    def self.result(character)
      return nil if character['version'] < 8

      id = Occupation.result(character)['id']
      return nil unless RULES.key?(id)

      entry = character.fetch('magic_points', {})[id]
      return {} unless entry

      level = entry['level']
      base, _, awake, asleep = RULES.fetch(id)
      { 'level' => level, 'maximum' => level * base + entry['rolls'].first(level).sum, 'awake' => level * awake, 'asleep' => level * asleep }
    end
  end
end
