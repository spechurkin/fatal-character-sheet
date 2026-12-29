# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes LP, BPP proportions, and 1d100 racial hit locations purely.

module Fatal
  # Racial base LP, ability tables and body-part proportions (pp. 12–34, 44, 77, 82, 92, 472–473).
  class Vitality
    BASE_LIFE = {
      'Anakim' => 27, 'Bugbear' => 25, 'Dwarf, Black' => 20, 'Dwarf, Brown' => 20,
      'Dwarf, White' => 20, 'Elf, Dark' => 15, 'Elf, Light' => 15, 'Human' => 20,
      'Kobold' => 15, 'Ogre' => 30, 'Ogre, Cliff' => 27, 'Ogre, Gruagach' => 35,
      'Ogre, Kinder-fresser' => 30, 'Troll, Borbytingarna' => 27, 'Troll, Hill' => 27,
      'Troll, Subterranean' => 27
    }.freeze
    HEALTH = [-20, -15, -13, -11, -10, -9, -7, -6, -5, -5, -4, -3, -2, -1, -1, -1, 0,
              1, 2, 2, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 10, 11, 11,
              12, 12, 13, 13, 13, 14, 14, 14, 15, 15, 16, 16].freeze
    DRIVE = [-5, -5, -5, -4, -4, -4, -3, -3, -3, -2, -2, -2, -1, -1, -1, 0, 0,
             0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 7, 7,
             7, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11].freeze
    PARTS = %w[left_foot right_foot left_lower_leg right_lower_leg left_upper_leg right_upper_leg
               groin lower_torso upper_torso left_hand right_hand left_lower_arm right_lower_arm
               left_upper_arm right_upper_arm].freeze
    PROPORTIONS = {
      'standard' => [1, 1, 5, 5, 10, 10, 1, 19, 29, 1, 1, 3, 3, 4, 4],
      'dwarf_ogre' => [1, 1, 4, 4, 8, 8, 1, 21, 22, 1, 1, 4, 4, 6, 6],
      'troll' => [1, 1, 10, 10, 10, 10, 1, 13, 14, 1, 1, 5, 5, 5, 5],
      'hill_troll' => [1, 1, 7, 7, 7, 7, 1, 33, 10, 1, 1, 4, 4, 4, 4]
    }.transform_values(&:freeze).freeze
    # Printed 1d100 upper bounds from Body Part Proportions (p. 44; standard lower_torso prints 34-47 vs 0.19).
    HIT_LOCATION_BOUNDS = {
      'standard' => [1, 2, 7, 12, 22, 32, 33, 47, 76, 77, 78, 81, 84, 88, 92, 94, 100].freeze,
      'dwarf_ogre' => [1, 2, 6, 10, 18, 26, 27, 48, 70, 71, 72, 76, 80, 86, 92, 94, 100].freeze,
      'troll' => [1, 2, 12, 22, 32, 42, 43, 56, 70, 71, 72, 77, 82, 87, 92, 94, 100].freeze,
      'hill_troll' => [1, 2, 9, 16, 23, 30, 31, 64, 74, 75, 76, 80, 84, 88, 92, 94, 100].freeze
    }.freeze
    HIT_LOCATION_ZONES = (PARTS + %w[face head]).freeze

    def self.choose_head_face_proportion(character, value)
      Rules.validate!(character)
      raise Error.new('errors.body_required') if character['version'] < 3
      raise Error.new('errors.invalid_head_face_proportion') unless value.nil? || (value.is_a?(Integer) && (1..100).cover?(value))

      character.merge('head_face_percent' => value)
    end

    def self.strength_modifier(score)
      return nil unless score.is_a?(Integer) && (1..1200).cover?(score)
      return (score - 97).div(12) if score < 97
      return 0 if score <= 102

      (score - 103).div(12) + 1
    end

    def self.table_modifier(score, table)
      return nil unless score.is_a?(Integer) && (1..300).cover?(score)

      table.fetch((score - 1) / 6)
    end

    def self.life(character)
      return nil if AnakimTraits.missing_wisdom?(character)

      scores = Rules.adjusted_abilities(character)
      modifiers = [strength_modifier(scores['Physique']['Strength']),
                   table_modifier(scores['Physique']['Health'], HEALTH),
                   table_modifier(scores['Wisdom']['Drive'], DRIVE)]
      return nil if modifiers.any?(&:nil?)

      BASE_LIFE.fetch(character.fetch('race')) + modifiers.sum
    end

    def self.race_group(race)
      if race == 'Troll, Hill'
        'hill_troll'
      elsif race.start_with?('Troll, ')
        'troll'
      elsif race.start_with?('Dwarf, ', 'Ogre')
        'dwarf_ogre'
      else
        'standard'
      end
    end

    # Maps a 1d100 roll to a body part using the racial Body Part Proportion 1d100 ranges (pp. 44, 475).
    def self.hit_location(race:, roll:)
      return nil unless race.is_a?(String) && roll.is_a?(Integer) && (1..100).cover?(roll)

      group = race_group(race)
      idx = HIT_LOCATION_BOUNDS.fetch(group).index { |max_roll| roll <= max_roll }
      idx ? { 'zone' => HIT_LOCATION_ZONES.fetch(idx), 'roll' => roll, 'group' => group, 'source_page' => 44 }.freeze : nil
    end

    def self.body_parts(character)
      life = life(character)
      return nil unless life&.positive?

      group = race_group(character.fetch('race'))
      result = PARTS.zip(PROPORTIONS.fetch(group)).to_h.transform_values { |percent| [life * 3 * percent / 100, 1].max }
      percent = character['head_face_percent']
      bonus = AnakimTraits.head_bpp_bonus(character) if percent
      result['head_face'] = [life * 3 * percent / 100, 1].max + bonus if percent && bonus
      result
    end
  end
end
