# frozen_string_literal: true
# pattern: Functional Core

module Fatal
  module Domain
    # Equipment items, carried weight, and starting-funds balance (pp. 402-469).
    class WealthAndInventory
      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def has_inventory?
        @snapshot.supports?(:inventory)
      end

      def items
        @snapshot.choice(:inventory) || [].freeze
      end

      def carried_weight
        @snapshot.choice(:carried_weight)
      end

      def inventory_weight
        return @inventory_weight if defined?(@inventory_weight)

        @inventory_weight = has_inventory? ? Inventory.total(items) : 0.0
      end

      def manual_total_mismatch?
        return false unless has_inventory?

        carried_weight.nil? || (inventory_weight - carried_weight).abs > 0.000001
      end

      def known_cost_sp
        has_inventory? ? Inventory.known_cost(items) : 0.0
      end

      def purchase_cost_sp
        return @purchase_cost_sp if defined?(@purchase_cost_sp)

        @purchase_cost_sp = has_inventory? ? Inventory.purchase_cost(items) : nil
      end

      def remaining_funds_sp
        funds = @character.life_path.starting_funds_sp
        spent = purchase_cost_sp
        return nil unless funds && spent

        funds - spent
      end
    end
  end
end
