# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates skill prerequisites against current character state.

require_relative 'skill'

module Fatal
  # Current direct requirements, not a reconstruction of eligibility in past years.
  class SkillRequirements
    CONFIRMED_CASTERS = %w[chancellor druid hierophant mage sorcerer].freeze

    def self.evaluate(character, id:, specialization: nil)
      definition = SkillDefinition.catalog.fetch(id)
      summary = character['version'] >= 6 ? SkillLedger.summary(character) : {}
      occ_weapon = OccupationSkills.weapon_points(character, id, specialization)
      sense_points = Senses::IDS.include?(id) ? Senses.points(character, id) : 0
      own_points = if occ_weapon.nil? || sense_points.nil?
                     nil
                   else
                     points_for(summary, id, specialization) +
                       OccupationSkills.generic_points(character, id) +
                       occ_weapon +
                       OccupationSkills.specialty_points(character, id, specialization) +
                       RacialSkills.weapon_points(character, id, specialization) +
                       RacialSkills.positive_points(character, id, specialization: specialization) +
                       sense_points
                   end
      scores = Rules.adjusted_abilities(character).values.reduce({}, :merge)
      abilities = Rules.domain_for(character).abilities
      definition.requirements.map do |rule|
        status = case rule['type']
                 when 'ability_score'
                   score = scores[rule.fetch('ability')]
                   if !abilities.ability_resolved?(rule.fetch('ability')) || score.nil? || (rule['table_limit'] && !(1..rule['table_limit']).cover?(score))
                     'unknown'
                   else
                     score >= rule.fetch('minimum') ? 'met' : 'unmet'
                   end
                 when 'creation_points'
                   own_points.nil? ? 'unknown' : (own_points >= rule.fetch('minimum') ? 'met' : 'unmet')
                 when 'literacy'
                   literacy_status(character, summary)
                 when 'weapon_points'
                   weapon_status(character, summary, specialization, rule)
                 when 'skill_modifier'
                   skill_status(character, summary, rule)
                 when 'caster_occupation'
                   CONFIRMED_CASTERS.include?(OccupationSkills.occupation_id(character)) ? 'met' : 'unknown'
                 else
                   'unknown'
                 end
        rule.merge('status' => status)
      end
    end

    def self.points_for(summary, id, specialization)
      summary.sum do |(skill_id, name), points|
        matches = if specialization.nil?
                    name.nil?
                  else
                    if SkillLedger::WEAPON_SPECIALIZATIONS.include?(skill_id)
                      WeaponTraining.same_weapon?(name, specialization)
                    elsif skill_id == 'armor_general_type' && ArmorTraining.general_type(specialization)
                      ArmorTraining.general_type(name) == ArmorTraining.general_type(specialization)
                    else
                      name.is_a?(String) && name.casecmp?(specialization)
                    end
                  end
        skill_id == id && matches ? points : 0
      end
    end

    private_class_method :points_for

    def self.literacy_status(character, summary)
      return 'met' if Languages.druid_literacy_status(character) == 'met'
      if character['version'] >= 7 && character.dig('social', 'class_roll')
        social = character.fetch('social')
        row = Social.row(race: character.fetch('race'), roll: social['class_roll'], birth_status: social['birth_status'])
        return 'met' if row && row[3]
      end
      return 'met' if summary.any? { |(id, name), points| id == 'language_read_write' && name && points.positive? }
      return 'met' if OccupationSkills.specialties(character).key?('language_read_write') && OccupationSkills.specialty_points(character, 'language_read_write', OccupationSkills.specialties(character)['language_read_write']).positive?

      'unknown'
    end

    private_class_method :literacy_status

    def self.weapon_status(character, summary, specialization, rule)
      return 'unknown' if specialization.nil?
      points = points_for(summary, rule.fetch('skill_id'), specialization)
      points += RacialSkills.weapon_points(character, rule.fetch('skill_id'), specialization)
      points += RacialSkills.positive_points(character, rule.fetch('skill_id'), specialization: specialization)
      occ_weapon = OccupationSkills.weapon_points(character, rule.fetch('skill_id'), specialization)
      return 'unknown' if occ_weapon.nil?

      points += occ_weapon
      return 'met' if points >= rule.fetch('minimum')
      return 'unknown' if RacialSkills::WEAPON_CHOICES.include?(character['race']) && !character['racial_weapon']
      occupation = OccupationSkills.occupation_id(character)
      return 'unknown' if OccupationSkills.weapons_pending?(character)
      return 'unknown' if occupation && !OccupationSkills.complete?(character)

      'unmet'
    end

    private_class_method :weapon_status

    def self.skill_status(character, summary, rule)
      id = rule.fetch('skill_id')
      invested = points_for(summary, id, nil)
      racial_points = RacialSkills.positive_points(character, id)
      occupational = OccupationSkills.generic_points(character, id)
      return 'unknown' if invested.zero? && racial_points.zero? && occupational.zero? && !Senses.points(character, id)

      definition = SkillDefinition.catalog.fetch(id)
      learning = SkillLedger.learning_for(character, id: id) || {}
      modifier = Skill.new(definition: definition, initial_points: invested, learning_curve_variant: learning['variant'], learning_attempts: learning.fetch('attempts', 0), learning_secondary_attempts: learning.fetch('secondary_attempts', 0)).total_modifier(character)
      return 'unknown' if modifier.nil?

      return 'met' if modifier >= rule.fetch('minimum')
      return 'unknown' if character['version'] < 8 || !OccupationSkills.complete?(character)

      'unmet'
    end

    private_class_method :skill_status
  end
end
