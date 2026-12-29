# frozen_string_literal: true
# pattern: Functional Core
# Reason: Converts, normalizes, and weighs Corebook coin denominations and bullion bars purely.

require_relative '../core/error'

module Fatal
  # Coin conversions, bullion bars, and coin weight rules (p. 402).
  class Currency
    # Exact values in bronze pieces (1 gp = 20 sp = 320 bp; 1 ep = 10 sp; 1 sp = 4 cp = 16 bp; 1 cp = 4 bp).
    BP_PER_COIN = { 'gp' => 320, 'ep' => 160, 'sp' => 16, 'cp' => 4, 'bp' => 1 }.freeze
    COINS = BP_PER_COIN.keys.freeze
    BULLION_SP_PER_BAR = { 'silver' => 240, 'gold' => 4800 }.freeze

    def self.coin_weight_options(count)
      return nil unless count.is_a?(Integer) && count >= 0

      { 'ounce_rule' => Rational(count, 128), 'pound_rule' => Rational(count, 240) }
    end

    def self.valid_purse?(purse)
      return false unless purse.is_a?(Hash) && (purse.keys - COINS).empty?

      purse.values.all? { |v| v.is_a?(Integer) && v >= 0 && v <= 1_000_000_000 }
    end

    def self.to_bp(purse)
      raise Error.new('errors.invalid_currency') unless valid_purse?(purse)

      purse.sum { |coin, count| count * BP_PER_COIN.fetch(coin) }
    end

    def self.to_sp(purse)
      Rational(to_bp(purse), 16)
    end

    def self.total_coins(purse)
      raise Error.new('errors.invalid_currency') unless valid_purse?(purse)

      purse.values.sum
    end

    # Normalizes an integer bp amount into circulated standard denominations (gp, sp, cp, bp).
    def self.from_bp(bp)
      raise Error.new('errors.invalid_currency') unless bp.is_a?(Integer) && bp >= 0

      rem = bp
      gp, rem = rem.divmod(320)
      sp, rem = rem.divmod(16)
      cp, rem = rem.divmod(4)
      { 'gp' => gp, 'sp' => sp, 'cp' => cp, 'bp' => rem }
    end

    def self.sp_to_bp(sp_amount)
      rat = Rational(sp_amount.to_s)
      bp_rat = rat * 16
      raise Error.new('errors.invalid_currency') unless bp_rat.denominator == 1 && bp_rat >= 0

      bp_rat.to_i
    end

    def self.add(purse, delta)
      total = to_bp(purse) + to_bp(delta)
      from_bp(total)
    end

    def self.subtract(purse, cost_sp:)
      current_bp = to_bp(purse)
      cost_bp = sp_to_bp(cost_sp)
      raise Error.new('errors.insufficient_funds') if cost_bp > current_bp

      from_bp(current_bp - cost_bp)
    end

    def self.bullion_value_sp(bars:, metal:)
      rate = BULLION_SP_PER_BAR[metal]
      raise Error.new('errors.invalid_currency') unless rate && bars.is_a?(Integer) && bars >= 0

      bars * rate
    end
  end
end
