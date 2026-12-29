# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Appendix 3 Random Magical Effects rolling, safety gating, and structured effect extraction purely.

require 'json'
require_relative '../core/dice_engine'
require_relative '../effects/effect'
require_relative '../combat/combat_rules'

module Fatal
  # Appendix 3 Random Magical Effects (pp. 847-886).
  module RandomMagicalEffects
    DATA_PATH = File.expand_path('../../../data/random_magical_effects.json', __dir__)

    Result = Data.define(:id, :page, :text, :adult_gated, :out_of_scope, :blocked, :effect, :duration_roll)

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).freeze
    end

    # Uniform 1..2000 roll: 1d1000 + (1d10 <= 5 ? 0 : 1000) (p. 847 footnote 1).
    def self.roll_uniform_id(dice_engine: Core::DiceEngine.new)
      base = dice_engine.roll('1d1000').total
      half = dice_engine.roll('1d10').total
      half <= 5 ? base : base + 1000
    end

    def self.lookup(id)
      catalog[id.to_s]
    end

    # Triggers a random magical effect respecting adult & out_of_scope safety gates (pp. 847-886).
    def self.trigger(character: nil, dice_engine: Core::DiceEngine.new, id: nil)
      adult = character.nil? ? false : Combat::CombatRules.adult_character?(character)
      chosen = nil

      if id
        entry = lookup(id)
        return nil unless entry
        if entry['out_of_scope'] || (entry['adult'] && !adult)
          return Result.new(
            id: entry['id'], page: entry['page'], text: nil,
            adult_gated: entry['adult'] && !adult, out_of_scope: entry['out_of_scope'],
            blocked: true, effect: nil, duration_roll: nil
          )
        end
        chosen = entry
      else
        25.times do
          cand = lookup(roll_uniform_id(dice_engine: dice_engine))
          next unless cand
          next if cand['out_of_scope'] || (cand['adult'] && !adult)

          chosen = cand
          break
        end
        return nil unless chosen
      end

      effect, dur = parse_effect(chosen, dice_engine: dice_engine)
      Result.new(
        id: chosen['id'],
        page: chosen['page'],
        text: chosen['text'],
        adult_gated: false,
        out_of_scope: false,
        blocked: false,
        effect: effect,
        duration_roll: dur
      )
    end

    def self.parse_effect(entry, dice_engine:)
      txt = entry['text'].to_s
      if (m = txt.match(/acquire\s+([+-])\s*(\d+)\s+(CA|SP in their weapon)\s+for\s+3d10\s+(seconds|rounds|minutes|hours|days|weeks|months)/i))
        sign = m[1] == '-' ? -1 : 1
        mag = sign * m[2].to_i
        target = m[3].upcase == 'CA' ? 'combat.ca' : 'skill.weapon_specific'
        dur_val = dice_engine.roll('3d10').total
        unit = m[4].downcase
        dur_rounds = case unit
                     when 'seconds' then [dur_val / 3, 1].max
                     when 'rounds' then dur_val
                     when 'minutes' then dur_val * 20
                     when 'hours' then dur_val * 1200
                     when 'days' then dur_val * 28_800
                     when 'weeks' then dur_val * 201_600
                     else dur_val * 864_000
                     end
        eff = Effects::Effect.new(
          id: "rme_#{entry['id']}",
          name: "RME ##{entry['id']}",
          source_type: :spell,
          target: target,
          operation: :add,
          value: mag,
          duration_rounds: dur_rounds,
          source_page: entry['page']
        )
        return [eff, "#{dur_val} #{unit}"]
      end
      [nil, nil]
    end
  end
end
