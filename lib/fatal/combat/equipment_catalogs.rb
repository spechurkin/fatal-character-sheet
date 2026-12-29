# frozen_string_literal: true
# pattern: Functional Core
# Reason: Loads and exposes frozen Chapter 9 food/beverages, vehicles/vessels/siege/fortifications, and horse barding catalogs.

require 'json'

module Fatal
  module Combat
    # Additional Chapter 9 equipment catalogs (pp. 416-419, 421-430, 468).
    module EquipmentCatalogs
      FOOD_BEVERAGES_PATH = File.expand_path('../../../data/equipment_food_beverages.json', __dir__)
      VEHICLES_SIEGE_PATH = File.expand_path('../../../data/equipment_vehicles_siege.json', __dir__)
      BARDING_PATH = File.expand_path('../../../data/equipment_barding.json', __dir__)

      def self.food_beverages
        @food_beverages ||= JSON.parse(File.read(FOOD_BEVERAGES_PATH, encoding: 'UTF-8')).transform_values(&:freeze).freeze
      end

      def self.vehicles_siege
        @vehicles_siege ||= JSON.parse(File.read(VEHICLES_SIEGE_PATH, encoding: 'UTF-8')).transform_values(&:freeze).freeze
      end

      def self.barding
        @barding ||= JSON.parse(File.read(BARDING_PATH, encoding: 'UTF-8')).transform_values(&:freeze).freeze
      end
    end
  end
end
