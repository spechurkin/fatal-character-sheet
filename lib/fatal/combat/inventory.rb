# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static equipment catalog from JSON and validates/totals inventories purely.

require 'json'
require_relative '../core/i18n'
require_relative 'weapon_training'
require_relative 'armor'
require_relative 'equipment_catalogs'

module Fatal
  class Inventory
    CATALOG_PATH = File.expand_path('../../../data/equipment_common.json', __dir__)
    ALLOWED_KEYS = %w[
      catalog_id condition container_id equipped equipped_side instance_id
      integrity_damage name notes price_sp purchased quantity shield_mode
      shield_target weight
    ].freeze
    CONDITIONS = %w[new used worn damaged broken].freeze

    def self.catalog
      @catalog ||= begin
                     common = JSON.parse(File.read(CATALOG_PATH, encoding: 'UTF-8'))
                     weapons = WeaponTraining.melee_catalog.to_h do |id, item|
                       ["weapon_#{id}", { 'weight' => item.fetch('weight'), 'price_sp' => item['price_sp'], 'source_page' => item.fetch('source_page') }]
                     end
                     armor = Armor.catalog.select { |_id, item| !item['weight'].nil? }
                     extras = Combat::EquipmentCatalogs.food_beverages.merge(Combat::EquipmentCatalogs.barding).to_h do |id, item|
                       [id, { 'weight' => item.fetch('weight'), 'price_sp' => item['price_sp'], 'source_page' => item.fetch('page') }.freeze]
                     end
                     common.merge(weapons, WeaponTraining.missile_catalog, armor, extras).freeze
                   end
    end

    def self.valid?(items)
      return false unless items.is_a?(Array) && items.length <= 500

      items.all? do |item|
        valid_item?(item)
      end && Armor.compatible?(items) && total(items) <= 1_000_000
    end

    def self.valid_item?(item)
      return false unless item.is_a?(Hash) && (item.keys - ALLOWED_KEYS).empty?
      return false unless %w[name quantity weight].all? { |key| item.key?(key) }
      return false unless !item.key?('catalog_id') || (item['catalog_id'].is_a?(String) && catalog.key?(item['catalog_id']))
      return false unless !item.key?('purchased') || [true, false].include?(item['purchased'])
      return false unless !item.key?('equipped') || [true, false].include?(item['equipped'])
      return false unless Armor.valid_equipment?(item) && Armor.valid_integrity?(item)
      return false unless !item.key?('price_sp') || (item['price_sp'].is_a?(Numeric) && item['price_sp'].finite? && item['price_sp'] >= 0 && item['price_sp'] <= 1_000_000)
      return false unless item['name'].is_a?(String) && item['name'] == item['name'].strip && !item['name'].empty? && item['name'].length <= 100 && !item['name'].match?(/[[:cntrl:]|]/)
      return false unless item['quantity'].is_a?(Integer) && (1..10_000).cover?(item['quantity'])
      return false unless item['weight'].is_a?(Numeric) && item['weight'].finite? && item['weight'] >= 0 && item['weight'] <= 1_000_000
      return false unless !item.key?('instance_id') || (item['instance_id'].is_a?(String) && !item['instance_id'].empty? && item['instance_id'].length <= 64)
      return false unless !item.key?('container_id') || item['container_id'].nil? || (item['container_id'].is_a?(String) && !item['container_id'].empty? && item['container_id'].length <= 64)
      return false unless !item.key?('condition') || CONDITIONS.include?(item['condition'])
      return false unless !item.key?('notes') || (item['notes'].is_a?(String) && item['notes'].length <= 500 && !item['notes'].match?(/[[:cntrl:]]/))

      true
    end

    def self.extra_catalog_ids_by_name
      @extra_catalog_ids_by_name ||= begin
                                       merged = Combat::EquipmentCatalogs.food_beverages
                                                                         .merge(Combat::EquipmentCatalogs.barding)
                                                                         .merge(Combat::EquipmentCatalogs.vehicles_siege)
                                       merged.each_with_object({}) { |(id, spec), map| map[spec.fetch('name')] = id }.freeze
                                     end
    end

    def self.display_name(item, locale:)
      return I18n.t(locale, "equipment.#{item['catalog_id']}") if item['catalog_id']

      raw_name = item.fetch('name')
      extra_id = extra_catalog_ids_by_name[raw_name]
      extra_id ? I18n.t(locale, "equipment.#{extra_id}") : raw_name
    end

    def self.identify(name, locale:)
      matches = catalog.keys.select { |id| I18n.t(locale, "equipment.#{id}") == name }
      matches.one? ? matches.first : nil
    end

    def self.total(items)
      items.sum { |item| item.fetch('quantity') * Rational(item.fetch('weight').to_s) }.to_f
    end

    def self.known_cost(items)
      items.sum { |item| item.fetch('quantity') * Rational(item.fetch('price_sp', 0).to_s) }
    end

    def self.purchase_cost(items)
      purchased = items.select { |item| item['purchased'] }
      return nil unless purchased.all? { |item| item.key?('price_sp') }

      known_cost(purchased)
    end

    def self.replace(character, items)
      Rules.validate!(character)
      raise Error.new('errors.invalid_inventory') unless valid?(items)

      character.merge('inventory' => items.map(&:dup), 'carried_weight' => total(items))
    end
  end
end
