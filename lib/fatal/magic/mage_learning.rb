# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates ceremonial spell-learning rolls and prerequisites purely.

module Fatal
  # Learning a previously encountered spell, p. 273.
  class MageLearning
    KEYS = %w[advancement_bonus chance discipline intelligence learning_bonus level name occupational_level roll specialty].freeze

    def self.valid?(history)
      history.is_a?(Array) && history.length <= 10_000 && history.all? do |event|
        next false unless event.is_a?(Hash) && event.keys.sort == KEYS

        spell = event.slice('name', 'discipline', 'level')
        specialty = event['specialty']
        next false unless SpellBook.valid?('mage' => [spell]) && (specialty.nil? || MageMagic::OPPOSITES.key?(specialty)) && [true, false].include?(event['learning_bonus']) && [true, false].include?(event['advancement_bonus']) && (!event['learning_bonus'] && !event['advancement_bonus'] || specialty) && event['roll'].is_a?(Integer) && (1..100).cover?(event['roll'])

        chance = MageMagic.learning_entry(level: event['occupational_level'], spell_level: event['level'], intelligence: event['intelligence'], bonus: event['learning_bonus'])
        chance && chance['chance'] == event['chance']
      end
    end

    def self.attempt(character, name:, learning_bonus: false, advancement_bonus: false, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      raise Error.new('errors.mage_learning_unavailable') unless id == 'mage' && name.is_a?(String)

      spell = SpellBook.catalog_for(character).find { |item| item['name'].casecmp?(name) }
      profile = MageMagic.result(character)
      chances = MageMagic.learning_chances(character)
      advancement = WizardAdvancement.result(character)
      path = advancement_bonus ? advancement && advancement['with_bonus'] : advancement
      allowed = spell && profile && profile['disciplines'] && chances && chances['status'] == 'known' && path && path['level'] && spell['level'] <= path['level'] && [true, false].include?(learning_bonus) && [true, false].include?(advancement_bonus) && (!learning_bonus || profile['specialty']) && SpellRequirements.evaluate(character)[spell['level'] - 1]['status'] == 'met' && SpellBook.entries(character).none? { |entry| entry['name'].casecmp?(name) }
      raise Error.new('errors.mage_learning_unavailable') unless allowed

      chance = chances['chances'].find { |entry| entry['spell_level'] == spell['level'] }
      raise Error.new('errors.mage_learning_unavailable') unless chance

      event = spell.slice('name', 'discipline', 'level').merge('roll' => random.rand(1..100), 'chance' => learning_bonus ? chance['with_bonus'] : chance['chance'], 'occupational_level' => MagicPoints.result(character)['level'], 'intelligence' => chances['intelligence'], 'specialty' => profile['specialty'], 'learning_bonus' => learning_bonus, 'advancement_bonus' => advancement_bonus
      )
      history = character.fetch('mage_learning', []) + [event]
      raise Error.new('errors.mage_learning_unavailable') unless valid?(history)

      updated = if event['roll'] <= event['chance']
                  SpellBook.replace(character, entries: SpellBook.entries(character) + [spell.slice('name', 'discipline', 'level')])
                else
                  character
                end
      updated.merge('mage_learning' => history)
    end
  end
end
