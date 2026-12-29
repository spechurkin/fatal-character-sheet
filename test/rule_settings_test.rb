# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/core/rule_settings'

class RuleSettingsTest < Minitest::Test
  def test_from_h_round_trips_valid_strings_and_defaults_missing_keys
    settings = Fatal::Core::RuleSettings.new(
      falling_human_terminal: :example_8d20,
      green_tourmaline_sp: :text_100000,
      encumbrance_gap_policy: :lower_tier,
      calendar_month_days: :fixed_28,
      coin_weight_policy: :eighth_ounce_128_per_lb
    )
    assert_equal settings, Fatal::Core::RuleSettings.from_h(settings.to_h)
    assert_equal Fatal::Core::RuleSettings.default, Fatal::Core::RuleSettings.from_h({})
  end

  def test_from_h_rejects_non_string_and_false_values
    [false, true, nil, 123, :table_8d8, [], {}].each do |bad_value|
      err = assert_raises(Fatal::Error) do
        Fatal::Core::RuleSettings.from_h('falling_human_terminal' => bad_value)
      end
      assert_equal 'errors.invalid_rule_setting', err.key
    end

    err = assert_raises(Fatal::Error) do
      Fatal::Core::RuleSettings.from_h('calendar_month_days' => false)
    end
    assert_equal 'errors.invalid_rule_setting', err.key

    assert_equal 'errors.invalid_rule_setting', assert_raises(Fatal::Error) { Fatal::Core::RuleSettings.from_h('bad') }.key
    assert_equal 'errors.invalid_rule_setting', assert_raises(Fatal::Error) { Fatal::Core::RuleSettings.from_h('calendar_month_days' => 'invalid') }.key
    assert_equal 'errors.invalid_rule_setting', assert_raises(Fatal::Error) { Fatal::Core::RuleSettings.new(falling_human_terminal: 'table_8d8') }.key
  end

  def test_all_enum_options_round_trip_and_unknown_keys_are_ignored
    Fatal::Core::RuleSettings::FALLING_OPTIONS.each do |opt|
      rs = Fatal::Core::RuleSettings.new(falling_human_terminal: opt)
      assert_equal rs, Fatal::Core::RuleSettings.from_h(rs.to_h.merge('future_unknown_key' => 'ignored'))
    end
    Fatal::Core::RuleSettings::TOURMALINE_OPTIONS.each do |opt|
      rs = Fatal::Core::RuleSettings.new(green_tourmaline_sp: opt)
      assert_equal rs, Fatal::Core::RuleSettings.from_h(rs.to_h)
    end
    Fatal::Core::RuleSettings::ENCUMBRANCE_GAP_OPTIONS.each do |opt|
      rs = Fatal::Core::RuleSettings.new(encumbrance_gap_policy: opt)
      assert_equal rs, Fatal::Core::RuleSettings.from_h(rs.to_h)
    end
    Fatal::Core::RuleSettings::CALENDAR_OPTIONS.each do |opt|
      rs = Fatal::Core::RuleSettings.new(calendar_month_days: opt)
      assert_equal rs, Fatal::Core::RuleSettings.from_h(rs.to_h)
    end
    Fatal::Core::RuleSettings::COIN_WEIGHT_OPTIONS.each do |opt|
      rs = Fatal::Core::RuleSettings.new(coin_weight_policy: opt)
      assert_equal rs, Fatal::Core::RuleSettings.from_h(rs.to_h)
    end

    Fatal::Core::RuleSettings::DEFAULTS.each_key do |key|
      [123, true, false, nil, [], {}].each do |bad|
        err = assert_raises(Fatal::Error) { Fatal::Core::RuleSettings.from_h(key => bad) }
        assert_equal 'errors.invalid_rule_setting', err.key, "#{key}=#{bad.inspect}"
      end
    end
  end
end
