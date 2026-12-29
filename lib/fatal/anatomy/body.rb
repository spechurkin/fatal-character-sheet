# frozen_string_literal: true
# pattern: Functional Core
# Reason: Generates and calculates body measurements using supplied randomness.

require_relative '../core/error'

module Fatal
  # Adult body measurements, F.A.T.A.L. Second Edition, pp. 41-42 and 55-56.
  class Body
    HEIGHT = { 'Anakim' => [[2, 20, 76, 96], [4, 10, 68, 90]], 'Bugbear' => [[6, 8, 57, 84], [8, 6, 50, 78]], 'Dwarf' => [[6, 6, 27, 48], [8, 4, 27, 47]], 'Elf' => [[6, 4, 33, 48], [6, 4, 33, 48]], 'Human' => [[6, 6, 49, 70], [8, 4, 44, 64]], 'Kobold' => [[6, 6, 33, 54], [6, 4, 36, 51]], 'Ogre' => [[6, 8, 81, 108], [8, 6, 68, 96]], 'Troll' => [[6, 8, 69, 96], [8, 6, 68, 96]]
    }.freeze

    # Each entry contains dice count, sides, fixed amount and average weight.
    WEIGHT = { 'Anakim' => [[3, 100, 249, 400], [2, 100, 99, 200]], 'Bugbear' => [[2, 100, 199, 300], [1, 100, 200, 250]], 'Dwarf' => [[4, 10, 78, 100], [6, 6, 69, 90]], 'Elf' => [[2, 6, 53, 60], [2, 4, 50, 55]], 'Human' => [[6, 20, 87, 150], [6, 12, 76, 115]], 'Kobold' => [[3, 6, 70, 80], [2, 6, 63, 70]], 'Ogre' => [[3, 100, 499, 650], [2, 100, 399, 500]], 'Troll, Hill' => [[3, 100, 499, 650], [2, 100, 399, 500]], 'Troll' => [[6, 20, 187, 250], [6, 12, 211, 250]]
    }.freeze

    # Weight adjustment per inch above and below the listed average height.
    HEIGHT_WEIGHT = { 'Anakim' => [[15, 6], [10, 10]], 'Bugbear' => [[12, 5], [7, 5]], 'Dwarf' => [[10, 4], [5, 1]], 'Elf' => [[4, 1], [2, 1]], 'Human' => [[10, 4], [5, 1]], 'Kobold' => [[7, 2], [3, 1]], 'Ogre' => [[20, 7], [15, 12]], 'Troll' => [[16, 6], [15, 6]]
    }.freeze

    HEIGHT_STRENGTH = { 'Anakim' => [[15, 4], [5, 10]], 'Bugbear' => [[12, 4], [4, 5]], 'Dwarf' => [[10, 3], [3, 1]], 'Elf' => [[4, 1], [1, 1]], 'Human' => [[10, 3], [3, 1]], 'Kobold' => [[7, 2], [2, 1]], 'Ogre' => [[20, 6], [8, 12]], 'Troll' => [[16, 5], [8, 6]]
    }.freeze
    HEIGHT_ATTRACTIVENESS = { 'Anakim' => 1, 'Bugbear' => 2, 'Dwarf' => 3, 'Elf' => 3, 'Human' => 2, 'Kobold' => 3, 'Ogre' => 1, 'Troll' => 1
    }.freeze
    WEIGHT_STRENGTH = { 'Anakim' => [4, 8], 'Bugbear' => [3, 7], 'Dwarf' => [1, 5], 'Elf' => [1, 2], 'Human' => [2, 5], 'Kobold' => [1, 3], 'Ogre' => [5, 10], 'Troll' => [4, 20]
    }.freeze
    BMI_LIMITS = { 'Anakim' => [[27, 33], [16, 19]], 'Bugbear' => [[28, 32], [27, 30]], 'Dwarf' => [[28, 32], [27, 30]], 'Elf' => [[17, 20], [16, 19]], 'Human' => [[20, 25], [18, 22]], 'Kobold' => [[18, 21], [17, 20]], 'Ogre' => [[36, 43], [35, 41]], 'Troll, Hill' => [[36, 43], [35, 41]], 'Troll' => [[17, 21], [17, 21]]
    }.freeze
    BMI_UNDER = { 'Anakim' => [-1, 10], 'Bugbear' => [-1, 1], 'Dwarf' => [-1, 2], 'Elf' => [-5, 10], 'Human' => [-1, 5], 'Kobold' => [-3, 3], 'Ogre' => [0, 0], 'Troll' => [-1, -1]
    }.freeze

    HEAD = { 'Anakim' => [24, 26, 28, 30, 32, 34, 36], 'Bugbear' => [22, 23, 24.5, 26, 27.5, 28.5, 30], 'Dwarf' => [19.2, 20.4, 21.6, 22.8, 23.9, 25, 26.1], 'Elf' => [19.12, 20.12, 21.12, 22.12, 23.12, 24.12, 25.12], 'Human' => [19.2, 20.4, 21.6, 22.8, 23.9, 25, 26.1], 'Kobold' => [19.12, 20.12, 21.12, 22.12, 23.12, 24.12, 25.12], 'Ogre' => [26, 28.5, 31, 33.5, 36, 38.5, 41], 'Troll' => [25, 27, 29, 31, 33, 35, 37]
    }.freeze
    FOOT = { 'large' => [[10, 11, 12, 13, 14, 15], [9, 10, 11, 12, 13, 14]], 'small' => [[6, 6, 7, 7, 8, 9], [6, 6, 6, 6, 7, 8]], 'human' => [[8, 8, 9, 11, 12, 13], [7, 7, 8, 9, 10, 11]], 'ogre' => [[12, 13, 14, 15, 16, 17], [11, 12, 13, 14, 15, 16]]
    }.freeze

    def self.generate(race:, gender:, random: Random.new)
      new(race, gender, random).generate
    end

    def self.generate_with_rolls(race:, gender:, random: Random.new)
      generator = new(race, gender, random)
      body = generator.generate
      [body, generator.raw_rolls]
    end

    def self.valid_rolls?(data)
      keys = %w[foot_roll gender handedness_roll head_direction_roll head_fraction_roll head_roll height_dice race weight_dice]
      return false unless data.is_a?(Hash) && data.keys.sort == keys
      return false unless Rules::RACES.any? { |race, _| race == data['race'] } && %w[Male Female].include?(data['gender'])

      family = data['race'].split(',').first
      sex = data['gender'] == 'Male' ? 0 : 1
      height_rule = HEIGHT.fetch(family)[sex]
      weight_rule = WEIGHT.fetch(data['race']) { WEIGHT.fetch(family) }[sex]
      dice_valid = { 'height_dice' => height_rule, 'weight_dice' => weight_rule }.all? do |key, rule|
        dice = data[key]
        dice.is_a?(Array) && dice.length == rule[0] && dice.all? { |value| value.is_a?(Integer) && (1..rule[1]).cover?(value) }
      end
      dice_valid && %w[foot_roll head_roll head_direction_roll head_fraction_roll handedness_roll].all? do |key|
        data[key].is_a?(Integer) && (1..100).cover?(data[key])
      end
    end

    # Manual young-adult measurements keep original rolls and recompute height-dependent values (pp. 41-42, 55).
    def self.valid_choices?(character, choices)
      return false unless choices.is_a?(Hash) && (choices.keys - %w[height_inches weight_pounds]).empty?
      return false unless choices.all? { |key, value| value.is_a?(Integer) && (1..(key == 'height_inches' ? 1000 : 1_000_000)).cover?(value) }
      return true unless choices.key?('height_inches')

      rolls = character['body_rolls']
      if rolls
        valid_rolls?(rolls) && rolls['race'] == character['race'] && rolls['gender'] == character['gender']
      else
        valid_foot_backfill?(character)
      end
    end

    def self.valid_foot_backfill?(character)
      roll = character['body_foot_roll']
      !character.key?('body_rolls') && roll.is_a?(Integer) && (1..100).cover?(roll)
    end

    def self.roll_missing_foot(character, random: Random.new)
      Rules.validate!(character)
      unless character['body'].is_a?(Hash) && !character.key?('body_rolls') && !character.key?('body_foot_roll')
        raise Error.new('errors.invalid_body_choice')
      end

      roll = random.rand(1..100)
      raise Error.new('errors.invalid_body_choice') unless roll.is_a?(Integer) && (1..100).cover?(roll)

      character.merge('body_foot_roll' => roll)
    end

    def self.choose_measurements(character, height_inches: nil, weight_pounds: nil)
      Rules.validate!(character)
      choices = { 'height_inches' => height_inches, 'weight_pounds' => weight_pounds }.compact
      raise Error.new('errors.invalid_body_choice') unless character['body'].is_a?(Hash) && valid_choices?(character, choices)

      character.merge('body_choices' => choices)
    end

    def self.with_choices(character)
      body = character['body']
      choices = character.fetch('body_choices', {})
      return body if body.nil? || choices.empty?

      result = body.dup
      height = choices['height_inches']
      if height && height != body['height_inches']
        race = character.fetch('race')
        gender = character.fetch('gender')
        family = race.split(',').first
        sex = gender == 'Male' ? 0 : 1
        average = HEIGHT.fetch(family)[sex][3]
        rates = HEIGHT_WEIGHT.fetch(family)[sex]
        adjustment = ->(value) { difference = value - average; difference * rates[difference.negative? ? 1 : 0] }
        result['weight_pounds'] += adjustment.call(height) - adjustment.call(body.fetch('height_inches'))
        result['height_inches'] = height
        foot_roll = character['body_rolls'] ? character['body_rolls'].fetch('foot_roll') : character.fetch('body_foot_roll')
        roll = foot_roll + (height - average) * 10
        index = [10, 20, 60, 90, 98, Float::INFINITY].index { |limit| roll <= limit }
        family_key = case family
                     when 'Anakim', 'Bugbear', 'Troll' then 'large'
                     when 'Dwarf', 'Elf' then 'small'
                     when 'Ogre' then 'ogre'
                     else 'human'
                     end
        minimum = FOOT.fetch(family_key)[sex][index]
        result['foot_inches'] = [minimum, minimum + 1].freeze
      end
      result['weight_pounds'] = choices['weight_pounds'] if choices.key?('weight_pounds')
      result.freeze
    end

    def self.bmi(body)
      return nil unless body.fetch('weight_pounds').positive?

      body.fetch('weight_pounds') * 705.0 / body.fetch('height_inches') ** 2
    end

    # Reach from the centre of the torso, not the full armspan (p. 46).
    def self.breadth(body, race:)
      percent = if race.start_with?('Dwarf, ') || race == 'Troll, Borbytingarna'
                  60
                elsif race.start_with?('Ogre')
                  45
                else
                  50
                end
      body.fetch('height_inches') * Rational(percent, 100)
    end

    # Percent of the young-adult measurements on p. 40.
    AGE_PERCENT = { 'age_zero' => [20, 5, 20, 55], 'infant' => [40, 40, 40, 70], 'child' => [80, 60, 80, 85], 'puberty' => [90, 80, 100, 100], 'young_adult' => [100, 100, 100, 100], 'middle_age' => [99, 110, 100, 100], 'old_age' => [98, 110, 100, 100], 'venerable' => [97, 110, 100, 100]
    }.freeze

    def self.at_age(body, category:, years:)
      height, weight, foot, head = AGE_PERCENT.fetch(years.zero? ? 'age_zero' : category)
      body.merge('height_inches' => body.fetch('height_inches') * Rational(height, 100), 'weight_pounds' => body.fetch('weight_pounds') * Rational(weight, 100), 'foot_inches' => body.fetch('foot_inches').map { |value| value * Rational(foot, 100) }, 'head_inches' => body.fetch('head_inches') * head / 100.0
      )
    end

    def self.ability_modifiers(body, race:, gender:, bmi_body: body)
      family = race.split(',').first
      sex = gender == 'Male' ? 0 : 1
      difference = body.fetch('height_inches') - HEIGHT.fetch(family)[sex][3]
      strength_rates = HEIGHT_STRENGTH.fetch(family)[sex]
      strength = difference * strength_rates[difference.negative? ? 1 : 0]
      attractiveness = sex.zero? ? difference * HEIGHT_ATTRACTIVENESS.fetch(family) : 0
      weight = body.fetch('weight_pounds')
      if weight.positive?
        average = WEIGHT.fetch(race) { WEIGHT.fetch(family) }[sex][3]
        weight_difference = weight - average
        rates = WEIGHT_STRENGTH.fetch(family)
        strength += if weight_difference.negative?
                      -((-weight_difference) / rates[1])
                    else
                      weight_difference / rates[0]
                    end
        height_squared = bmi_body.fetch('height_inches') ** 2
        under, over = BMI_LIMITS.fetch(race) { BMI_LIMITS.fetch(family) }[sex]
        bmi_numerator = bmi_body.fetch('weight_pounds') * 705
        if bmi_numerator < under * height_squared
          steps = (((under * height_squared - bmi_numerator) * 10) / height_squared).floor
          attractiveness += steps * BMI_UNDER.fetch(family)[sex]
        elsif bmi_numerator > over * height_squared
          denominator = %w[Ogre Troll].include?(family) ? 2 : 10
          steps = (((bmi_numerator - over * height_squared) * denominator) / height_squared).floor
          attractiveness -= steps
        end
      end
      { 'Strength' => strength, 'Bodily Attractiveness' => attractiveness }
    end

    def initialize(race, gender, random)
      @race, @gender, @random = race, gender, random
      @family = race.split(',').first
      @sex_index = gender == 'Male' ? 0 : 1
    end

    attr_reader :raw_rolls

    def generate
      height_rule = HEIGHT.fetch(@family)[@sex_index]
      height_dice = roll(height_rule)
      height = height_dice.sum + height_rule[2]
      difference = height - height_rule[3]
      weight_rule = WEIGHT.fetch(@race) { WEIGHT.fetch(@family) }[@sex_index]
      weight_rates = HEIGHT_WEIGHT.fetch(@family)[@sex_index]
      weight_dice = roll(weight_rule)
      weight = weight_dice.sum + weight_rule[2] + difference * weight_rates[difference.negative? ? 1 : 0]
      raw_foot_roll = die(100)
      foot_roll = raw_foot_roll + difference * 10
      foot_index = [10, 20, 60, 90, 98, Float::INFINITY].index { |limit| foot_roll <= limit }
      foot_family = case @family
                    when 'Anakim', 'Bugbear', 'Troll' then 'large'
                    when 'Dwarf', 'Elf' then 'small'
                    when 'Ogre' then 'ogre'
                    else 'human'
                    end
      foot_min = FOOT.fetch(foot_family)[@sex_index][foot_index]
      head_roll = die(100)
      head_index = [2, 5, 31, 68, 94, 98, 100].index { |limit| head_roll <= limit }
      head = HEAD.fetch(@family)[head_index] * (@sex_index == 1 ? 0.97 : 1)
      direction_roll = die(100)
      direction = direction_roll <= 50 ? -1 : 1
      fraction_roll = die(100)
      head = (head + direction * fraction_roll / 100.0).round(2)
      handedness_roll = die(100)
      @raw_rolls = { 'race' => @race, 'gender' => @gender, 'height_dice' => height_dice, 'weight_dice' => weight_dice, 'foot_roll' => raw_foot_roll, 'head_roll' => head_roll, 'head_direction_roll' => direction_roll, 'head_fraction_roll' => fraction_roll, 'handedness_roll' => handedness_roll }
      { 'height_inches' => height, 'weight_pounds' => weight, 'foot_inches' => [foot_min, foot_min + 1], 'head_inches' => head, 'handedness' => handedness_roll <= 10 ? 'left' : 'right' }
    end

    private

    def die(sides)
      @random.rand(1..sides)
    end

    def roll(rule)
      Array.new(rule[0]) { die(rule[1]) }
    end
  end
end
