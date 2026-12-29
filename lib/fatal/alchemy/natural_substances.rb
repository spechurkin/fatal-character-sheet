# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 17 Acids, Bases, Medicinal Herbs, Extraction Forms, and Poisons purely.

require_relative '../core/dice_engine'
require_relative '../effects/effect'

module Fatal
  module Alchemy
    # Chapter 17 Acids, Bases, Herbs, and Poisons (pp. 789-802).
    module NaturalSubstances
      # Acids and Bases per-round LP damage, metal thickness eaten, and duration (p. 790).
      CORROSIVES = {
        'hydrochloric_acid' => { 'kind' => 'acid', 'lp_per_round' => '1d6', 'metal_in_per_round' => 1.0, 'flesh_dur' => '1d4', 'metal_dur' => '1d4' },
        'nitric_acid' => { 'kind' => 'acid', 'lp_per_round' => '1', 'metal_in_per_round' => nil, 'copper_only_in' => 1.0, 'flesh_dur' => '1d6+1', 'metal_dur' => nil },
        'perchloric_acid' => { 'kind' => 'acid', 'lp_per_round' => '2d4', 'metal_in_per_round' => nil, 'flesh_dur' => '1', 'metal_dur' => nil },
        'phosphoric_acid' => { 'kind' => 'acid', 'lp_per_round' => '1d2', 'metal_in_per_round' => 0.5, 'flesh_dur' => '1d4', 'metal_dur' => '2d4' },
        'sulfuric_acid' => { 'kind' => 'acid', 'lp_per_round' => '1d4', 'metal_in_per_round' => 2.0, 'flesh_dur' => '1d4+1', 'metal_dur' => '1' },
        'lithium_hydroxide' => { 'kind' => 'base', 'lp_per_round' => '1d2', 'metal_in_per_round' => nil, 'flesh_dur' => '1d4', 'metal_dur' => nil },
        'lye' => { 'kind' => 'base', 'lp_per_round' => '1d2', 'metal_in_per_round' => nil, 'flesh_dur' => '1d4', 'metal_dur' => nil }
      }.transform_values(&:freeze).freeze

      EXTRACTION_FORMS = %w[decoction infusion macerate oil ointment poultice syrup tincture wash].freeze

      # Medicinal herbs with structured in-game mechanics (pp. 791-794).
      HERBS = {
        'anemone' => { 'page' => 791, 'use' => 'disease_ward' },
        'angelica' => { 'page' => 791, 'use' => 'exorcism_contagion_poison' },
        'basil' => { 'page' => 791, 'use' => 'purification_banishing' },
        'cypress' => { 'page' => 791, 'use' => 'banishing_rot_resistant_wood' },
        'daffodil' => { 'page' => 791, 'use' => 'burns_joints_emetic' },
        'dill' => { 'page' => 791, 'use' => 'anti_sorcery_charm' },
        'elder' => { 'page' => 791, 'use' => 'anti_sorcery_emetic' },
        'fennel' => { 'page' => 791, 'use' => 'strength_boost', 'strength_dice' => '1d10' },
        'frankincense' => { 'page' => 791, 'antidote_for' => ['poison_hemlock'] },
        'garlic' => { 'page' => 791, 'use' => 'anti_vampire_stimulant' },
        'horehound' => { 'page' => 791, 'antidote_for' => ['spider_venoms'] },
        'hyssop' => { 'page' => 792, 'use' => 'pulmonary_cleansing' },
        'ivy' => { 'page' => 792, 'use' => 'dysentery_sunburn' },
        'juniper' => { 'page' => 792, 'use' => 'moth_repellent_diuretic' },
        'mistletoe' => { 'page' => 792, 'use' => 'poison_antidote' },
        'rosemary' => { 'page' => 792, 'use' => 'reflection_boost', 'reflection_dice' => '1d10' },
        'rue' => { 'page' => 792, 'antidote_for' => %w[aconitine destroying_angel histamines snake_venoms spider_venoms] },
        'sage' => { 'page' => 793, 'use' => 'dental_cleanser' },
        'tarragon' => { 'page' => 793, 'use' => 'venomous_bites_toothache' },
        'thyme' => { 'page' => 793, 'use' => 'melancholic_remedy', 'melancholic_dice' => '-1d10', 'duration_hours' => '1d10' },
        'valerian' => { 'page' => 794, 'use' => 'banishing_cramps' },
        'willow' => { 'page' => 794, 'use' => 'wound_healing', 'heal_per_wound_per_day' => 1 },
        'yarrow' => { 'page' => 794, 'use' => 'wound_healing', 'direct_heal_dice' => '1d4', 'ointment_heal_dice' => '1d6', 'melancholic_dice' => '-1d10' }
      }.transform_values(&:freeze).freeze

      # Poisons table (p. 797; note wild_black_cherry is described on p. 802 despite omission on p. 797 table).
      POISONS = {
        'aconitine' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'average', 'type' => 'narcotic', 'page' => 797 },
        'arsenic' => { 'find' => 'very_rare', 'identify' => 'obscure', 'extract' => 'difficult', 'prepare' => 'easy', 'type' => 'irritant', 'lp_per_grain' => 15, 'page' => 797 },
        'baneberry' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'irritant', 'lp_per_berry' => 1, 'base_th' => 17, 'page' => 798 },
        'belladonna' => { 'find' => 'rare', 'identify' => 'ordinary', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'narcotic', 'lp_per_berry' => 2, 'page' => 798 },
        'bittersweet' => { 'find' => 'rare', 'identify' => 'ordinary', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'narcotic', 'health_th' => 18, 'page' => 798 },
        'botulism' => { 'find' => 'very_rare', 'identify' => 'obscure', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'narcotic', 'lethality_pct' => 66, 'page' => 798 },
        'cantharides' => { 'find' => 'uncommon', 'identify' => 'ordinary', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'irritant', 'lp_per_vial' => '1d4', 'page' => 798 },
        'cocklebur' => { 'find' => 'uncommon', 'identify' => 'ordinary', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'narcotic', 'page' => 798 },
        'daphne' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'irritant', 'lp_per_berry' => 2, 'page' => 798 },
        'destroying_angel' => { 'find' => 'uncommon', 'identify' => 'uncommon', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'irritant', 'lp_per_half_cap' => 25, 'page' => 799 },
        'diphtheria' => { 'find' => 'very_rare', 'identify' => 'ordinary', 'extract' => 'impossible', 'prepare' => 'hard', 'type' => 'bacterial', 'health_th' => 15, 'page' => 799 },
        'dysentery' => { 'find' => 'very_rare', 'identify' => 'obscure', 'extract' => 'impossible', 'prepare' => 'hard', 'type' => 'parasite', 'health_th' => 13, 'page' => 799 },
        'ergot' => { 'find' => 'rare', 'identify' => 'obscure', 'extract' => 'moderate', 'prepare' => 'easy', 'type' => 'fungal', 'ability_loss_dice' => '1d100', 'page' => 799 },
        'false_hellebore' => { 'find' => 'uncommon', 'identify' => 'ordinary', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'teratogen', 'page' => 799 },
        'henbane' => { 'find' => 'uncommon', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'narcotic', 'health_th' => 18, 'page' => 799 },
        'histamines' => { 'find' => 'common', 'identify' => 'ordinary', 'extract' => 'moderate', 'prepare' => 'easy', 'type' => 'irritant', 'th_per_oz' => 13, 'page' => 800 },
        'mercury' => { 'find' => 'rare', 'identify' => 'obvious', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'irritant', 'page' => 800 },
        'oleander' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'narcotic', 'health_th' => 18, 'page' => 800 },
        'poison_hemlock' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'narcotic', 'lp_per_oz' => 2, 'page' => 800 },
        'poison_ivy' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'simple', 'prepare' => 'average', 'type' => 'irritant', 'recovery_weeks' => '1d4', 'page' => 800 },
        'rhubarb' => { 'find' => 'uncommon', 'identify' => 'obscure', 'extract' => 'moderate', 'prepare' => 'easy', 'type' => 'irritant', 'page' => 800 },
        'sapremia' => { 'find' => 'very_rare', 'identify' => 'obscure', 'extract' => 'impossible', 'prepare' => 'hard', 'type' => 'bacterial', 'health_th' => 16, 'page' => 801 },
        'serums' => { 'find' => nil, 'identify' => 'ordinary', 'extract' => 'difficult', 'prepare' => 'easy', 'type' => 'antivenin', 'page' => 801 },
        'snake_venoms' => { 'find' => 'uncommon', 'identify' => 'obvious', 'extract' => 'moderate', 'prepare' => 'easy', 'type' => 'venom', 'health_th' => 17, 'page' => 801 },
        'spider_black_widow' => { 'find' => 'rare', 'identify' => 'obvious', 'extract' => 'difficult', 'prepare' => 'easy', 'type' => 'venom', 'health_th' => 17, 'page' => 801 },
        'spider_brown_recluse' => { 'find' => 'rare', 'identify' => 'obvious', 'extract' => 'difficult', 'prepare' => 'easy', 'type' => 'venom', 'health_th' => 17, 'page' => 801 },
        'spider_venoms' => { 'find' => 'common', 'identify' => 'obvious', 'extract' => 'difficult', 'prepare' => 'easy', 'type' => 'venom', 'page' => 801 },
        'tetanus' => { 'find' => 'very_rare', 'identify' => 'obscure', 'extract' => 'difficult', 'prepare' => 'hard', 'type' => 'bacterial', 'health_th' => 19, 'page' => 801 },
        'water_hemlock' => { 'find' => 'uncommon', 'identify' => 'obvious', 'extract' => 'moderate', 'prepare' => 'average', 'type' => 'narcotic', 'lp_per_bite' => 20, 'page' => 801 },
        'wild_black_cherry' => { 'find' => nil, 'identify' => nil, 'extract' => nil, 'prepare' => nil, 'type' => 'narcotic', 'lp_per_oz' => 10, 'page' => 802 },
        'yew' => { 'find' => 'common', 'identify' => 'obscure', 'extract' => 'simple', 'prepare' => 'easy', 'type' => 'narcotic', 'page' => 802 }
      }.transform_values(&:freeze).freeze

      def self.splash_corrosive(id, surface: :flesh, dice_engine: Core::DiceEngine.new)
        spec = CORROSIVES[id.to_s]
        return nil unless spec

        if %i[metal copper].include?(surface.to_sym)
          rate = surface.to_sym == :copper ? (spec['copper_only_in'] || spec['metal_in_per_round']) : spec['metal_in_per_round']
          if rate.nil? && spec['copper_only_in']
            return { 'status' => 'copper_only', 'substance' => id.to_s, 'metal_in_per_round' => nil, 'copper_only_in' => Rational(spec['copper_only_in'].to_s), 'duration_rounds' => nil, 'source_page' => 790 }.freeze
          end
          if spec['metal_dur'].nil? && rate.nil?
            return { 'status' => 'no_metal_corrosion', 'substance' => id.to_s, 'metal_in_per_round' => nil, 'duration_rounds' => nil, 'source_page' => 790 }.freeze
          end

          dur = spec['metal_dur'] ? dice_engine.roll(spec['metal_dur']).total : nil
          return {
            'status' => dur.nil? ? 'unresolved_metal_duration' : 'corroding_metal',
            'substance' => id.to_s,
            'metal_in_per_round' => rate ? Rational(rate.to_s) : nil,
            'duration_rounds' => dur,
            'source_page' => 790
          }.freeze
        end

        dur = dice_engine.roll(spec['flesh_dur']).total
        dmg = dice_engine.roll(spec['lp_per_round']).total
        Effects::Effect.new(
          id: "corrosive_#{id}",
          name: id.tr('_', ' ').capitalize,
          source_type: :poison,
          target: 'combat.lp',
          operation: :periodic_damage,
          value: dmg,
          duration_rounds: dur,
          period_rounds: 1,
          source_page: 790
        )
      end

      def self.apply_herb(id, form: 'direct', dice_engine: Core::DiceEngine.new)
        spec = HERBS[id.to_s]
        return nil unless spec

        case id.to_s
        when 'willow'
          { 'heal_lp_per_wound' => 1, 'max_once_per_day' => true, 'source_page' => 794 }
        when 'yarrow'
          case form.to_s
          when 'direct'
            { 'heal_lp_per_wound' => dice_engine.roll('1d4').total, 'melancholic_delta' => -dice_engine.roll('1d10').total, 'source_page' => 794 }
          when 'ointment'
            { 'heal_lp_per_wound' => dice_engine.roll('1d6').total, 'melancholic_delta' => -dice_engine.roll('1d10').total, 'source_page' => 794 }
          when 'tea'
            { 'melancholic_delta' => -dice_engine.roll('1d10').total, 'source_page' => 794 }
          else
            { 'status' => 'unresolved_form', 'form' => form.to_s, 'source_page' => 794 }.freeze
          end
        when 'fennel'
          { 'strength_delta' => dice_engine.roll('1d10').total, 'source_page' => 791 }
        when 'rosemary'
          { 'reflection_delta' => dice_engine.roll('1d10').total, 'source_page' => 792 }
        when 'thyme'
          { 'melancholic_delta' => -dice_engine.roll('1d10').total, 'duration_hours' => dice_engine.roll('1d10').total, 'source_page' => 793 }
        else
          spec
        end
      end

      def self.antidotes_for(poison_id)
        HERBS.select { |_k, v| v.fetch('antidote_for', []).include?(poison_id.to_s) }.keys
      end
    end
  end
end
