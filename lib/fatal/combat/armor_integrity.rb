# frozen_string_literal: true
# pattern: Functional Core
# Reason: Records armor damage as a reversible change to a character snapshot.

module Fatal
  # Armor loses the weapon damage on both armor strikes and hits (pp. 401, 455, 475).
  class ArmorIntegrity
    KEYS = %w[after before catalog_id damage item_index maximum].freeze

    def self.valid_event?(event)
      return false unless event.is_a?(Hash) && event.keys.all? { |key| key.is_a?(String) } && event.keys.sort == KEYS
      return false unless event['catalog_id'].is_a?(String) && Armor.catalog.key?(event['catalog_id']) && %w[after before damage item_index maximum].all? { |key| event[key].is_a?(Integer) }

      event['maximum'].positive? && event['item_index'] >= 0 && event['damage'].positive? && (0...event['maximum']).cover?(event['before']) && event['after'] == [event['before'] + event['damage'], event['maximum']].min
    end

    def self.apply(character, attack_index:, item_index:, damage:)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      inventory = character.fetch('inventory', [])
      unless attack_index.is_a?(Integer) && attack_index >= 0 && attack_index < attacks.length && item_index.is_a?(Integer) && item_index >= 0 && item_index < inventory.length && damage.is_a?(Integer) && damage.positive?
        raise Error.new('errors.invalid_damage_calculation')
      end
      attack, item = attacks[attack_index], inventory[item_index]
      id = item['catalog_id']
      maximum = Armor.catalog[id]&.fetch('integrity_points')
      unless %w[armor hit].include?(attack['outcome']) && !attack.key?('armor_integrity') && attack.fetch('armor_layers', []).include?(id) && item['quantity'] == 1 && Armor.active?(item) && Armor.coverage(item).include?(attack['zone']) && maximum.is_a?(Integer) && maximum.positive?
        raise Error.new('errors.invalid_damage_calculation')
      end

      before = item.fetch('integrity_damage', 0)
      event = { 'catalog_id' => id, 'item_index' => item_index, 'maximum' => maximum, 'before' => before, 'after' => [before + damage, maximum].min, 'damage' => damage }
      changed_item = item.merge('integrity_damage' => event['after'])
      changed_attack = attack.merge('armor_integrity' => event)
      character.merge('inventory' => inventory.each_with_index.map { |value, index| index == item_index ? changed_item : value }, 'attack_checks' => attacks.each_with_index.map { |value, index| index == attack_index ? changed_attack : value })
    end

    def self.undo(character, attack_index:)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      raise Error.new('errors.invalid_damage_calculation') unless attack_index.is_a?(Integer) && attack_index >= 0 && attack_index < attacks.length

      event = attacks[attack_index]['armor_integrity']
      raise Error.new('errors.invalid_damage_calculation') unless event
      index = event['item_index']
      item = character.fetch('inventory', [])[index]
      unless item && item['catalog_id'] == event['catalog_id'] && item['integrity_damage'] == event['after']
        raise Error.new('errors.invalid_damage_calculation')
      end
      changed_item = item.merge('integrity_damage' => event['before'])
      changed_attack = attacks[attack_index].reject { |key, _| key == 'armor_integrity' }
      character.merge('inventory' => character.fetch('inventory').each_with_index.map { |value, i| i == index ? changed_item : value }, 'attack_checks' => attacks.each_with_index.map { |value, i| i == attack_index ? changed_attack : value })
    end
  end
end
