# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates facial-feature rolls and modifiers purely.

module Fatal
  # Facial feature table and its charisma adjustments, pp. 48–49.
  class FacialFeature
    ROWS = [
      [2, 'large_ears', -4], [4, 'high_ears', 4], [6, 'low_ears', -4],
      [7, 'blade_brows', 0], [8, 'heavy_brows', 0], [9, 'curled_brows', 0],
      [10, 'arched_brows', 0], [11, 'downward_brows', 0], [13, 'upward_brows', 0],
      [14, 'rounded_brows', 0], [15, 'short_brows', -4], [18, 'joined_brows', -4],
      [20, 'long_lashes', 4], [21, 'lazy_eye', -10], [22, 'defined_irises', 0],
      [23, 'downward_eyes', 0], [24, 'hooded_eyes', 0], [26, 'large_eyes', -4],
      [29, 'deep_eyes', 0], [31, 'small_eyes', -4], [32, 'small_irises', -4],
      [33, 'eye_bags', -4], [35, 'tired_eyes', -4], [37, 'large_forehead', -4],
      [40, 'facial_hair', 'female_negative'], [42, 'prominent_jaw', 'gendered'],
      [44, 'small_jaw', 'ambiguous'], [46, 'mole_above_mouth', 0], [47, 'mole_brow', 0],
      [51, 'mole_cheekbone', 0], [52, 'mole_ear', 0], [53, 'mole_lip', 0],
      [55, 'mole_nose', 0], [58, 'mole_near_eye', 0], [59, 'mole_foot', 0],
      [62, 'mole_throat', 0], [65, 'large_lips', -4], [67, 'uneven_lips', -4],
      [69, 'downward_mouth', 0], [71, 'full_lips', 4], [74, 'upper_lip', -4],
      [77, 'lower_lip', -4], [78, 'rectangular_lips', 0], [80, 'thin_upper_lip', -4],
      [82, 'upward_mouth', 0], [85, 'large_nose', -4], [87, 'large_nostrils', 0],
      [88, 'overlap_nose', 0], [90, 'bony_nose', 0], [92, 'broad_nose', -4],
      [93, 'bulbous_nose', -4], [94, 'rounded_nose', -4], [95, 'hooked_nose', -4],
      [96, 'small_nostrils', 0], [97, 'sharp_nose', -4], [100, 'unkempt_teeth', -4]
    ].freeze

    def self.generate(random: Random.new)
      { 'roll' => random.rand(1..100), 'modifier_roll' => random.rand(1..20) }
    end

    def self.valid?(value)
      value.is_a?(Hash) && value.keys.sort == %w[modifier_roll roll] &&
        value['roll'].is_a?(Integer) && (1..100).cover?(value['roll']) &&
        value['modifier_roll'].is_a?(Integer) && (1..20).cover?(value['modifier_roll'])
    end

    def self.result(value, gender:)
      _, id, rule = ROWS.find { |maximum, *_| value.fetch('roll') <= maximum }
      die = value.fetch('modifier_roll')
      d4 = (die - 1) % 4 + 1
      modifier = case rule
                 when 'ambiguous' then nil
                 when 'female_negative' then gender == 'Female' ? -d4 : 0
                 when 'gendered' then gender == 'Female' ? -d4 : d4
                 when 0 then 0
                 else
                   magnitude = (die - 1) % rule.abs + 1
                   rule.negative? ? -magnitude : magnitude
                 end
      { 'id' => id, 'modifier' => modifier }
    end
  end
end
