# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements pure inventory transactions, container capacity checks, encumbrance tiers, and armor/load effects.

require_relative '../anatomy/movement'
require_relative '../anatomy/strength'
require_relative '../effects/effect'
require_relative 'armor'
require_relative 'currency'
require_relative 'inventory'

module Fatal
  module Combat
    # Carrying capacities, market buy/sell/transfer, racial armor scaling, and encumbrance rules (pp. 401-402, 455-469).
    module Economy
      # Container Carrying Capacity table (p. 469). Weight capacity in lbs; fluid volume noted separately.
      CARRYING_CAPACITIES = {
        'ballantion' => { dimensions: '2" x 2" x 3"', weight_lb: 1, coins: 10 },
        'backpack_leather' => { dimensions: '18" x 12" x 2"', weight_lb: 30, coins: 400 },
        'backpack_straw' => { dimensions: "2' x 2' x 2'", weight_lb: 10, coins: 500 },
        'barrel' => { dimensions: "4' x 30\" x 30\"", weight_lb: 217, gallons: 31, coins: 10_850 },
        'bucket_metal' => { dimensions: "1' x 1' x 1'", weight_lb: 20, coins: 250 },
        'bucket_wood' => { dimensions: "1' x 1' x 1'", weight_lb: 10, coins: 250 },
        'chest_wood' => { dimensions: "3' x 2' x 2'", weight_lb: 100, coins: 5_000 },
        'flask' => { dimensions: '4" x 4" x 5"', weight_lb: 2, fluid: '1 pint', coins: nil },
        'pouch_belt' => { dimensions: '6" x 2" x 8"', weight_lb: 5, coins: 50 },
        'sack' => { dimensions: '8" x 8" x 8"', weight_lb: 4, coins: 200 },
        'saddlebag' => { dimensions: '24" x 10" x 10"', weight_lb: 20, coins: 1_000 },
        'tankard' => { dimensions: '4" x 4" x 8"', weight_lb: 2, fluid: '1 pint', coins: 50 },
        'vial' => { dimensions: '1" x 1" x 2"', weight_lb: Rational(1, 16), fluid: '1 fluid ounce', coins: nil },
        'wine_bottle' => { dimensions: '4" x 4" x 10"', weight_lb: Rational(7, 2), fluid: '0.5 gallon', coins: nil },
        'wineskin' => { dimensions: '4" x 4" x 10"', weight_lb: Rational(7, 2), fluid: '0.5 gallon', coins: nil }
      }.transform_values(&:freeze).freeze

      # Racial armor cost percentage in own society (p. 455; Bugbear not specified).
      RACE_ARMOR_COST_SCALE = {
        'Anakim' => Rational(200, 100),
        'Bugbear' => nil,
        'Dwarf' => Rational(75, 100),
        'Elf' => Rational(67, 100),
        'Human' => Rational(100, 100),
        'Kobold' => Rational(75, 100),
        'Ogre' => Rational(300, 100),
        'Troll, Subterranean' => Rational(150, 100)
      }.freeze

      # Racial armor weight percentage (p. 455).
      RACE_ARMOR_WEIGHT_SCALE = {
        'Anakim' => Rational(150, 100),
        'Bugbear' => Rational(150, 100),
        'Dwarf' => Rational(75, 100),
        'Elf' => Rational(67, 100),
        'Human' => Rational(100, 100),
        'Kobold' => Rational(75, 100),
        'Ogre' => Rational(200, 100),
        'Troll' => Rational(150, 100)
      }.freeze

      def self.scaled_armor_price(base_price_sp, race:)
        return nil unless finite_number?(base_price_sp) && race.is_a?(String)

        scale = RACE_ARMOR_COST_SCALE[race] || RACE_ARMOR_COST_SCALE[race.split(',').first]
        scale ? (Rational(base_price_sp.to_s) * scale) : nil
      end

      def self.scaled_armor_weight(base_weight, race:)
        return nil unless finite_number?(base_weight) && race.is_a?(String)

        scale = RACE_ARMOR_WEIGHT_SCALE[race] || RACE_ARMOR_WEIGHT_SCALE[race.split(',').first]
        scale ? (Rational(base_weight.to_s) * scale) : nil
      end

      def self.buy(character, catalog_id: nil, name: nil, weight: nil, price_sp: nil, quantity: 1, used: false, container_id: nil, instance_id: nil)
        Rules.validate!(character)
        raise Error.new('errors.invalid_inventory') unless quantity.is_a?(Integer) && quantity.positive?

        entry = catalog_id ? Inventory.catalog[catalog_id] : nil
        raise Error.new('errors.invalid_inventory') if catalog_id && entry.nil?

        item_name = name || (catalog_id ? catalog_id.tr('_', ' ').capitalize : nil)
        race = character.fetch('race')
        scaled_weight = catalog_id&.start_with?('armor_') && entry['weight'] ? scaled_armor_weight(entry['weight'], race: race) : nil
        raise Error.new('errors.invalid_inventory') if !weight.nil? && !finite_number?(weight)
        raise Error.new('errors.invalid_currency') if !price_sp.nil? && (!finite_number?(price_sp) || price_sp.negative?)

        raw_weight = if !weight.nil?
                       weight
                     elsif scaled_weight
                       scaled_weight.denominator == 1 ? scaled_weight.to_i : scaled_weight.to_f
                     elsif catalog_id&.start_with?('armor_') && entry['weight']
                       nil
                     else
                       entry&.fetch('weight', nil)
                     end
        raw_price = if !price_sp.nil?
                      price_sp
                    elsif catalog_id&.start_with?('armor_') && entry['price_sp']
                      scaled = scaled_armor_price(entry['price_sp'], race: race)
                      raise Error.new('errors.armor_price_unresolved') if scaled.nil?

                      scaled
                    else
                      entry&.fetch('price_sp', nil)
                    end
        raise Error.new('errors.invalid_inventory') if item_name.nil? || raw_weight.nil?

        unit_price = used && raw_price ? Rational(raw_price.to_s) * Rational(1, 2) : (raw_price ? Rational(raw_price.to_s) : nil)
        updated = character
        if unit_price
          raise Error.new('errors.invalid_currency') unless character.key?('purse')

          total_cost_sp = unit_price * quantity
          updated = updated.merge('purse' => Currency.subtract(character['purse'], cost_sp: total_cost_sp))
        end

        item = {
          'name' => item_name.strip,
          'quantity' => quantity,
          'weight' => raw_weight,
          'purchased' => true,
          'condition' => used ? 'used' : 'new'
        }
        item['catalog_id'] = catalog_id if catalog_id
        item['price_sp'] = unit_price.to_f if unit_price
        item['container_id'] = container_id if container_id
        item['instance_id'] = instance_id if instance_id

        items = updated.fetch('inventory', []) + [item]
        Inventory.replace(updated, items)
      end

      def self.sell(character, index:, quantity: 1, used_ratio: Rational(1, 2))
        Rules.validate!(character)
        raise Error.new('errors.invalid_currency') unless finite_number?(used_ratio) && used_ratio >= 0

        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item && quantity.is_a?(Integer) && quantity.positive? && quantity <= item.fetch('quantity')

        effective_ratio = item['condition'] == 'used' ? Rational(1) : used_ratio
        unit_price = item.key?('price_sp') ? Rational(item['price_sp'].to_s) * effective_ratio : nil
        if item['quantity'] == quantity
          items.delete_at(index)
        else
          item['quantity'] -= quantity
        end

        updated = Inventory.replace(character, items)
        if unit_price
          purse = updated.fetch('purse', { 'gp' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 })
          added_bp = (unit_price * quantity * 16).truncate
          updated = updated.merge('purse' => Currency.add(purse, { 'bp' => added_bp }))
        end
        updated
      end

      def self.transfer(from_char, to_char, index:, quantity: 1)
        Rules.validate!(from_char)
        Rules.validate!(to_char)
        from_items = from_char.fetch('inventory', []).map(&:dup)
        source = from_items[index]
        raise Error.new('errors.invalid_inventory') unless source && quantity.is_a?(Integer) && quantity.positive? && quantity <= source.fetch('quantity')

        moved = source.merge('quantity' => quantity, 'equipped' => false)
        moved.delete('container_id')
        moved.delete('equipped_side')
        moved.delete('shield_target')
        moved.delete('shield_mode')
        if source['quantity'] == quantity
          from_items.delete_at(index)
        else
          source['quantity'] -= quantity
        end

        to_items = to_char.fetch('inventory', []).map(&:dup) + [moved]
        [Inventory.replace(from_char, from_items), Inventory.replace(to_char, to_items)]
      end

      def self.equip(character, index:, side: nil)
        Rules.validate!(character)
        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item

        item['equipped'] = true
        item['equipped_side'] = side if side
        Inventory.replace(character, items)
      end

      def self.unequip(character, index:)
        Rules.validate!(character)
        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item

        item['equipped'] = false
        item.delete('equipped_side')
        item.delete('shield_target')
        item.delete('shield_mode')
        Inventory.replace(character, items)
      end

      def self.consume(character, index:, quantity: 1)
        Rules.validate!(character)
        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item && quantity.is_a?(Integer) && quantity.positive? && quantity <= item.fetch('quantity')

        if item['quantity'] == quantity
          items.delete_at(index)
        else
          item['quantity'] -= quantity
        end
        Inventory.replace(character, items)
      end

      def self.repair(character, index:, cost_sp: 0)
        Rules.validate!(character)
        raise Error.new('errors.invalid_currency') unless cost_sp.is_a?(Numeric) && !cost_sp.is_a?(Complex) && cost_sp.finite? && cost_sp >= 0

        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item

        item['integrity_damage'] = 0 if item.key?('integrity_damage')
        item['condition'] = 'used' if %w[damaged broken worn].include?(item['condition'])
        updated = Inventory.replace(character, items)
        if cost_sp.positive?
          raise Error.new('errors.invalid_currency') unless updated.key?('purse')

          updated = updated.merge('purse' => Currency.subtract(updated['purse'], cost_sp: cost_sp))
        end
        updated
      end

      def self.container_load(items, container_instance_id:)
        items.sum do |item|
          item['container_id'] == container_instance_id ? Rational(item.fetch('weight').to_s) * item.fetch('quantity') : Rational(0)
        end
      end

      def self.pack_into_container(character, index:, container_instance_id:)
        Rules.validate!(character)
        items = character.fetch('inventory', []).map(&:dup)
        item = items[index]
        container = items.find { |i| i['instance_id'] == container_instance_id }
        raise Error.new('errors.invalid_inventory') unless item && container && index != items.index(container)

        cap = CARRYING_CAPACITIES[container['catalog_id']]
        if cap && item['container_id'] != container_instance_id
          other_items = items.each_with_index.reject { |_, i| i == index }.map(&:first)
          new_load = container_load(other_items, container_instance_id: container_instance_id) + (Rational(item.fetch('weight').to_s) * item.fetch('quantity'))
          raise Error.new('errors.container_capacity_exceeded') if new_load > cap.fetch(:weight_lb)
        end

        item['container_id'] = container_instance_id
        Inventory.replace(character, items)
      end

      # Maps weight load / Dead Lift ratio to named Corebook tier (p. 469).
      def self.encumbrance_tier(load:, dead_lift:, rule_settings: Core::RuleSettings.default)
        return nil unless finite_number?(load) && load >= 0 && finite_positive?(dead_lift)

        factor = Movement.encumbrance(load: load, dead_lift: dead_lift)
        if factor.nil? && rule_settings.encumbrance_gap_policy == :lower_tier
          pct = (Rational(load.to_s) * 100) / Rational(dead_lift.to_s)
          return :unencumbered if pct <= 26
          return :light if pct <= 51
          return :moderate if pct <= 76
          return :heavy if pct <= 95

          return :immobile
        end
        return nil unless factor

        case factor
        when Rational(1) then :unencumbered
        when Rational(3, 4) then :light
        when Rational(1, 2) then :moderate
        when Rational(1, 4) then :heavy
        else :immobile
        end
      end

      def self.dead_lift_for(character)
        str = Rules.adjusted_abilities(character).fetch('Physique').fetch('Strength')
        Strength.lifting(str)&.fetch('dead_lift')
      end

      def self.pull_capacity(character)
        dl = dead_lift_for(character)
        wt = Rules.domain_for(character).anatomy.current_body&.fetch('weight_pounds', nil)
        dl && wt&.positive? ? dl + wt : nil
      end

      def self.push_capacity(character)
        str = Rules.adjusted_abilities(character).fetch('Physique').fetch('Strength')
        bp = Strength.bench_press(str)
        wt = Rules.domain_for(character).anatomy.current_body&.fetch('weight_pounds', nil)
        bp && wt&.positive? ? bp + wt : nil
      end

      def self.pull_duration_rounds(character, weight:, roll_1d4:)
        cap = pull_capacity(character)
        return nil unless cap && finite_positive?(weight) && (1..4).cover?(roll_1d4)

        (Rational(cap.to_s) / Rational(weight.to_s)) * roll_1d4
      end

      def self.push_duration_rounds(character, weight:, roll_1d4:)
        cap = push_capacity(character)
        return nil unless cap && finite_positive?(weight) && (1..4).cover?(roll_1d4)

        (Rational(cap.to_s) / Rational(weight.to_s)) * roll_1d4
      end

      def self.finite_number?(value)
        value.is_a?(Numeric) && !value.is_a?(Complex) && value.finite?
      end

      def self.finite_positive?(value)
        finite_number?(value) && value.positive?
      end

      # Emits active EffectEngine penalties for worn armor (p. 455-461) and encumbrance (p. 469).
      def self.effects_for(character)
        Rules.validate!(character)
        effects = []
        items = character.fetch('inventory', [])

        items.each_with_index do |item, idx|
          armor = item['catalog_id'] && Armor.catalog[item['catalog_id']]
          next unless armor && Armor.active?(item)

          multiplier = item['equipped_side'] == 'both' ? 2 : 1
          name = item['name'] || item['catalog_id']
          if armor['hide']&.nonzero?
            effects << Effects::Effect.new(
              id: "armor_hide_#{idx}", name: "#{name} Hide", source_type: :equipment,
              target: 'skill.hide', operation: :add, value: armor['hide'] * multiplier, source_page: 456
            )
          end
          if armor['silence']&.nonzero?
            effects << Effects::Effect.new(
              id: "armor_silence_#{idx}", name: "#{name} Silence", source_type: :equipment,
              target: 'skill.silence', operation: :add, value: armor['silence'] * multiplier, source_page: 456
            )
          end
          if armor['vision_sound_penalty']&.nonzero?
            effects << Effects::Effect.new(
              id: "armor_vision_#{idx}", name: "#{name} Vision", source_type: :equipment,
              target: 'sub_ability.Vision', operation: :add, value: armor['vision_sound_penalty'] * multiplier, source_page: 455
            )
            effects << Effects::Effect.new(
              id: "armor_sound_#{idx}", name: "#{name} Sound", source_type: :equipment,
              target: 'skill.sound', operation: :add, value: armor['vision_sound_penalty'] * multiplier, source_page: 455
            )
          end
          if armor['hand_eye_penalty']&.nonzero?
            effects << Effects::Effect.new(
              id: "armor_hand_eye_#{idx}", name: "#{name} Hand-Eye", source_type: :equipment,
              target: 'sub_ability.Hand-Eye Coordination', operation: :add, value: armor['hand_eye_penalty'] * multiplier, source_page: 461
            )
          end
        end

        load_wt = character['carried_weight'] || Inventory.total(items)
        dl = dead_lift_for(character)
        if dl
          factor = Movement.encumbrance(load: load_wt, dead_lift: dl)
          if factor && factor != Rational(1)
            effects << Effects::Effect.new(
              id: 'encumbrance_speed', name: "Encumbrance (#{encumbrance_tier(load: load_wt, dead_lift: dl)})",
              source_type: :equipment, target: 'movement.sprint_factor',
              operation: :override, value: factor.to_f, source_page: 469
            )
          end
        end

        effects.freeze
      end
    end
  end
end
