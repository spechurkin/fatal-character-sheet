# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class TemperamentTest < Minitest::Test
  def test_ranking_and_ties
    result = Fatal::Temperament.ranking('Sanguine' => 80, 'Choleric' => 70, 'Melancholic' => 70, 'Phlegmatic' => 20)
    assert_equal ['Sanguine'], result['dominant']
    assert_equal %w[Choleric Melancholic], result['secondary']
    refute result['top_tie']
    result = Fatal::Temperament.ranking('Sanguine' => 80, 'Choleric' => 80, 'Melancholic' => 70, 'Phlegmatic' => 20)
    assert result['top_tie']
    assert_equal %w[Sanguine Choleric], result['dominant']
    assert_equal %w[Sanguine Choleric], result['secondary']
  end

  def test_sheet_uses_adjusted_scores_and_reports_top_tie
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['temperament'] = { 'Sanguine' => 52, 'Choleric' => 48, 'Melancholic' => 10, 'Phlegmatic' => 1 }
    sheet = Fatal::Sheet.render(character, locale: :en)
    assert_includes sheet, 'Dominant and secondary are tied among: Sanguine / Choleric'
    character['temperament']['Sanguine'] = 60
    sheet = Fatal::Sheet.render(character, locale: :ru)
    assert_includes sheet, 'Доминирующий темперамент:'
    assert_includes sheet, 'Вторичный темперамент:'
  end
end
