# frozen_string_literal: true
# pattern: Functional Core
# Reason: Encapsulates explicit Aedile rule-override settings for documented Corebook errata and ambiguities.

require_relative 'error'

module Fatal
  module Core
    # Explicit Aedile toggles for printed Corebook contradictions (defaults strictly follow printed tables).
    class RuleSettings < Data.define(
      :falling_human_terminal,
      :green_tourmaline_sp,
      :encumbrance_gap_policy,
      :calendar_month_days,
      :coin_weight_policy
    )
      FALLING_OPTIONS = %i[table_8d8 example_8d20].freeze
      TOURMALINE_OPTIONS = %i[table_1000 text_100000].freeze
      ENCUMBRANCE_GAP_OPTIONS = %i[unresolved lower_tier].freeze
      CALENDAR_OPTIONS = %i[unresolved fixed_28].freeze
      COIN_WEIGHT_OPTIONS = %i[coins_240_per_lb eighth_ounce_128_per_lb].freeze
      DEFAULTS = {
        'falling_human_terminal' => 'table_8d8',
        'green_tourmaline_sp' => 'table_1000',
        'encumbrance_gap_policy' => 'unresolved',
        'calendar_month_days' => 'unresolved',
        'coin_weight_policy' => 'coins_240_per_lb'
      }.freeze

      def initialize(
        falling_human_terminal: :table_8d8,
        green_tourmaline_sp: :table_1000,
        encumbrance_gap_policy: :unresolved,
        calendar_month_days: :unresolved,
        coin_weight_policy: :coins_240_per_lb
      )
        raise Error.new('errors.invalid_rule_setting') unless FALLING_OPTIONS.include?(falling_human_terminal)
        raise Error.new('errors.invalid_rule_setting') unless TOURMALINE_OPTIONS.include?(green_tourmaline_sp)
        raise Error.new('errors.invalid_rule_setting') unless ENCUMBRANCE_GAP_OPTIONS.include?(encumbrance_gap_policy)
        raise Error.new('errors.invalid_rule_setting') unless CALENDAR_OPTIONS.include?(calendar_month_days)
        raise Error.new('errors.invalid_rule_setting') unless COIN_WEIGHT_OPTIONS.include?(coin_weight_policy)

        super(
          falling_human_terminal: falling_human_terminal,
          green_tourmaline_sp: green_tourmaline_sp,
          encumbrance_gap_policy: encumbrance_gap_policy,
          calendar_month_days: calendar_month_days,
          coin_weight_policy: coin_weight_policy
        )
      end

      def self.default
        @default ||= new
      end

      def self.from_h(data)
        raise Error.new('errors.invalid_rule_setting') unless data.is_a?(Hash)

        options = DEFAULTS.to_h do |key, default|
          value = data.fetch(key, default)
          raise Error.new('errors.invalid_rule_setting') unless value.is_a?(String)

          [key.to_sym, value.to_sym]
        end
        new(**options)
      end

      def to_h
        {
          'falling_human_terminal' => falling_human_terminal.to_s,
          'green_tourmaline_sp' => green_tourmaline_sp.to_s,
          'encumbrance_gap_policy' => encumbrance_gap_policy.to_s,
          'calendar_month_days' => calendar_month_days.to_s,
          'coin_weight_policy' => coin_weight_policy.to_s
        }.freeze
      end
    end
  end
end
