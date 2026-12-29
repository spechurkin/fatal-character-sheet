# frozen_string_literal: true
# pattern: Functional Core
# Reason: Orchestrates multi-participant F.A.T.A.L. encounters immutably using existing combat rules.

require_relative 'initiative'
require_relative 'attack_check'
require_relative 'armor_damage'
require_relative 'combat_rules'
require_relative 'economy'
require_relative 'wounds'
require_relative '../time/world_clock'

module Fatal
  module Combat
    # Multi-participant combat tracker coordinating initiative, turns, effects, and attack resolution (pp. 471-481).
    class CombatTracker
      ROLES = %i[pc npc ally enemy].freeze
      Combatant = Data.define(:id, :name, :role, :character, :initiative, :effects, :acted)
      AttackResolution = Data.define(
        :attacker_id, :defender_id, :zone, :type, :natural, :total,
        :base_armor, :current_armor, :outcome, :raw_damage, :final_damage,
        :armor_status, :wound_applied, :defender_status
      )

      attr_reader :round, :turn_index, :clock, :combatants, :events

      def initialize(round: 1, turn_index: 0, clock: Time::WorldClock.new, combatants: [], events: [])
        raise Error.new('errors.invalid_encounter') unless round.is_a?(Integer) && round.positive? && turn_index.is_a?(Integer) && turn_index >= 0
        raise Error.new('errors.invalid_encounter') unless clock.is_a?(Time::WorldClock) && combatants.is_a?(Array) && events.is_a?(Array)
        raise Error.new('errors.invalid_encounter') if combatants.empty? ? turn_index.positive? : turn_index >= combatants.length

        @round = round
        @turn_index = turn_index
        @clock = clock
        @combatants = combatants.freeze
        @events = events.freeze
      end

      def add_combatant(id:, character:, role: :pc, initiative: nil, effects: [], name: nil)
        role_sym = role.is_a?(String) ? role.to_sym : role
        unless id.is_a?(String) && !id.strip.empty? && ROLES.include?(role_sym) &&
               (initiative.nil? || initiative.is_a?(Integer)) && effects.is_a?(Array)
          raise Error.new('errors.invalid_encounter')
        end
        raise Error.new('errors.invalid_encounter') if @combatants.any? { |c| c.id == id }

        domain = Domain::Character.from(character)
        display_name = name || (domain.name.empty? ? id : domain.name)
        entry = Combatant.new(
          id: id.freeze,
          name: display_name.freeze,
          role: role_sym,
          character: domain,
          initiative: initiative,
          effects: effects.dup.freeze,
          acted: false
        )
        self.class.new(
          round: @round,
          turn_index: @turn_index,
          clock: @clock,
          combatants: @combatants + [entry],
          events: @events
        )
      end

      def find_combatant(id)
        @combatants.find { |c| c.id == id }
      end

      def turn_order
        @combatants.each_with_index.sort_by do |c, idx|
          [c.initiative.nil? ? 1 : 0, -(c.initiative || 0), idx]
        end.map(&:first)
      end

      def current_combatant
        order = turn_order
        order[@turn_index]
      end

      def roll_initiatives(dice_engine:, defaults: {}, per_combatant: {}, reroll: false)
        raise Error.new('errors.invalid_encounter') unless dice_engine.is_a?(Core::DiceEngine)

        rng = EngineRandomAdapter.new(dice_engine)
        default_opts = {
          mode: 'individual',
          attack_kind: 'unarmed',
          first_attack: true,
          delivery_penalty: 0,
          sprint_percent: 0,
          reach_rule: 'corebook',
          reach: 0
        }.merge(defaults)

        new_events = @events.dup
        updated_combatants = @combatants.map do |c|
          next c if !reroll && !c.initiative.nil?

          opts = default_opts.merge(per_combatant.fetch(c.id, {}))
          updated_raw = Initiative.record(c.character.to_h, **opts, random: rng)
          last_entry = updated_raw.fetch('initiative_checks').last
          init_result = Initiative.result(updated_raw, last_entry)
          total = init_result['total']
          new_events << {
            'type' => 'initiative',
            'round' => @round,
            'combatant_id' => c.id,
            'roll' => last_entry['roll'],
            'total' => total
          }.freeze
          c.with(character: Domain::Character.from(updated_raw), initiative: total)
        end

        self.class.new(
          round: @round,
          turn_index: @turn_index,
          clock: @clock,
          combatants: updated_combatants,
          events: new_events
        )
      end

      def next_turn
        order = turn_order
        raise Error.new('errors.invalid_encounter') if order.empty?

        current = order[@turn_index]
        marked = @combatants.map { |c| c.id == current.id ? c.with(acted: true) : c }

        if @turn_index + 1 < order.length
          return self.class.new(
            round: @round,
            turn_index: @turn_index + 1,
            clock: @clock,
            combatants: marked,
            events: @events
          )
        end

        next_clock = @clock.advance(rounds: 1).clock
        new_events = @events.dup
        reset_combatants = marked.map do |c|
          updated_effects, tick_events = Effects::EffectEngine.advance(c.effects, rounds: 1)
          tick_events.each do |ev|
            new_events << {
              'type' => "effect_#{ev.type}",
              'round' => @round + 1,
              'combatant_id' => c.id,
              'effect_id' => ev.effect_id,
              'target' => ev.target,
              'amount' => ev.amount
            }.freeze
          end
          c.with(effects: updated_effects, acted: false)
        end

        self.class.new(
          round: @round + 1,
          turn_index: 0,
          clock: next_clock,
          combatants: reset_combatants,
          events: new_events
        )
      end

      def resolve_attack(
        attacker_id:,
        defender_id:,
        zone:,
        type:,
        dice_engine: nil,
        natural: nil,
        dice: nil,
        total: nil,
        attack_modifier: 0,
        shield_applies: false,
        natural_hit: nil,
        boundary: nil,
        weapon_magic: nil,
        attacker_initiative_index: nil,
        damage: 0,
        stacking: nil,
        armor_rounding: nil,
        face_choice: nil,
        head_rounding: nil,
        apply_armor_damage: true
      )
        attacker = find_combatant(attacker_id)
        defender = find_combatant(defender_id)
        raise Error.new('errors.invalid_encounter') unless attacker && defender

        if natural.nil?
          raise Error.new('errors.invalid_encounter') unless dice_engine.is_a?(Core::DiceEngine)

          roll_res = dice_engine.roll('3d10')
          dice = roll_res.rolls.map(&:value)
          natural = roll_res.total
        end
        effective_total = total.nil? ? natural + attack_modifier : total

        defender_raw = defender.character.to_h
        raise Error.new('errors.invalid_wounds') if Wounds.state(defender_raw)&.fetch('status') == 'dead'
        attacker_raw = attacker_initiative_index.nil? ? nil : attacker.character.to_h
        eval_result = AttackCheck.evaluate(
          defender_raw,
          zone: zone,
          type: type,
          total: effective_total,
          natural: natural,
          shield_applies: shield_applies,
          natural_hit: natural_hit,
          boundary: boundary,
          dice: dice,
          attacker: attacker_raw,
          initiative_index: attacker_initiative_index
        )

        if %w[unresolved approval_required].include?(eval_result.outcome)
          resolution = AttackResolution.new(
            attacker_id: attacker_id,
            defender_id: defender_id,
            zone: zone,
            type: type,
            natural: natural,
            total: effective_total,
            base_armor: eval_result.base_armor,
            current_armor: eval_result.current_armor,
            outcome: eval_result.outcome,
            raw_damage: damage,
            final_damage: nil,
            armor_status: 'not_evaluated',
            wound_applied: false,
            defender_status: Wounds.state(defender_raw)&.fetch('status')
          )
          event = resolution_event(resolution)
          tracker = self.class.new(round: @round, turn_index: @turn_index, clock: @clock, combatants: @combatants, events: @events + [event])
          return [tracker, resolution]
        end

        updated_raw = AttackCheck.record(
          defender_raw,
          zone: zone,
          type: type,
          total: effective_total,
          natural: natural,
          shield_applies: shield_applies,
          natural_hit: natural_hit,
          boundary: boundary,
          dice: dice,
          weapon_magic: weapon_magic,
          attacker: attacker_raw,
          initiative_index: attacker_initiative_index
        )
        attack_index = updated_raw.fetch('attack_checks').length - 1
        recorded_attack = updated_raw.fetch('attack_checks').last

        final_damage = nil
        armor_status = 'not_applicable'
        wound_applied = false

        if eval_result.outcome == 'hit' && damage.is_a?(Integer) && damage.positive?
          if apply_armor_damage
            armor_res = ArmorDamage.calculate(
              attack: recorded_attack,
              damage: damage,
              stacking: stacking,
              rounding: armor_rounding
            )
            armor_status = armor_res.status
            if armor_res.status == 'resolved'
              final_damage = armor_res.rounded
              if final_damage.positive?
                updated_raw = Wounds.apply_calculated_attack(
                  updated_raw,
                  index: attack_index,
                  damage: damage,
                  stacking: stacking,
                  rounding: armor_rounding,
                  face_choice: face_choice,
                  head_rounding: head_rounding
                )
                wound_applied = true
              end
            end
          else
            armor_status = 'bypassed'
            updated_raw = Wounds.apply_attack(
              updated_raw,
              index: attack_index,
              damage: damage,
              face_choice: face_choice,
              head_rounding: head_rounding
            )
            final_damage = updated_raw.fetch('wounds').last.fetch('damage')
            wound_applied = true
          end
        end

        updated_defender = defender.with(character: Domain::Character.from(updated_raw))
        updated_combatants = @combatants.map { |c| c.id == defender_id ? updated_defender : c }
        defender_status = Wounds.state(updated_raw)&.fetch('status')

        resolution = AttackResolution.new(
          attacker_id: attacker_id,
          defender_id: defender_id,
          zone: zone,
          type: type,
          natural: natural,
          total: recorded_attack.fetch('total'),
          base_armor: eval_result.base_armor,
          current_armor: eval_result.current_armor,
          outcome: eval_result.outcome,
          raw_damage: damage,
          final_damage: final_damage,
          armor_status: armor_status,
          wound_applied: wound_applied,
          defender_status: defender_status
        )
        event = resolution_event(resolution)
        tracker = self.class.new(
          round: @round,
          turn_index: @turn_index,
          clock: @clock,
          combatants: updated_combatants,
          events: @events + [event]
        )
        [tracker, resolution]
      end

      # Returns combined EffectEngine effects from wounds, equipment/encumbrance, and encounter effects.
      def effective_effects_for(combatant_id)
        combatant = find_combatant(combatant_id)
        raise Error.new('errors.invalid_encounter') unless combatant

        raw = combatant.character.to_h
        (combatant.effects + Wounds.effects_for(raw) + Economy.effects_for(raw)).freeze
      end

      # Evaluates a Drive morale check for a combatant in the current encounter (p. 481).
      def morale_check(combatant_id, circumstances: [], dice_engine: Core::DiceEngine.new)
        combatant = find_combatant(combatant_id)
        raise Error.new('errors.invalid_encounter') unless combatant

        CombatRules.morale_check(character: combatant.character.to_h, circumstances: circumstances, dice_engine: dice_engine)
      end

      # Resolves Graphic Gore if hit qualified (natural >= 25 and total >= CA + 3, p. 485).
      def resolve_graphic_gore(attacker_id:, defender_id:, part:, attack_type:, natural:, attack_total:, defender_ca:, dice_engine: Core::DiceEngine.new)
        return nil unless CombatRules.graphic_gore_eligible?(natural: natural, attack_total: attack_total, defender_ca: defender_ca)

        attacker = find_combatant(attacker_id)
        defender = find_combatant(defender_id)
        raise Error.new('errors.invalid_encounter') unless attacker && defender

        CombatRules.resolve_graphic_gore(
          character: defender.character.to_h,
          part: part,
          attack_type: attack_type,
          dice_engine: dice_engine,
          attacker: attacker.character.to_h
        )
      end

      def to_h
        {
          'round' => @round,
          'turn_index' => @turn_index,
          'clock' => @clock.to_h,
          'combatants' => @combatants.map do |c|
            {
              'id' => c.id,
              'name' => c.name,
              'role' => c.role.to_s,
              'character' => c.character.to_h,
              'initiative' => c.initiative,
              'effects' => Effects::EffectEngine.serialize(c.effects),
              'acted' => c.acted
            }
          end,
          'events' => Persistence::SnapshotAdapter.deep_dup(@events)
        }
      end

      def self.from_h(data)
        unless data.is_a?(Hash) && %w[round turn_index clock combatants events].all? { |k| data.key?(k) }
          raise Error.new('errors.invalid_encounter')
        end

        clock = Time::WorldClock.from_h(data.fetch('clock'))
        combatants = data.fetch('combatants').map do |entry|
          unless entry.is_a?(Hash) && %w[id name role character initiative effects acted].all? { |k| entry.key?(k) }
            raise Error.new('errors.invalid_encounter')
          end

          role = entry.fetch('role')
          raise Error.new('errors.invalid_encounter') unless role.is_a?(String)

          role_sym = role.to_sym
          raise Error.new('errors.invalid_encounter') unless ROLES.include?(role_sym)

          Combatant.new(
            id: entry.fetch('id').freeze,
            name: entry.fetch('name').freeze,
            role: role_sym,
            character: Domain::Character.from(entry.fetch('character')),
            initiative: entry.fetch('initiative'),
            effects: Effects::EffectEngine.deserialize(entry.fetch('effects')),
            acted: entry.fetch('acted')
          )
        end
        new(
          round: data.fetch('round'),
          turn_index: data.fetch('turn_index'),
          clock: clock,
          combatants: combatants,
          events: Persistence::SnapshotAdapter.deep_freeze(data.fetch('events'))
        )
      end

      private

      def resolution_event(res)
        {
          'type' => 'attack',
          'round' => @round,
          'attacker_id' => res.attacker_id,
          'defender_id' => res.defender_id,
          'zone' => res.zone,
          'attack_type' => res.type,
          'natural' => res.natural,
          'total' => res.total,
          'outcome' => res.outcome,
          'raw_damage' => res.raw_damage,
          'final_damage' => res.final_damage,
          'armor_status' => res.armor_status,
          'wound_applied' => res.wound_applied,
          'defender_status' => res.defender_status
        }.freeze
      end

      class EngineRandomAdapter
        def initialize(dice_engine)
          @dice_engine = dice_engine
        end

        def rand(range_or_max)
          if range_or_max.is_a?(Range)
            min = range_or_max.begin
            max = range_or_max.end
            span = max - min + 1
            return min if span <= 1

            @dice_engine.roll("1d#{span}").total + min - 1
          else
            @dice_engine.roll("1d#{range_or_max}").total
          end
        end
      end
    end
  end
end
