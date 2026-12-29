# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives base unarmored defense and reaction modifiers purely.

require_relative '../core/skill_modifier'
require_relative '../anatomy/anakim_traits'

module Fatal
  # Unarmored defenses and the fixed part of initiative (pp. 12–34, 86, 472, 474–475).
  class CombatProfile
    BASE_ARMOR = { 'Anakim' => 11, 'Bugbear' => 12, 'Dwarf, Black' => 10, 'Dwarf, Brown' => 10, 'Dwarf, White' => 10, 'Elf, Dark' => 10, 'Elf, Light' => 10, 'Human' => 10, 'Kobold' => 10, 'Ogre' => 13, 'Ogre, Cliff' => 13, 'Ogre, Gruagach' => 13, 'Ogre, Kinder-fresser' => 13, 'Troll, Borbytingarna' => 14, 'Troll, Hill' => 14, 'Troll, Subterranean' => 14
    }.freeze

    def self.agility_armor_modifier(score)
      return nil unless score.is_a?(Integer) && (1..300).cover?(score)

      (score - 1) / 6 - 16
    end

    def self.unarmored(character)
      agility = Rules.effective_agility(character)
      modifier = agility_armor_modifier(agility)
      return nil unless modifier
      natural_armor = AnakimTraits.misc_total(character, 'armor_bonus')
      return nil if natural_armor.nil?

      [BASE_ARMOR.fetch(character.fetch('race')) + natural_armor + modifier, 1].max
    end

    def self.reaction_modifier(character)
      reaction = Rules.adjusted_abilities(character)['Dexterity']['Reaction Speed']
      SkillModifier.for(reaction)
    end
  end
end
