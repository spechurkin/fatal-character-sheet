# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives rulebook measures from supplied ability scores.

require_relative '../core/skill_modifier'

module Fatal
  # Derived sub-ability measures from pp. 87–88 and 91.
  class AbilityDetails
    ASSEMBLY = [nil, 2, 3, 4, 5, 6, 7, 10, 12, 15, 17, 20, 50, 100, 125, 150, 200, 250, 350, 500, 750, 1000, 1250, 1500, 1750, 2000, 2500, 3000, 3500, 4000, 5000, 6000, 7000, 8000, 9000, 10_000, 11_000, 12_000, 13_000, 14_000, 15_000, 16_000, 17_000, 18_000, 19_000, 20_000, 21_000, 22_000, 23_000, 24_000].freeze
    SPEECH = [1, 5, 20, 40, 60, 80, 90, [100, 270], [110, 260], [115, 250], [120, 240], [125, 230], [130, 220], [135, 210], [140, 200], [145, 195], [150, 190], [152, 187], [155, 185], [157, 182], [160, 180], [162, 177], [165, 175], [167, 172]].freeze
    ILLNESS_IMMUNITY = [0, 14, 20, 24, 28, 32, 35, 37, 40, 42, 45, 47, 49, 51, 53, 55, 57, 58, 60, 62, 63, 65, 66, 68, 69, 71, 72, 73, 75, 76, 77, 79, 80, 81, 82, 84, 85, 86, 87, 88, 89, 91, 92, 93, 94, 95, 96, 97, 98, 99].freeze
    VOCABULARY = %w[not_applicable not_applicable ga_ga mom horse woman violate delicious insanity wavering
                    preparation combination authorize substantial experimental conversion instantaneous undismayed
                    beguile transcendental discursivity paradigmatic contumacious perniciousness disapprobation
                    neminecontradicente antidisestablishmentarianism].freeze
    # Description bands and sexually explicit effects are from pp. 83-84.
    CHARISMA_DESCRIPTIONS = { 'Facial' => [[6, 'monstrous'], [12, 'hideous'], [18, 'deformed'], [24, 'disgusting'], [30, 'repulsive'], [36, 'ugly'], [42, 'uncomely'], [48, 'repelling'], [54, 'unsightly'], [60, 'but_her_face'], [66, 'ill_looking'], [72, 'homely'], [126, 'plain'], [132, 'attractive'], [138, 'inviting'], [150, 'enticing'], [162, 'good_looking'], [174, 'comely'], [186, 'alluring'], [198, 'enchanting'], [210, 'fascinating'], [222, 'true_beauty'], [234, 'arousal_response'], [246, 'inspires_jealousy'], [258, 'inspires_lust'], [270, 'strangers_stare'], [282, 'others_stare'], [288, 'maddening'], [294, 'orgasm_response'], [300, 'perfection']], 'Vocal' => [[6, 'ambiguous_source'], [12, 'weak'], [18, 'detached'], [24, 'whiney'], [30, 'soft'], [36, 'raspy'], [42, 'shrill'], [48, 'scratchy'], [54, 'hoarse'], [60, 'monotone'], [72, 'frequent_fillers'], [126, 'normal'], [138, 'avoids_fillers'], [150, 'effective_pauses'], [162, 'rhythmic'], [180, 'melodic'], [204, 'strong'], [228, 'confident'], [252, 'clear'], [276, 'projecting'], [300, 'otherworldly']], 'Kinetic' => [[6, 'degenerate'], [12, 'lumbering'], [18, 'loutish'], [24, 'rough'], [30, 'inept'], [36, 'uncouth'], [42, 'ungraceful'], [48, 'coarse'], [54, 'bungling'], [60, 'unrefined'], [66, 'abrupt'], [72, 'awkward'], [126, 'ordinary'], [138, 'smooth'], [150, 'flowing'], [162, 'becoming'], [174, 'refined'], [192, 'polished'], [210, 'graceful'], [228, 'natural'], [246, 'sleek'], [264, 'suave'], [282, 'cat_like'], [300, 'glabrous']]
    }.transform_values { |rows| rows.each(&:freeze).freeze }.freeze
    ADULT_CHARISMA_DESCRIPTIONS = %w[arousal_response inspires_lust orgasm_response].freeze
    # Common Sense examples are descriptive, not verified character history (p. 94).
    COMMON_SENSE_EXAMPLES = [[6, 'attack_deity'], [12, 'deceive_own_deity'], [18, 'deceive_deity'], [24, 'disrespect_deity'], [30, 'pact_unethical_deity'], [36, 'threaten_captors'], [42, 'curse_captors'], [48, 'insult_army'], [54, 'friend_spouse'], [60, 'steal_master'], [66, 'steal_militia'], [72, 'flirt_fight'], [126, 'no_example'], [132, 'trust_immediate_family'], [138, 'trust_close_friends'], [144, 'trust_extended_family'], [150, 'trust_friends'], [156, 'trust_associates'], [162, 'trust_strangers'], [168, 'no_trouble_year'], [174, 'no_trouble_five_years'], [180, 'no_trouble_decade'], [186, 'trouble_three_times'], [192, 'trouble_twice'], [198, 'trouble_once'], [204, 'no_trouble_life'], [222, 'sought_locally'], [240, 'sought_nearby_countries'], [258, 'sought_worldwide'], [282, 'sought_other_worlds'], [300, 'sought_other_planes']].map(&:freeze).freeze

    def self.valid_score?(score)
      score.is_a?(Integer) && (1..300).cover?(score)
    end

    private_class_method :valid_score?

    def self.sleep_recovery(score)
      return nil unless valid_score?(score)

      [[12, 7], [24, 6], [36, 5], [48, 4], [60, 3], [144, 2], [198, 1], [300, 0]].find { |max, _| score <= max }.last
    end

    def self.enunciation(score)
      return nil unless valid_score?(score)

      band = (score - 1) / 6
      casting = if band < 3
                  nil
                elsif band < 17
                  (16 - band) * 10
                else
                  -(band - 16) * 2
                end
      { 'maximum_speech' => 40 + band * 10, 'casting_percent' => casting }
    end

    def self.object_assembly(score)
      return nil unless valid_score?(score)

      ASSEMBLY.fetch((score - 1) / 6)
    end

    def self.average_speech(rhetorical:, enunciation:, variant: nil)
      return nil unless valid_score?(rhetorical)
      maximum = enunciation(enunciation)&.fetch('maximum_speech')
      return nil unless maximum

      choice = SPEECH.fetch((rhetorical - 1) / 6, 170)
      values = choice.is_a?(Array) ? (variant ? [choice.fetch(variant - 1)] : choice) : [choice]
      values.map { |value| [value, maximum].min }.uniq
    end

    def self.finger_precision(score)
      return nil unless valid_score?(score)

      [[6, 12], [12, 6], [18, 2], [24, 1], [30, Rational(1, 2)], [36, Rational(3, 8)], [54, Rational(1, 4)], [72, Rational(1, 8)], [102, Rational(1, 16)], [132, Rational(1, 32)], [162, Rational(1, 64)], [192, Rational(1, 100)], [228, Rational(1, 250)], [264, Rational(1, 500)], [300, Rational(1, 1000)]].find { |maximum, _| score <= maximum }.last
    end

    def self.agility_details(score)
      return nil unless valid_score?(score)

      attacks = if score <= 6
                  Rational(1, 4)
                elsif score <= 12 then
                  Rational(1, 3)
                elsif score <= 18 then
                  Rational(1, 2)
                elsif score <= 30 then
                  1
                elsif score <= 144 then
                  2
                elsif score <= 174 then
                  3
                elsif score <= 234 then
                  4
                elsif score <= 294 then
                  5
                else
                  6
                end
      stand = [[6, 9], [18, 8], [24, 7], [30, 6], [36, 5], [42, 4], [144, 3], [294, 2], [300, 1]].find { |maximum, _| score <= maximum }.last
      { 'brawling_attacks' => attacks, 'stand_seconds' => stand }
    end

    def self.rest_hours(score)
      return nil unless valid_score?(score)

      24 - ((score - 1) / 12)
    end

    def self.math_level(score)
      return nil unless valid_score?(score)

      [[18, 'addition'], [36, 'subtraction'], [54, 'multiplication'], [72, 'division'], [90, 'fractions'], [108, 'algebra'], [126, 'geometry'], [300, 'trigonometry']].find { |max, _| score <= max }.last
    end

    # Vocabulary examples are absent from the table above 162 (p. 89).
    def self.vocabulary_limit(score)
      return nil unless valid_score?(score)

      VOCABULARY[(score - 1) / 6]
    end

    def self.charisma_description(type, score, adult:)
      return nil unless valid_score?(score) && CHARISMA_DESCRIPTIONS.key?(type)

      description = CHARISMA_DESCRIPTIONS.fetch(type).find { |maximum, _| score <= maximum }.last
      return nil if !adult && ADULT_CHARISMA_DESCRIPTIONS.include?(description)

      description
    end

    def self.common_sense_example(score, adult:)
      return nil unless valid_score?(score)

      example = COMMON_SENSE_EXAMPLES.find { |maximum, _| score <= maximum }.last
      return nil if example == 'friend_spouse' && !adult

      example
    end

    # Intelligence classification bands (p. 97) by race group.
    INTELLIGENCE_RANGES = {
      'Anakim' => [75, 90, 120, 135].freeze,
      'Bugbear' => [68, 83, 113, 128].freeze,
      'Dwarf' => [73, 88, 118, 133].freeze,
      'Elf' => [70, 85, 115, 130].freeze,
      'Human' => [70, 85, 115, 130].freeze,
      'Kobold' => [68, 83, 113, 128].freeze,
      'Ogre' => [30, 45, 75, 90].freeze,
      'Ogre, Cliff' => [48, 63, 93, 108].freeze,
      'Ogre, Gruagach' => [21, 36, 66, 81].freeze,
      'Ogre, Kinder-fresser' => [40, 55, 85, 100].freeze,
      'Troll, Borbytingarna' => [15, 30, 60, 75].freeze,
      'Troll, Hill' => [15, 30, 60, 75].freeze,
      'Troll, Subterranean' => [80, 95, 125, 140].freeze
    }.freeze

    def self.intelligence_thresholds(race)
      INTELLIGENCE_RANGES[race] || INTELLIGENCE_RANGES[race.to_s.split(',').first]
    end

    private_class_method :intelligence_thresholds

    # Cognitive tier from Intelligence Range table (p. 97).
    def self.cognitive_tier(race, score)
      bounds = intelligence_thresholds(race)
      return nil unless bounds && score.is_a?(Integer) && score >= 1
      return 'impaired' if score <= bounds[0]
      return 'slow' if score <= bounds[1]
      return 'average' if score <= bounds[2]
      return 'gifted' if score <= bounds[3]

      'genius'
    end

    # Chance (%) of +2d10% Strength for lowest cognitive tier: (lowest_slow - score) * 3 (p. 97).
    def self.low_intellect_strength_chance(race, score)
      bounds = intelligence_thresholds(race)
      return 0 unless bounds && score.is_a?(Integer) && score >= 1 && score <= bounds[0]

      lowest_slow = bounds[0] + 1
      ((lowest_slow - score) * 3).clamp(0, 100)
    end

    def self.roll_low_intellect_strength(race:, intelligence_score:, random: Random.new)
      chance = low_intellect_strength_chance(race, intelligence_score)
      return { 'chance_percent' => 0, 'roll' => nil, 'triggered' => false, 'strength_bonus_percent' => 0, 'source_page' => 97 }.freeze if chance.zero?

      roll = random.rand(1..100)
      triggered = roll <= chance
      bonus_pct = triggered ? (random.rand(1..10) + random.rand(1..10)) : 0
      {
        'chance_percent' => chance,
        'roll' => roll,
        'triggered' => triggered,
        'strength_bonus_percent' => bonus_pct,
        'source_page' => 97
      }.freeze
    end

    def self.unconscious_threshold(max_lp)
      return nil unless max_lp.is_a?(Integer) && max_lp >= 0

      Rational(max_lp * 20, 100).truncate
    end

    def self.health(score)
      return nil unless valid_score?(score)

      intox = -SkillModifier.for(score)
      { 'intoxication_modifier' => intox, 'vomiting_modifier' => intox, 'illness_immunity_percent' => ILLNESS_IMMUNITY.fetch((score - 1) / 6) }
    end

    def self.earliest_memory(score)
      return nil unless valid_score?(score)
      return ['day_ago', nil] if score <= 6
      return ['month_ago', nil] if score <= 12
      return ['year_ago', nil] if score <= 18
      return ['age_years', 8] if score <= 24
      return ['age_years', 7] if score <= 30
      return ['age_years', 6] if score <= 36
      return ['age_years', 5] if score <= 60
      return ['age_years', 4] if score <= 84
      return ['age_years', 3] if score <= 114
      return ['age_years', 2] if score <= 144
      return ['age_years', 1] if score <= 192
      return ['age_months', 11 - (score - 193) / 6] if score <= 258

      index = (score - 259) / 6
      [%w[week day hour minute second birth womb].fetch(index), nil]
    end
  end
end
