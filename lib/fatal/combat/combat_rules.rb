# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements pure Chapter 10 combat mechanics, physics, gore, fumbles, morale, and death stages.

require 'json'
require_relative '../core/dice_engine'
require_relative '../core/error'
require_relative '../core/skill_modifier'
require_relative '../effects/effect'
require_relative '../life/sexuality'
require_relative '../skills/skill_check'

module Fatal
  module Combat
    # Chapter 10 combat actions, smiting, charging, morale, falling, bashing, gore, fumbles, and death (pp. 470-497).
    module CombatRules
      GORE_DATA_PATH = File.expand_path('../../../data/graphic_gore.json', __dir__)

      # Action duration lookup (p. 471).
      ACTION_DURATIONS = {
        'attack_body' => { 'seconds' => 1.5, 'per_round' => 2 },
        'attack_bow' => { 'rounds' => 2 },
        'attack_crossbow' => { 'rounds' => 1 },
        'bandage_wounds' => { 'dice' => '2d10', 'unit' => 'rounds' },
        'cast_spell_1' => { 'seconds' => 1 },
        'cast_spell_2' => { 'rounds' => 1 },
        'cast_spell_3' => { 'rounds' => 2 },
        'cast_spell_4' => { 'rounds' => 4 },
        'cast_spell_5' => { 'minutes' => 1 },
        'cast_spell_6' => { 'minutes' => 30 },
        'cast_spell_7' => { 'hours' => 1 },
        'cast_spell_8' => { 'hours' => 12 },
        'cast_spell_9' => { 'days' => 1 },
        'cast_spell_10' => { 'days' => 7 },
        'dismount_horse' => { 'rounds' => 1 },
        'drink_potion' => { 'rounds' => 2 },
        'drop_item' => { 'seconds' => 0 },
        'drop_prone' => { 'seconds' => 1 },
        'extinguish_self' => { 'rounds' => 3 },
        'load_hand_crossbow' => { 'rounds' => 2 },
        'load_wheel_ratchet_crossbow' => { 'rounds' => 3 },
        'mount_horse' => { 'rounds' => 2 },
        'open_door_haste' => { 'seconds' => 1 },
        'retrieve_item' => { 'rounds' => 3 },
        'sheathe_sword' => { 'rounds' => 1 },
        'stand_up' => { 'rounds' => 1 },
        'turn_retreat' => { 'seconds' => 1 },
        'unsheathe_sword' => { 'seconds' => 1 }
      }.transform_values(&:freeze).freeze

      # Charging modifiers: speed -> { ca_percent, stabbing_damage_percent } (p. 477).
      CHARGING_TABLE = {
        'jog' => { 'ca_percent' => -15, 'stabbing_damage_percent' => 10 },
        'run' => { 'ca_percent' => -20, 'stabbing_damage_percent' => 20 },
        'sprint' => { 'ca_percent' => -40, 'stabbing_damage_percent' => 40 }
      }.transform_values(&:freeze).freeze

      # Smiting multiplier matrix: [weapon_size, attack_type] -> { creature_size => factor } (p. 477).
      SMITING_FACTORS = {
        %w[brawling brawling] => { 'small' => Rational(1, 10), 'medium' => Rational(1, 10), 'large' => Rational(1, 10) },
        %w[small hacking] => { 'small' => Rational(1, 10), 'medium' => nil, 'large' => nil },
        %w[small pounding] => { 'small' => Rational(1, 4), 'medium' => Rational(1, 10), 'large' => nil },
        %w[small stabbing] => { 'small' => Rational(1, 10), 'medium' => nil, 'large' => nil },
        %w[medium hacking] => { 'small' => Rational(1, 2), 'medium' => Rational(1, 4), 'large' => Rational(1, 10) },
        %w[medium pounding] => { 'small' => Rational(1, 1), 'medium' => Rational(1, 2), 'large' => Rational(1, 4) },
        %w[medium stabbing] => { 'small' => Rational(1, 4), 'medium' => Rational(1, 10), 'large' => nil },
        %w[large hacking] => { 'small' => Rational(1, 1), 'medium' => Rational(1, 2), 'large' => Rational(1, 4) },
        %w[large pounding] => { 'small' => Rational(2, 1), 'medium' => Rational(1, 1), 'large' => Rational(1, 2) },
        %w[large stabbing] => { 'small' => Rational(1, 2), 'medium' => Rational(1, 4), 'large' => Rational(1, 10) }
      }.transform_values(&:freeze).freeze

      # Drive morale check circumstances (p. 481).
      DRIVE_COMBAT_MODIFIERS = {
        'abandoned_by_companions' => -14,
        'leader_killed' => -13,
        'lp_halved' => -13,
        'most_powerful_ally_killed' => -13,
        'opponent_invisible' => -16,
        'outnumbered_3_to_1' => -10,
        'outnumbered_10_to_1' => -14
      }.freeze

      # Falling damage dice counts for 1..6+ seconds (terminal velocity at 6s, p. 482 PNG-verified).
      # Note: p. 482 body example states 8d20 for a human in error while the table states 8d8.
      FALLING_DAMAGE_GROUPS = {
        'Anakim' => 'd10',
        'Bugbear' => 'd10',
        'Troll' => 'd10',
        'Elf' => 'd6',
        'Kobold' => 'd6',
        'Dwarf' => 'd8',
        'Human' => 'd8',
        'Ogre' => 'd12'
      }.freeze

      # Wood Bashing physics per inch of thickness (p. 483).
      BASHING_WOODS = {
        'ash' => { 'damage_th' => 600, 'bash_th' => 800, 'ip' => 28 },
        'beech' => { 'damage_th' => 656, 'bash_th' => 875, 'ip' => 31 },
        'cherry' => { 'damage_th' => 581, 'bash_th' => 775, 'ip' => 27 },
        'maple_hard' => { 'damage_th' => 637, 'bash_th' => 850, 'ip' => 30 },
        'oak_white' => { 'damage_th' => 675, 'bash_th' => 900, 'ip' => 32 },
        'pine' => { 'damage_th' => 450, 'bash_th' => 600, 'ip' => 21 },
        'spruce' => { 'damage_th' => 412, 'bash_th' => 550, 'ip' => 19 },
        'sycamore' => { 'damage_th' => 562, 'bash_th' => 750, 'ip' => 26 },
        'walnut' => { 'damage_th' => 600, 'bash_th' => 800, 'ip' => 28 }
      }.transform_values(&:freeze).freeze

      FUMBLES_TABLE = [
        [(1..1), 'punished_by_the_gods'],
        [(2..17), 'over_extension'],
        [(18..33), 'under_extension'],
        [(34..49), 'loss_of_grip'],
        [(50..65), 'loss_of_balance'],
        [(66..84), 'environmental_cause'],
        [(85..100), 'armor_anomaly']
      ].freeze

      SEVERITY_BY_TYPE = {
        'hacking' => 'dismemberment',
        'stabbing' => 'impaling',
        'pounding' => 'mangling'
      }.freeze

      GoreResolution = Data.define(:eligible, :table_key, :roll, :sp_bonus, :total, :row, :adult_gated, :instant_death, :effect_text)

      def self.graphic_gore_catalog
        @graphic_gore_catalog ||= JSON.parse(File.read(GORE_DATA_PATH, encoding: 'UTF-8')).freeze
      end

      def self.surprise_bonus(dice_engine: Core::DiceEngine.new)
        dice_engine.roll('3d10')
      end

      # Reaction Speed TH 17 check to switch target/intention mid-round (p. 472).
      def self.change_intention_check(character:, dice_engine: Core::DiceEngine.new)
        rs = Rules.adjusted_abilities(character).fetch('Dexterity').fetch('Reaction Speed')
        mod = SkillModifier.for(rs)
        return { 'roll' => nil, 'modifier' => nil, 'total' => nil, 'threshold' => 17, 'passed' => nil, 'status' => 'unresolved', 'source_page' => 472 }.freeze if mod.nil?

        roll = dice_engine.roll('3d10')
        { 'roll' => roll.total, 'modifier' => mod, 'total' => roll.total + mod, 'threshold' => 17, 'passed' => (roll.total + mod) >= 17, 'source_page' => 472 }.freeze
      end

      # Damaged foe with >= 20% cumulative LP loss in current combat must exceed 1d100 > loss% (pp. 476-477).
      def self.flinch_check(cumulative_lp_lost_pct:, dice_engine: Core::DiceEngine.new)
        return nil unless finite_number?(cumulative_lp_lost_pct) && cumulative_lp_lost_pct >= 0
        return { 'required' => false, 'passed' => true, 'roll' => nil, 'threshold' => cumulative_lp_lost_pct } if cumulative_lp_lost_pct < 20

        roll = dice_engine.roll('1d100').total
        { 'required' => true, 'passed' => roll > cumulative_lp_lost_pct, 'roll' => roll, 'threshold' => cumulative_lp_lost_pct, 'source_page' => 476 }.freeze
      end

      def self.charging_modifiers(speed)
        CHARGING_TABLE[speed.to_s]
      end

      # Smiting knockdown check (p. 477).
      def self.smiting_check(weapon_size:, attack_type:, creature_size:, lp_damage:, potential_lp:, dice_engine: Core::DiceEngine.new)
        return nil unless finite_positive?(potential_lp) && finite_number?(lp_damage) && lp_damage >= 0

        factor = SMITING_FACTORS[[weapon_size.to_s, attack_type.to_s]]&.fetch(creature_size.to_s, nil)
        return { 'possible' => false, 'smote' => false, 'threshold' => nil, 'roll' => nil, 'source_page' => 477 } unless factor

        base_pct = Rational(lp_damage.to_s) * 100 / Rational(potential_lp.to_s)
        scaled = base_pct * factor
        if scaled > 100
          return { 'possible' => true, 'auto' => true, 'smote' => true, 'threshold' => 0, 'roll' => nil, 'source_page' => 477 }
        end

        th = 100 - scaled
        roll = dice_engine.roll('1d100').total
        { 'possible' => true, 'auto' => false, 'smote' => roll >= th, 'threshold' => th, 'roll' => roll, 'source_page' => 477 }.freeze
      end

      # Drive check to remain in combat; rolling <= adjusted Drive stays, > flees (p. 481; equality stays per Aedile ruling).
      def self.morale_check(character:, circumstances: [], dice_engine: Core::DiceEngine.new)
        drive = Rules.adjusted_abilities(character).fetch('Wisdom').fetch('Drive')
        return { 'drive' => nil, 'penalty' => nil, 'target' => nil, 'roll' => nil, 'stays' => nil, 'status' => 'unresolved', 'source_page' => 481 }.freeze if drive.nil?

        unknown = circumstances.map(&:to_s).reject { |c| DRIVE_COMBAT_MODIFIERS.key?(c) }
        raise Error.new('errors.invalid_encounter') unless unknown.empty?

        penalty = circumstances.sum { |c| DRIVE_COMBAT_MODIFIERS.fetch(c.to_s) }
        target = drive + penalty
        roll = dice_engine.roll('3d10').total
        {
          'drive' => drive,
          'penalty' => penalty,
          'target' => target,
          'roll' => roll,
          'stays' => roll <= target,
          'source_page' => 481
        }.freeze
      end

      # Suffocation/drowning tick: 1 subdual LP loss every other round + 1d6 Strength loss per round (p. 481).
      def self.suffocation_round(round_number:, dice_engine: Core::DiceEngine.new)
        raise Error.new('errors.invalid_encounter') unless round_number.is_a?(Integer) && round_number.positive?

        str_loss = dice_engine.roll('1d6').total
        subdual_lp_loss = round_number.even? ? 1 : 0
        { 'round' => round_number, 'subdual_lp_loss' => subdual_lp_loss, 'strength_loss' => str_loss, 'source_page' => 481 }.freeze
      end

      def self.falling_damage(race:, seconds:, dice_engine: Core::DiceEngine.new, rule_settings: Core::RuleSettings.default)
        return nil unless race.is_a?(String) && seconds.is_a?(Integer) && seconds >= 1

        family = race.split(',').first
        die = FALLING_DAMAGE_GROUPS[family]
        return nil unless die

        dice_count = [seconds + 2, 8].min
        expr = if family == 'Human' && seconds >= 6 && rule_settings.falling_human_terminal == :example_8d20
                 '8d20'
               else
                 "#{dice_count}#{die}"
               end
        roll_res = dice_engine.roll(expr)
        { 'expression' => expr, 'total' => roll_res.total, 'rolls' => roll_res.rolls.map(&:value), 'seconds' => seconds, 'source_page' => 482 }.freeze
      end

      # Bashing door physics: Newtons = weight * sprint_speed * 0.046 (p. 483).
      def self.bash_door(weight_lbs:, sprint_speed:, wood:, thickness_inches:, barred: false, buttressed: false, hinges_on_basher_side: false, dice_engine: Core::DiceEngine.new)
        spec = BASHING_WOODS[wood.to_s]
        return nil unless spec && finite_number?(weight_lbs) && weight_lbs >= 0 && finite_number?(sprint_speed) && sprint_speed >= 0 && finite_positive?(thickness_inches)

        newtons = Rational(weight_lbs.to_s) * Rational(sprint_speed.to_s) * Rational(46, 1000)
        scale = Rational(1) + (barred ? Rational(1, 2) : 0) + (buttressed ? Rational(1, 2) : 0) + (hinges_on_basher_side ? Rational(1, 4) : 0)
        thickness = Rational(thickness_inches.to_s)
        bash_th = spec['bash_th'] * thickness * scale
        dmg_th = spec['damage_th'] * thickness
        ip_capacity = spec['ip'] * thickness

        if newtons >= bash_th * 2
          outcome = 'shattered'
          ip_damage = ip_capacity
        elsif newtons >= bash_th * Rational(3, 2)
          outcome = 'hinges_broken'
          ip_damage = ip_capacity
        elsif newtons >= bash_th
          outcome = 'opened'
          ip_damage = Rational(0)
        elsif newtons >= dmg_th
          outcome = 'chipped'
          ip_damage = newtons / 100
        else
          outcome = 'no_effect'
          ip_damage = Rational(0)
        end

        self_injury = false
        shoulder_hours = 0
        if %w[chipped no_effect].include?(outcome) && dice_engine.roll('1d100').total <= 25
          self_injury = true
          shoulder_hours = dice_engine.roll('2d10').total
        end

        {
          'newtons' => newtons.round(2),
          'bash_th' => bash_th,
          'damage_th' => dmg_th,
          'outcome' => outcome,
          'ip_damage' => ip_damage.round(2),
          'self_injury' => self_injury,
          'lp_loss_percent' => self_injury ? 10 : 0,
          'injured_shoulder_hours' => shoulder_hours,
          'source_page' => 483
        }.freeze
      end

      def self.home_advantage_effects
        [
          Effects::Effect.new(
            id: 'home_advantage_init', name: 'Home Advantage Initiative', source_type: :environment,
            target: 'combat.initiative', operation: :add, value: 5, source_page: 484
          ),
          Effects::Effect.new(
            id: 'home_advantage_attack', name: 'Home Advantage Attack', source_type: :environment,
            target: 'combat.attack', operation: :add, value: 2, source_page: 484
          )
        ].freeze
      end

      # Called shot CA penalty = (100 - truncated_pct) / 5 (p. 484 example: 7/108 -> 6%, (100-6)/5 = 18).
      def self.called_shot_penalty(attacker_height_inches:, target_size_inches:)
        return nil unless finite_positive?(attacker_height_inches) && finite_positive?(target_size_inches)

        pct = (Rational(target_size_inches.to_s) * 100 / Rational(attacker_height_inches.to_s)).truncate
        pct = [pct, 100].min
        (100 - pct) / 5
      end

      def self.graphic_gore_eligible?(natural:, attack_total:, defender_ca:)
        natural.is_a?(Integer) && natural >= 25 && attack_total.is_a?(Integer) && defender_ca.is_a?(Integer) && attack_total >= defender_ca + 3
      end

      def self.adult_character?(character)
        Sexuality.adult?(character)
      end

      # Resolves Graphic Gore table with 3d10 + Dismemberment/Impaling/Mangling SP and strict adult gate (pp. 485-493).
      def self.resolve_graphic_gore(character:, part:, attack_type:, dice_engine: Core::DiceEngine.new, attacker: nil)
        adult = Sexuality.adult?(character)
        gender = character['gender']
        normalized_part = case part.to_s
                          when /\A(?:left|right)_(foot|lower_leg|upper_leg|hand|lower_arm|upper_arm)\z/ then Regexp.last_match(1)
                          when 'head_face' then 'head'
                          when 'groin'
                            return nil unless %w[Male Female].include?(gender)

                            gender == 'Female' ? 'groin_female' : 'groin_male'
                          else
                            part.to_s
                          end

        key = "#{attack_type}_#{normalized_part}"
        table = graphic_gore_catalog[key]
        return nil unless table

        if table['adult'] && !adult
          return GoreResolution.new(
            eligible: true, table_key: key, roll: nil, sp_bonus: 0, total: nil,
            row: nil, adult_gated: true, instant_death: false, effect_text: 'adult_gated'
          )
        end

        sev_skill = SEVERITY_BY_TYPE[attack_type.to_s]
        sp_bonus = attacker && sev_skill ? SkillCheck.damage_severity_bonus(attacker, sev_skill) : 0
        if sp_bonus.nil?
          return GoreResolution.new(
            eligible: true, table_key: key, roll: nil, sp_bonus: nil, total: nil,
            row: nil, adult_gated: false, instant_death: false, effect_text: nil
          )
        end

        roll_val = nil
        total = nil
        row = nil
        10.times do
          roll_val = dice_engine.roll('3d10').total
          total = roll_val + sp_bonus
          row = table['rows'].find { |r| total >= r['min'] && total <= r['max'] }
          break unless row && row['adult'] && !adult
          # Upper torso row <9 / <10 (breast trauma) must reroll if target is male or underage.
          row = nil
        end

        if normalized_part == 'upper_torso' && row && row['effect'].include?('If the foe is male, then reroll.')
          row = nil
          if gender == 'Male'
            10.times do
              roll_val = dice_engine.roll('3d10').total
              total = roll_val + sp_bonus
              candidate = table['rows'].find { |r| total >= r['min'] && total <= r['max'] }
              if candidate && !(candidate['adult'] && !adult) && !candidate['effect'].include?('If the foe is male, then reroll.')
                row = candidate
                break
              end
            end
          elsif gender != 'Female'
            row = nil
          end
        end

        GoreResolution.new(
          eligible: true,
          table_key: key,
          roll: roll_val,
          sp_bonus: sp_bonus,
          total: total,
          row: row,
          adult_gated: row ? (row['adult'] && !adult) : false,
          instant_death: row ? row['instant_death'] : false,
          effect_text: row ? row['effect'] : nil
        )
      end

      def self.resolve_fumble(roll_1d100)
        return nil unless roll_1d100.is_a?(Integer) && (1..100).cover?(roll_1d100)

        entry = FUMBLES_TABLE.find { |range, _| range.cover?(roll_1d100) }
        { 'roll' => roll_1d100, 'cause' => entry.last, 'source_page' => 494 }.freeze
      end

      # Post-mortem decomposition stages (p. 497).
      def self.decomposition_stage(hours_dead)
        return nil unless finite_number?(hours_dead) && hours_dead >= 0

        days = Rational(hours_dead.to_s) / 24
        if days < 2
          'initial_decay'
        elsif days < 14
          'putrefaction'
        elsif days < 20
          'black_putrefaction'
        elsif days <= 60
          'butyric_fermentation'
        else
          'dry_decay'
        end
      end

      def self.finite_number?(value)
        value.is_a?(Numeric) && !value.is_a?(Complex) && value.finite?
      end

      def self.finite_positive?(value)
        finite_number?(value) && value.positive?
      end
    end
  end
end
