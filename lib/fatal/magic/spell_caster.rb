# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 11 Defigere checks, MP cost/recovery, Chaos spell components, and spellcasting resolution.

require_relative '../core/dice_engine'
require_relative '../core/error'
require_relative '../core/rule_settings'
require_relative '../combat/armor'
require_relative '../combat/combat_rules'
require_relative '../combat/currency'
require_relative '../effects/effect'
require_relative '../life/occupation'
require_relative '../life/sexuality'
require_relative 'chaos_requirements'
require_relative 'random_magical_effects'
require_relative 'spell_book'

module Fatal
  # Chapter 11 spellcasting engine: Defigere, MP cost/recovery, chants/ingredients/rituals, and casting (pp. 498-509).
  module SpellCaster
    # Defigere per pound of metal (p. 500).
    DEFIGERE_PER_POUND = {
      'lead' => 13,
      'carbon_steel' => Rational(79, 10),
      'iron' => Rational(63, 10),
      'bronze' => Rational(9, 5),
      'gold' => Rational(7, 5),
      'copper' => Rational(21, 20),
      'silver' => 1
    }.freeze

    # Defigere spell failure percentile upper bounds (p. 500).
    DEFIGERE_FAILURE_TABLE = [
      [11, 0],
      [25, 1],
      [75, 2],
      [150, 4],
      [300, 8],
      [600, 16],
      [1200, 32],
      [2400, 64]
    ].map(&:freeze).freeze

    # MP cost per spell level 1..10 (p. 506).
    MP_COST_BY_LEVEL = {
      1 => 8, 2 => 16, 3 => 24, 4 => 32, 5 => 40,
      6 => 48, 7 => 56, 8 => 64, 9 => 270, 10 => 1800
    }.freeze

    # Astronomical/seasonal mana enhancements (%) (p. 503).
    MANA_TIMING_BONUS = {
      'horizon' => 10,
      'autumn_to_winter' => 50,
      'spring_to_summer' => 40,
      'other_season_transition' => 25
    }.freeze

    # Ephesia Grammata / Chaos chant character ranges derived from ChaosRequirements::SOUNDS (p. 502).
    EPHESIA_GRAMMATA = begin
                         low = 1
                         ChaosRequirements::SOUNDS.map do |high, sound|
                           entry = [(low..high), sound].freeze
                           low = high + 1
                           entry
                         end.freeze
                       end

    CastResult = Data.define(
      :spell_name, :level, :discipline, :mp_spent, :remaining_mp,
      :defigere_load, :defigere_failure_pct, :status,
      :damage_total, :heal_total, :timing_bonus_pct, :side_effect, :clock
    )

    def self.mp_cost(spell_level)
      MP_COST_BY_LEVEL[spell_level]
    end

    # Resolves MP cost, surfacing contradictions such as Demokritos' Table Gimmicks (p. 558: 16 MP vs p. 506 level 1: 8 MP).
    def self.mp_cost_for(spell, policy: nil)
      table_cost = mp_cost(spell['level'])
      spell_cost = spell['magic_points']
      if !spell_cost.nil? && !table_cost.nil? && spell_cost != table_cost
        return case policy
               when :spell_entry
                 { 'cost' => spell_cost, 'status' => 'resolved', 'table_cost' => table_cost, 'spell_cost' => spell_cost }.freeze
               when :level_table
                 { 'cost' => table_cost, 'status' => 'resolved', 'table_cost' => table_cost, 'spell_cost' => spell_cost }.freeze
               else
                 { 'cost' => nil, 'status' => 'conflict', 'table_cost' => table_cost, 'spell_cost' => spell_cost }.freeze
               end
      end

      cost = spell_cost || table_cost
      { 'cost' => cost, 'status' => cost.nil? ? 'unresolved' : 'resolved', 'table_cost' => table_cost, 'spell_cost' => spell_cost }.freeze
    end

    def self.mp_recovery_per_hour(occupation_id:, level:, sleeping: false)
      return 0 unless level.is_a?(Integer) && level >= 1

      case occupation_id.to_s
      when 'druid', 'hierophant' then level
      when 'mage', 'sorcerer' then (sleeping ? 3 : 2) * level
      else 0
      end
    end

    def self.defigere_for(metal_weights)
      total = Rational(0)
      metal_weights.each do |metal, pounds|
        wt = Rational(pounds.to_s)
        next if wt.zero?

        rate = DEFIGERE_PER_POUND[metal.to_s]
        return nil if rate.nil?

        total += rate * wt
      end
      total
    end

    def self.defigere_failure_percent(total_defigere)
      return nil if total_defigere.nil?
      return 0 if total_defigere < 11
      return 100 if total_defigere > 2400

      row = DEFIGERE_FAILURE_TABLE.find { |max_load, _| total_defigere <= max_load }
      row ? row.last : 100
    end

    # Estimates caster's carried/worn metallic defigere load using purse coins and catalog metal metadata (pp. 402, 456, 500).
    def self.character_defigere_details(character, rule_settings: Core::RuleSettings.default)
      coins_per_lb = rule_settings.coin_weight_policy == :eighth_ounce_128_per_lb ? Rational(128) : Rational(240)
      metals = Hash.new(Rational(0))
      unresolved_items = []
      unresolved_metals = []
      purse = character['purse']
      if purse.is_a?(Hash)
        metals['gold'] += Rational(purse.fetch('gp', 0)) / coins_per_lb
        electrum_lb = Rational(purse.fetch('ep', 0)) / coins_per_lb
        metals['gold'] += electrum_lb / 2
        metals['silver'] += electrum_lb / 2
        metals['silver'] += Rational(purse.fetch('sp', 0)) / coins_per_lb
        metals['copper'] += Rational(purse.fetch('cp', 0)) / coins_per_lb
        metals['bronze'] += Rational(purse.fetch('bp', 0)) / coins_per_lb
      end
      character.fetch('inventory', []).each do |item|
        cid = item['catalog_id'].to_s
        next if cid.empty?

        qty = item.fetch('quantity', 1)
        raw_weight = item['weight']
        armor = Armor.catalog[cid]
        if armor
          comp = armor['metal_composition']
          if comp.nil?
            unresolved_items << { 'catalog_id' => cid, 'reason' => 'missing_metadata' }.freeze
            next
          end
          case comp['status']
          when 'none'
            next
          when 'pure'
            if raw_weight.nil?
              unresolved_items << { 'catalog_id' => cid, 'reason' => 'missing_weight' }.freeze
              next
            end
            wt = Rational(raw_weight.to_s) * qty
            next unless wt.positive?

            metal_list = comp['metals'] || []
            if metal_list.length != 1
              unresolved_items << { 'catalog_id' => cid, 'reason' => 'ambiguous_metal' }.freeze
              next
            end
            metal = metal_list.first
            if DEFIGERE_PER_POUND.key?(metal)
              metals[metal] += wt
            else
              unresolved_metals << metal unless unresolved_metals.include?(metal)
              unresolved_items << { 'catalog_id' => cid, 'reason' => 'unknown_metal_rate', 'metal' => metal }.freeze
            end
          else
            unresolved_items << { 'catalog_id' => cid, 'reason' => comp['status'] || 'unresolved' }.freeze
          end
        else
          wt = raw_weight.nil? ? nil : Rational(raw_weight.to_s) * qty
          next if wt && !wt.positive?

          unresolved_items << { 'catalog_id' => cid, 'reason' => 'missing_metadata' }.freeze
        end
      end
      known_load = defigere_for(metals)
      resolved = unresolved_items.empty? && unresolved_metals.empty? && !known_load.nil?
      {
        'load' => resolved ? known_load : nil,
        'known_load' => known_load,
        'status' => resolved ? 'resolved' : 'unresolved',
        'unresolved_items' => unresolved_items.freeze,
        'unresolved_metals' => unresolved_metals.freeze
      }.freeze
    end

    def self.character_defigere(character, rule_settings: Core::RuleSettings.default)
      character_defigere_details(character, rule_settings: rule_settings)['load']
    end

    # Generates Chaos magic requirements (75% chant of 33-3d10 chars, 1d100/1d100 + 1d4 ingredients, 10%*level ritual) (pp. 502-503).
    def self.generate_chaos_requirements(spell_level:, dice_engine: Core::DiceEngine.new)
      chant = nil
      if dice_engine.roll('1d100').total <= 75
        len = [33 - dice_engine.roll('3d10').total, 1].max
        chant = Array.new(len) do
          ChaosRequirements.sound_for(dice_engine.roll('1d100').total)
        end.join
      end

      c1 = dice_engine.roll('1d100').total
      c2 = dice_engine.roll('1d100').total
      ingredients_needed = c2 <= c1 ? dice_engine.roll('1d4').total : 0

      ritual_required = dice_engine.roll('1d100').total <= (10 * spell_level)
      {
        'chant' => chant,
        'ingredients_count' => ingredients_needed,
        'ritual_required' => ritual_required,
        'source_page' => 502
      }.freeze
    end

    def self.cast(character:, spell_name:, current_mp:, dice_engine: Core::DiceEngine.new, world_clock: nil, timing: nil, substitute_ingredient: false, chant_altered_10pct: false, rule_settings: Core::RuleSettings.default, mp_cost_policy: nil)
      Rules.validate!(character)
      spell = SpellBook.catalog.find { |s| s['name'].casecmp?(spell_name.to_s) }
      raise Error.new('errors.invalid_spell') unless spell

      if spell['out_of_scope'] || (spell['adult'] && !Sexuality.adult?(character))
        return CastResult.new(
          spell_name: spell['name'], level: spell['level'], discipline: spell['discipline'],
          mp_spent: 0, remaining_mp: current_mp, defigere_load: nil, defigere_failure_pct: nil,
          status: 'blocked', damage_total: nil, heal_total: nil, timing_bonus_pct: nil,
          side_effect: nil, clock: world_clock
        )
      end

      cost_info = mp_cost_for(spell, policy: mp_cost_policy)
      if cost_info['status'] == 'conflict' || cost_info['cost'].nil?
        status = cost_info['status'] == 'conflict' ? 'mp_cost_conflict' : 'unresolved_mp_cost'
        return CastResult.new(
          spell_name: spell['name'], level: spell['level'], discipline: spell['discipline'],
          mp_spent: 0, remaining_mp: current_mp, defigere_load: nil, defigere_failure_pct: nil,
          status: status, damage_total: nil, heal_total: nil, timing_bonus_pct: nil,
          side_effect: nil, clock: world_clock
        )
      end

      cost = cost_info['cost']
      raise Error.new('errors.insufficient_magic_points') if current_mp.nil? || current_mp < cost

      if timing.nil?
        bonus_pct = 0
      elsif MANA_TIMING_BONUS.key?(timing.to_s)
        bonus_pct = MANA_TIMING_BONUS.fetch(timing.to_s)
      else
        return CastResult.new(
          spell_name: spell['name'], level: spell['level'], discipline: spell['discipline'],
          mp_spent: 0, remaining_mp: current_mp, defigere_load: nil, defigere_failure_pct: nil,
          status: 'unresolved_timing', damage_total: nil, heal_total: nil, timing_bonus_pct: nil,
          side_effect: nil, clock: world_clock
        )
      end

      defigere_val = character_defigere(character, rule_settings: rule_settings)
      if defigere_val.nil?
        return CastResult.new(
          spell_name: spell['name'], level: spell['level'], discipline: spell['discipline'],
          mp_spent: 0, remaining_mp: current_mp, defigere_load: nil, defigere_failure_pct: nil,
          status: 'unresolved_defigere', damage_total: nil, heal_total: nil, timing_bonus_pct: bonus_pct,
          side_effect: nil, clock: world_clock
        )
      end

      fail_pct = defigere_failure_percent(defigere_val)
      next_mp = current_mp - cost
      next_clock = advance_casting_clock(world_clock, spell['level'])

      if fail_pct.positive? && dice_engine.roll('1d100').total <= fail_pct
        return CastResult.new(
          spell_name: spell['name'], level: spell['level'], discipline: spell['discipline'],
          mp_spent: cost, remaining_mp: next_mp, defigere_load: defigere_val, defigere_failure_pct: fail_pct,
          status: 'defigere_fizzle', damage_total: nil, heal_total: nil, timing_bonus_pct: 0,
          side_effect: nil, clock: next_clock
        )
      end

      dmg = if spell['damage_dice']
              raw = dice_engine.roll(spell['damage_dice']).total
              bonus_pct.positive? ? (Rational(raw * (100 + bonus_pct), 100)).truncate : raw
            end
      heal = if spell['heal_dice']
               raw = dice_engine.roll(spell['heal_dice']).total
               bonus_pct.positive? ? (Rational(raw * (100 + bonus_pct), 100)).truncate : raw
             end

      side = (substitute_ingredient || chant_altered_10pct) ? RandomMagicalEffects.trigger(character: character, dice_engine: dice_engine) : nil

      CastResult.new(
        spell_name: spell['name'],
        level: spell['level'],
        discipline: spell['discipline'],
        mp_spent: cost,
        remaining_mp: next_mp,
        defigere_load: defigere_val,
        defigere_failure_pct: fail_pct,
        status: (dmg || heal) ? 'resolved' : 'aedile_resolution_required',
        damage_total: dmg,
        heal_total: heal,
        timing_bonus_pct: bonus_pct,
        side_effect: side,
        clock: next_clock
      )
    end

    def self.advance_casting_clock(world_clock, spell_level)
      return nil unless world_clock

      dur = Combat::CombatRules::ACTION_DURATIONS["cast_spell_#{spell_level}"]
      return world_clock unless dur

      if dur.key?('rounds')
        world_clock.advance(rounds: dur['rounds']).clock
      elsif dur.key?('minutes')
        world_clock.advance(minutes: dur['minutes']).clock
      elsif dur.key?('hours')
        world_clock.advance(hours: dur['hours']).clock
      elsif dur.key?('days')
        world_clock.advance(days: dur['days']).clock
      else
        world_clock
      end
    end
  end
end
