# frozen_string_literal: true
# pattern: Functional Core
# Reason: Records optional ability attempts and their required illness rolls.

module Fatal
  # Referee-authorized alternative creation rolls (pp. 99, 100, 145).
  class AlternativeAbilities
    LIMIT = 4
    KEYS = %w[dice existing_ids group illness_rolls subability].freeze

    def self.analyze(entry)
      pending = 1
      seen = entry.fetch('existing_ids').dup
      accepted = []
      entry.fetch('illness_rolls').each do |roll|
        return nil unless pending.positive? && roll.is_a?(Integer) && (1..1000).cover?(roll)

        if roll == 999
          accepted << roll
        elsif roll == 1000
          pending += 1
          accepted << roll
        else
          id = MentalIllnesses::TABLE.find { |maximum, _| roll <= maximum }.last
          next if seen.include?(id)

          seen << id
          accepted << roll
          pending -= 1
        end
      end
      { 'pending' => pending, 'accepted_rolls' => accepted }.freeze
    end

    def self.valid?(character)
      attempts = character['alternative_ability_attempts']
      return false unless attempts.is_a?(Array) && attempts.length <= LIMIT

      attempts.each_with_index.all? do |entry, index|
        next false unless entry.is_a?(Hash) && entry.keys.sort == KEYS
        next false unless Rules::ABILITIES.fetch(entry['group'], []).include?(entry['subability'])
        dice = entry['dice']
        next false unless dice.is_a?(Array) && dice.length == 5 && dice.all? { |die| die.is_a?(Integer) && (1..100).cover?(die) }
        ids = entry['existing_ids']
        next false unless ids.is_a?(Array) && ids.uniq == ids && (ids - MentalIllnesses::TABLE.map(&:last)).empty?
        next false unless entry['illness_rolls'].is_a?(Array) && !entry['illness_rolls'].empty?

        result = analyze(entry)
        next false unless result && (result['pending'].zero? || index == attempts.length - 1)
        next true unless result['pending'].zero?

        character.fetch('mental_illnesses', []).any? { |episode| episode['rolls'] == result['accepted_rolls'] }
      end
    end

    def self.score(entry)
      (entry.fetch('dice').sum - entry.fetch('dice').min) / 2 - 1
    end

    def self.start(character, group:, subability:, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)
      attempts = character.fetch('alternative_ability_attempts', [])
      raise Error.new('errors.invalid_alternative_ability') if attempts.length >= LIMIT || attempts.any? { |entry| analyze(entry)['pending'].positive? }
      raise Error.new('errors.invalid_alternative_ability') unless Rules::ABILITIES.fetch(group, []).include?(subability)
      illnesses = MentalIllnesses.result(character) || []
      raise Error.new('errors.invalid_alternative_ability') if illnesses.any? { |episode| episode['pending'].positive? }

      entry = { 'group' => group, 'subability' => subability,
                'dice' => Array.new(5) { random.rand(1..100) },
                'existing_ids' => illnesses.flat_map { |episode| episode['items'].map { |item| item['id'] } }.uniq,
                'illness_rolls' => [random.rand(1..1000)] }
      apply_episode(character.merge('alternative_ability_attempts' => attempts + [entry]))
    end

    def self.continue(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)
      attempts = character.fetch('alternative_ability_attempts', [])
      entry = attempts.last
      raise Error.new('errors.invalid_alternative_ability') unless entry && analyze(entry)['pending'].positive?
      illnesses = MentalIllnesses.result(character) || []
      current_ids = illnesses.flat_map { |episode| episode['items'].map { |item| item['id'] } }.uniq
      raise Error.new('errors.invalid_alternative_ability') unless illnesses.none? { |episode| episode['pending'].positive? } && current_ids == entry['existing_ids']

      updated = entry.merge('illness_rolls' => entry.fetch('illness_rolls') + [random.rand(1..1000)])
      apply_episode(character.merge('alternative_ability_attempts' => attempts[0...-1] + [updated]))
    end

    def self.apply_episode(character)
      result = analyze(character.fetch('alternative_ability_attempts').last)
      return character unless result['pending'].zero?

      character.merge('mental_illnesses' => character.fetch('mental_illnesses', []) + [{ 'rolls' => result['accepted_rolls'] }])
    end

    private_class_method :apply_episode
  end
end
