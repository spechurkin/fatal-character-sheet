# frozen_string_literal: true
# pattern: Functional Core
# Reason: Resolves Chapter 8 skill checks, sense checks, severity bonuses, and crafting tables purely.

require_relative '../core/dice_engine'
require_relative '../effects/effect_engine'
require_relative 'skill'

module Fatal
  # Skill checks, Time/Quality crafting table, sense checks, and damage severity bonuses (pp. 314-400).
  module SkillCheck
    # Time Invested (%) -> [Quality (%), Time Required (%)] (p. 317).
    TIME_QUALITY_TABLE = [
      [50, 75, 10_000],
      [60, 80, 1_000],
      [70, 85, 500],
      [80, 90, 200],
      [90, 95, 150],
      [100, 100, 100],
      [125, 105, 95],
      [150, 110, 90],
      [175, 115, 85],
      [200, 120, 80],
      [250, 125, 75],
      [300, 130, 70],
      [400, 135, 65],
      [500, 140, 60],
      [1_000, 145, 55],
      [10_000, 150, 50]
    ].map(&:freeze).freeze

    SEVERITY_SKILLS = %w[dismemberment impaling mangling].freeze
    SENSE_SKILLS = %w[smell sound taste touch].freeze

    Result = Data.define(
      :skill_id, :dice, :natural, :base_total_modifier, :points_invested,
      :bonus_points, :situational_modifier, :total, :threshold,
      :passed, :fumble, :critical_30, :trace
    )

    def self.time_and_quality(time_invested_percent)
      return nil unless time_invested_percent.is_a?(Integer) && time_invested_percent >= 50

      row = TIME_QUALITY_TABLE.reverse.find { |ti, *| time_invested_percent >= ti }
      return nil unless row

      { 'time_invested_percent' => row[0], 'quality_percent' => row[1], 'time_required_percent' => row[2], 'source_page' => 317 }.freeze
    end

    # Dismemberment, Impaling, and Mangling have no roll check; invested points add to Graphic Gore severity (pp. 343, 357, 361).
    def self.damage_severity_bonus(character, skill_id)
      return nil unless SEVERITY_SKILLS.include?(skill_id)

      domain = Rules.domain_for(character)
      entry = domain.skills.invested_entries.find { |e| e.id == skill_id }
      entry ? entry.total_points : 0
    end

    # Weapon Mastery requires >= 15 SP in specific weapon and >= 5 SP in Weapon Mastery (p. 395).
    def self.weapon_mastery_active?(character, weapon_id)
      domain = Rules.domain_for(character)
      entries = domain.skills.invested_entries
      specific_entry = entries.find { |e| e.id == 'weapon_specific' && e.specialization.to_s.casecmp?(weapon_id.to_s) }
      mastery_entry = entries.find { |e| e.id == 'weapon_mastery' && e.specialization.to_s.casecmp?(weapon_id.to_s) }
      return nil if (specific_entry && specific_entry.total_points.nil?) || (mastery_entry && mastery_entry.total_points.nil?)

      specific = specific_entry ? specific_entry.total_points : 0
      mastery = mastery_entry ? mastery_entry.total_points : 0
      specific >= 15 && mastery >= 5
    end

    # Executes a 3d10 skill check with full CalculationTrace (p. 316).
    def self.perform(character:, skill_id:, specialty: nil, threshold: nil, situational: 0, effects: [], dice_engine: Core::DiceEngine.new)
      raise Error.new('errors.invalid_skill_learning') unless SkillDefinition.catalog.key?(skill_id)
      raise Error.new('errors.invalid_skill_learning') if SEVERITY_SKILLS.include?(skill_id)

      domain = Rules.domain_for(character)
      raw = domain.snapshot.raw_data
      entry = if specialty.nil? || specialty.to_s.empty?
                domain.skills.invested_entries.find { |e| e.id == skill_id && (e.specialization.nil? || e.specialization.to_s.empty?) }
              else
                domain.skills.invested_entries.find { |e| e.id == skill_id && e.specialization.to_s.casecmp?(specialty.to_s) }
              end

      if entry
        base_mod = entry.total_modifier
        invested = entry.invested_points
        racial = entry.racial_bonus
        occ = entry.occupational_points
        bonus_points = racial && occ ? racial + occ : nil
      else
        defn = SkillDefinition.catalog.fetch(skill_id)
        skill = Skill.new(definition: defn, initial_points: 0, specialization: specialty)
        base_mod = skill.total_modifier(raw)
        invested = 0
        bonus_points = 0
      end

      roll_res = dice_engine.roll('3d10')
      natural = roll_res.total
      fumble = natural <= 6
      if base_mod.nil? || situational.nil?
        return Result.new(
          skill_id: skill_id,
          dice: roll_res.rolls.map(&:value),
          natural: natural,
          base_total_modifier: base_mod,
          points_invested: invested,
          bonus_points: bonus_points,
          situational_modifier: situational,
          total: nil,
          threshold: nil,
          passed: nil,
          fumble: fumble,
          critical_30: natural == 30,
          trace: nil
        )
      end

      static_base = base_mod + situational
      eff_trace = Effects::EffectEngine.apply_to(target: "skill.#{skill_id}", base_value: static_base, effects: effects)

      final_total = natural + eff_trace.total
      passed = threshold.nil? ? nil : (!fumble && final_total >= threshold)

      Result.new(
        skill_id: skill_id,
        dice: roll_res.rolls.map(&:value),
        natural: natural,
        base_total_modifier: base_mod,
        points_invested: invested,
        bonus_points: bonus_points,
        situational_modifier: situational,
        total: final_total,
        threshold: threshold,
        passed: passed,
        fumble: fumble,
        critical_30: natural == 30,
        trace: eff_trace
      )
    end
  end
end
