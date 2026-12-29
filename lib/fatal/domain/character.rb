# frozen_string_literal: true
# pattern: Functional Core

require_relative 'ability_set'
require_relative 'anatomy'
require_relative 'life_path'
require_relative 'occupation_profile'
require_relative 'skill_portfolio'
require_relative 'combat_loadout'
require_relative 'wealth_and_inventory'
require_relative 'grimoire'

module Fatal
  module Domain
    # Aggregate root encapsulating a character's persisted snapshot and lazy domain sub-aggregates.
    class Character
      attr_reader :snapshot, :rule_settings, :effects, :world_clock

      def self.from(source, validate: true, overrides: [].freeze, rule_settings: nil, effects: nil, world_clock: nil)
        if source.is_a?(self)
          if (rule_settings.nil? || source.rule_settings == rule_settings) &&
             (effects.nil? || source.effects == effects) &&
             (world_clock.nil? || source.world_clock == world_clock)
            return source
          end

          return new(
            source.snapshot,
            rule_settings: rule_settings || source.rule_settings,
            effects: effects.nil? ? source.effects : effects,
            world_clock: world_clock.nil? ? source.world_clock : world_clock
          )
        end

        snapshot = source.is_a?(Persistence::CharacterSnapshot) ? source : Persistence::SnapshotAdapter.from_hash(source, validate: validate, overrides: overrides)
        new(
          snapshot,
          rule_settings: rule_settings || Core::RuleSettings.default,
          effects: effects || [].freeze,
          world_clock: world_clock
        )
      end

      def initialize(snapshot, rule_settings: Core::RuleSettings.default, effects: [].freeze, world_clock: nil)
        raise ArgumentError, 'Expected CharacterSnapshot' unless snapshot.is_a?(Persistence::CharacterSnapshot)
        raise Error.new('errors.invalid_rule_setting') unless rule_settings.is_a?(Core::RuleSettings)
        raise Error.new('errors.invalid_effect') unless effects.is_a?(Array)
        raise Error.new('errors.invalid_game_time') unless world_clock.nil? || world_clock.is_a?(Time::WorldClock)

        @snapshot = snapshot
        @rule_settings = rule_settings
        @effects = effects.dup.freeze
        @world_clock = world_clock
      end

      def name
        @snapshot.name
      end

      def race
        @snapshot.race
      end

      def gender
        @snapshot.gender
      end

      def supports?(capability)
        @snapshot.supports?(capability)
      end

      def adult?
        anatomy.adult?
      end

      def abilities
        @abilities ||= AbilitySet.new(self)
      end

      def anatomy
        @anatomy ||= Anatomy.new(self)
      end

      def life_path
        @life_path ||= LifePath.new(self)
      end

      def occupation
        @occupation ||= OccupationProfile.new(self)
      end

      def skills
        @skills ||= SkillPortfolio.new(self)
      end

      def combat
        @combat ||= CombatLoadout.new(self)
      end

      def wealth
        @wealth ||= WealthAndInventory.new(self)
      end

      def grimoire
        @grimoire ||= Grimoire.new(self)
      end

      def pending_decisions
        @pending_decisions ||= Builder::PendingDecisions.collect(self)
      end

      def apply_effects(target:, base_value:)
        Effects::EffectEngine.apply_to(target: target, base_value: base_value, effects: @effects)
      end

      def with_updates(changes, overrides: @snapshot.overrides)
        merged = @snapshot.to_h.merge(Persistence::SnapshotAdapter.deep_dup(changes))
        self.class.from(merged, validate: true, overrides: overrides, rule_settings: @rule_settings, effects: @effects, world_clock: @world_clock)
      end

      def apply_transition(overrides: @snapshot.overrides)
        updated_hash = yield(@snapshot.to_h)
        self.class.from(updated_hash, validate: true, overrides: overrides, rule_settings: @rule_settings, effects: @effects, world_clock: @world_clock)
      end

      def to_h
        @snapshot.to_h
      end

      def ==(other)
        other.is_a?(self.class) && @snapshot.raw_data == other.snapshot.raw_data
      end

      alias eql? ==

      def hash
        @snapshot.raw_data.hash
      end
    end
  end
end
