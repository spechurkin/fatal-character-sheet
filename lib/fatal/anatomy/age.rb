# frozen_string_literal: true
# pattern: Functional Core
# Reason: Generates and calculates age from supplied random rolls.

module Fatal
  # Starting age and lifespan categories, F.A.T.A.L. Second Edition, pp. 23, 39-40.
  class Age
    CATEGORIES = %w[infant child puberty young_adult middle_age old_age venerable].freeze
    LIMITS = { 'Anakim' => [4, 14, 21, 45, 70, 100], 'Bugbear' => [4, 13, 20, 35, 50, 70], 'Dwarf' => [6, 25, 50, 100, 150, 200], 'Human' => [3, 11, 15, 30, 40, 50], 'Kobold' => [2, 7, 12, 20, 30, 40], 'Ogre' => [5, 20, 40, 70, 100, 130], 'Troll' => [4, 14, 25, 40, 60, 80]
    }.freeze
    ELF_LIFESPANS = [250, 500, 750, 1000, 1500, 2000, 2500, 3000].freeze
    # Numerator and denominator avoid rounding before taking the absolute value.
    ROLLS = { 'Anakim' => [2, 5, 50], 'Bugbear' => [1, 3, 40], 'Human' => [1, 4, 30], 'Kobold' => [1, 5, 25], 'Ogre' => [1, 2, 55], 'Troll' => [1, 3, 40]
    }.freeze

    def self.generate(race:, gender:, years: nil, random: Random.new)
      generate_with_rolls(race: race, gender: gender, years: years, random: random).first
    end

    def self.generate_with_rolls(race:, gender:, years: nil, random: Random.new)
      unless years.nil? || (years.is_a?(Integer) && (0..10_000).cover?(years))
        raise Error.new('errors.invalid_age')
      end
      chosen = !years.nil?
      family = race.split(',').first
      extension = gender == 'Female' ? random.rand(1..10) : 0
      if family == 'Elf'
        forest_roll = random.rand(1..8)
        lifespan = ELF_LIFESPANS.fetch(forest_roll - 1) * (100 + extension) / 100
        first = Rational(lifespan * 26, 100).ceil
        last = Rational(lifespan * 41, 100).ceil - 1
        years = random.rand(first..last) unless chosen
        dice = chosen ? [] : [years]
      elsif family == 'Dwarf'
        years = random.rand(1..1000) unless chosen
        dice = chosen ? [] : [years]
        forest_roll = nil
      else
        numerator, denominator, offset = ROLLS.fetch(family)
        dice = chosen ? [] : Array.new(4) { random.rand(1..100) }
        years = ((dice.sum * numerator - offset * denominator).abs / denominator) unless chosen
        forest_roll = nil
      end
      age = { 'years' => years, 'lifespan_extension_percent' => extension, 'elf_forest_roll' => forest_roll }
      rolls = { 'race' => race, 'gender' => gender, 'age_dice' => dice, 'lifespan_extension_percent' => extension, 'elf_forest_roll' => forest_roll }
      rolls['source'] = 'chosen' if chosen
      [age, rolls]
    end

    def self.valid_rolls?(rolls)
      keys = %w[age_dice elf_forest_roll gender lifespan_extension_percent race]
      return false unless rolls.is_a?(Hash) && (rolls.keys - ['source']).sort == keys
      return false unless !rolls.key?('source') || rolls['source'] == 'chosen'
      return false unless Rules::RACES.any? { |race, _| race == rolls['race'] } && %w[Male Female].include?(rolls['gender'])

      extension = rolls['lifespan_extension_percent']
      return false unless extension.is_a?(Integer) && (rolls['gender'] == 'Male' ? extension.zero? : (1..10).cover?(extension))
      dice = rolls['age_dice']
      return false unless dice.is_a?(Array)

      family = rolls['race'].split(',').first
      if rolls['source'] == 'chosen'
        forest = rolls['elf_forest_roll']
        return dice.empty? && (family == 'Elf' ? forest.is_a?(Integer) && (1..8).cover?(forest) : forest.nil?)
      end

      if family == 'Elf'
        forest = rolls['elf_forest_roll']
        return false unless forest.is_a?(Integer) && (1..8).cover?(forest) && dice.length == 1 && dice[0].is_a?(Integer)

        lifespan = ELF_LIFESPANS.fetch(forest - 1) * (100 + extension) / 100
        first = Rational(lifespan * 26, 100).ceil
        last = Rational(lifespan * 41, 100).ceil - 1
        (first..last).cover?(dice[0])
      elsif family == 'Dwarf'
        rolls['elf_forest_roll'].nil? && dice.length == 1 && dice[0].is_a?(Integer) && (1..1000).cover?(dice[0])
      else
        rolls['elf_forest_roll'].nil? && dice.length == 4 && dice.all? { |die| die.is_a?(Integer) && (1..100).cover?(die) }
      end
    end

    def self.category(age, race:)
      family = race.split(',').first
      years = age.fetch('years')
      if family == 'Elf'
        lifespan = elf_lifespan(age)
        percentile = years * 100 / lifespan
        index = [5, 15, 25, 40, 55, 75].index { |limit| percentile <= limit } || 6
      else
        index = LIMITS.fetch(family).index { |limit| years <= limit } || 6
      end
      CATEGORIES.fetch(index)
    end

    def self.elf_lifespan(age)
      base = ELF_LIFESPANS.fetch(age.fetch('elf_forest_roll') - 1)
      base * (100 + age.fetch('lifespan_extension_percent')) / 100
    end

    # Percent changes relative to young adulthood, in CATEGORIES order (p. 98).
    ABILITY_PERCENT = { 'Physical Fitness' => [-90, -40, -10, 0, -10, -30, -60], 'Strength' => [-90, -60, -20, 0, -5, -25, -65], 'Bodily Attractiveness' => [-90, -40, -10, 0, -10, -40, -90], 'Health' => [-35, -15, -5, 0, -10, -30, -60], 'Facial' => [-70, -30, -10, 0, -5, -25, -65], 'Vocal' => [-90, -40, -10, 0, 0, -20, -60], 'Kinetic' => [-90, -35, -5, 0, 0, -20, -60], 'Rhetorical' => [-90, -45, -15, 0, 15, 0, -55], 'Hand-Eye Coordination' => [-90, -30, -10, 0, -10, -20, -30], 'Agility' => [-90, -30, -10, 0, -10, -40, -80], 'Reaction Speed' => [-90, -30, -10, 0, -10, -30, -50], 'Enunciation' => [-90, -40, -10, 0, 0, -10, -30], 'Language' => [-90, -40, -10, 0, 10, 0, -20], 'Math' => [-90, -60, -20, 0, -5, -25, -65], 'Analytic' => [-90, -60, -20, 0, 20, 0, -40], 'Spatial' => [-90, -40, -10, 0, 10, 0, -20], 'Drive' => [-40, 0, 0, 0, 0, 0, -40], 'Intuition' => [-55, -15, -5, 0, 10, 0, -40], 'Common Sense' => [-90, -40, -10, 0, 10, 0, -40], 'Reflection' => [-90, -40, -10, 0, 20, 25, -25]
    }.freeze

    def self.adjust_score(name, score, category)
      percent = ABILITY_PERCENT.fetch(name).fetch(CATEGORIES.index(category))
      Rational(score * (100 + percent), 100).truncate
    end
  end
end
