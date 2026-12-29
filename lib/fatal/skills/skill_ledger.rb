# frozen_string_literal: true
# pattern: Functional Core
# Reason: Manages yearly skill-point allocations, quotas, and practice records purely.

require_relative 'skill'
require_relative 'skill_points'

module Fatal
  # Records starting skill points by year; incomplete years remain editable.
  class SkillLedger
    SPECIALIZATIONS = %w[aim hurl juggling weaponsmithing armor_general_type armor_specific weapon_general_type weapon_specific weapon_mastery weapon_trick
                         language_read_write language_speak musical_instrument spellcasting_specific
                         cosmos_specific_plane religion_specific].freeze
    LEGACY_UNSPECIFIED_SPECIALIZATIONS = %w[aim hurl juggling weaponsmithing weapon_mastery weapon_trick].freeze
    WEAPON_SPECIALIZATIONS = %w[aim hurl weapon_specific weapon_mastery weapon_trick].freeze
    ADULT_SKILLS = %w[seduction sexual_adeptness].freeze
    ENTRY_KEYS = %w[points skill_id specialization year].freeze
    QUOTA_ROUNDING = %w[down nearest up].freeze

    def self.specialized?(id)
      SPECIALIZATIONS.include?(id)
    end

    def self.set_silence_rule(character, rule)
      Rules.validate!(character)
      raise Error.new('errors.invalid_skill_learning') unless rule.nil? || SkillDefinition::SILENCE_RULES.include?(rule)

      rule.nil? ? character.reject { |key, _| key == 'silence_rule' } : character.merge('silence_rule' => rule)
    end

    def self.valid_selection?(character, year, id, name)
      age = character.fetch('age')
      return false unless year.is_a?(Integer) && (1..age['years']).cover?(year)
      return false unless id.is_a?(String) && SkillDefinition.catalog.key?(id)
      if specialized?(id)
        legacy_unspecified = name.nil? && LEGACY_UNSPECIFIED_SPECIALIZATIONS.include?(id)
        valid_name = name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
        return false unless legacy_unspecified || valid_name
      else
        return false unless name.nil?
      end
      category = Age.category(age.merge('years' => year), race: character.fetch('race'))
      return false if ADULT_SKILLS.include?(id) && (year < 18 || %w[infant child puberty].include?(category))

      true
    end

    def self.valid?(character)
      entries = character['skill_allocations']
      return false unless entries.is_a?(Array)

      age = character.fetch('age')
      race = character.fetch('race')
      rolls = character.fetch('skill_point_rolls')
      seen = {}
      by_year = Hash.new { |hash, key| hash[key] = [] }
      entries.each do |entry|
        return false unless entry.is_a?(Hash) && entry.keys.sort == ENTRY_KEYS
        year, id, name, points = entry.values_at('year', 'skill_id', 'specialization', 'points')
        return false unless points.is_a?(Integer) && points.positive? && valid_selection?(character, year, id, name)

        key = [year, id, name&.downcase]
        return false if seen[key]

        seen[key] = true
        by_year[year] << entry
      end
      by_year.all? do |year, allocations|
        _, divisor = SkillPoints.rule_for(race: race, age: age, year: year)
        budget = SkillPoints.points(rolls.fetch(year - 1), divisor)
        spent = allocations.sum { |entry| entry['points'] }
        spent <= budget && !(budget >= 3 && spent == budget && allocations.length < 2)
      end
    end

    def self.replace(character, year:, skill_id:, specialization:, points:)
      Rules.validate!(character)
      raise Error.new('errors.skill_history_required') if character['version'] < 5
      raise Error.new('errors.invalid_skill_allocation') unless year.is_a?(Integer) && points.is_a?(Integer) && points >= 0
      name = specialization.to_s.strip
      name = nil if name.empty?
      raise Error.new('errors.invalid_skill_allocation') unless valid_selection?(character, year, skill_id, name)
      raise Error.new('errors.invalid_skill_allocation') if points.positive? && specialized?(skill_id) && name.nil?
      existing = character['version'] >= 6 ? character['skill_allocations'] : []
      candidates = existing.select { |entry| entry['year'] == year && entry['skill_id'] == skill_id }
      previous = candidates.find { |entry| entry['specialization']&.downcase == name&.downcase }
      if !previous && WEAPON_SPECIALIZATIONS.include?(skill_id)
        aliases = candidates.select { |entry| WeaponTraining.same_weapon?(entry['specialization'], name) }
        previous = aliases.first if aliases.one?
      end
      if !previous && skill_id == 'armor_general_type' && (type = ArmorTraining.general_type(name))
        aliases = candidates.select { |entry| ArmorTraining.general_type(entry['specialization']) == type }
        previous = aliases.first if aliases.one?
      end
      name = previous['specialization'] if previous
      entries = existing.reject do |entry|
        entry['year'] == year && entry['skill_id'] == skill_id && entry['specialization']&.downcase == name&.downcase
      end
      entries << { 'year' => year, 'skill_id' => skill_id, 'specialization' => name, 'points' => points } if points.positive?
      if Senses::IDS.include?(skill_id)
        limit = character.dig('sense_rolls', skill_id, 'investment_limit_roll')
        old_total = existing.select { |entry| entry['skill_id'] == skill_id }.sum { |entry| entry['points'] }
        new_total = entries.select { |entry| entry['skill_id'] == skill_id }.sum { |entry| entry['points'] }
        raise Error.new('errors.invalid_skill_allocation') if new_total > old_total && (limit.nil? || new_total > limit)
      end
      updated = character.merge('version' => [character['version'], 6].max, 'skill_allocations' => entries.sort_by { |e| [e['year'], e['skill_id'], e['specialization'].to_s.downcase] })
      raise Error.new('errors.invalid_skill_allocation') unless valid?(updated)

      updated
    end

    # Previous-year practice is recorded explicitly (p. 315).
    def self.valid_practice?(character)
      entries = character['skill_practice']
      return false unless entries.is_a?(Array) && character['version'] >= 5

      seen = {}
      entries.all? do |entry|
        next false unless entry.is_a?(Hash) && entry.keys.sort == %w[practiced skill_id specialization year]
        year, id, name, practiced = entry.values_at('year', 'skill_id', 'specialization', 'practiced')
        next false unless [true, false].include?(practiced) && valid_selection?(character, year, id, name)
        next false if specialized?(id) && name.nil?

        key = [year, id, name&.downcase]
        next false if seen[key]

        seen[key] = true
      end
    end

    def self.practice_for(character, year:, id:, specialization: nil)
      candidates = character.fetch('skill_practice', []).select { |entry| entry['year'] == year && entry['skill_id'] == id }
      exact = candidates.find { |entry| entry['specialization']&.downcase == specialization&.downcase }
      return exact if exact

      if id == 'armor_general_type' && (type = ArmorTraining.general_type(specialization))
        aliases = candidates.select { |entry| ArmorTraining.general_type(entry['specialization']) == type }
        return aliases.one? ? aliases.first : nil
      end
      return nil unless WEAPON_SPECIALIZATIONS.include?(id)

      aliases = candidates.select { |entry| WeaponTraining.same_weapon?(entry['specialization'], specialization) }
      aliases.one? ? aliases.first : nil
    end

    def self.set_practice(character, year:, id:, specialization:, practiced:)
      Rules.validate!(character)
      raise Error.new('errors.skill_history_required') if character['version'] < 5
      raise Error.new('errors.invalid_skill_allocation') unless [true, false, nil].include?(practiced)

      name = specialization.to_s.strip
      name = nil if name.empty?
      raise Error.new('errors.invalid_skill_allocation') unless valid_selection?(character, year, id, name)
      raise Error.new('errors.invalid_skill_allocation') if specialized?(id) && name.nil?
      previous = practice_for(character, year: year, id: id, specialization: name)
      name = previous['specialization'] if previous
      entries = character.fetch('skill_practice', []).reject do |entry|
        entry['year'] == year && entry['skill_id'] == id && entry['specialization']&.downcase == name&.downcase
      end
      entries << { 'year' => year, 'skill_id' => id, 'specialization' => name, 'practiced' => practiced } unless practiced.nil?
      updated = character.merge('skill_practice' => entries)
      raise Error.new('errors.invalid_skill_allocation') unless valid_practice?(updated)

      updated
    end

    def self.practice_status(character, allocation)
      year = allocation.fetch('year')
      return 'unknown' if year <= 1

      id, name = allocation.values_at('skill_id', 'specialization')
      record = practice_for(character, year: year - 1, id: id, specialization: name)
      return 'unknown' unless record
      return 'met' if record['practiced']
      return 'unmet' if character['version'] < 8 || year <= Occupation.work_start_age(character)

      occupation = OccupationSkills.occupation_id(character)
      return 'unknown' unless occupation
      if OccupationSkills.occupational_skill?(character, id, name)
        quota = occupation_quota(character, year)
        return 'unmet' if quota && quota['max_required'] && allocation['points'] > quota['max_required']
        if quota && quota['status'] == 'met' && OccupationSkills.complete?(character) && quota['known'] == quota['required']
          return 'met'
        end

        return 'unknown'
      end
      return 'unknown' unless OccupationSkills.complete?(character)

      'unmet'
    end

    def self.valid_learning?(character)
      entries = character['skill_learning']
      return true if entries.nil? && !character.key?('skill_learning')
      return false unless entries.is_a?(Array)
      return true if entries.empty?
      return false if character['version'] < 5

      seen = {}
      entries.all? do |entry|
        next false unless entry.is_a?(Hash) && (entry.keys - %w[attempts secondary_attempts skill_id specialization variant]).empty? && %w[attempts skill_id specialization variant].all? { |key| entry.key?(key) }

        id, name, variant, attempts = entry.values_at('skill_id', 'specialization', 'variant', 'attempts')
        next false unless valid_selection?(character, character['age']['years'], id, name)
        next false unless attempts.is_a?(Integer) && (0..10_000).cover?(attempts)
        secondary = entry.fetch('secondary_attempts', 0)
        next false unless secondary.is_a?(Integer) && (0..10_000).cover?(secondary)
        definition = SkillDefinition.catalog.fetch(id)
        next false if secondary.positive? && definition.curve_decrease_secondary.zero? && definition.practice_secondary_bonus.zero?
        variants = SkillDefinition.catalog.fetch(id).learning_variants
        next false unless variant.nil? || (variant.is_a?(String) && variants.include?(variant))

        key = [id, name&.downcase]
        next false if seen[key]

        seen[key] = true
      end
    end

    def self.learning_for(character, id:, specialization: nil)
      entries = (character['skill_learning'] || []).select { |entry| entry['skill_id'] == id }
      exact = entries.find do |entry|
        entry['skill_id'] == id && entry['specialization']&.downcase == specialization&.downcase
      end
      return exact if exact

      if id == 'armor_general_type' && (type = ArmorTraining.general_type(specialization))
        aliases = entries.select { |entry| ArmorTraining.general_type(entry['specialization']) == type }
        return aliases.one? ? aliases.first : nil
      end
      return nil unless WEAPON_SPECIALIZATIONS.include?(id)

      aliases = entries.select { |entry| WeaponTraining.same_weapon?(entry['specialization'], specialization) }
      aliases.one? ? aliases.first : nil
    end

    def self.set_learning(character, id:, specialization:, variant:, attempts:, secondary_attempts: 0)
      Rules.validate!(character)
      name = specialization.to_s.strip
      name = nil if name.empty?
      previous = learning_for(character, id: id, specialization: name)
      name = previous['specialization'] if previous
      entry = { 'skill_id' => id, 'specialization' => name, 'variant' => variant, 'attempts' => attempts }
      entry['secondary_attempts'] = secondary_attempts unless secondary_attempts == 0
      entries = (character['skill_learning'] || []).reject do |existing|
        existing['skill_id'] == id && existing['specialization']&.downcase == name&.downcase
      end
      updated = character.merge('skill_learning' => entries + [entry])
      raise Error.new('errors.invalid_skill_learning') unless valid_learning?(updated)

      updated
    end

    def self.summary(character)
      labels = {}
      character.fetch('skill_allocations').each_with_object({}) do |entry, result|
        id, name = entry.values_at('skill_id', 'specialization')
        type = ArmorTraining.general_type(name) if id == 'armor_general_type'
        canonical = [id, type || name&.downcase]
        key = labels[canonical] ||= [entry['skill_id'], entry['specialization']]
        result[key] = result.fetch(key, 0) + entry['points']
      end
    end

    # Page 315 forbids investing annual points in occupational skills before work starts.
    # Only verified occupational skills can be identified; other entries remain unchecked.
    def self.early_occupation_allocations(character)
      return [] unless character['version'] >= 8

      occupation = OccupationSkills.occupation_id(character)
      return [] unless occupation

      start = Occupation.work_start_age(character)
      character.fetch('skill_allocations').select do |entry|
        next false if entry['year'] > start

        OccupationSkills.occupational_skill?(character, entry['skill_id'], entry['specialization'])
      end
    end

    def self.occupation_quota(character, year)
      return nil if character['version'] < 8 || year <= Occupation.work_start_age(character)
      occupation = OccupationSkills.occupation_id(character)
      return nil unless occupation

      known = OccupationSkills.points(character)
      if OccupationSkills.complete?(character) && known.empty? && OccupationSkills.weapons(character).empty? && OccupationSkills.specialties(character).empty?
        return nil
      end
      roll = character.fetch('occupation_percent_rolls', [])[year - 1]
      return { 'status' => 'missing_roll' } unless roll

      _, divisor = SkillPoints.rule_for(race: character['race'], age: character['age'], year: year)
      budget = SkillPoints.points(character.fetch('skill_point_rolls').fetch(year - 1), divisor)
      numerator = budget * roll
      lower = numerator / 100
      upper = (numerator + 99) / 100
      case character['occupation_quota_rounding']
      when 'down' then upper = lower
      when 'nearest' then lower = upper = (numerator + 50) / 100
      when 'up' then lower = upper
      else # type code here
      end
      required = lower == upper ? lower : nil
      entries = character.fetch('skill_allocations').select { |entry| entry['year'] == year }
      known_points = entries.sum do |entry|
        is_known = OccupationSkills.occupational_skill?(character, entry['skill_id'], entry['specialization'])
        is_known ? entry['points'] : 0
      end
      spent = entries.sum { |entry| entry['points'] }
      uncertain = OccupationSkills.complete?(character) ? 0 : spent - known_points
      statuses = [lower, upper].uniq.map do |minimum|
        if known_points >= minimum
          'met'
        elsif spent < budget
          'pending'
        elsif known_points + uncertain >= minimum
          'unknown'
        else
          'unmet'
        end
      end
      status = statuses.uniq.one? ? statuses.first : 'unknown'
      { 'status' => status, 'percent' => roll, 'required' => required, 'min_required' => lower, 'max_required' => upper, 'known' => known_points, 'uncertain' => uncertain }
    end

    def self.choose_quota_rounding(character, choice)
      Rules.validate!(character)
      raise Error.new('errors.skill_history_required') if character['version'] < 8
      raise Error.new('errors.invalid_skill_allocation') unless choice.nil? || QUOTA_ROUNDING.include?(choice)

      character.merge('occupation_quota_rounding' => choice)
    end

    # Non-practiced occupational points cannot all fit in a smaller mandatory share (p. 315).
    def self.unpracticed_occupation_overflow(character, year)
      return nil unless year.is_a?(Integer) && year > 1

      quota = occupation_quota(character, year)
      return nil unless quota && quota['max_required']

      points = character.fetch('skill_allocations').select { |entry| entry['year'] == year }.sum do |entry|
        id, name = entry.values_at('skill_id', 'specialization')
        record = practice_for(character, year: year - 1, id: id, specialization: name)
        record && !record['practiced'] && OccupationSkills.occupational_skill?(character, id, name) ? entry['points'] : 0
      end
      return nil unless points > quota['max_required']

      { 'points' => points, 'required' => quota['max_required'], 'overflow' => points - quota['max_required'] }
    end

    def self.roll_missing_occupation_percentages(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.skill_history_required') if character['version'] < 8

      count = character.fetch('age').fetch('years')
      raise Error.new('errors.invalid_occupation_percent_rolls') if count > 10_000

      rolls = character.fetch('occupation_percent_rolls', []).dup
      rolls << random.rand(1..100) while rolls.length < count
      character.merge('occupation_percent_rolls' => rolls)
    end
  end
end
