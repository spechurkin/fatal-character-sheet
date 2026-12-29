# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates occupation requirements against current character values.

require 'json'
require_relative '../rules'
require_relative '../anatomy/strength'
require_relative '../magic/spell_requirements'

module Fatal
  # Current scores are useful for review, but do not reconstruct eligibility in earlier years.
  class OccupationRequirements
    DATA_PATH = File.expand_path('../../../data/occupation_requirements.json', __dir__)
    GLADIATOR_CULTURES = %w[human other].freeze

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8'))
    end

    def self.evaluate(character, id:)
      entry = catalog[id]
      return nil unless entry && !entry['spell_level_based']

      results = ability_check_rows(character, entry.fetch('abilities'))
      if entry['unresolved'] == 'bench_press_body_weight'
        scores = adjusted_scores_map(character)
        strength = scores.fetch('Strength')
        press = Strength.bench_press(strength)
        weight = current_weight(character)
        status = if press && weight && weight.positive?
                   press >= weight ? 'met' : 'unmet'
                 else
                   'unknown'
                 end
        results << { 'type' => 'bench_press_body_weight', 'current' => press, 'minimum' => weight, 'status' => status, 'anomalous' => Strength.bench_press_anomaly?(strength) }
      end
      if entry['unresolved'] == 'gladiator_culture_age'
        culture = character['gladiator_culture']
        status = if culture == 'other'
                   'met'
                 elsif culture == 'human' && character['race'] == 'Human' && character['age']
                   minimum = character['gender'] == 'Male' ? 25 : 21
                   character['age']['years'] >= minimum ? 'met' : 'unmet'
                 else
                   'unknown'
                 end
        results << { 'type' => 'gladiator_culture_age', 'status' => status }
      end
      if entry['unresolved'] == 'chancellor_priesthood'
        results << { 'type' => 'chancellor_priesthood', 'status' => chancellor_priesthood_status(character) }
      end
      results
    end

    def self.race_match?(race, token)
      race == token || race.start_with?("#{token}, ")
    end

    # Racial occupation tables (pp. 28-33) take precedence over Chapter 7 race exclusions.
    def self.race_allowed?(race, entry, id: nil)
      return true if id && RacialOccupation.includes?(race, id)

      if entry['allowed_races']
        entry['allowed_races'].any? { |token| race_match?(race, token) }
      elsif entry['excluded_races']
        entry['excluded_races'].none? { |token| race_match?(race, token) }
      else
        true
      end
    end

    def self.restrictions(character, id:)
      results = []
      results << { 'type' => 'adult_only', 'status' => 'unmet' } if Occupation.restricted?(character, id)
      entry = catalog[id]
      return results unless entry

      race = character['race']
      if entry['allowed_races'] || entry['excluded_races']
        status = race ? (race_allowed?(race, entry, id: id) ? 'met' : 'unmet') : 'unknown'
        row = { 'type' => 'race', 'current' => race, 'status' => status }
        row['allowed_races'] = entry['allowed_races'] if entry['allowed_races']
        row['excluded_races'] = entry['excluded_races'] if entry['excluded_races']
        results << row
      end

      if (required_gender = entry['gender'])
        gender = character['gender']
        status = gender ? (gender == required_gender ? 'met' : 'unmet') : 'unknown'
        results << { 'type' => 'gender', 'required' => required_gender, 'current' => gender, 'status' => status }
      end

      if (disp_rule = entry['disposition'])
        profile = Disposition.result(Rules.adjusted_disposition(character))
        status = if profile.nil?
                   'unknown'
                 elsif disp_rule.all? { |axis, allowed| allowed.include?(profile.public_send(axis)) }
                   'met'
                 else
                   'unmet'
                 end
        results << { 'type' => 'disposition', 'rule' => disp_rule, 'current' => profile&.grid_code, 'status' => status }
      end

      if (min_age = entry['min_age'])
        years = character.dig('age', 'years')
        status = years.is_a?(Integer) ? (years >= min_age ? 'met' : 'unmet') : 'unknown'
        results << { 'type' => 'min_age', 'minimum' => min_age, 'current' => years, 'status' => status }
      end

      if (spell_minimums = SpellRequirements::FIRST_LEVEL[id])
        base = entry.fetch('abilities')
        extra = spell_minimums.reject { |ability, minimum| base.key?(ability) && base.fetch(ability) >= minimum }
        unless extra.empty?
          ability_check_rows(character, extra).each do |row|
            results << row.merge('type' => 'spell_level_1')
          end
        end
      end

      results
    end

    def self.eligibility(character, id:)
      checks = (evaluate(character, id: id) || []) + restrictions(character, id: id)
      unmet = checks.select { |entry| entry['status'] == 'unmet' }
      { 'eligible' => unmet.empty?, 'unmet' => unmet }
    end

    def self.adjusted_scores_map(character)
      adjusted = Rules.adjusted_abilities(character)
      adjusted.values.reduce({}, :merge).merge(Rules.averages(character, adjusted: true))
    end

    def self.ability_check_rows(character, minimums)
      return [] if minimums.empty?

      adjusted = Rules.adjusted_abilities(character)
      fitness_known = !SkillModifier.for(adjusted.fetch('Physique').fetch('Physical Fitness')).nil?
      abilities = Rules.domain_for(character).abilities
      scores = adjusted.values.reduce({}, :merge)
      scores.merge!(Rules.averages(character, adjusted: true))
      minimums.map do |ability, minimum|
        score = scores.fetch(ability)
        known = abilities.ability_resolved?(ability) && (fitness_known || !['Physique', 'Bodily Attractiveness'].include?(ability))
        status = if !known
                   'unknown'
                 else
                   score >= minimum ? 'met' : 'unmet'
                 end
        { 'ability' => ability, 'minimum' => minimum, 'current' => known ? score : nil, 'status' => status }
      end
    end

    private_class_method :adjusted_scores_map, :ability_check_rows

    # A chancellor must be a hierophant of the same religion (p. 229).
    def self.valid_chancellor_priesthood?(value)
      return false unless value.is_a?(Hash) && value.keys.sort == %w[led_religion level priest_religion]
      level = value['level']
      return false unless level.nil? || (level.is_a?(Integer) && (0..10_000).cover?(level))

      %w[led_religion priest_religion].all? do |key|
        name = value[key]
        name.nil? || (name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/))
      end
    end

    def self.chancellor_priesthood_status(character)
      data = character['chancellor_priesthood']
      return 'unknown' unless data && data['level']
      magic_level = character.dig('magic_points', 'chancellor', 'level')
      return 'unknown' if magic_level && magic_level != data['level']
      return 'unmet' if data['level'].zero?
      priest = data['priest_religion']
      led = data['led_religion']
      return 'unknown' unless priest && led

      priest.casecmp?(led) ? 'met' : 'unmet'
    end

    def self.choose_chancellor_priesthood(character, level:, priest_religion:, led_religion:)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless character['version'] >= 8 && Occupation.result(character)['id'] == 'chancellor'

      data = { 'level' => level, 'priest_religion' => priest_religion, 'led_religion' => led_religion }
      raise Error.new('errors.invalid_occupation') unless valid_chancellor_priesthood?(data)

      character.merge('chancellor_priesthood' => data)
    end

    def self.choose_gladiator_culture(character, culture)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless culture.nil? || GLADIATOR_CULTURES.include?(culture)
      raise Error.new('errors.invalid_occupation') unless character['version'] >= 8 && Occupation.result(character)['id'] == 'gladiator'

      character.merge('gladiator_culture' => culture)
    end

    def self.current_weight(character)
      return nil if character['version'] < 3

      Rules.domain_for(character).anatomy.current_body.fetch('weight_pounds')
    end
  end
end
