# frozen_string_literal: true
# pattern: Functional Core
# Reason: Records dice and choices while deriving initiative from the current character.

module Fatal
  # Corebook initiative and character-sheet reach discrepancy (pp. 46, 472; sheet p. 838).
  class Initiative
    KINDS = %w[unarmed melee missile].freeze
    MODES = %w[individual group].freeze
    REACH_RULES = %w[corebook sheet].freeze
    KEYS = %w[attack_kind delivery_penalty first_attack mode reach reach_rule roll sprint_percent].freeze

    def self.valid?(entries)
      entries.is_a?(Array) && entries.all? do |entry|
        entry.is_a?(Hash) && entry.keys.all? { |key| key.is_a?(String) } && (entry.keys - %w[weapon_id melee_parameters melee_weapon_id]).sort == KEYS && entry['roll'].is_a?(Integer) && (1..100).cover?(entry['roll']) && MODES.include?(entry['mode']) && KINDS.include?(entry['attack_kind']) && [true, false].include?(entry['first_attack']) && (entry['delivery_penalty'].nil? || entry['delivery_penalty'].is_a?(Integer)) && (!entry.key?('melee_parameters') || MeleeDelivery.valid?(entry['melee_parameters'])) && (!entry.key?('weapon_id') || (entry['weapon_id'].is_a?(String) && WeaponTraining.missile_catalog.key?(entry['weapon_id']))) && (!entry.key?('melee_weapon_id') || (entry['melee_weapon_id'].is_a?(String) && WeaponTraining.melee_catalog.key?(entry['melee_weapon_id']) && entry.key?('melee_parameters'))) && (entry['sprint_percent'].nil? || (entry['sprint_percent'].is_a?(Integer) && (0..100).cover?(entry['sprint_percent']))) && (entry['reach'].nil? || (entry['reach'].is_a?(Integer) && entry['reach'] >= 0)) && (entry['reach_rule'].nil? || REACH_RULES.include?(entry['reach_rule']))
      end
    end

    def self.record(character, mode:, attack_kind:, first_attack:, delivery_penalty:, sprint_percent:, reach_rule:, reach:, weapon_id: nil, melee_parameters: nil, melee_weapon_id: nil, random: Random.new)
      Rules.validate!(character)
      entry = { 'roll' => 1, 'mode' => mode, 'attack_kind' => attack_kind, 'first_attack' => first_attack, 'delivery_penalty' => delivery_penalty, 'sprint_percent' => sprint_percent, 'reach_rule' => reach_rule, 'reach' => reach }
      entry['weapon_id'] = weapon_id unless weapon_id.nil?
      entry['melee_parameters'] = melee_parameters.dup unless melee_parameters.nil?
      entry['melee_weapon_id'] = melee_weapon_id unless melee_weapon_id.nil?
      raise Error.new('errors.invalid_initiative') unless valid?([entry]) && catalog_choice_valid?(entry)
      entry['roll'] = random.rand(1..100)
      raise Error.new('errors.invalid_initiative') unless valid?([entry])

      character.merge('initiative_checks' => character.fetch('initiative_checks', []) + [entry])
    end

    def self.undo(character)
      Rules.validate!(character)
      entries = character.fetch('initiative_checks', [])
      raise Error.new('errors.invalid_initiative') if entries.empty?

      character.merge('initiative_checks' => entries[0...-1])
    end

    def self.revise(character, index:, mode:, attack_kind:, first_attack:, delivery_penalty:, sprint_percent:, reach_rule:, reach:, weapon_id: :unchanged, melee_parameters: :unchanged, melee_weapon_id: :unchanged)
      Rules.validate!(character)
      entries = character.fetch('initiative_checks', [])
      raise Error.new('errors.invalid_initiative') unless index.is_a?(Integer) && index >= 0 && index < entries.length
      weapon_id = entries[index]['weapon_id'] if weapon_id == :unchanged
      melee_parameters = entries[index]['melee_parameters'] if melee_parameters == :unchanged
      melee_weapon_id = entries[index]['melee_weapon_id'] if melee_weapon_id == :unchanged

      entry = { 'roll' => entries[index]['roll'], 'mode' => mode, 'attack_kind' => attack_kind, 'first_attack' => first_attack, 'delivery_penalty' => delivery_penalty, 'sprint_percent' => sprint_percent, 'reach_rule' => reach_rule, 'reach' => reach }
      entry['weapon_id'] = weapon_id unless weapon_id.nil?
      entry['melee_parameters'] = melee_parameters.dup unless melee_parameters.nil?
      entry['melee_weapon_id'] = melee_weapon_id unless melee_weapon_id.nil?
      raise Error.new('errors.invalid_initiative') unless valid?([entry]) && catalog_choice_valid?(entry)

      character.merge('initiative_checks' => entries.each_with_index.map { |current, i| i == index ? entry : current })
    end

    # Catalog measurements and fulcrum constraints (pp. 435-437).
    def self.catalog_choice_valid?(entry)
      return true unless entry['melee_weapon_id']
      return false unless entry['attack_kind'] == 'melee'

      weapon = WeaponTraining.melee_catalog.fetch(entry['melee_weapon_id'])
      input = entry.fetch('melee_parameters')
      return false unless input['weapon_class'] == weapon['attack_type'] && input['weight_hundredths'] == Rational(weapon['weight'].to_s) * 100 && size_allowed?(weapon.fetch('size_inches_rule'), input['size_inches'])
      return true unless input['motion'] == 'swing'

      distribution = weapon['swing_distribution_percent']
      range = weapon['swing_fulcrum_range']
      (distribution.nil? || input['distribution_percent'].nil? || input['distribution_percent'] == distribution) && (range.nil? || input['fulcrum'].nil? || (range[0]..range[1]).cover?(input['fulcrum']))
    end

    def self.size_allowed?(rule, size)
      case rule
      when /\A(\d+)-(\d+)\z/ then (Regexp.last_match(1).to_i..Regexp.last_match(2).to_i).cover?(size)
      when /\A>(\d+)\z/ then size > Regexp.last_match(1).to_i
      when /\A<(\d+)\z/ then size < Regexp.last_match(1).to_i
      when /\A\d+(?:\+\d+)*\z/ then size == rule.split('+').sum(&:to_i)
      else false
      end
    end

    def self.melee_result(domain, entry)
      return nil unless entry['attack_kind'] == 'melee' && entry['melee_parameters']

      MeleeDelivery.calculate(entry['melee_parameters'], strength: domain.abilities.score('Physique', 'Strength'), agility: domain.abilities.effective_agility, height_inches: domain.anatomy.current_body.fetch('height_inches'))
    end

    def self.result(character, entry)
      return { 'total' => entry['roll'], 'reaction' => nil, 'breadth' => nil, 'reach' => nil, 'delivery' => nil, 'movement' => nil } if entry['mode'] == 'group'

      domain = Rules.domain_for(character)
      reaction = domain.combat.reaction_initiative_modifier
      melee = entry['attack_kind'] == 'melee'
      breadth = melee && entry['first_attack'] ? domain.anatomy.breadth : 0
      delivery = if entry['attack_kind'] == 'unarmed'
                   0
                 elsif !entry['delivery_penalty'].nil?
                   entry['delivery_penalty']
                 elsif melee && entry['melee_parameters']
                   melee_result(domain, entry)&.delivery
                 elsif entry['attack_kind'] == 'missile' && entry['weapon_id']
                   WeaponTraining.missile_catalog.fetch(entry['weapon_id']).fetch('delivery_penalty')
                 end
      movement = entry['sprint_percent'] && (entry['sprint_percent'] / 10) * 10
      reach = if !melee || entry['reach_rule'] == 'corebook'
                0
              elsif entry['reach_rule'] == 'sheet'
                entry['reach']
              end
      total = entry['roll'] + reaction + breadth + reach - delivery - movement if [reaction, breadth, reach, delivery, movement].none?(&:nil?)
      { 'total' => total, 'reaction' => reaction, 'breadth' => breadth, 'reach' => reach, 'delivery' => delivery, 'movement' => movement }
    end
  end
end
