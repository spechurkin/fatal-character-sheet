# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates vision rolls and low-light racial modifiers purely.

module Fatal
  # Vision table, F.A.T.A.L. Second Edition, p. 47.
  class Vision
    TABLE = [
      [1, 'near', -27, 5], [2, 'near', -24, 50], [4, 'near', -21, 100],
      [6, 'near', -18, 200], [9, 'near', -15, 300], [12, 'near', -12, 400],
      [16, 'near', -9, 500], [20, 'near', -6, 600], [25, 'near', -3, 700],
      [75, 'normal', nil, 750], [80, 'far', nil, 1], [84, 'far', nil, 3],
      [88, 'far', nil, 5], [91, 'far', nil, 10], [94, 'far', nil, 15],
      [96, 'far', nil, 20], [98, 'far', nil, 25], [99, 'far', nil, 50],
      [100, 'far', nil, 100]
    ].freeze
    AFFECTED_SKILLS = %w[aim hurl mounted_archery search sight].freeze
    LOW_LIGHT_LEVELS = { 'full_moon' => 100, 'twilight' => 75, 'darkness' => 25, 'daylight' => 0 }.freeze

    def self.for_roll(roll)
      raise ArgumentError, 'invalid vision roll' unless roll.is_a?(Integer) && (1..100).cover?(roll)

      _, condition, modifier, distance = TABLE.find { |maximum, *_| roll <= maximum }
      { 'condition' => condition, 'modifier' => modifier, 'distance_feet' => distance }
    end

    def self.effective_roll(character)
      original = character.fetch('vision_roll')
      return nil if AnakimTraits.missing_eyes?(character)
      return original if character['version'] < 31

      improvement = character.fetch('anakim_traits', []).each_index.sum do |index|
        values = AnakimTraits.eye_roll_at(character, index)
        values ? values.fetch('vision_improvement') : 0
      end
      return [original + improvement, 50].min if original < 50

      [original - improvement, 50].max
    end

    def self.low_light?(race)
      race.start_with?('Dwarf, ') || race == 'Kobold' || race == 'Troll, Subterranean'
    end

    def self.supernatural?(character)
      character['race'] == 'Anakim' && character['version'] >= 31 && character.fetch('anakim_traits').include?(96)
    end

    # Lighting and near-sightedness are independent limits (p. 47 example).
    def self.recognition_distance(roll:, light_percent:)
      raise ArgumentError, 'invalid lighting' unless light_percent.is_a?(Integer) && (0..100).cover?(light_percent)

      vision = for_roll(roll)
      lit_range = Rational(750 * light_percent, 100)
      vision['condition'] == 'near' ? [lit_range, vision['distance_feet']].min : lit_range
    end
  end
end
