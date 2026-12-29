# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static weapon catalogs from JSON and evaluates weapon proficiency purely.

require 'json'
require_relative '../core/i18n'
require_relative '../core/skill_modifier'

module Fatal
  # Weapon proficiencies grant threshold-based effects, not +1 per invested point (pp. 393–394).
  class WeaponTraining
    GENERAL_TYPES = %w[bows_crossbows axes_clubs_hammers knives polearms swords tools].freeze
    ATTACK_TYPES = %w[S SA A].freeze
    EXTRA_ATTACK_STEPS = { 'S' => 100, 'SA' => 30, 'A' => 20 }.freeze

    def self.melee_catalog
      @melee_catalog ||= JSON.parse(File.read(File.expand_path('../../../data/weapons_melee.json', __dir__), encoding: 'UTF-8'))
    end

    def self.missile_catalog
      @missile_catalog ||= JSON.parse(File.read(File.expand_path('../../../data/equipment_missile.json', __dir__), encoding: 'UTF-8'))
    end

    def self.same_weapon?(first, second)
      return false unless first.is_a?(String) && second.is_a?(String)
      return true if first.casecmp?(second)

      first_id = catalog_weapon_id(first)
      !first_id.nil? && first_id == catalog_weapon_id(second)
    end

    def self.catalog_weapon_id(name)
      matches = melee_catalog.keys.select do |id|
        I18n.locales.any? { |locale| I18n.t(locale, "weapons.#{id}").casecmp?(name) }
      end
      matches.concat(missile_catalog.keys.select do |id|
        I18n.locales.any? { |locale| I18n.t(locale, "equipment.#{id}").casecmp?(name) }
      end)
      matches.one? ? matches.first : nil
    end

    def self.weapon_choice(choices, name)
      exact = choices.find { |key, _| key.casecmp?(name) }
      return exact.last if exact

      matches = choices.select { |key, _| same_weapon?(key, name) }
      matches.length == 1 ? matches.values.first : nil
    end

    private_class_method :weapon_choice

    def self.valid_attack_types?(character)
      choices = character['weapon_attack_types']
      return true if choices.nil?
      return false unless choices.is_a?(Hash) && choices.length <= 1000

      valid_names = choices.keys.all? do |name|
        name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
      end
      valid_names && choices.keys.map(&:downcase).uniq.length == choices.length && choices.values.all? { |type| ATTACK_TYPES.include?(type) }
    end

    def self.choose_attack_type(character, name, type)
      Rules.validate!(character)
      raise Error.new('errors.invalid_weapon_attack_type') unless name.is_a?(String) && (type.nil? || ATTACK_TYPES.include?(type))

      name = name.strip
      choices = (character['weapon_attack_types'] || {}).reject { |key, _| key.casecmp?(name) }
      choices[name] = type if type
      updated = character.merge('weapon_attack_types' => choices)
      raise Error.new('errors.invalid_weapon_attack_type') if name.empty? || !valid_attack_types?(updated)

      updated
    end

    def self.attack_type(character, name)
      return nil unless name.is_a?(String)

      weapon_choice(character['weapon_attack_types'] || {}, name)
    end

    def self.valid_general_types?(character)
      choices = character['weapon_general_types']
      return true if choices.nil?
      return false unless choices.is_a?(Hash) && choices.length <= 1000

      names = choices.keys
      names.all? { |name| name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/) } && names.map(&:downcase).uniq.length == names.length && choices.values.all? { |type| GENERAL_TYPES.include?(type) }
    end

    def self.choose_general_type(character, name, type)
      Rules.validate!(character)
      raise Error.new('errors.invalid_weapon_general_type') unless name.is_a?(String) && (type.nil? || GENERAL_TYPES.include?(type))

      name = name.strip
      choices = (character['weapon_general_types'] || {}).reject { |key, _| key.casecmp?(name) }
      choices[name] = type if type
      updated = character.merge('weapon_general_types' => choices)
      raise Error.new('errors.invalid_weapon_general_type') if name.empty? || !valid_general_types?(updated)

      updated
    end

    def self.weapon_category(character, name)
      return nil unless name.is_a?(String)

      weapon_choice(character['weapon_general_types'] || {}, name)
    end

    def self.general_points(character, category)
      summary = character['version'] >= 6 ? SkillLedger.summary(character) : {}
      invested = summary.sum do |(id, specialty), points|
        id == 'weapon_general_type' && general_type(specialty) == category ? points : 0
      end
      specialty = OccupationSkills.specialties(character)['weapon_general_type']
      professional = general_type(specialty) == category ? OccupationSkills.specialty_points(character, 'weapon_general_type', specialty) : 0
      invested + professional
    end

    def self.specific_points(character, weapon)
      return 0 unless weapon.is_a?(String)
      summary = character['version'] >= 6 ? SkillLedger.summary(character) : {}
      invested = summary.sum do |(id, specialty), points|
        id == 'weapon_specific' && same_weapon?(specialty, weapon) ? points : 0
      end
      invested + RacialSkills.weapon_points(character, 'weapon_specific', weapon) + RacialSkills.positive_points(character, 'weapon_specific', specialization: weapon) + OccupationSkills.weapon_points(character, 'weapon_specific', weapon) + OccupationSkills.specialty_points(character, 'weapon_specific', weapon)
    end

    def self.attack_profile(character, specialty:, points:)
      type = attack_type(character, specialty)
      return nil unless type

      dexterity = Rules.adjusted_abilities(character).fetch('Dexterity')
      hand = SkillModifier.for(dexterity.fetch('Hand-Eye Coordination'))
      agility = SkillModifier.for(Rules.effective_agility(character))
      base = case type
             when 'S' then hand
             when 'SA' then (2 * hand + agility).fdiv(3).truncate if hand && agility
             when 'A' then (hand + agility).fdiv(2).truncate if hand && agility
             else # type code here
             end
      category = weapon_category(character, specialty)
      general = category ? general_points(character, category) : nil
      learning = SkillLedger.learning_for(character, id: 'weapon_specific', specialization: specialty) || {}
      combats = learning.fetch('attempts', 0)
      specific_penalty = learning_penalty(points, combats)
      general_penalty = general.nil? ? nil : learning_penalty(general, combats)
      trained = base && general && general >= 5 && points >= 5
      total = trained ? base + (general - 5) / 5 + (points - 5) / 5 : nil
      { 'type' => type, 'base' => base, 'extra_attacks' => points / EXTRA_ATTACK_STEPS.fetch(type), 'category' => category, 'general_points' => general, 'total' => total, 'combats' => combats, 'specific_penalty' => specific_penalty, 'general_penalty' => general_penalty }
    end

    def self.learning_penalty(points, combats)
      return 0 if points >= 5

      -[5 - 2 * combats, 0].max
    end

    def self.general_type(name)
      return nil unless name.is_a?(String)

      GENERAL_TYPES.find do |id|
        ([id] + I18n.locales.map { |locale| I18n.t(locale, "weapon_types.#{id}") }).any? { |value| value.casecmp?(name) }
      end
    end

    def self.effect(id:, specialty:, points:)
      return nil unless %w[weapon_general_type weapon_specific].include?(id) && specialty.is_a?(String)
      raise ArgumentError, 'invalid weapon skill points' unless points.is_a?(Integer) && points >= 0
      return { 'status' => 'unknown_type' } if id == 'weapon_general_type' && !general_type(specialty)
      return { 'status' => 'incomplete', 'remaining' => 5 - points } if points < 5

      { 'status' => 'trained', 'bonus' => (points - 5) / 5 }
    end
  end
end
