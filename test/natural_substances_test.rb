# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class NaturalSubstancesTest < Minitest::Test
  def test_yarrow_does_not_default_unknown_form_to_1d4
    engine = Fatal::Core::DiceEngine.new(seed: 7)
    direct = Fatal::Alchemy::NaturalSubstances.apply_herb('yarrow', form: 'direct', dice_engine: engine)
    assert direct['heal_lp_per_wound'].between?(1, 4)
    assert direct['melancholic_delta'].between?(-10, -1)

    ointment = Fatal::Alchemy::NaturalSubstances.apply_herb('yarrow', form: 'ointment', dice_engine: engine)
    assert ointment['heal_lp_per_wound'].between?(1, 6)
    assert ointment['melancholic_delta'].between?(-10, -1)

    tea = Fatal::Alchemy::NaturalSubstances.apply_herb('yarrow', form: 'tea', dice_engine: engine)
    refute tea.key?('heal_lp_per_wound')
    assert tea['melancholic_delta'].between?(-10, -1)

    unknown = Fatal::Alchemy::NaturalSubstances.apply_herb('yarrow', form: 'poultice', dice_engine: engine)
    assert_equal 'unresolved_form', unknown['status']
    assert_equal 'poultice', unknown['form']
    refute unknown.key?('heal_lp_per_wound')
  end

  def test_splash_corrosive_reports_metal_corrosion_metadata
    engine = Fatal::Core::DiceEngine.new(seed: 5)
    phos = Fatal::Alchemy::NaturalSubstances.splash_corrosive('phosphoric_acid', surface: :metal, dice_engine: engine)
    assert_equal 'corroding_metal', phos['status']
    assert_equal Rational(1, 2), phos['metal_in_per_round']
    assert phos['duration_rounds'].between?(2, 8)

    nitric_metal = Fatal::Alchemy::NaturalSubstances.splash_corrosive('nitric_acid', surface: :metal, dice_engine: engine)
    assert_equal 'copper_only', nitric_metal['status']
    assert_equal Rational(1, 1), nitric_metal['copper_only_in']
    assert_nil nitric_metal['metal_in_per_round']

    nitric_copper = Fatal::Alchemy::NaturalSubstances.splash_corrosive('nitric_acid', surface: :copper, dice_engine: engine)
    assert_equal 'unresolved_metal_duration', nitric_copper['status']
    assert_equal Rational(1, 1), nitric_copper['metal_in_per_round']
    assert_nil nitric_copper['duration_rounds']

    lye = Fatal::Alchemy::NaturalSubstances.splash_corrosive('lye', surface: :metal, dice_engine: engine)
    assert_equal 'no_metal_corrosion', lye['status']
    assert_nil lye['duration_rounds']
  end

  def test_all_corrosives_herbs_and_poisons_catalog_boundaries
    engine = Fatal::Core::DiceEngine.new(seed: 13)
    assert_equal 7, Fatal::Alchemy::NaturalSubstances::CORROSIVES.size
    Fatal::Alchemy::NaturalSubstances::CORROSIVES.each_key do |id|
      flesh = Fatal::Alchemy::NaturalSubstances.splash_corrosive(id, surface: :flesh, dice_engine: engine)
      assert_equal :poison, flesh.source_type, id
      metal = Fatal::Alchemy::NaturalSubstances.splash_corrosive(id, surface: :metal, dice_engine: engine)
      assert_includes %w[corroding_metal copper_only no_metal_corrosion], metal['status'], id
    end

    assert_equal 23, Fatal::Alchemy::NaturalSubstances::HERBS.size
    Fatal::Alchemy::NaturalSubstances::HERBS.each_key do |id|
      res = Fatal::Alchemy::NaturalSubstances.apply_herb(id, dice_engine: engine)
      assert_kind_of Hash, res, id
    end
    assert_nil Fatal::Alchemy::NaturalSubstances.apply_herb('unknown_herb', dice_engine: engine)
    assert_nil Fatal::Alchemy::NaturalSubstances.splash_corrosive('unknown_acid', dice_engine: engine)

    assert_equal 31, Fatal::Alchemy::NaturalSubstances::POISONS.size
    wbc = Fatal::Alchemy::NaturalSubstances::POISONS.fetch('wild_black_cherry')
    assert_nil wbc['find']
    assert_equal 10, wbc['lp_per_oz']
    assert_includes Fatal::Alchemy::NaturalSubstances.antidotes_for('spider_venoms'), 'horehound'
    assert_empty Fatal::Alchemy::NaturalSubstances.antidotes_for('unknown_poison')
  end
end
