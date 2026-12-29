# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes damage from recorded armor and explicit interpretation choices.

require 'json'

module Fatal
  # Damage adjustments and missing table entries (pp. 475, 479-480).
  class ArmorDamage
    DATA_PATH = File.expand_path('../../../data/armor_damage.json', __dir__)
    STACKING = %w[additive sequential].freeze
    ROUNDING = %w[truncate ceil].freeze
    Result = Data.define(:exact, :rounded, :status, :modifiers)

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).freeze
    end

    def self.calculate(attack:, damage:, stacking: nil, rounding: nil)
      unless AttackCheck.valid_history?([attack]) && attack['outcome'] == 'hit' && damage.is_a?(Integer) && damage >= 0 && (stacking.nil? || STACKING.include?(stacking)) && (rounding.nil? || ROUNDING.include?(rounding))
        raise Error.new('errors.invalid_damage_calculation')
      end
      return Result.new(nil, nil, 'unknown_armor', nil) unless attack.key?('armor_layers')

      modifiers = attack['armor_layers'].map do |id|
        armor = Armor.catalog.fetch(id)
        next nil if attack['zone'] == 'face' && armor.key?('face_bonus') && armor['face_bonus'][attack['type']].nil?

        catalog[id]&.fetch('modifiers')&.fetch(attack['type'])
      end
      return Result.new(nil, nil, 'unknown_modifier', nil) if modifiers.any?(&:nil?)

      calculate_modifiers(damage: damage, modifiers: modifiers, stacking: stacking, rounding: rounding)
    end

    def self.calculate_modifiers(damage:, modifiers:, stacking:, rounding:)
      return Result.new(nil, nil, 'stacking_required', modifiers) if modifiers.length > 1 && stacking.nil?

      factor = if stacking == 'additive'
                 Rational(100 + modifiers.sum, 100)
               else
                 modifiers.reduce(Rational(1)) { |product, percent| product * Rational(100 + percent, 100) }
               end
      return Result.new(nil, nil, 'negative_factor', modifiers) if factor.negative?

      exact = damage * factor
      return Result.new(exact, exact.to_i, 'resolved', modifiers) if exact.denominator == 1
      return Result.new(exact, nil, 'rounding_required', modifiers) unless rounding

      Result.new(exact, rounding == 'ceil' ? exact.ceil : exact.truncate, 'resolved', modifiers)
    end

    def self.valid_record?(data, damage)
      return false unless data.is_a?(Hash) && data.keys.all? { |key| key.is_a?(String) } && data.keys.sort == %w[modifiers raw_damage rounding stacking] && data['raw_damage'].is_a?(Integer) && data['raw_damage'] >= 0 && data['modifiers'].is_a?(Array) && data['modifiers'].all? { |value| value.is_a?(Integer) && (-100..100).cover?(value) } && (data['stacking'].nil? || STACKING.include?(data['stacking'])) && (data['rounding'].nil? || ROUNDING.include?(data['rounding']))

      result = calculate_modifiers(damage: data['raw_damage'], modifiers: data['modifiers'], stacking: data['stacking'], rounding: data['rounding'])
      result.status == 'resolved' && result.rounded == damage
    end
  end
end
