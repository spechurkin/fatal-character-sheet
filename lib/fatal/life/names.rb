# frozen_string_literal: true
# pattern: Functional Core
# Reason: Rolls and records explicitly requested names using immutable character state.

require 'json'

module Fatal
  # Character name tables (pp. 947-963).
  class Names
    DATA_PATH = File.expand_path('../../../data/names_dwarf.json', __dir__)
    BUGBEAR_PATH = File.expand_path('../../../data/names_bugbear.json', __dir__)
    KOBOLD_PATH = File.expand_path('../../../data/names_kobold.json', __dir__)
    NICKNAME_PATH = File.expand_path('../../../data/names_nicknames.json', __dir__)
    TROLL_PATH = File.expand_path('../../../data/names_troll_subterranean.json', __dir__)
    ELF_PATH = File.expand_path('../../../data/names_elf.json', __dir__)
    ELF_KEYS = %w[candidates choice gender race result roll].freeze
    HUMAN_PATH = File.expand_path('../../../data/names_human.json', __dir__)
    KEYS = %w[gender race result roll].freeze
    COMPOSITE_KEYS = %w[gender race result rolls].freeze
    HUMAN_KEYS = %w[first_name gender race result rolls surname_candidates surname_choice].freeze

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).freeze
    end

    def self.bugbear_catalog
      @bugbear_catalog ||= JSON.parse(File.read(BUGBEAR_PATH, encoding: 'UTF-8')).freeze
    end

    def self.human_catalog
      @human_catalog ||= JSON.parse(File.read(HUMAN_PATH, encoding: 'UTF-8')).freeze
    end

    def self.kobold_result(gender:, roll:)
      return nil unless %w[Male Female].include?(gender) && roll.is_a?(Integer) && (1..1000).cover?(roll)

      @kobold_catalog ||= JSON.parse(File.read(KOBOLD_PATH, encoding: 'UTF-8')).freeze
      row = @kobold_catalog.fetch(gender.downcase).fetch('rows').find { |low, high, _name, _page| (low..high).cover?(roll) }
      row && row[2]
    end

    def self.elf_options(gender, roll)
      @elf_catalog ||= JSON.parse(File.read(ELF_PATH, encoding: 'UTF-8')).freeze
      @elf_catalog.fetch(gender.downcase).fetch('rows').filter_map do |low, high, name, _page|
        name if (low..high).cover?(roll)
      end.uniq
    end

    def self.troll_options(gender, roll)
      @troll_catalog ||= JSON.parse(File.read(TROLL_PATH, encoding: 'UTF-8')).freeze
      @troll_catalog.fetch(gender.downcase).fetch('rows').filter_map do |low, high, name, _page|
        name if (low..high).cover?(roll)
      end.uniq
    end

    def self.valid_elf_entry?(entry)
      return false unless entry.keys.sort == ELF_KEYS && entry['roll'].is_a?(Integer) && (1..(entry['race'] == 'Troll, Subterranean' || entry['gender'] == 'Male' ? 1000 : 100)).cover?(entry['roll']) && entry['candidates'].is_a?(Array) && entry['candidates'].length <= 10 && entry['candidates'].uniq == entry['candidates'] && entry['candidates'].all? { |name| valid_result?(name) }

      choice = entry['choice']
      return entry['result'].nil? && entry['candidates'].length != 1 if choice.nil?

      valid_result?(choice) && entry['result'] == choice && (entry['candidates'].empty? || entry['candidates'].include?(choice))
    end

    def self.pending_resolution?(entry)
      entry && entry['result'].nil? && (entry.key?('surname_candidates') || entry.key?('candidates'))
    end

    def self.choose_elf_name(character, choice:)
      Rules.validate!(character)
      history = character.fetch('name_roll_history', [])
      entry = history.last
      choice = choice.strip if choice.is_a?(String)
      unless entry && entry.key?('candidates') && entry['result'].nil? && valid_result?(choice) && (entry['candidates'].empty? || entry['candidates'].include?(choice))
        raise Error.new('errors.invalid_name_roll')
      end
      updated = entry.merge('choice' => choice, 'result' => choice)
      character.merge('name_roll_history' => history[0...-1] + [updated], 'name' => choice)
    end

    def self.human_options(table, roll)
      human_catalog.fetch(table).fetch('rows').filter_map { |low, high, name, _page| name if (low..high).cover?(roll) }.uniq
    end

    def self.human_roll(race:, gender:, random:)
      first_roll = random.rand(1..(gender == 'Male' ? 1000 : 100))
      surname_roll = random.rand(1..1000)
      maximum = gender == 'Male' ? 1000 : 100
      unless first_roll.is_a?(Integer) && (1..maximum).cover?(first_roll) && surname_roll.is_a?(Integer) && (1..1000).cover?(surname_roll)
        raise Error.new('errors.invalid_name_roll')
      end
      first = human_options(gender == 'Male' ? 'male_first' : 'female_first', first_roll)
      surnames = human_options('surname', surname_roll)
      raise Error.new('errors.invalid_name_roll') unless first.one? && !surnames.empty?

      selected = surnames.one? ? surnames.first : nil
      { 'race' => race, 'gender' => gender, 'rolls' => [first_roll, surname_roll], 'first_name' => first.first, 'surname_candidates' => surnames, 'surname_choice' => selected, 'result' => selected ? "#{first.first} #{selected}" : nil }
    end

    def self.valid_human_entry?(entry)
      return false unless entry.keys.sort == HUMAN_KEYS && %w[Human Anakim].include?(entry['race']) && entry['rolls'].is_a?(Array) && entry['rolls'].length == 2 && entry['rolls'][0].is_a?(Integer) && (1..(entry['gender'] == 'Male' ? 1000 : 100)).cover?(entry['rolls'][0]) && entry['rolls'][1].is_a?(Integer) && (1..1000).cover?(entry['rolls'][1]) && valid_result?(entry['first_name']) && entry['surname_candidates'].is_a?(Array) && entry['surname_candidates'].length.between?(1, 10) && entry['surname_candidates'].uniq == entry['surname_candidates'] && entry['surname_candidates'].all? { |name| valid_result?(name) }
      choice = entry['surname_choice']
      return entry['result'].nil? if choice.nil? && entry['surname_candidates'].length > 1

      entry['surname_candidates'].include?(choice) && entry['result'] == "#{entry['first_name']} #{choice}"
    end

    def self.choose_surname(character, choice:)
      Rules.validate!(character)
      history = character.fetch('name_roll_history', [])
      entry = history.last
      unless entry && %w[Human Anakim].include?(entry['race']) && entry['result'].nil? && entry['surname_candidates'].include?(choice)
        raise Error.new('errors.invalid_name_roll')
      end
      name = "#{entry['first_name']} #{choice}"
      updated = entry.merge('surname_choice' => choice, 'result' => name)
      character.merge('name_roll_history' => history[0...-1] + [updated], 'name' => name)
    end

    def self.nickname_catalog
      @nickname_catalog ||= JSON.parse(File.read(NICKNAME_PATH, encoding: 'UTF-8')).freeze
    end

    def self.nickname_available?(race:, gender:)
      nickname_catalog.key?(race) && %w[Male Female].include?(gender) && (!race.start_with?('Ogre') || gender == 'Male')
    end

    def self.nickname_result(race:, gender:, rolls:)
      return nil unless nickname_available?(race: race, gender: gender) && rolls.is_a?(Array) && rolls.length == 2 && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }

      table = nickname_catalog.fetch(race)
      parts = %w[prefixes suffixes].each_with_index.map do |key, index|
        table.fetch(key).find { |low, high, _name| (low..high).cover?(rolls[index]) }&.last
      end
      parts.join if parts.none?(&:nil?)
    end

    def self.bugbear_result(gender:, rolls:)
      return nil unless %w[Male Female].include?(gender) && rolls.is_a?(Array) && rolls.length == 4 && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }

      family = gender.downcase
      parts = rolls.each_with_index.map do |roll, index|
        table = bugbear_catalog.fetch("#{family}_#{index.even? ? 'prefix' : 'suffix'}").fetch('rows')
        table.find { |lower, upper, _| (lower..upper).cover?(roll) }&.last
      end
      return nil if parts.any?(&:nil?)

      "#{parts[0]}#{parts[1]} #{parts[2]}#{parts[3]}"
    end

    def self.result(race:, gender:, roll:)
      return nil unless Rules::RACES.any? { |name, _| name == race && name.start_with?('Dwarf, ') } && %w[Male Female].include?(gender) && roll.is_a?(Integer) && (1..100).cover?(roll)

      return nil if gender == 'Male' && roll >= 97

      names = catalog.fetch(gender == 'Male' ? 'dwarf_male' : 'dwarf_female').fetch('names')
      names.fetch(gender == 'Male' ? roll - 1 : (roll - 1) / 5)
    end

    def self.valid_history?(entries)
      entries.is_a?(Array) && entries.length <= 10_000 && entries.all? do |entry|
        next false unless entry.is_a?(Hash) && entry.keys.all? { |key| key.is_a?(String) } && %w[Male Female].include?(entry['gender'])

        if %w[Human Anakim].include?(entry['race'])
          valid_human_entry?(entry)
        elsif entry['race'] == 'Troll, Subterranean' || Rules::RACES.any? { |race, _| race == entry['race'] && race.start_with?('Elf, ') }
          valid_elf_entry?(entry)
        elsif entry['race'] == 'Kobold'
          entry.keys.sort == KEYS && entry['roll'].is_a?(Integer) && (1..1000).cover?(entry['roll']) && valid_result?(entry['result'])
        elsif nickname_available?(race: entry['race'], gender: entry['gender'])
          entry.keys.sort == COMPOSITE_KEYS && entry['rolls'].is_a?(Array) && entry['rolls'].length == 2 && entry['rolls'].all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) } && valid_result?(entry['result'])
        elsif entry['race'] == 'Bugbear'
          entry.keys.sort == COMPOSITE_KEYS && entry['rolls'].is_a?(Array) && entry['rolls'].length == 4 && entry['rolls'].all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) } && valid_result?(entry['result'])
        else
          entry.keys.sort == KEYS && Rules::RACES.any? { |race, _| race == entry['race'] && race.start_with?('Dwarf, ') } && entry['roll'].is_a?(Integer) && (1..100).cover?(entry['roll']) && (entry['gender'] == 'Male' && entry['roll'] >= 97 ? entry['result'].nil? : valid_result?(entry['result']))
        end
      end
    end

    def self.valid_result?(value)
      value.is_a?(String) && value.valid_encoding? && !value.empty? && value.length <= 100 && !value.match?(/[[:cntrl:]]/)
    end

    def self.roll(character, random: Random.new)
      Rules.validate!(character)
      last = character.fetch('name_roll_history', []).last
      raise Error.new('errors.invalid_name_roll') if pending_resolution?(last)

      if %w[Human Anakim].include?(character['race'])
        entry = human_roll(race: character['race'], gender: character['gender'], random: random)
        name = entry['result']
      elsif character['race'] == 'Troll, Subterranean' || Rules::RACES.any? { |race, _| race == character['race'] && race.start_with?('Elf, ') }
        maximum = character['race'] == 'Troll, Subterranean' || character['gender'] == 'Male' ? 1000 : 100
        value = random.rand(1..maximum)
        raise Error.new('errors.invalid_name_roll') unless value.is_a?(Integer) && (1..maximum).cover?(value)

        candidates = if character['race'] == 'Troll, Subterranean'
                       troll_options(character['gender'], value)
                     else
                       elf_options(character['gender'], value)
                     end
        name = candidates.one? ? candidates.first : nil
        entry = { 'race' => character['race'], 'gender' => character['gender'], 'roll' => value, 'candidates' => candidates, 'choice' => name, 'result' => name }
      elsif character['race'] == 'Kobold'
        value = random.rand(1..1000)
        name = kobold_result(gender: character['gender'], roll: value)
        raise Error.new('errors.invalid_name_roll') unless name

        entry = { 'race' => character['race'], 'gender' => character['gender'], 'roll' => value, 'result' => name }
      elsif nickname_available?(race: character['race'], gender: character['gender'])
        values = Array.new(2) { random.rand(1..100) }
        name = nickname_result(race: character['race'], gender: character['gender'], rolls: values)
        raise Error.new('errors.invalid_name_roll') unless name

        entry = { 'race' => character['race'], 'gender' => character['gender'], 'rolls' => values, 'result' => name }
      elsif character['race'] == 'Bugbear'
        values = Array.new(4) { random.rand(1..100) }
        name = bugbear_result(gender: character['gender'], rolls: values)
        raise Error.new('errors.invalid_name_roll') unless name

        entry = { 'race' => character['race'], 'gender' => character['gender'], 'rolls' => values, 'result' => name }
      else
        raise Error.new('errors.invalid_name_roll') unless character['race'].start_with?('Dwarf, ')

        value = random.rand(1..100)
        raise Error.new('errors.invalid_name_roll') unless value.is_a?(Integer) && (1..100).cover?(value)

        name = result(race: character['race'], gender: character['gender'], roll: value)
        entry = { 'race' => character['race'], 'gender' => character['gender'], 'roll' => value, 'result' => name }
      end
      history = character.fetch('name_roll_history', []) + [entry]
      raise Error.new('errors.invalid_name_roll') unless valid_history?(history)

      character.merge('name_roll_history' => history, 'name' => name || character['name'])
    end
  end
end
