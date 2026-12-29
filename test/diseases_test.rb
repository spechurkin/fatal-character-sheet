# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class DiseasesTest < Minitest::Test
  def test_disease_catalog_roll_and_effects
    assert_equal 20, Fatal::Diseases.catalog.size
    assert_equal 'anthrax', Fatal::Diseases.for_roll(1)['id']
    assert_equal 'undulant_fever', Fatal::Diseases.for_roll(100)['id']
    assert_nil Fatal::Diseases.for_roll(101)

    rolled = Fatal::Diseases.roll(random: Random.new(7))
    assert_includes 1..100, rolled['roll']

    imm = Fatal::Diseases.immunity_check(health_score: 100, random: Random.new(7))
    assert_equal 57, imm['immunity_percent']

    char = { 'diseases' => [{ 'id' => 'measles', 'int_wis_loss' => 15 }, { 'id' => 'muscular_dystrophy' }] }
    assert Fatal::Diseases.valid?(char['diseases'])
    effs = Fatal::Diseases.effects_for(char)
    assert Fatal::Effects::EffectEngine.restricted?(target: 'action.walk', effects: effs)
    trace = Fatal::Effects::EffectEngine.apply_to(target: 'sub_ability.Analytic', base_value: 100, effects: effs)
    assert_equal 85, trace.total
  end
end
