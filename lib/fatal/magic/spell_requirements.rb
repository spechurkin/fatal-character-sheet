# frozen_string_literal: true
# pattern: Functional Core
# Reason: Checks spell discipline, ability, and occupation prerequisites purely.

module Fatal
  # Spell-level ability requirements, pp. 261, 274 and 302.
  class SpellRequirements
    FIRST_LEVEL = { 'mage' => { 'Language' => 110, 'Math' => 105, 'Analytic' => 100, 'Drive' => 105, 'Reflection' => 100 }, 'sorcerer' => { 'Drive' => 110, 'Intuition' => 100, 'Reflection' => 105 }, 'druid' => { 'Language' => 90, 'Wisdom' => 100 }, 'hierophant' => { 'Language' => 90, 'Wisdom' => 100 }, 'chancellor' => { 'Language' => 90, 'Wisdom' => 100 }
    }.freeze

    def self.evaluate(character)
      return nil if character['version'] < 8

      id = Occupation.result(character)['id']
      bases = FIRST_LEVEL[id]
      return nil unless bases

      scores = Rules.adjusted_abilities(character).values.reduce({}, :merge)
      scores.merge!(Rules.averages(character, adjusted: true))
      abilities = Rules.domain_for(character).abilities
      (1..10).map do |level|
        requirements = bases.map do |ability, base|
          minimum = base + (level - 1) * 5
          current = abilities.ability_resolved?(ability) ? scores.fetch(ability) : nil
          status = if current.nil?
                     'unknown'
                   else
                     current >= minimum ? 'met' : 'unmet'
                   end
          { 'ability' => ability, 'minimum' => minimum, 'current' => current, 'status' => status }
        end
        states = requirements.map { |requirement| requirement['status'] }
        status = if states.include?('unmet')
                   'unmet'
                 else
                   states.include?('unknown') ? 'unknown' : 'met'
                 end
        { 'level' => level, 'requirements' => requirements, 'status' => status }
      end
    end
  end
end
