# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 14 Individual/Hoard treasure tables, Gems, Jewelry, and Plunder generation purely.

require_relative '../core/dice_engine'
require_relative '../core/error'
require_relative 'currency'

module Fatal
  module Combat
    # Chapter 14 Treasure, Hoards, Gems, Jewelry, and Plunder (pp. 764-772).
    module Treasure
      CATEGORIES = %w[bronze copper silver electrum gold gems jewelry plunder magical].freeze

      # Row: [roll_range, { category => [th, dice_expr] }]
      INDIVIDUAL_TABLE = [
        [-999..15, { 'bronze' => [30, '1d12'], 'copper' => [30, '1d10'], 'silver' => [17, '1d8'], 'electrum' => [30, '1d6'], 'gold' => [29, '1d4'], 'gems' => [30, '1'], 'jewelry' => [30, '1'], 'plunder' => [30, '1'], 'magical' => [30, '1'] }],
        [16..18, { 'bronze' => [30, '1d20'], 'copper' => [30, '1d12'], 'silver' => [17, '1d10'], 'electrum' => [30, '1d8'], 'gold' => [29, '1d6'], 'gems' => [30, '1'], 'jewelry' => [30, '1'], 'plunder' => [30, '1'], 'magical' => [30, '1'] }],
        [19..21, { 'bronze' => [30, '2d20'], 'copper' => [30, '1d20'], 'silver' => [17, '1d10'], 'electrum' => [30, '1d10'], 'gold' => [29, '1d8'], 'gems' => [30, '1d4'], 'jewelry' => [30, '1d4'], 'plunder' => [30, '1d4'], 'magical' => [30, '1'] }],
        [22..23, { 'bronze' => [30, '3d20'], 'copper' => [30, '2d20'], 'silver' => [17, '1d12'], 'electrum' => [30, '1d12'], 'gold' => [29, '1d10'], 'gems' => [30, '1d4'], 'jewelry' => [29, '1d4'], 'plunder' => [26, '1d4'], 'magical' => [30, '1d4'] }],
        [24..25, { 'bronze' => [30, '4d20'], 'copper' => [30, '3d20'], 'silver' => [17, '1d20'], 'electrum' => [30, '1d20'], 'gold' => [29, '1d12'], 'gems' => [26, '1d6'], 'jewelry' => [26, '1d4'], 'plunder' => [24, '1d6'], 'magical' => [30, '1d4'] }],
        [26..27, { 'bronze' => [30, '1d100'], 'copper' => [30, '4d20'], 'silver' => [17, '2d20'], 'electrum' => [30, '2d20'], 'gold' => [29, '1d20'], 'gems' => [24, '1d8'], 'jewelry' => [24, '1d6'], 'plunder' => [23, '1d6'], 'magical' => [30, '1d4'] }],
        [28..29, { 'bronze' => [30, '5d100'], 'copper' => [30, '1d100'], 'silver' => [17, '3d20'], 'electrum' => [30, '3d20'], 'gold' => [29, '2d20'], 'gems' => [23, '1d10'], 'jewelry' => [23, '1d6'], 'plunder' => [22, '1d8'], 'magical' => [30, '1d6'] }],
        [30..999, { 'bronze' => [30, '1d1000'], 'copper' => [30, '5d100'], 'silver' => [17, '1d100'], 'electrum' => [30, '1d100'], 'gold' => [26, '3d20'], 'gems' => [23, '1d12'], 'jewelry' => [22, '1d6'], 'plunder' => [21, '1d8'], 'magical' => [26, '1d6'] }]
      ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

      HOARD_SIZE_TABLE = [
        [3..17, 'small'],
        [18..24, 'medium'],
        [25..29, 'large'],
        [30..30, 'colossal']
      ].freeze

      SMALL_HOARD = [
        [-999..15, { 'bronze' => [23, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [20, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [19, '2d20'], 'gems' => [24, '2d6'], 'jewelry' => [26, '1d4'], 'plunder' => [29, '2d6'], 'magical' => [30, '1d6'] }],
        [16..18, { 'bronze' => [24, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [13, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [20, '2d20'], 'gems' => [23, '2d6'], 'jewelry' => [24, '1d4'], 'plunder' => [25, '2d6'], 'magical' => [29, '1d6'] }],
        [19..21, { 'bronze' => [25, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [3, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [13, '2d20'], 'gems' => [20, '2d6'], 'jewelry' => [23, '1d4'], 'plunder' => [24, '2d6'], 'magical' => [28, '1d6'] }],
        [22..23, { 'bronze' => [26, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [13, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [3, '2d20'], 'gems' => [13, '2d6'], 'jewelry' => [20, '1d4'], 'plunder' => [23, '2d6'], 'magical' => [27, '1d6'] }],
        [24..25, { 'bronze' => [27, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [20, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [13, '2d20'], 'gems' => [3, '2d6'], 'jewelry' => [13, '1d4'], 'plunder' => [20, '2d6'], 'magical' => [26, '1d6'] }],
        [26..27, { 'bronze' => [28, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [23, '1d100'], 'electrum' => [21, '3d20'], 'gold' => [20, '2d20'], 'gems' => [13, '2d6'], 'jewelry' => [3, '1d4'], 'plunder' => [13, '2d6'], 'magical' => [25, '1d6'] }],
        [28..29, { 'bronze' => [29, '1d1000'], 'copper' => [29, '5d100'], 'silver' => [27, '1d100'], 'electrum' => [24, '3d20'], 'gold' => [23, '2d20'], 'gems' => [23, '2d6'], 'jewelry' => [20, '1d4'], 'plunder' => [3, '2d6'], 'magical' => [24, '1d6'] }],
        [30..999, { 'bronze' => [30, '2d1000'], 'copper' => [29, '1d1000'], 'silver' => [28, '5d100'], 'electrum' => [26, '1d100'], 'gold' => [25, '3d20'], 'gems' => [23, '2d10'], 'jewelry' => [20, '2d6'], 'plunder' => [13, '2d10'], 'magical' => [3, '2d6'] }]
      ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

      MEDIUM_HOARD = [
        [-999..15, { 'bronze' => [23, '2d1000'], 'copper' => [22, '1d1000'], 'silver' => [20, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [23, '1d100'], 'gems' => [24, '2d10'], 'jewelry' => [26, '2d6'], 'plunder' => [29, '2d10'], 'magical' => [30, '1d6'] }],
        [16..18, { 'bronze' => [24, '2d1000'], 'copper' => [23, '1d1000'], 'silver' => [13, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [20, '1d100'], 'gems' => [23, '2d10'], 'jewelry' => [24, '2d6'], 'plunder' => [25, '2d10'], 'magical' => [29, '1d6'] }],
        [19..21, { 'bronze' => [25, '2d1000'], 'copper' => [24, '1d1000'], 'silver' => [3, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [13, '1d100'], 'gems' => [20, '2d10'], 'jewelry' => [23, '2d6'], 'plunder' => [24, '2d10'], 'magical' => [28, '1d6'] }],
        [22..23, { 'bronze' => [26, '2d1000'], 'copper' => [25, '1d1000'], 'silver' => [13, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [3, '1d100'], 'gems' => [16, '2d10'], 'jewelry' => [20, '2d6'], 'plunder' => [23, '2d10'], 'magical' => [27, '1d8'] }],
        [24..25, { 'bronze' => [27, '2d1000'], 'copper' => [26, '1d1000'], 'silver' => [20, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [13, '1d100'], 'gems' => [3, '2d10'], 'jewelry' => [13, '2d6'], 'plunder' => [20, '2d10'], 'magical' => [26, '1d8'] }],
        [26..27, { 'bronze' => [28, '2d1000'], 'copper' => [27, '1d1000'], 'silver' => [23, '5d100'], 'electrum' => [21, '2d100'], 'gold' => [20, '1d100'], 'gems' => [13, '2d10'], 'jewelry' => [3, '2d6'], 'plunder' => [13, '2d10'], 'magical' => [25, '1d8'] }],
        [28..29, { 'bronze' => [29, '2d1000'], 'copper' => [28, '1d1000'], 'silver' => [24, '5d100'], 'electrum' => [24, '2d100'], 'gold' => [23, '1d100'], 'gems' => [20, '2d10'], 'jewelry' => [13, '2d6'], 'plunder' => [3, '2d10'], 'magical' => [24, '1d8'] }],
        [30..999, { 'bronze' => [30, '5d1000'], 'copper' => [29, '2d1000'], 'silver' => [26, '1d1000'], 'electrum' => [26, '8d100'], 'gold' => [24, '5d100'], 'gems' => [23, '2d20'], 'jewelry' => [20, '2d10'], 'plunder' => [13, '2d20'], 'magical' => [3, '2d8'] }]
      ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

      LARGE_HOARD = [
        [-999..15, { 'bronze' => [18, '5d1000'], 'copper' => [13, '2d1000'], 'silver' => [20, '1d1000'], 'electrum' => [21, '8d100'], 'gold' => [23, '5d100'], 'gems' => [24, '2d20'], 'jewelry' => [26, '2d10'], 'plunder' => [29, '2d20'], 'magical' => [30, '1d12'] }],
        [16..18, { 'bronze' => [20, '5d1000'], 'copper' => [3, '2d1000'], 'silver' => [13, '1d1000'], 'electrum' => [20, '8d100'], 'gold' => [20, '5d100'], 'gems' => [23, '2d20'], 'jewelry' => [25, '2d10'], 'plunder' => [26, '2d20'], 'magical' => [29, '1d12'] }],
        [19..21, { 'bronze' => [22, '5d1000'], 'copper' => [13, '2d1000'], 'silver' => [3, '1d1000'], 'electrum' => [20, '8d100'], 'gold' => [13, '5d100'], 'gems' => [20, '2d20'], 'jewelry' => [23, '2d10'], 'plunder' => [24, '2d20'], 'magical' => [28, '1d12'] }],
        [22..23, { 'bronze' => [24, '5d1000'], 'copper' => [20, '2d1000'], 'silver' => [13, '1d1000'], 'electrum' => [20, '8d100'], 'gold' => [3, '5d100'], 'gems' => [13, '2d20'], 'jewelry' => [20, '2d10'], 'plunder' => [23, '2d20'], 'magical' => [27, '1d20'] }],
        [24..25, { 'bronze' => [26, '5d1000'], 'copper' => [23, '2d1000'], 'silver' => [20, '1d1000'], 'electrum' => [21, '8d100'], 'gold' => [13, '5d100'], 'gems' => [3, '2d20'], 'jewelry' => [13, '2d10'], 'plunder' => [20, '2d20'], 'magical' => [26, '1d20'] }],
        [26..27, { 'bronze' => [28, '5d1000'], 'copper' => [24, '2d1000'], 'silver' => [23, '1d1000'], 'electrum' => [22, '8d100'], 'gold' => [20, '5d100'], 'gems' => [13, '2d20'], 'jewelry' => [3, '2d10'], 'plunder' => [13, '2d20'], 'magical' => [25, '1d20'] }],
        [28..29, { 'bronze' => [29, '5d1000'], 'copper' => [26, '2d1000'], 'silver' => [24, '1d1000'], 'electrum' => [23, '8d100'], 'gold' => [23, '5d100'], 'gems' => [20, '2d20'], 'jewelry' => [13, '2d10'], 'plunder' => [3, '2d20'], 'magical' => [24, '1d20'] }],
        [30..999, { 'bronze' => [30, '10d1000'], 'copper' => [29, '5d1000'], 'silver' => [28, '2d1000'], 'electrum' => [26, '1d1000'], 'gold' => [24, '1d1000'], 'gems' => [23, '1d100'], 'jewelry' => [20, '2d20'], 'plunder' => [13, '1d100'], 'magical' => [3, '2d20'] }]
      ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

      COLOSSAL_HOARD = [
        [-999..15, { 'bronze' => [13, '10d1000'], 'copper' => [13, '5d1000'], 'silver' => [20, '2d1000'], 'electrum' => [22, '1d1000'], 'gold' => [23, '1d1000'], 'gems' => [24, '1d100'], 'jewelry' => [26, '2d20'], 'plunder' => [29, '1d100'], 'magical' => [30, '2d20'] }],
        [16..18, { 'bronze' => [13, '10d1000'], 'copper' => [3, '5d1000'], 'silver' => [13, '2d1000'], 'electrum' => [17, '1d1000'], 'gold' => [20, '5d100'], 'gems' => [23, '1d100'], 'jewelry' => [24, '2d20'], 'plunder' => [26, '1d100'], 'magical' => [29, '2d20'] }],
        [19..21, { 'bronze' => [20, '10d1000'], 'copper' => [13, '5d1000'], 'silver' => [3, '2d1000'], 'electrum' => [13, '1d1000'], 'gold' => [13, '5d100'], 'gems' => [20, '1d100'], 'jewelry' => [23, '2d20'], 'plunder' => [24, '1d100'], 'magical' => [28, '2d20'] }],
        [22..23, { 'bronze' => [23, '10d1000'], 'copper' => [20, '5d1000'], 'silver' => [13, '2d1000'], 'electrum' => [13, '1d1000'], 'gold' => [3, '5d100'], 'gems' => [13, '1d100'], 'jewelry' => [20, '2d20'], 'plunder' => [23, '1d100'], 'magical' => [27, '1d100'] }],
        [24..25, { 'bronze' => [24, '10d1000'], 'copper' => [23, '5d1000'], 'silver' => [20, '2d1000'], 'electrum' => [17, '1d1000'], 'gold' => [13, '5d100'], 'gems' => [3, '1d100'], 'jewelry' => [13, '2d20'], 'plunder' => [20, '1d100'], 'magical' => [26, '1d100'] }],
        [26..27, { 'bronze' => [25, '10d1000'], 'copper' => [24, '5d1000'], 'silver' => [23, '2d1000'], 'electrum' => [22, '1d1000'], 'gold' => [20, '5d100'], 'gems' => [13, '1d100'], 'jewelry' => [3, '2d20'], 'plunder' => [13, '1d100'], 'magical' => [25, '1d100'] }],
        [28..29, { 'bronze' => [29, '10d1000'], 'copper' => [26, '5d1000'], 'silver' => [24, '2d1000'], 'electrum' => [23, '1d1000'], 'gold' => [23, '5d100'], 'gems' => [20, '1d100'], 'jewelry' => [13, '2d20'], 'plunder' => [3, '1d100'], 'magical' => [24, '1d100'] }],
        [30..999, { 'bronze' => [30, '50d1000'], 'copper' => [29, '20d1000'], 'silver' => [27, '10d1000'], 'electrum' => [25, '1d1000'], 'gold' => [24, '5d1000'], 'gems' => [23, '1d1000'], 'jewelry' => [20, '5d100'], 'plunder' => [13, '1d1000'], 'magical' => [3, '1d100'] }]
      ].map { |rng, map| [rng, map.transform_values(&:freeze).freeze].freeze }.freeze

      HOARD_TABLES = { 'small' => SMALL_HOARD, 'medium' => MEDIUM_HOARD, 'large' => LARGE_HOARD, 'colossal' => COLOSSAL_HOARD }.freeze

      # Gems 1d1000 table (p. 768; note Green Tourmaline prose p. 770 erratum says 100,000 sp vs 1,000 sp in table).
      GEMS_TABLE = [
        [1..50, 'obsidian', '6d1000', 3],
        [51..100, 'agate', '1d1000', 5],
        [101..150, 'turquoise', '1d100', 6],
        [151..160, 'bloodstone', '1d100', 8],
        [161..170, 'coral', '1d100', 8],
        [171..250, 'iolite', '1d100', 8],
        [251..351, 'cats_eye', '1d100', 9],
        [352..500, 'quartz', '6d1000', 9],
        [501..550, 'citrine', '1d100', 10],
        [551..600, 'amber', '3d100', 10],
        [601..675, 'amethyst', '1d1000', 20],
        [676..800, 'onyx', '1d100', 20],
        [801..810, 'white_opal', '1d100', 30],
        [811..850, 'peridot', '4d100', 30],
        [851..860, 'lapis_lazuli', '1d100', 40],
        [861..884, 'chalcedony', '1d100', 40],
        [885..935, 'fire_opal', '1d100', 50],
        [936..968, 'topaz', '1d100', 70],
        [969..983, 'moonstone', '1d100', 80],
        [984..991, 'green_tourmaline', '1d100', 1_000],
        [992..996, 'sapphire', '2d20', 5_000],
        [997..998, 'emerald', '1d100', 10_000],
        [999..999, 'diamond', '1d100', 12_500],
        [1000..1000, 'ruby', '2d20', 20_000]
      ].freeze

      # Jewelry 1d100 table (p. 772).
      JEWELRY_TABLE = [
        [1..1, 'amulet', '2d100'],
        [2..10, 'anklet', '4d100'],
        [11..20, 'bracelet', '4d100'],
        [21..35, 'brooch', '2d100'],
        [36..50, 'charm', '1d100'],
        [51..51, 'crown', '1d10000'],
        [52..60, 'earring', '2d100'],
        [61..61, 'locket', '6d100'],
        [62..62, 'medallion', '8d100'],
        [63..73, 'necklace', '4d100'],
        [74..75, 'pendant', '4d100'],
        [76..85, 'religious_symbol', '4d100'],
        [86..99, 'ring', '2d100'],
        [100..100, 'talisman', '4d100']
      ].freeze

      # Plunder 1d100 table (p. 772; 69-70 livestock only, 75 torture excluded as out_of_scope).
      PLUNDER_TABLE = [
        [1..50, 'equipment_common', '1d100+1d20-1'],
        [51..60, 'beverages', '1d6'],
        [61..68, 'food', '1d10+1d20-1'],
        [69..70, 'livestock_only', '1d10+1d20-1'],
        [71..72, 'vehicles', '1d6'],
        [73..73, 'vessels', '1d12'],
        [74..74, 'siege_equipment', '2d6-1'],
        [75..75, 'out_of_scope', '1d8'],
        [76..80, 'weapons_melee', '4d20-3'],
        [81..90, 'weapons_miscellaneous', '1d20+1d12-1'],
        [91..94, 'weapons_missile', '1d20+1d10-1'],
        [95..98, 'armor_individual', '1d100'],
        [99..99, 'armor_suits', '1d6'],
        [100..100, 'armor_barding', '1d6']
      ].freeze

      def self.roll_treasure(table:, row_roll:, dice_engine: Core::DiceEngine.new)
        row = table.find { |rng, _| rng.cover?(row_roll) }&.last
        return nil unless row

        out = {}
        row.each do |cat, (th, expr)|
          chk = dice_engine.roll('3d10').total
          out[cat] = chk >= th ? dice_engine.roll(expr).total : 0
        end
        out.freeze
      end

      def self.generate_individual(dice_engine: Core::DiceEngine.new, modifier: 0)
        r = dice_engine.roll('3d10').total + modifier
        roll_treasure(table: INDIVIDUAL_TABLE, row_roll: r, dice_engine: dice_engine)
      end

      def self.generate_hoard(size: nil, dice_engine: Core::DiceEngine.new)
        hoard_size = size || begin
                               sr = dice_engine.roll('3d10').total
                               HOARD_SIZE_TABLE.find { |rng, _| rng.cover?(sr) }.last
                             end
        table = HOARD_TABLES.fetch(hoard_size.to_s)
        r = dice_engine.roll('3d10').total
        { 'size' => hoard_size.to_s, 'contents' => roll_treasure(table: table, row_roll: r, dice_engine: dice_engine) }.freeze
      end

      def self.roll_gem(dice_engine: Core::DiceEngine.new, rough: false, rule_settings: Core::RuleSettings.default)
        r = dice_engine.roll('1d1000').total
        _, id, expr, val_per_carat = GEMS_TABLE.find { |rng, *| rng.cover?(r) }
        if id == 'green_tourmaline' && rule_settings.green_tourmaline_sp == :text_100000
          val_per_carat = 100_000
        end
        carats = dice_engine.roll(expr).total
        total_sp = Rational(carats * val_per_carat)
        total_sp = total_sp * Rational(1, 100) if rough
        { 'id' => id, 'carats' => carats, 'value_per_carat_sp' => val_per_carat, 'rough' => rough, 'total_sp' => total_sp, 'source_page' => 768 }.freeze
      end

      def self.roll_jewelry(dice_engine: Core::DiceEngine.new)
        r = dice_engine.roll('1d100').total
        _, id, expr = JEWELRY_TABLE.find { |rng, *| rng.cover?(r) }
        { 'id' => id, 'value_sp' => dice_engine.roll(expr).total, 'source_page' => 772 }.freeze
      end

      def self.roll_plunder_category(dice_engine: Core::DiceEngine.new)
        20.times do
          r = dice_engine.roll('1d100').total
          _, cat, expr = PLUNDER_TABLE.find { |rng, *| rng.cover?(r) }
          next if cat == 'out_of_scope'

          return { 'category' => cat, 'item_number' => dice_engine.roll(expr).total, 'source_page' => 772 }.freeze
        end
        nil
      end

      def self.credit_purse(character, coins)
        Rules.validate!(character)
        purse = character.fetch('purse', { 'gp' => 0, 'ep' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 })
        delta = {
          'gp' => coins.fetch('gold', 0),
          'ep' => coins.fetch('electrum', 0),
          'sp' => coins.fetch('silver', 0),
          'cp' => coins.fetch('copper', 0),
          'bp' => coins.fetch('bronze', 0)
        }
        character.merge('purse' => Currency.add(purse, delta))
      end
    end
  end
end
