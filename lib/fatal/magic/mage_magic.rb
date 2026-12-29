# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates mage spell-level limits and grimoire rules purely.

module Fatal
  # Mage spell counts and specialization, pp. 272-273 and 507.
  class MageMagic
    OPPOSITES = { 'air' => %w[fire water], 'earth' => %w[ether water], 'ether' => %w[earth fire], 'fire' => %w[air ether], 'water' => %w[air earth]
    }.freeze

    def self.valid?(data)
      data.is_a?(Hash) && data.keys.sort == %w[specialty spell_rolls] && (data['specialty'].nil? || OPPOSITES.key?(data['specialty'])) && data['spell_rolls'].is_a?(Array) && data['spell_rolls'].length <= MagicPoints::MAX_LEVEL && data['spell_rolls'].all? { |roll| roll.is_a?(Integer) && (1..10).cover?(roll) }
    end

    def self.configure(character, specialty:, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      unless id == 'mage' && magic && magic['level'] && (specialty.nil? || OPPOSITES.key?(specialty))
        raise Error.new('errors.invalid_mage_magic')
      end

      rolls = character.fetch('mage_magic', {}).fetch('spell_rolls', []).dup
      rolls << random.rand(1..10) while magic['level'] > 1 && rolls.length < magic['level']
      data = { 'specialty' => specialty, 'spell_rolls' => rolls }
      raise Error.new('errors.invalid_mage_magic') unless valid?(data)

      character.merge('mage_magic' => data)
    end

    def self.result(character)
      return nil unless character['version'] >= 8 && Occupation.result(character)['id'] == 'mage'

      magic = MagicPoints.result(character)
      data = character['mage_magic']
      return {} unless magic && magic['level'] && data

      level = magic['level']
      return {} if level > 1 && data['spell_rolls'].length < level

      specialty = data['specialty']
      count = if level == 1
                Rules.averages(character, adjusted: true).fetch('Intelligence') / 10
              else
                data['spell_rolls'].first(level).sum
              end
      { 'specialty' => specialty, 'disciplines' => OPPOSITES.keys - (OPPOSITES[specialty] || []), 'known_spells' => count, 'intelligence_based' => level == 1 }
    end

    # The table in p. 273 has no rows after occupational level 10.
    def self.learning_chances(character)
      profile = result(character)
      return nil unless profile
      return {} unless profile['disciplines']

      level = MagicPoints.result(character)['level']
      return { 'status' => 'outside_table' } unless (1..10).cover?(level)

      intelligence = Rules.averages(character, adjusted: true).fetch('Intelligence')
      modifier = SkillModifier.for(intelligence)
      return { 'status' => 'unknown_modifier', 'intelligence' => intelligence } unless modifier

      chances = (1..level).map do |spell_level|
        entry = learning_entry(level: level, spell_level: spell_level, intelligence: intelligence)
        base = entry['base']
        chance = entry['chance']
        alternative = [[base + modifier + 10, 0].max, 100].min if profile['specialty']
        { 'spell_level' => spell_level, 'base' => base, 'chance' => chance, 'with_bonus' => alternative }
      end
      { 'status' => 'known', 'intelligence' => intelligence, 'modifier' => modifier, 'chances' => chances }
    end

    def self.learning_entry(level:, spell_level:, intelligence:, bonus: false)
      return nil unless level.is_a?(Integer) && (1..10).cover?(level) && spell_level.is_a?(Integer) && (1..level).cover?(spell_level)
      return nil unless [true, false].include?(bonus) && (modifier = SkillModifier.for(intelligence))

      gap = level - spell_level
      base = gap <= 5 ? 70 + gap * 5 : 95 + gap - 5
      { 'base' => base, 'chance' => [[base + modifier + (bonus ? 10 : 0), 0].max, 100].min }
    end
  end
end
