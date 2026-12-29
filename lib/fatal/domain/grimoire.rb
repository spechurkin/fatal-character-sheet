# frozen_string_literal: true
# pattern: Functional Core

module Fatal
  module Domain
    # Spellcasting pools, disciplines, advancement, spellbook, and chaos ingredients (pp. 512-835).
    class Grimoire
      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def caster?
        occ_id = @character.occupation.id
        !occ_id.nil? && SpellBook::CASTERS.include?(occ_id)
      end

      def priest?
        %w[druid hierophant chancellor].include?(@character.occupation.id)
      end

      def priest_piety_effect
        return @priest_piety_effect if defined?(@priest_piety_effect)
        return @priest_piety_effect = nil unless priest?

        @priest_piety_effect = PriestlyMagic.for_character(@snapshot.raw_data)
      end

      def magic_points
        return @magic_points if defined?(@magic_points)
        return @magic_points = nil unless @character.occupation.supported?

        @magic_points = MagicPoints.result(@snapshot.raw_data)
      end

      def sorcery
        return @sorcery if defined?(@sorcery)
        return @sorcery = nil unless @character.occupation.supported?

        @sorcery = Sorcery.result(@snapshot.raw_data)
      end

      def druid_magic
        return @druid_magic if defined?(@druid_magic)
        return @druid_magic = nil unless @character.occupation.supported?

        @druid_magic = DruidMagic.result(@snapshot.raw_data)
      end

      def priest_advancement
        return @priest_advancement if defined?(@priest_advancement)
        return @priest_advancement = nil unless @character.occupation.supported?

        @priest_advancement = PriestAdvancement.result(@snapshot.raw_data)
      end

      def mage_magic
        return @mage_magic if defined?(@mage_magic)
        return @mage_magic = nil unless @character.occupation.supported?

        @mage_magic = MageMagic.result(@snapshot.raw_data)
      end

      def mage_learning_chances
        return @mage_learning_chances if defined?(@mage_learning_chances)
        return @mage_learning_chances = nil unless mage_magic && !mage_magic.empty?

        @mage_learning_chances = MageMagic.learning_chances(@snapshot.raw_data)
      end

      def wizard_advancement
        return @wizard_advancement if defined?(@wizard_advancement)
        return @wizard_advancement = nil unless @character.occupation.supported?

        @wizard_advancement = WizardAdvancement.result(@snapshot.raw_data)
      end

      def spell_requirements
        return @spell_requirements if defined?(@spell_requirements)
        return @spell_requirements = nil unless @character.occupation.supported?

        @spell_requirements = SpellRequirements.evaluate(@snapshot.raw_data)
      end

      def known_spells
        return @known_spells if defined?(@known_spells)
        return @known_spells = [].freeze unless caster?

        @known_spells = SpellBook.review(@snapshot.raw_data).freeze
      end

      def mage_learning_history
        return [].freeze unless @character.occupation.id == 'mage'

        (@snapshot.choice(:mage_learning) || []).freeze
      end
    end
  end
end
