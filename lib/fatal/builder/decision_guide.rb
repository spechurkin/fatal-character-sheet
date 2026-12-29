# frozen_string_literal: true
# pattern: Functional Core
# Reason: Maps pending creation decisions to localized guidance and existing forms.

module Fatal
  module Builder
    # Guidance for recorded decisions; rules and page references remain in PendingDecisions.
    module DecisionGuide
      GROUPS = { 'troll_name_conflict' => ['elf_name', :open_name_resolution], 'elf_name_conflict' => ['elf_name', :open_name_resolution], 'surname_conflict' => ['surname', :open_name_resolution], 'occupation_choice_pending' => ['occupation', :open_occupation], 'occupation_roll_overlap' => ['occupation', :open_occupation], 'occupation_restricted_review' => ['occupation', :open_occupation], 'occupation_no_eligible' => ['occupation_no_eligible', :open_occupation], 'occupation_race_unmet' => ['occupation_race', :open_occupation], 'occupation_gender_unmet' => ['occupation_gender', :open_occupation], 'occupation_disposition_unmet' => ['occupation_disposition', :open_occupation], 'occupation_age_unmet' => ['occupation_age', :open_occupation], 'racial_vs_social_occupation_conflict' => ['occupation_source', :open_occupation_source], 'gladiator_culture_age_unresolved' => ['gladiator', :open_gladiator_culture], 'chancellor_priesthood_unresolved' => ['chancellor', :open_chancellor_priesthood], 'occupation_weapons_pending' => ['occupation_weapons', :open_occupation_weapon], 'occupation_specialties_pending' => ['occupation_specialties', :open_occupation_specialties], 'artist_skill_pending' => ['artist', :open_artist_skill], 'head_face_proportion_pending' => ['head_face', :open_head_face], 'mammal_allergy_species_pending' => ['allergy', :open_allergy_species], 'racial_weapon_pending' => ['racial_weapon', :open_racial_weapon], 'racial_hurl_pending' => ['racial_weapon', :open_racial_weapon], 'native_language_pending' => ['native_language', :open_native_language], 'weapon_attack_type_pending' => ['weapon_type', :open_weapon_attack_type], 'unallocated_skill_points' => ['unallocated_points', :open_skills], 'sense_rolls_missing' => ['sense_rolls', :open_skills], 'sense_investment_exceeded' => ['sense_limit', :open_skills], 'skill_previous_practice_unmet' => ['practice_unmet', :open_skills], 'skill_previous_practice_unresolved' => ['practice_unknown', :open_skills], 'skill_practice_quota_overflow' => ['practice_quota', :open_skills], 'occupation_quota_rounding_unresolved' => ['quota_rounding', :open_skills], 'missing_occupation_quota_rolls' => ['quota_rolls', :open_skills], 'anakim_skill_traits_missing' => ['anakim_skill_traits', :open_skills], 'anakim_natural_weapons_missing' => ['anakim_natural_weapons', :open_body_constructor], 'anakim_appearance_missing' => ['anakim_appearance', :open_ability_constructor], 'anakim_wisdom_missing' => ['anakim_wisdom', :open_ability_constructor], 'schoolmaster_subject_unresolved' => ['schoolmaster_subject', :open_skills], 'courtesan_music_unresolved' => ['courtesan_music', :open_skills], 'occupation_bonus_unresolved' => ['occupation_bonus', :open_skills], 'silence_rule_pending' => ['silence_rule', :open_skills], 'nonpositive_weight' => ['body_weight', :open_body_constructor], 'nonpositive_life_points' => ['life_points', :open_ability_constructor], 'facial_feature_conflict' => ['facial_feature', nil], 'magic_setup_pending' => ['magic', :open_magic_points], 'priest_advancement_pending' => ['magic', :open_magic_points], 'wizard_advancement_pending' => ['magic', :open_magic_points], 'spell_source_conflict' => ['spell', :open_spell_book]
      }.transform_values(&:freeze).freeze
      PREFIXES = { 'marital_status_' => ['marital', :open_marital_status], 'sexuality_' => ['sexuality', :open_sexuality], 'debauchery_' => ['debauchery', :open_sexuality], 'cup_size_' => ['cup_size', :open_sexuality], 'sexual_measurements_' => ['sexual_measurements', :open_sexuality], 'vaginal_circumference_' => ['vaginal_measurements', :open_sexuality], 'anal_measurements_' => ['anal_measurements', :open_sexuality], 'hymen_resistance_' => ['hymen', :open_sexuality], 'chest_measurements_' => ['chest', :open_sexuality], 'mental_illness_' => ['mental', :open_sexuality], 'anorexia_' => ['mental', :open_sexuality], 'alternative_ability_' => ['alternative', :open_alternative_ability], 'unallocated_skill_' => ['skills', :open_skills], 'skill_' => ['skills', :open_skills], 'sense_' => ['skills', :open_skills], 'silence_' => ['skills', :open_skills], 'occupation_quota_' => ['skills', :open_skills], 'occupation_bonus_' => ['skills', :open_skills], 'missing_occupation_quota_' => ['skills', :open_skills]
      }.transform_values(&:freeze).freeze

      def self.route(decision)
        id = decision.id.to_s
        return ['hair_type', :open_hair_resolution] if id == 'hair_type_unresolved'
        return ['hair_length', nil] if id == 'hair_length_unresolved'
        return ['inventory', :open_inventory] if id == 'inventory_pending'
        return ['inventory_price', :open_inventory] if id == 'inventory_price_pending'
        return ['inventory_budget', :open_inventory] if id == 'inventory_budget_exceeded'
        return ['occupation_ability', :open_ability_constructor] if id == 'occupation_ability_unmet'
        return ['occupation_bench', :open_ability_constructor] if id == 'occupation_bench_unmet'
        return ['occupation_gladiator_age', :open_gladiator_culture] if id == 'occupation_gladiator_age_unmet'
        return ['occupation_priesthood', :open_chancellor_priesthood] if id == 'occupation_priesthood_unmet'
        return ['spell_book', :open_spell_book] if id == 'spell_book_pending'
        return ['spell_count', :open_spell_book] if id == 'spell_count_shortfall'
        return [id, :open_spell_book] if %w[spell_catalog_unmet spell_discipline_unmet spell_ability_unmet spell_advancement_unmet].include?(id)
        return ['anakim_skill_traits', :open_skills] if id == 'anakim_social_traits_missing'
        return ['anakim_appearance', :open_ability_constructor] if id == 'anakim_eyes_missing'
        return ['anakim_appearance', :open_ability_constructor] if id == 'anakim_misc_missing'

        GROUPS[id] || PREFIXES.find { |prefix, _| id.start_with?(prefix) }&.last || ['other', nil]
      end

      def self.label(decision, locale:)
        group, = route(decision)
        detail = I18n.t(locale, "ui.creation.issue.#{group}")
        if (skill = decision.metadata[:skill_id])
          skill_label = I18n.t(locale, "skills.#{skill}")
          if (spec = decision.metadata[:specialization]) && !spec.to_s.empty?
            skill_label = I18n.t(locale, 'ui.creation.specialization_context', detail: skill_label, specialization: spec)
          end
          detail = I18n.t(locale, 'ui.creation.skill_context', detail: detail, skill: skill_label)
        elsif (spec = decision.metadata[:specialization]) && !spec.to_s.empty?
          detail = I18n.t(locale, 'ui.creation.specialization_context', detail: detail, specialization: spec)
        end
        if (year = decision.metadata[:year])
          detail = I18n.t(locale, 'ui.creation.year_context', detail: detail, year: year)
        end
        if (points = decision.metadata[:unspent_points])
          detail = I18n.t(locale, 'ui.creation.points_context', detail: detail, points: points)
        end
        if decision.metadata.key?(:life_points)
          detail = I18n.t(locale, 'ui.creation.points_context', detail: detail, points: decision.metadata.fetch(:life_points))
        end
        if decision.metadata.key?(:recorded) && decision.metadata.key?(:expected)
          detail = I18n.t(locale, 'ui.creation.spell_count_context', detail: detail, recorded: decision.metadata.fetch(:recorded), expected: decision.metadata.fetch(:expected))
        end
        if (name = decision.metadata[:spell_name])
          detail = I18n.t(locale, 'ui.creation.spell_name_context', detail: detail, name: SpellBook.display_name(name, locale: locale))
        end
        if (ability = decision.metadata[:ability]) && decision.metadata.key?(:minimum) && decision.metadata.key?(:current)
          detail = I18n.t(locale, 'ui.creation.occupation_ability_context', detail: detail, ability: I18n.name(locale, ability),
                          current: decision.metadata.fetch(:current), minimum: decision.metadata.fetch(:minimum))
        end
        category = I18n.t(locale, "ui.creation.category.#{decision.category}")
        I18n.t(locale, 'ui.creation.entry', category: category, detail: detail, page: decision.source_page)
      end
    end
  end
end
