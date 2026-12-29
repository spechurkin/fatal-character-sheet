# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 16 Advancement Points, level-up SP rewards, and multiple/successive occupation transitions purely.

require_relative '../core/dice_engine'
require_relative '../core/error'
require_relative '../life/occupation'

module Fatal
  # Chapter 16 Advancement Points, level-ups, and multi-occupation progression (pp. 785-788).
  module Advancement
    SUCCESSIVE_CHAINS = {
      'squire' => 'knight',
      'prince_princess' => 'king_queen'
    }.freeze

    SessionReward = Data.define(:base_bp, :cohesiveness, :task_performance, :insurmountable_odds, :creativity, :total_ap)

    def self.initial_level_for_experience(years)
      return nil unless years.is_a?(Integer) && years >= 0

      [Math.sqrt(years).floor, 1].max
    end

    # Calculates end-of-session Bonus Points (p. 785: 0..25% cohesiveness, 0..25% task, 0..10% odds, 0..10% creativity).
    def self.session_bonus(base_bp:, cohesiveness_pct: 0, task_pct: 0, odds_pct: 0, creativity_pct: 0)
      coh = (Rational(base_bp) * cohesiveness_pct.clamp(0, 25) / 100).truncate
      tsk = (Rational(base_bp) * task_pct.clamp(0, 25) / 100).truncate
      odd = (Rational(base_bp) * odds_pct.clamp(0, 10) / 100).truncate
      crt = (Rational(base_bp) * creativity_pct.clamp(0, 10) / 100).truncate
      SessionReward.new(
        base_bp: base_bp,
        cohesiveness: coh,
        task_performance: tsk,
        insurmountable_odds: odd,
        creativity: crt,
        total_ap: coh + tsk + odd + crt
      )
    end

    # Applies 1 level-up SP roll (1d10 for skilled occupations; 0 if laborer/no occupational skills, p. 786).
    def self.advance_level(character, ap_gained: 0, dice_engine: Core::DiceEngine.new)
      Rules.validate!(character)
      occ_res = Occupation.result(character)
      occ_id = occ_res['id']
      no_skills = %w[laborer slave beggar].include?(occ_id)
      sp_gained = no_skills ? 0 : dice_engine.roll('1d10').total

      adv = character.fetch('advancement', {}).dup
      current_lvl = adv.fetch('level', 1)
      current_ap = adv.fetch('ap', 0) + ap_gained
      history = adv.fetch('history', []).dup
      history << {
        'from_level' => current_lvl,
        'to_level' => current_lvl + 1,
        'occupation_id' => occ_id,
        'sp_gained' => sp_gained,
        'ap_gained' => ap_gained
      }
      updated_adv = {
        'level' => current_lvl + 1,
        'ap' => current_ap,
        'unspent_sp' => adv.fetch('unspent_sp', 0) + sp_gained,
        'occupations' => adv.fetch('occupations', occ_id ? { occ_id => current_lvl } : {}),
        'history' => history
      }
      updated_adv['occupations'] = updated_adv['occupations'].merge(occ_id => current_lvl + 1) if occ_id
      character.merge('advancement' => updated_adv)
    end

    # Adds a simultaneous occupation (requires >= level 2 in first occupation, max 1 new per level, p. 787).
    def self.add_occupation(character, new_occupation_id:)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless Occupation.data.fetch('names').key?(new_occupation_id)
      raise Error.new('errors.invalid_occupation') if Occupation.restricted?(character, new_occupation_id)

      adv = character.fetch('advancement', { 'level' => 1, 'occupations' => {} })
      raise Error.new('errors.invalid_occupation') if adv.fetch('level', 1) < 2

      occs = adv.fetch('occupations', {}).dup
      raise Error.new('errors.invalid_occupation') if occs.key?(new_occupation_id) || occs.size >= adv.fetch('level', 1)

      occs[new_occupation_id] = 1
      character.merge('advancement' => adv.merge('occupations' => occs))
    end
  end
end
