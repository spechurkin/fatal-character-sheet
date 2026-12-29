# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Ch. 6 offspring inheritance, demographics percentiles, and crime severity tables purely.

module Fatal
  # Social rules from Chapter 6: Sociality (pp. 157, 160, 178).
  module SocialRules
    # Offspring modifier table (p. 157): [max_roll, sign, base_percent, die_sides]
    OFFSPRING_TABLE = [
      [1, -1, 80, 20],
      [4, -1, 60, 20],
      [10, -1, 40, 20],
      [22, -1, 20, 20],
      [48, -1, 0, 20],
      [52, 0, 0, 0],
      [77, 1, 0, 20],
      [90, 1, 20, 20],
      [96, 1, 40, 20],
      [99, 1, 60, 20],
      [100, 1, 80, 20]
    ].map(&:freeze).freeze

    # Demographics by Occupation and Race (p. 160): cumulative percentile by occupational level 1..20.
    DEMOGRAPHICS = {
      'bugbear_troll' => [10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 99, 99.5, 99.9, 99.95, 99.99, 99.995, 99.999, 99.9995, 99.9999, 99.99995].freeze,
      'dwarf' => [10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 99, 99.5].freeze,
      'elf' => [14, 16, 18, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46, 48, 50, 52].freeze,
      'human_kobold' => [20, 30, 40, 50, 65, 80, 95, 99, 99.5, 99.9, 99.95, 99.99, 99.9995, 99.9999, 99.999995, 99.999999, 99.9999995, 99.9999999, 99.99999995, 99.99999999].freeze,
      'ogre' => [20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 99, 99.5, 99.9, 99.95].freeze
    }.freeze

    SOCIETY_ORDER = ['Bugbear', 'Dwarf, Black', 'Dwarf, White', 'Elf, Dark', 'Elf, Light', 'Human', 'Kobold', 'Troll, Subterranean'].freeze

    # Crime Severity 1..10 verified from rendered p. 178 PNG (Rape excluded as OUT_OF_SCOPE).
    CRIME_SEVERITY = {
      'adultery' => [1, 3, 5, 5, 5, 5, 2, 5].freeze,
      'arson' => [6, 7, 7, 8, 8, 7, 5, 5].freeze,
      'assault' => [3, 3, 5, 3, 5, 4, 3, 4].freeze,
      'assault_in_palace_court_church' => [5, 5, 7, 5, 7, 6, 5, 6].freeze,
      'assault_in_victims_home' => [4, 4, 6, 4, 6, 5, 4, 5].freeze,
      'blasphemy' => [2, 4, 4, 4, 3, 4, 6, 4].freeze,
      'breaking_and_entering' => [4, 2, 2, 2, 2, 2, 5, 4].freeze,
      'burglary' => [6, 6, 7, 5, 7, 7, 8, 7].freeze,
      'counterfeiting' => [7, 7, 7, 6, 7, 6, 7, 7].freeze,
      'covetous_eyes' => [nil, 1, 2, nil, nil, 4, 5, 5].freeze,
      'debt' => [2, 3, 2, 2, 2, 3, 4, 3].freeze,
      'dishonest_merchant' => [3, 4, 5, 2, 2, 3, 1, 2].freeze,
      'drawing_blood' => [3, 4, 5, 5, 7, 5, 5, 6].freeze,
      'extortion' => [2, 4, 4, 4, 4, 4, 4, 4].freeze,
      'failure_to_pay_rent' => [nil, 1, 1, 1, 1, 1, 1, 1].freeze,
      'false_weights_and_measures' => [7, 8, 8, 2, 2, 4, 8, 5].freeze,
      'gambling' => [nil, nil, nil, 1, 1, 1, 1, 1].freeze,
      'heresy' => [2, 1, 1, 1, 1, 1, 1, 1].freeze,
      'homosexuality' => [nil, nil, nil, nil, nil, 1, 5, nil].freeze,
      'ignoring_a_crime' => [4, 1, 1, 1, 1, 1, 1, 1].freeze,
      'incest' => [7, 1, 1, nil, 1, 1, 1, 2].freeze,
      'issuing_a_threat' => [2, 2, 2, 2, 2, 2, 2, 2].freeze,
      'kidnapping' => [5, 4, 4, 4, 4, 4, 4, 4].freeze,
      'libel' => [2, 2, 2, 2, 2, 2, 2, 2].freeze,
      'lycanthropy' => [8, 7, 7, 7, 7, 7, 7, 7].freeze,
      'murder' => [8, 7, 9, 7, 9, 8, 8, 8].freeze,
      'mass_murder' => [9, 8, 10, 8, 10, 9, 9, 9].freeze,
      'perjury' => [5, 2, 6, 2, 6, 5, 5, 5].freeze,
      'pimping' => [5, nil, 7, nil, 7, 2, 5, 5].freeze,
      'poaching' => [nil, nil, nil, 9, 9, 1, nil, nil].freeze,
      'slander' => [1, 1, 1, 1, 1, 1, 1, 1].freeze,
      'sodomy_buggery' => [nil, nil, 3, nil, nil, 1, nil, nil].freeze,
      'theft' => [6, 3, 6, 3, 6, 6, 7, 7].freeze,
      'theft_petty' => [3, 2, 5, 2, 4, 3, 5, 6].freeze,
      'treason' => [10, 10, 10, 10, 10, 10, 10, 10].freeze,
      'treason_petty' => [5, 8, 4, 6, 2, 7, 10, 6].freeze,
      'trespassing' => [1, 1, 1, 2, 2, 1, 3, 3].freeze,
      'vagrancy' => [2, 1, 1, 1, 1, 1, 1, 1].freeze,
      'whoring' => [nil, nil, 3, nil, 3, nil, nil, nil].freeze,
      'witchcraft' => [5, 9, 9, nil, nil, 7, 5, nil].freeze
    }.freeze

    def self.offspring_inherit(mother_value:, father_value:, random: Random.new)
      unless mother_value.is_a?(Numeric) && father_value.is_a?(Numeric)
        raise Error.new('errors.invalid_ability', ability: 'offspring')
      end

      basis = Rational(mother_value + father_value, 2)
      roll = random.rand(1..100)
      _, sign, base_pct, sides = OFFSPRING_TABLE.find { |max, *| roll <= max }
      die = sides.positive? ? random.rand(1..sides) : 0
      percent = sign * (base_pct + die)
      value = (basis * Rational(100 + percent, 100)).truncate
      {
        'basis' => basis.truncate,
        'roll' => roll,
        'percent_change' => percent,
        'value' => value,
        'source_page' => 157
      }.freeze
    end

    def self.demographics_group(race)
      prefix = race.to_s.split(',').first
      case prefix
      when 'Bugbear', 'Troll' then 'bugbear_troll'
      when 'Dwarf' then 'dwarf'
      when 'Elf' then 'elf'
      when 'Human', 'Kobold', 'Anakim' then 'human_kobold'
      when 'Ogre' then 'ogre'
      end
    end

    def self.percentile_for_level(race:, level:)
      group = demographics_group(race)
      return nil unless group && level.is_a?(Integer) && (1..20).cover?(level)

      DEMOGRAPHICS.fetch(group).fetch(level - 1)
    end

    def self.roll_npc_level(race:, random: Random.new)
      group = demographics_group(race)
      return nil unless group

      table = DEMOGRAPHICS.fetch(group)
      pct = random.rand * 100.0
      idx = table.index { |threshold| pct <= threshold }
      idx ? idx + 1 : 20
    end

    def self.crime_severity(crime_id:, society:)
      row = CRIME_SEVERITY[crime_id]
      col = SOCIETY_ORDER.index(society)
      return nil unless row && col

      row.fetch(col)
    end
  end
end
