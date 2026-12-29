# frozen_string_literal: true
# pattern: Functional Core
# Reason: Reads armor references and derives racial weight without changing inventory.

require 'json'

module Fatal
  # Armor reference values and racial weight factors (pp. 455-457).
  class Armor
    DATA_PATH = File.expand_path('../../../data/armor.json', __dir__)
    WEIGHT_FACTORS = { 'Anakim' => Rational(3, 2), 'Bugbear' => Rational(3, 2), 'Dwarf' => Rational(3, 4), 'Elf' => Rational(67, 100), 'Human' => Rational(1, 1), 'Kobold' => Rational(3, 4), 'Ogre' => Rational(2, 1), 'Troll' => Rational(3, 2) }.freeze

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).freeze
    end

    def self.weight_for(id, race:)
      weight = catalog.fetch(id).fetch('weight')
      weight && weight * WEIGHT_FACTORS.fetch(race.split(',').first)
    end

    def self.valid_integrity?(item)
      return true unless item.key?('integrity_damage')

      maximum = catalog[item['catalog_id']]&.fetch('integrity_points')
      maximum.is_a?(Integer) && item['quantity'] == 1 && item['integrity_damage'].is_a?(Integer) && (0..maximum).cover?(item['integrity_damage'])
    end

    def self.active?(item)
      return false unless item['equipped']

      maximum = catalog.fetch(item.fetch('catalog_id')).fetch('integrity_points')
      maximum.nil? || item.fetch('integrity_damage', 0) < maximum
    end

    def self.worn?(character)
      character.fetch('inventory', []).any? { |item| active?(item) }
    end

    # Each selected piece contributes once per worn side (p. 455).
    def self.worn_modifier(character, field)
      character.fetch('inventory', []).sum do |item|
        next 0 unless active?(item)

        armor = catalog.fetch(item.fetch('catalog_id'))
        value = field == 'vision_sound_penalty' ? armor.fetch(field, 0) : armor.fetch(field)
        value * (item['equipped_side'] == 'both' ? 2 : 1)
      end
    end

    def self.covering_layers(character, zone:, shield_applies:)
      character.fetch('inventory', []).filter_map do |item|
        next unless active?(item)

        armor = catalog.fetch(item.fetch('catalog_id'))
        next if armor.key?('shield_coverage') && !shield_applies
        next unless coverage(item).include?(zone)

        item.fetch('catalog_id')
      end
    end

    def self.equippable?(id)
      item = catalog[id]
      item && (item.key?('face_bonus') || item.key?('coverage') || item.key?('coverage_per_side') || item.key?('shield_coverage'))
    end

    def self.valid_equipment?(item)
      choices_present = item.key?('shield_target') || item.key?('shield_mode')
      return !item.key?('equipped_side') && !choices_present unless item['equipped']
      return false unless equippable?(item['catalog_id'])

      data = catalog.fetch(item['catalog_id'])
      if data.key?('shield_coverage')
        return false unless %w[left right].include?(item['equipped_side'])
        return true unless choices_present

        return (%w[head face] + Vitality::PARTS).include?(item['shield_target']) && %w[additional replace].include?(item['shield_mode'])
      end
      return false if choices_present
      return !item.key?('equipped_side') unless data.key?('coverage_per_side')

      side = item['equipped_side']
      %w[left right both].include?(side) && (side != 'both' || (item['quantity'].is_a?(Integer) && item['quantity'] >= 2))
    end

    def self.coverage(item)
      data = catalog.fetch(item.fetch('catalog_id'))
      if data.key?('shield_coverage')
        normal = data['shield_coverage'] + data['shield_coverage_per_side'].map { |part| "#{item['equipped_side']}_#{part}" }
        return normal unless item['shield_target']

        item['shield_mode'] == 'replace' ? [item['shield_target']] : (normal + [item['shield_target']]).uniq
      elsif data.key?('face_bonus')
        ['head'] + (data['face_bonus'].values.any? ? ['face'] : [])
      elsif data.key?('coverage_per_side')
        sides = item['equipped_side'] == 'both' ? %w[left right] : [item['equipped_side']]
        sides.flat_map { |side| data['coverage_per_side'].map { |part| "#{side}_#{part}" } }
      else
        data.fetch('coverage')
      end
    end

    def self.compatible?(items)
      worn = items.select { |item| active?(item) }
      worn.each_with_index.all? do |item, index|
        next true unless item['catalog_id'] == 'armor_bracers_steel'

        protected = coverage(item).flat_map do |zone|
          side = zone.start_with?('left_') ? 'left' : 'right'
          ["#{side}_upper_arm", "#{side}_lower_arm"]
        end
        worn.each_with_index.none? do |other, other_index|
          other_index != index && !catalog.fetch(other['catalog_id']).key?('shield_coverage') && !(protected & coverage(other)).empty?
        end
      end
    end

    # Zonal protection before proficiency and situational modifiers (pp. 455, 458-466, 474).
    def self.zonal_protection(character)
      items = character.fetch('inventory', []).select { |item| active?(item) }
      return nil if items.empty?

      armor = items.map { |item| [item, catalog.fetch(item.fetch('catalog_id')), coverage(item)] }
      penalty = worn_modifier(character, 'agility')
      agility = Rules.effective_agility(character)
      modifier = CombatProfile.agility_armor_modifier(agility)
      natural_armor = AnakimTraits.misc_total(character, 'armor_bonus')
      base = modifier && natural_armor && [CombatProfile::BASE_ARMOR.fetch(character.fetch('race')) + natural_armor + modifier, 1].max
      zones = %w[head face] + Vitality::PARTS
      covered = armor.reject { |_, data, _| data.key?('shield_coverage') }.flat_map { |_, _, areas| areas }.uniq
      front_covered = armor.select { |_, data, _| data.key?('shield_coverage') }.flat_map { |_, _, areas| areas }.uniq
      protection = zones.to_h do |zone|
        values = %w[brawling hacking pounding stabbing].to_h do |type|
          bonuses = armor.filter_map do |_, data, areas|
            next if data.key?('shield_coverage')
            next unless areas.include?(zone)

            if zone == 'face' && data.key?('face_bonus')
              data['face_bonus'].fetch(type) || :unresolved
            else
              data.fetch('armor_bonus').fetch(type)
            end
          end
          [type, base && !bonuses.include?(:unresolved) ? base + bonuses.sum : nil]
        end
        [zone, values.freeze]
      end
      front = zones.to_h do |zone|
        shields = armor.select { |_, data, areas| data.key?('shield_coverage') && areas.include?(zone) }
        [zone, %w[brawling hacking pounding stabbing].to_h do |type|
          value = protection.fetch(zone).fetch(type)
          [type, value && value + shields.sum { |_, data, _| data.fetch('armor_bonus').fetch(type) }]
        end.freeze]
      end
      protection.merge('covered_zones' => covered.freeze, 'front_covered_zones' => front_covered.freeze, 'front' => front.freeze, 'agility_penalty' => penalty).freeze
    end
  end
end
