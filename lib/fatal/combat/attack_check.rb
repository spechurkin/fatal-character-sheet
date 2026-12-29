# frozen_string_literal: true
# pattern: Functional Core
# Reason: Rolls on request and classifies supplied checks without changing character state.

module Fatal
  # Skill checks use 3d10; armor thresholds disagree at equality (pp. 316, 455, 474-475).
  class AttackCheck
    Result = Data.define(:base_armor, :current_armor, :outcome)
    TYPES = %w[brawling hacking pounding stabbing].freeze
    ZONES = (Vitality::PARTS + %w[head face]).freeze
    OUTCOMES = %w[miss armor hit].freeze
    WEAPON_MAGIC = %w[nonmagical magical].freeze
    KEYS = %w[base_armor boundary current_armor natural natural_hit outcome shield_applies total type zone].freeze

    def self.roll(random: Random.new)
      Array.new(3) { random.rand(1..10) }
    end

    def self.valid_dice?(dice, natural)
      dice.is_a?(Array) && dice.length == 3 && dice.all? { |die| die.is_a?(Integer) && (1..10).cover?(die) } && dice.sum == natural
    end

    def self.evaluate(character, zone:, type:, total:, natural:, shield_applies: false, natural_hit: nil, boundary: nil, dice: nil, attacker: nil, initiative_index: nil)
      Rules.validate!(character)
      unless ZONES.include?(zone) && TYPES.include?(type) && total.is_a?(Integer) && natural.is_a?(Integer) && (3..30).cover?(natural) && [true, false].include?(shield_applies) && [true, false, nil].include?(natural_hit) && (natural == 30 || natural_hit.nil?) && (boundary.nil? || OUTCOMES.include?(boundary)) && (dice.nil? || valid_dice?(dice, natural))
        raise Error.new('errors.invalid_attack_check')
      end

      total -= melee_penalty(attacker, initiative_index, type) if attacker || !initiative_index.nil?

      base = CombatProfile.unarmored(character)
      armor = Armor.zonal_protection(character)
      current = if armor
                  table = shield_applies ? armor.fetch('front') : armor
                  table.fetch(zone).fetch(type)
                else
                  base
                end
      Result.new(base, current, resolve(base, current, total, natural, natural_hit, boundary))
    end

    def self.melee_penalty(attacker, index, type)
      raise Error.new('errors.invalid_attack_check') unless attacker && index.is_a?(Integer) && index >= 0

      Rules.validate!(attacker)
      entry = attacker.fetch('initiative_checks', [])[index]
      raise Error.new('errors.invalid_attack_check') unless entry && entry['attack_kind'] == 'melee' && entry['melee_parameters']

      valid_type = %w[hacking pounding stabbing].include?(type)
      result = Initiative.melee_result(Rules.domain_for(attacker), entry)
      raise Error.new('errors.invalid_attack_check') unless valid_type && result && !result.attack_penalty.nil? && result.status != 'cannot_wield'

      result.attack_penalty
    end

    def self.resolve(base, current, total, natural, natural_hit, boundary)
      unless base && current
        raise Error.new('errors.invalid_attack_check') unless boundary.nil?

        return natural == 30 && natural_hit == true ? 'hit' : 'unresolved'
      end

      choices = if total == base && total == current
                  %w[miss hit]
                elsif total == base
                  %w[miss armor]
                elsif total == current
                  %w[armor hit]
                end
      raise Error.new('errors.invalid_attack_check') if boundary && (!choices || !choices.include?(boundary))

      outcome = if choices
                  boundary || 'unresolved'
                elsif total < base
                  'miss'
                elsif total < current
                  'armor'
                else
                  'hit'
                end
      if natural == 30 && outcome != 'hit'
        outcome = natural_hit.nil? ? 'approval_required' : (natural_hit ? 'hit' : outcome)
      end
      outcome
    end

    def self.record(character, zone:, type:, total:, natural:, shield_applies: false, natural_hit: nil, boundary: nil, dice: nil, weapon_magic: nil, attacker: nil, initiative_index: nil)
      raise Error.new('errors.invalid_attack_check') unless weapon_magic.nil? || WEAPON_MAGIC.include?(weapon_magic)

      result = evaluate(character, zone: zone, type: type, total: total, natural: natural, shield_applies: shield_applies, natural_hit: natural_hit, boundary: boundary, dice: dice, attacker: attacker, initiative_index: initiative_index)
      raise Error.new('errors.invalid_attack_check') unless OUTCOMES.include?(result.outcome)

      penalty = attacker || !initiative_index.nil? ? melee_penalty(attacker, initiative_index, type) : nil
      entry = { 'zone' => zone, 'type' => type, 'total' => total - (penalty || 0), 'natural' => natural, 'shield_applies' => shield_applies, 'natural_hit' => natural_hit, 'boundary' => boundary, 'base_armor' => result.base_armor, 'current_armor' => result.current_armor, 'outcome' => result.outcome, 'armor_layers' => Armor.covering_layers(character, zone: zone, shield_applies: shield_applies) }
      entry['melee_adjustment'] = { 'input_total' => total, 'penalty' => penalty, 'initiative_index' => initiative_index } if penalty
      if attacker && initiative_index
        initiative = attacker.fetch('initiative_checks')[initiative_index]
        profile = WeaponDamage.profile(attacker, initiative, type)
        entry['weapon_damage_profile'] = profile if profile
      end
      entry['dice'] = dice.dup if dice
      entry['weapon_magic'] = weapon_magic if weapon_magic
      character.merge('attack_checks' => character.fetch('attack_checks', []) + [entry])
    end

    def self.roll_weapon_damage(character, index:, random: Random.new)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      raise Error.new('errors.invalid_damage_calculation') unless index.is_a?(Integer) && index >= 0 && index < attacks.length

      attack = attacks[index]
      profile = attack['weapon_damage_profile']
      unless %w[armor hit].include?(attack['outcome']) && profile && !attack.key?('weapon_damage_dice') && character.fetch('wounds', []).none? { |wound| wound['attack_index'] == index }
        raise Error.new('errors.invalid_damage_calculation')
      end
      dice = Array.new(profile['count']) { random.rand(1..profile['sides']) }
      raise Error.new('errors.invalid_damage_calculation') unless WeaponDamage.valid_roll?(profile, dice)

      updated = attack.merge('weapon_damage_dice' => dice)
      character.merge('attack_checks' => attacks.each_with_index.map { |current, i| i == index ? updated : current })
    end

    def self.choose_weapon_damage_rounding(character, index:, rounding:, edge: :unchanged)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      valid = index.is_a?(Integer) && index >= 0 && index < attacks.length && (rounding.nil? || ArmorDamage::ROUNDING.include?(rounding)) && [:unchanged, nil, 'dull'].include?(edge) && (edge != 'dull' || %w[hacking stabbing].include?(attacks[index]['type'])) && attacks[index].key?('weapon_damage_dice') && character.fetch('wounds', []).none? { |wound| wound['attack_index'] == index }
      raise Error.new('errors.invalid_damage_calculation') unless valid

      updated = attacks[index].reject { |key, _| key == 'weapon_damage_rounding' }
      updated['weapon_damage_rounding'] = rounding if rounding
      updated.delete('weapon_damage_edge') unless edge == :unchanged
      updated['weapon_damage_edge'] = edge if edge == 'dull'
      character.merge('attack_checks' => attacks.each_with_index.map { |current, i| i == index ? updated : current })
    end

    def self.choose_weapon_magic(character, index:, choice:)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      unless index.is_a?(Integer) && index >= 0 && index < attacks.length && (choice.nil? || WEAPON_MAGIC.include?(choice)) && character.fetch('wounds', []).none? { |entry| entry['attack_index'] == index }
        raise Error.new('errors.invalid_attack_check')
      end

      updated = choice ? attacks[index].merge('weapon_magic' => choice) : attacks[index].reject { |key, _| key == 'weapon_magic' }
      character.merge('attack_checks' => attacks.each_with_index.map { |entry, i| i == index ? updated : entry })
    end

    def self.undo_last(character)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      raise Error.new('errors.invalid_attack_check') if attacks.empty?
      raise Error.new('errors.invalid_damage_calculation') if attacks.last.key?('armor_integrity')
      if character.fetch('wounds', []).any? { |entry| entry['attack_index'] == attacks.length - 1 }
        raise Error.new('errors.undo_linked_wound_first')
      end
      last_time = character.dig('game_time', 'entries')&.last
      raise Error.new('errors.undo_time_first') if last_time && last_time['attack_count'] == attacks.length

      character.merge('attack_checks' => attacks[0...-1])
    end

    def self.valid_history?(entries)
      entries.is_a?(Array) && entries.all? do |entry|
        entry.is_a?(Hash) && entry.keys.all? { |key| key.is_a?(String) } && (entry.keys - %w[dice armor_layers weapon_magic melee_adjustment weapon_damage_profile weapon_damage_dice weapon_damage_rounding weapon_damage_edge armor_integrity]).sort == KEYS && ZONES.include?(entry['zone']) && TYPES.include?(entry['type']) && entry['total'].is_a?(Integer) && entry['natural'].is_a?(Integer) && (3..30).cover?(entry['natural']) && (!entry.key?('dice') || valid_dice?(entry['dice'], entry['natural'])) && (!entry.key?('melee_adjustment') || valid_melee_adjustment?(entry)) && (!entry.key?('weapon_damage_profile') || WeaponDamage.valid_profile?(entry['weapon_damage_profile'])) && (!entry.key?('weapon_damage_dice') || (entry.key?('weapon_damage_profile') && WeaponDamage.valid_roll?(entry['weapon_damage_profile'], entry['weapon_damage_dice']))) && (!entry.key?('weapon_damage_rounding') || (entry.key?('weapon_damage_dice') && ArmorDamage::ROUNDING.include?(entry['weapon_damage_rounding']))) && (!entry.key?('weapon_damage_edge') || (entry.key?('weapon_damage_dice') && entry['weapon_damage_edge'] == 'dull' && %w[hacking stabbing].include?(entry['type']))) && (!entry.key?('armor_integrity') || (%w[armor hit].include?(entry['outcome']) && ArmorIntegrity.valid_event?(entry['armor_integrity']) && entry['armor_layers'].is_a?(Array) && entry['armor_layers'].include?(entry['armor_integrity']['catalog_id']))) && (!entry.key?('weapon_magic') || WEAPON_MAGIC.include?(entry['weapon_magic'])) && (!entry.key?('armor_layers') || (entry['armor_layers'].is_a?(Array) && entry['armor_layers'].all? { |id| Armor.catalog.key?(id) })) && [true, false].include?(entry['shield_applies']) && [true, false, nil].include?(entry['natural_hit']) && (entry['natural'] == 30 || entry['natural_hit'].nil?) && (entry['boundary'].nil? || OUTCOMES.include?(entry['boundary'])) && OUTCOMES.include?(entry['outcome']) && %w[base_armor current_armor].all? { |key| entry[key].nil? || (entry[key].is_a?(Integer) && entry[key].positive?) } && valid_outcome?(entry)
      end
    end

    def self.valid_melee_adjustment?(entry)
      value = entry['melee_adjustment']
      value.is_a?(Hash) && value.keys.sort == %w[initiative_index input_total penalty] && value.values.all? { |item| item.is_a?(Integer) } && value['initiative_index'] >= 0 && value['penalty'] >= 0 && value['input_total'] - value['penalty'] == entry['total']
    rescue ArgumentError
      false
    end

    def self.valid_outcome?(entry)
      resolve(entry['base_armor'], entry['current_armor'], entry['total'], entry['natural'], entry['natural_hit'], entry['boundary']) == entry['outcome']
    rescue Error
      false
    end
  end
end
