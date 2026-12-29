# frozen_string_literal: true
# pattern: Functional Core

module Fatal
  module Domain
    SkillEntry = Data.define(:id, :specialization, :definition, :invested_points, :racial_bonus, :occupational_points, :occupation_unknown, :total_points, :total_modifier, :armor_context_modifier, :native_speech, :armor_effect, :weapon_effect, :attack_profile, :spell_effect, :requirements)

    # Invested, racial, occupational, and reference skills (pp. 315-400, 841-845).
    class SkillPortfolio
      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def has_points?
        @snapshot.supports?(:skill_point_rolls)
      end

      def total_age_points
        return @total_age_points if defined?(@total_age_points)
        return @total_age_points = nil unless has_points?

        @total_age_points = SkillPoints.total(@snapshot.roll(:skill_point_rolls), race: @snapshot.race, age: @character.anatomy.age_data
        )
      end

      def spent_points
        return 0 unless @snapshot.supports?(:skill_allocations)

        @snapshot.choice(:skill_allocations, []).sum { |entry| entry.fetch('points') }
      end

      def unspent_points
        total_age_points ? total_age_points - spent_points : nil
      end

      def invested_entries
        @invested_entries ||= build_invested_entries
      end

      def unlisted_definitions
        @unlisted_definitions ||= begin
                                    listed_ids = invested_entries.map(&:id).uniq
                                    adult = @character.adult?
                                    SkillDefinition.catalog.reject do |id, _definition|
                                      listed_ids.include?(id) || (SkillLedger::ADULT_SKILLS.include?(id) && !adult)
                                    end.freeze
                                  end
      end

      private

      def collect_active_skill_map
        raw = @snapshot.raw_data
        skills = @snapshot.supports?(:skill_allocations) ? SkillLedger.summary(raw) : {}
        (@snapshot.choice(:skill_learning) || []).each do |entry|
          id, name = entry.values_at('skill_id', 'specialization')
          present = skills.keys.any? do |skill_id, specialty|
            next false unless skill_id == id

            type = ArmorTraining.general_type(name) if id == 'armor_general_type'
            type ? ArmorTraining.general_type(specialty) == type : specialty&.downcase == name&.downcase
          end
          skills[[id, name]] = 0 unless present
        end
        OccupationSkills.specialties(raw).each do |id, name|
          present = skills.keys.any? do |skill_id, specialty|
            skill_id == id && specialty && (
              if %w[aim hurl].include?(id)
                WeaponTraining.same_weapon?(specialty, name)
              elsif id == 'armor_general_type' && ArmorTraining.general_type(name)
                ArmorTraining.general_type(specialty) == ArmorTraining.general_type(name)
              else
                specialty.casecmp?(name)
              end)
          end
          skills[[id, name]] = 0 unless present
        end
        if @snapshot.choice(:racial_weapon)
          name = @snapshot.choice(:racial_weapon)
          present = skills.keys.any? { |id, specialty| id == 'weapon_specific' && WeaponTraining.same_weapon?(specialty, name) }
          skills[['weapon_specific', name]] = 0 unless present
        end
        OccupationSkills.weapons(raw).each do |weapon_name, localized|
          key = localized ? "__localized_specialty__:#{weapon_name}" : weapon_name
          present = skills.keys.any? do |id, specialty|
            id == 'weapon_specific' && specialty && (localized ? RacialSkills.specialty_matches?(specialty, weapon_name) : WeaponTraining.same_weapon?(specialty, weapon_name))
          end
          skills[['weapon_specific', key]] = 0 unless present
        end
        RacialSkills.entries(raw).each do |id, specialty, _bonus|
          existing = skills.keys.any? do |item_id, name|
            item_id == id && (RacialSkills.specialty_matches?(name, specialty) || (id == 'hurl' && WeaponTraining.same_weapon?(name, specialty)))
          end
          next if existing

          marker = specialty ? "__racial_specialty__:#{specialty}" : nil
          skills[[id, marker]] = 0
        end
        Senses::IDS.each { |id| skills[[id, nil]] ||= 0 if Senses.points(raw, id) }
        if OccupationSkills.occupation_id(raw) == 'courtesan'
          raw.fetch('occupation_bonus_rulings', []).each do |ruling|
            next unless ruling['occupation'] == 'courtesan' && ruling['bonus'] == 3

            skills[[ruling['skill_id'], ruling['specialization']]] ||= 0
          end
        end
        if OccupationSkills.occupation_id(raw) == 'schoolmaster'
          raw.fetch('occupation_bonus_rulings', []).each do |ruling|
            next unless ruling['occupation'] == 'schoolmaster'
            next if SkillLedger::ADULT_SKILLS.include?(ruling['skill_id']) && !@character.adult?

            skills[[ruling['skill_id'], ruling['specialization']]] ||= 0
          end
        end
        occupational_skills = OccupationSkills.points(raw)
        (occupational_skills || {}).each_key do |id|
          next if %w[aim hurl].include?(id) && OccupationSkills.specialties(raw).key?(id)

          skills[[id, nil]] ||= 0
        end
        skills.delete_if { |(id, _), _| SkillLedger::ADULT_SKILLS.include?(id) } unless @character.adult?
        [skills, occupational_skills]
      end

      def resolve_specialty_marker(marker, locale: :en)
        return nil if marker.nil?

        if marker.start_with?('__localized_specialty__:')
          id = marker.sub('__localized_specialty__:', '')
          I18n.t(locale, "specialties.#{id}")
        elsif marker.start_with?('__racial_specialty__:')
          id = marker.sub('__racial_specialty__:', '')
          key = "specialties.#{id}"
          translated = I18n.t(locale, key)
          translated == key ? id : translated
        else
          marker
        end
      end

      def build_invested_entries(locale: :en)
        raw = @snapshot.raw_data
        skills, _occupational_skills = collect_active_skill_map
        skills.map do |(id, raw_specialty), points|
          specialty = resolve_specialty_marker(raw_specialty, locale: :en)
          display_specialty = resolve_specialty_marker(raw_specialty, locale: locale)
          definition = SkillDefinition.catalog.fetch(id)
          learning = SkillLedger.learning_for(raw, id: id, specialization: specialty) || {}
          skill = Skill.new(definition: definition, initial_points: points, specialization: specialty, learning_curve_variant: learning['variant'], learning_attempts: learning.fetch('attempts', 0), learning_secondary_attempts: learning.fetch('secondary_attempts', 0)
          )
          racial = RacialSkills.bonus(raw, id, specialization: specialty) + RacialSkills.weapon_points(raw, id, specialty)
          generic_occ = OccupationSkills.generic_points(raw, id)
          occ_weapon = OccupationSkills.weapon_points(raw, id, specialty)
          occupational = generic_occ + (occ_weapon || 0) + OccupationSkills.specialty_points(raw, id, specialty)
          sense_points = Senses.points(raw, id) || 0
          racial_points = RacialSkills.positive_points(raw, id, specialization: specialty) + RacialSkills.weapon_points(raw, id, specialty)
          total_pts = points + racial_points + occupational + sense_points
          occupation_unknown = occ_weapon.nil? || OccupationSkills.specialty_bonus_unknown?(raw, id, specialty)
          missing_skill_trait = AnakimTraits.missing_skill_traits?(raw, skill: id)
          points_unknown = occupation_unknown || missing_skill_trait
          reqs = if points.positive? || racial.positive? || occupational.positive?
                   SkillRequirements.evaluate(raw, id: id, specialization: specialty).freeze
                 else
                   [].freeze
                 end
          SkillEntry.new(id: id, specialization: display_specialty, definition: definition, invested_points: points + sense_points, racial_bonus: racial, occupational_points: occupational, occupation_unknown: occupation_unknown, total_points: missing_skill_trait || occ_weapon.nil? ? nil : total_pts, total_modifier: missing_skill_trait || occ_weapon.nil? ? nil : skill.total_modifier(raw), armor_context_modifier: !missing_skill_trait && !occ_weapon.nil? && %w[hide silence].include?(id) && Armor.worn?(raw) ? skill.total_modifier(raw, armor_applicable: true) : nil, native_speech: skill.native_speech?(raw), armor_effect: points_unknown ? nil : ArmorTraining.effect(id: id, specialty: specialty, points: total_pts), weapon_effect: points_unknown ? nil : WeaponTraining.effect(id: id, specialty: specialty, points: total_pts), attack_profile: !points_unknown && id == 'weapon_specific' && specialty ? WeaponTraining.attack_profile(raw, specialty: specialty, points: total_pts) : nil, spell_effect: !points_unknown && id == 'spellcasting_specific' && specialty ? SpellTraining.effect(specialty: specialty, points: total_pts) : nil, requirements: reqs
          )
        end.freeze
      end

      public :build_invested_entries
    end
  end
end
