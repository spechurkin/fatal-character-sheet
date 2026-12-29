# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static occupation tables from JSON and evaluates occupation rolls purely.

require 'json'
require_relative 'social'
require_relative '../anatomy/age'

module Fatal
  # Initial occupation tables and starting ages, pp. 200 and 203-205.
  class Occupation
    DATA_PATH = File.expand_path('../../../data/occupations.json', __dir__)
    START_AGES = { 'Anakim' => 10, 'Bugbear' => 12, 'Dwarf' => 24, 'Human' => 10, 'Kobold' => 6, 'Ogre' => 18, 'Troll' => 13 }.freeze
    ADULT_ONLY = %w[brotheler courtesan wench whore].freeze

    def self.data
      @data ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8'))
    end

    def self.all_ids
      @all_ids ||= (data.fetch('names').keys + ['slave']).uniq.freeze
    end

    def self.all_options(character)
      all_ids.reject { |id| restricted?(character, id) }
    end

    def self.override_id(character)
      id = character['occupation_override']
      id.is_a?(String) && !id.empty? ? id : nil
    end

    def self.overridden?(character)
      !override_id(character).nil?
    end

    def self.valid_override?(character)
      return true unless character.key?('occupation_override')

      override = character['occupation_override']
      return true if override.nil?
      return false unless character['version'] >= 8 && override.is_a?(String) && all_ids.include?(override)

      !restricted?(character, override)
    end

    def self.start_age(character)
      family = character.fetch('race').split(',').first
      return START_AGES.fetch(family) unless family == 'Elf'

      (Age.elf_lifespan(character.fetch('age')) * 16 + 99) / 100
    end

    def self.work_start_age(character)
      age = start_age(character)
      selected = result(character) if character['version'] >= 8
      selected && selected['id'] == 'druid' ? age + 10 : age
    end

    def self.social_class(character)
      social = character.fetch('social')
      return nil unless social['class_roll']

      Social.row(race: character.fetch('race'), roll: social['class_roll'], birth_status: social['birth_status']).first
    end

    def self.mode(character)
      social = social_class(character)
      return 'unknown_class' unless social
      return 'slave' if social == 'slave'
      return 'ogre_chieftain' if social == 'royalty' && character.fetch('race').start_with?('Ogre')
      return 'random' if social == 'royalty' || character.fetch('age').fetch('years') > start_age(character)

      'choice'
    end

    def self.generate(character, random: Random.new)
      { 'roll' => mode(character) == 'random' ? random.rand(1..1000) : nil, 'choice' => nil }
    end

    def self.eligible?(character, id)
      OccupationRequirements.eligibility(character, id: id)['eligible']
    end

    def self.eligible_ids(character, ids = nil)
      candidates = if ids
                     ids
                   elsif mode(character) == 'random'
                     data.fetch('tables').fetch(social_class(character)).map(&:last).uniq
                   else
                     options(character)
                   end
      candidates.uniq.select { |id| eligible?(character, id) }
    end

    # Collects 1..1000 table rolls matching at least one eligible occupation (preserving class weights).
    def self.eligible_rolls(character)
      return [] unless mode(character) == 'random'

      rows = data.fetch('tables').fetch(social_class(character))
      allowed = rows.map(&:last).uniq.to_h { |id| [id, eligible?(character, id)] }
      (1..1000).select do |roll|
        rows.any? { |low, high, id| (low..high).cover?(roll) && allowed[id] }
      end
    end

    def self.roll_eligible(character, random: Random.new, rolls: nil)
      return { 'roll' => nil, 'choice' => nil } unless mode(character) == 'random'

      pool = rolls || eligible_rolls(character)
      return { 'roll' => nil, 'choice' => nil } if pool.empty?

      roll = pool[random.rand(0...pool.size)]
      matches = matching(character, roll)
      choice = if matches.length > 1
                 eligible_matches = matches.select { |id| eligible?(character, id) }
                 eligible_matches.length == 1 ? eligible_matches.first : nil
               end
      { 'roll' => roll, 'choice' => choice }
    end

    def self.reroll_eligible(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.occupation_not_selectable') unless character['version'] >= 8

      updated = case mode(character)
                when 'random'
                  pool = eligible_rolls(character)
                  raise Error.new('errors.no_eligible_occupation') if pool.empty?

                  character.merge('occupation' => roll_eligible(character, random: random, rolls: pool))
                when 'choice'
                  pool = eligible_ids(character, options(character))
                  raise Error.new('errors.no_eligible_occupation') if pool.empty?

                  character.merge('occupation' => { 'roll' => nil, 'choice' => pool[random.rand(0...pool.size)] })
                else
                  raise Error.new('errors.occupation_not_selectable')
                end
      updated.delete('occupation_override')
      updated
    end

    def self.options(character)
      candidates = case mode(character)
                   when 'choice'
                     royal_ids = data.fetch('tables').fetch('royalty').map(&:last)
                     data.fetch('names').keys - royal_ids
                   when 'random'
                     roll = character.dig('occupation', 'roll')
                     matches = roll.is_a?(Integer) ? matching(character, roll) : []
                     matches.length > 1 ? matches : []
                   else
                     []
                   end
      candidates.uniq.reject { |id| restricted?(character, id) }
    end

    def self.matching(character, roll)
      data.fetch('tables').fetch(social_class(character)).filter_map do |low, high, id|
        id if (low..high).cover?(roll)
      end
    end

    def self.restricted?(character, id)
      return false unless ADULT_ONLY.include?(id)

      age = character.fetch('age')
      age['years'] < 18 || %w[infant child puberty].include?(Age.category(age, race: character.fetch('race')))
    end

    def self.rule_result(character)
      if character['occupation_source'] == 'racial'
        id = RacialOccupation.result(race: character.fetch('race'), roll: character['racial_occupation_roll'])
        return { 'status' => 'pending_review' } if id.nil? || restricted?(character, id)

        return { 'status' => 'selected', 'id' => id }
      end

      social_result(character)
    end

    def self.result(character)
      if (override = override_id(character))
        return { 'status' => 'pending_review' } if restricted?(character, override)

        return { 'status' => 'selected', 'id' => override }
      end

      rule_result(character)
    end

    def self.social_result(character)
      occupation = character.fetch('occupation')
      case mode(character)
      when 'unknown_class' then { 'status' => 'unknown_class' }
      when 'slave' then { 'status' => 'selected', 'id' => 'slave' }
      when 'ogre_chieftain' then { 'status' => 'selected', 'id' => 'chieftain' }
      when 'choice'
        occupation['choice'] ? { 'status' => 'selected', 'id' => occupation['choice'] } : { 'status' => 'pending_choice' }
      when 'random'
        roll = occupation.fetch('roll')
        if roll.nil?
          return eligible_rolls(character).empty? ? { 'status' => 'no_eligible' } : { 'status' => 'pending_choice' }
        end

        matches = matching(character, roll)
        if matches.length != 1
          return { 'status' => 'selected', 'id' => occupation['choice'] } if occupation['choice']

          return { 'status' => 'ambiguous', 'roll' => roll, 'options' => matches }
        end

        id = matches.first
        return { 'status' => 'pending_review' } if restricted?(character, id)

        { 'status' => 'selected', 'id' => id }
      end
    end

    def self.valid_source?(character)
      source = character['occupation_source']
      return true if source.nil? || source == 'social'

      source == 'racial' && character['version'] >= 8 && !RacialOccupation.result(race: character['race'], roll: character['racial_occupation_roll']).nil?
    end

    def self.choose_source(character, source)
      Rules.validate!(character)
      updated = character.merge('occupation_source' => source)
      raise Error.new('errors.invalid_occupation_source') unless %w[social racial].include?(source) && valid_source?(updated)

      updated
    end

    def self.valid?(occupation, character:)
      return false unless occupation.is_a?(Hash) && occupation.keys.sort == %w[choice roll]

      case mode(character)
      when 'random'
        return true if occupation['roll'].nil? && occupation['choice'].nil? && eligible_rolls(character).empty?
        return false unless occupation['roll'].is_a?(Integer) && (1..1000).cover?(occupation['roll'])

        occupation['choice'].nil? || (matching(character, occupation['roll']).length > 1 && options(character).include?(occupation['choice']))
      when 'choice'
        occupation['roll'].nil? && (occupation['choice'].nil? || options(character).include?(occupation['choice']))
      else
        occupation['roll'].nil? && occupation['choice'].nil?
      end
    end

    def self.choose(character, id)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless character['version'] >= 8 && options(character).include?(id)

      updated = character.merge('occupation' => { 'roll' => character['occupation']['roll'], 'choice' => id })
      updated.delete('occupation_override')
      updated
    end

    def self.override(character, id)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless character['version'] >= 8

      if id.nil?
        updated = character.dup
        updated.delete('occupation_override')
        return updated
      end

      raise Error.new('errors.invalid_occupation') unless all_options(character).include?(id)

      character.merge('occupation_override' => id)
    end
  end
end
