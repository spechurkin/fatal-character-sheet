# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates druid discipline and spell eligibility purely.

module Fatal
  # Druid disciplines and starting spell counts, p. 244; p. 507 differs.
  class DruidMagic
    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == %w[disciplines spell_rolls]

      disciplines = data['disciplines']
      rolls = data['spell_rolls']
      disciplines.is_a?(Array) && disciplines.length == 2 && disciplines.uniq.length == 2 && disciplines.all? { |id| MageMagic::OPPOSITES.key?(id) } && !MageMagic::OPPOSITES.fetch(disciplines[0]).include?(disciplines[1]) && rolls.is_a?(Array) && (1..MagicPoints::MAX_LEVEL).cover?(rolls.length) && rolls.all? { |roll| roll.is_a?(Integer) && (1..4).cover?(roll) }
    end

    def self.configure(character, disciplines:, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      raise Error.new('errors.invalid_druid_magic') unless id == 'druid' && magic && magic['level']

      rolls = character.fetch('druid_magic', {}).fetch('spell_rolls', []).dup
      rolls << random.rand(1..4) while rolls.length < magic['level']
      data = { 'disciplines' => disciplines, 'spell_rolls' => rolls }
      raise Error.new('errors.invalid_druid_magic') unless valid?(data)

      character.merge('druid_magic' => data)
    end

    def self.result(character)
      return nil unless character['version'] >= 8 && Occupation.result(character)['id'] == 'druid'

      magic = MagicPoints.result(character)
      data = character['druid_magic']
      return {} unless magic && magic['level'] && data && data['spell_rolls'].length >= magic['level']

      { 'disciplines' => data['disciplines'], 'known_spells' => data['spell_rolls'].first(magic['level']).sum }
    end
  end
end
