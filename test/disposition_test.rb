# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class DispositionTest < Minitest::Test
  def test_table_boundaries_for_both_axes
    bands = {
      1 => %w[unethical immoral], 5 => %w[unethical immoral],
      6 => %w[unethical_neutral immoral_neutral], 15 => %w[unethical_neutral immoral_neutral],
      16 => %w[neutral_unethical neutral_immoral], 30 => %w[neutral_unethical neutral_immoral],
      31 => %w[neutral neutral], 70 => %w[neutral neutral],
      71 => %w[neutral_ethical neutral_moral], 85 => %w[neutral_ethical neutral_moral],
      86 => %w[ethical_neutral moral_neutral], 95 => %w[ethical_neutral moral_neutral],
      96 => %w[ethical moral], 100 => %w[ethical moral]
    }
    bands.each do |roll, expected|
      profile = Fatal::Disposition.result('Ethicality' => roll, 'Morality' => roll)
      assert_equal expected, [profile.ethicality, profile.morality]
    end
    [nil, 0, 101, 1.5].each do |invalid|
      assert_nil Fatal::Disposition.result('Ethicality' => invalid, 'Morality' => 50)
      assert_nil Fatal::Disposition.result('Ethicality' => 50, 'Morality' => invalid)
    end
    assert_nil Fatal::Disposition.result(nil)
  end

  def test_book_example_retains_both_tendencies
    profile = Fatal::Disposition.result('Ethicality' => 20, 'Morality' => 11)
    assert_equal 'neutral_unethical', profile.ethicality
    assert_equal 'immoral_neutral', profile.morality
  end

  def test_profile_uses_racial_adjustments_preserves_rolls_and_supports_legacy
    raw = Fatal::Rules::Generator.new(random: Random.new(7)).generate(name: '', race: 'Bugbear', gender: 'Male')
    raw['version'] = 2
    raw['disposition'] = { 'Ethicality' => 90, 'Morality' => 20 }
    domain = Fatal::Domain::Character.from(JSON.parse(JSON.generate(raw)))
    assert_equal 'ethical', domain.abilities.disposition_profile.ethicality
    assert_equal 'immoral', domain.abilities.disposition_profile.morality
    assert_equal({ 'Ethicality' => 90, 'Morality' => 20 }, domain.to_h['disposition'])
    assert_includes Fatal::Sheet.render(domain, locale: :en), 'Disposition: ethical; immoral.'
    assert_includes Fatal::Sheet.render(domain, locale: :ru), 'Мировоззрение: этичность; аморальность.'
    raw['version'] = 1
    raw.delete('disposition')
    legacy = Fatal::Domain::Character.from(raw)
    assert_nil legacy.abilities.disposition_profile
    refute_includes Fatal::Sheet.render(legacy, locale: :en), 'Disposition: ethical; immoral.'
  end

  def test_grid_code_matrix_and_change_adjustment
    profile = Fatal::Disposition.result('Ethicality' => 20, 'Morality' => 11)
    assert_equal 'NI w/UN', profile.grid_code
    assert_equal 'EM', Fatal::Disposition.grid_code('ethical', 'moral')
    assert_equal 'NN', Fatal::Disposition.grid_code('neutral', 'neutral')
    assert_equal 'UI', Fatal::Disposition.grid_code('unethical', 'immoral')

    adj = Fatal::Disposition.change_adjustment(prior_familiar: false, random: Random.new(1))
    assert_includes 4..7, adj['months']
    assert_equal 0.5, adj['ap_multiplier']
    rev = Fatal::Disposition.change_adjustment(prior_familiar: true)
    assert_equal 0, rev['months']
    assert_equal 1.0, rev['ap_multiplier']
  end
end
