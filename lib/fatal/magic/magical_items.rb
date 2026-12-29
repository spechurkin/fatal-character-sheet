# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 13 magical item tables, generation, and Ch. 11 stacking/precedence effect resolution purely.

require 'json'
require_relative '../core/dice_engine'
require_relative '../effects/effect'
require_relative '../combat/combat_rules'

module Fatal
  # Chapter 13 magical items and Ch. 11 pp. 504-505 conflict/precedence rules (pp. 705-763).
  module MagicalItems
    DATA_PATH = File.expand_path('../../../data/magical_items.json', __dir__)

    GeneratedItem = Data.define(:category, :extraordinary, :rarity, :effects, :rarity_erratum)

    def self.data
      @data ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).freeze
    end

    def self.categories
      data.fetch('categories')
    end

    def self.ordinary_effects
      data.fetch('ordinary_effects')
    end

    def self.named_items
      data.fetch('named_items')
    end

    def self.roll_category(dice_engine: Core::DiceEngine.new)
      r = dice_engine.roll('1d1000').total
      categories.find { |c| r >= c['min'] && r <= c['max'] }
    end

    # Note: p. 706 text states 1d1000 before a 3-30 (3d10) rarity table.
    def self.roll_rarity(dice_engine: Core::DiceEngine.new)
      r = dice_engine.roll('3d10').total
      data.fetch('rarity_table').find { |row| r >= row['min'] && r <= row['max'] }
    end

    def self.roll_ordinary_effect(dice_engine: Core::DiceEngine.new, adult: false, exclude_rolls: [])
      25.times do
        r = dice_engine.roll('1d1000').total
        next if r == 990 # Omitted in Corebook between 989 and 991-995
        next if exclude_rolls.include?(r)

        row = ordinary_effects.find { |e| r >= e['min'] && r <= e['max'] }
        next unless row
        next if row['out_of_scope'] || (row['adult'] && !adult)

        return row
      end
      nil
    end

    def self.generate(dice_engine: Core::DiceEngine.new, character: nil)
      adult = character.nil? ? false : Combat::CombatRules.adult_character?(character)
      cat = roll_category(dice_engine: dice_engine)
      if cat && cat['extraordinary']
        return GeneratedItem.new(
          category: cat['category'],
          extraordinary: true,
          rarity: 'extraordinary',
          effects: [].freeze,
          rarity_erratum: data['rarity_erratum']
        )
      end

      rar = roll_rarity(dice_engine: dice_engine)
      if rar && rar['rarity'] == 'extraordinary'
        return GeneratedItem.new(
          category: cat&.fetch('category'),
          extraordinary: true,
          rarity: 'extraordinary',
          effects: [].freeze,
          rarity_erratum: data['rarity_erratum']
        )
      end

      count = rar ? rar.fetch('effect_count', 1) : 1
      picked = []
      used_mins = []
      count.times do
        eff = roll_ordinary_effect(dice_engine: dice_engine, adult: adult, exclude_rolls: used_mins)
        next unless eff

        picked << eff
        used_mins.concat((eff['min']..eff['max']).to_a)
      end

      GeneratedItem.new(
        category: cat&.fetch('category'),
        extraordinary: false,
        rarity: 'ordinary',
        effects: picked.freeze,
        rarity_erratum: data['rarity_erratum']
      )
    end

    # Resolves pp. 504-505 Multiple Magical Effects conflicts (ConflictEntry or Hash); ties negate both effects.
    ConflictEntry = Data.define(:effect, :conflict_group, :polarity, :spell_level, :caster_level, :ap)

    def self.resolve_conflicts(entries)
      normalized = entries.map do |item|
        if item.is_a?(ConflictEntry)
          item
        elsif item.is_a?(Hash)
          ConflictEntry.new(
            effect: item.fetch(:effect),
            conflict_group: item[:conflict_group],
            polarity: item[:polarity],
            spell_level: item.fetch(:spell_level, 0),
            caster_level: item.fetch(:caster_level, 0),
            ap: item.fetch(:ap, 0)
          )
        else
          ConflictEntry.new(effect: item, conflict_group: nil, polarity: nil, spell_level: 0, caster_level: 0, ap: 0)
        end
      end

      grouped = normalized.group_by(&:conflict_group)
      resolved = []

      grouped.each do |group, list|
        if group.nil?
          resolved.concat(list.map(&:effect))
          next
        end

        polarities = list.map(&:polarity).uniq
        if polarities.size <= 1
          resolved.concat(list.map(&:effect))
          next
        end

        ranked = list.sort_by { |e| [-e.spell_level, -e.caster_level, -e.ap] }
        top = ranked.first
        top_rank = [top.spell_level, top.caster_level, top.ap]
        top_pol = top.polarity
        tied_opposing = ranked.any? { |e| e.polarity != top_pol && [e.spell_level, e.caster_level, e.ap] == top_rank }

        next if tied_opposing # Exact tie causes mutual negation (p. 505)

        resolved.concat(ranked.select { |e| e.polarity == top_pol }.map(&:effect))
      end

      resolved.freeze
    end
  end
end
