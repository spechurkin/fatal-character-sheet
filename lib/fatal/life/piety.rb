# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives piety from saved rolls and current character values.

require_relative '../core/skill_modifier'

module Fatal
  # Piety modifiers at character creation, F.A.T.A.L. Second Edition, pp. 12, 40, 102.
  class Piety
    CHANCES = { 'age' => 75, 'bodily' => 25, 'culture' => 50, 'drive' => 75, 'facial' => 25, 'health' => 75 }.freeze
    MAX_AGE = { 'Anakim' => 150, 'Bugbear' => 125, 'Human' => 115, 'Kobold' => 80, 'Ogre' => 200, 'Troll' => 150 }.freeze
    CULTURE = { 'Bugbear' => 1, 'Kobold' => 2, 'Ogre' => -100 }.freeze
    ABILITIES = { 'bodily' => ['Physique', 'Bodily Attractiveness', -1], 'drive' => ['Wisdom', 'Drive', 1], 'facial' => ['Charisma', 'Facial', -1], 'health' => ['Physique', 'Health', -1] }.freeze

    def self.generate(random: Random.new)
      { 'base' => random.rand(1..100), 'checks' => CHANCES.keys.to_h { |key| [key, random.rand(1..100)] }, 'anakim_bonus' => random.rand(1..20) }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == %w[anakim_bonus base checks]
      return false unless data['base'].is_a?(Integer) && (1..100).cover?(data['base'])
      return false unless data['anakim_bonus'].is_a?(Integer) && (1..20).cover?(data['anakim_bonus'])

      checks = data['checks']
      checks.is_a?(Hash) && checks.keys.sort == CHANCES.keys.sort && checks.values.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
    end

    def self.result(character)
      data = character.fetch('piety')
      family = character.fetch('race').split(',').first
      checks = data.fetch('checks')
      amount = Rational(data.fetch('base'), 1)
      amount += data.fetch('anakim_bonus') if family == 'Anakim'
      unknown = []
      if checks['age'] <= CHANCES['age'] && family != 'Elf'
        if MAX_AGE.key?(family)
          max = Rational(MAX_AGE.fetch(family) * (100 + character.fetch('age').fetch('lifespan_extension_percent')), 100)
          amount += 4 * character.fetch('age').fetch('years') / max
        else
          unknown << 'age'
        end
      end
      amount += CULTURE.fetch(family, 0) if checks['culture'] <= CHANCES['culture']
      scores = Rules.adjusted_abilities(character)
      abilities = Rules.domain_for(character).abilities
      ABILITIES.each do |id, (group, name, sign)|
        next unless checks[id] <= CHANCES[id]

        modifier = SkillModifier.for(scores.fetch(group).fetch(name))
        modifier = nil unless abilities.ability_resolved?(name)
        if id == 'facial' && character['version'] >= 11
          category = Age.category(character.fetch('age'), race: character.fetch('race'))
          modifier = nil unless Appearance.hair_type(character.fetch('hair_details'), race: character.fetch('race'), gender: character.fetch('gender'), category: category)
          modifier = nil if character['version'] >= 13 && FacialFeature.result(character.fetch('facial_feature'), gender: character.fetch('gender'))['modifier'].nil?
        end
        modifier ? amount += sign * modifier : unknown << id
      end
      { 'value' => unknown.empty? ? amount.clamp(1, 100) : nil, 'unknown' => unknown }
    end
  end
end
