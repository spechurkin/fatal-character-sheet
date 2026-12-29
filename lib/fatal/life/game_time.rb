# frozen_string_literal: true
# pattern: Functional Core
# Reason: Advances an explicit relative day counter and records its health consequences.

module Fatal
  # Relative elapsed days and natural LP recovery (pp. 146, 481).
  class GameTime
    STATUSES = %w[healed not_needed dead unresolved].freeze
    ENTRY_KEYS = %w[attack_count days healing_count healing_was_absent status wound_count].freeze

    def self.valid?(character)
      clock = character['game_time']
      return false unless clock.is_a?(Hash) && clock.keys.all? { |key| key.is_a?(String) } && clock.keys.sort == %w[elapsed_days entries]
      return false unless clock['elapsed_days'].is_a?(Integer) && clock['elapsed_days'] >= 0 && clock['entries'].is_a?(Array)

      previous = [0, 0, 0]
      valid = clock['entries'].all? do |entry|
        next false unless entry.is_a?(Hash) && entry.keys.all? { |key| key.is_a?(String) } && entry.keys.sort == ENTRY_KEYS
        counts = entry.values_at('wound_count', 'healing_count', 'attack_count')
        limits = [character.fetch('wounds', []).length, character.fetch('natural_healing', []).length, character.fetch('attack_checks', []).length]
        good = entry['days'].is_a?(Integer) && entry['days'].positive? && STATUSES.include?(entry['status']) && [true, false].include?(entry['healing_was_absent']) && (entry['status'] == 'healed' || !entry['healing_was_absent']) && counts.each_with_index.all? { |value, index| value.is_a?(Integer) && value >= previous[index] && value <= limits[index] }
        if good && entry['status'] == 'healed'
          event = character.fetch('natural_healing', [])[entry['healing_count'] - 1] if entry['healing_count'].positive?
          good = event && event['days'] == entry['days'] && event['after_wounds'] == entry['wound_count'] && entry['healing_count'] > previous[1]
          good &&= entry['healing_count'] == 1 && previous[1].zero? if entry['healing_was_absent']
        end
        previous = counts if good
        good
      end
      valid && clock['elapsed_days'] == clock['entries'].sum { |entry| entry['days'] }
    end

    def self.start(character)
      Rules.validate!(character)
      raise Error.new('errors.invalid_game_time') if character.key?('game_time')

      character.merge('game_time' => { 'elapsed_days' => 0, 'entries' => [] })
    end

    def self.advance(character, days:, stabilized: false)
      Rules.validate!(character)
      unless character.key?('game_time') && days.is_a?(Integer) && days.positive? && [true, false].include?(stabilized)
        raise Error.new('errors.invalid_game_time')
      end
      raise Error.new('errors.unresolved_health_time') if character.dig('game_time', 'entries').any? { |entry| entry['status'] == 'unresolved' }

      health = Wounds.state(character)
      domain = Rules.domain_for(character)
      updated = character
      checked = Wounds.stabilization(character)&.fetch('outcome') == 'stabilized'
      status = if health.nil? || !domain.anatomy.has_age? || (health['status'] == 'unconscious' && !stabilized && !checked)
                 'unresolved'
               elsif health['status'] == 'dead'
                 'dead'
               elsif health['life'] < Vitality.life(character)
                 updated = Wounds.heal(character, days: days, stabilized: stabilized)
                 'healed'
               else
                 'not_needed'
               end
      clock = character.fetch('game_time')
      entry = { 'days' => days, 'status' => status, 'wound_count' => updated.fetch('wounds', []).length, 'healing_count' => updated.fetch('natural_healing', []).length, 'attack_count' => updated.fetch('attack_checks', []).length, 'healing_was_absent' => status == 'healed' && !character.key?('natural_healing') }
      updated.merge('game_time' => { 'elapsed_days' => clock['elapsed_days'] + days, 'entries' => clock['entries'] + [entry] })
    end

    def self.undo(character)
      Rules.validate!(character)
      clock = character['game_time']
      entry = clock && clock['entries'].last
      current = [character.fetch('wounds', []).length, character.fetch('natural_healing', []).length, character.fetch('attack_checks', []).length]
      unless entry && current == entry.values_at('wound_count', 'healing_count', 'attack_count')
        raise Error.new('errors.invalid_game_time')
      end

      updated = character.merge('game_time' => { 'elapsed_days' => clock['elapsed_days'] - entry['days'], 'entries' => clock['entries'][0...-1] })
      return updated unless entry['status'] == 'healed'

      updated = Wounds.undo_healing(updated)
      entry['healing_was_absent'] ? updated.reject { |key, _| key == 'natural_healing' } : updated
    end
  end
end
