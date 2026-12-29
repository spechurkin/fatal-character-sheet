# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class AlternativeAbilitiesTest < Minitest::Test
  class Rolls
    def initialize(*values)
      @values = values
    end

    def rand(range)
      value = @values.shift
      raise 'unexpected roll' unless range.cover?(value)

      value
    end
  end

  def adult
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character
  end

  def test_attempt_preserves_original_score_and_applies_accepted_illness
    original = adult
    updated = Fatal::AlternativeAbilities.start(original, group: 'Intelligence', subability: 'Math',
                                                random: Rolls.new(10, 20, 30, 40, 50, 500))
    assert_equal original['abilities'], updated['abilities']
    assert_equal 69, Fatal::Domain::Character.from(updated).abilities.base_scores['Intelligence']['Math']
    assert_equal 'panic_disorder', Fatal::MentalIllnesses.result(updated).last['items'].first['id']
    assert_equal updated, JSON.parse(JSON.generate(updated))
    assert Fatal::Rules.validate!(updated)
    retried = Fatal::AlternativeAbilities.start(updated, group: 'Intelligence', subability: 'Math',
                                                random: Rolls.new(30, 40, 50, 60, 70, 700))
    assert_equal 109, Fatal::Domain::Character.from(retried).abilities.base_scores['Intelligence']['Math']
    assert_equal [10, 20, 30, 40, 50], retried['alternative_ability_attempts'].first['dice']
    assert_equal original['abilities'], retried['abilities']
  end

  def test_duplicate_and_extra_rolls_remain_pending_and_are_preserved
    character = adult.merge('mental_illnesses' => [{ 'rolls' => [500] }])
    pending = Fatal::AlternativeAbilities.start(character, group: 'Intelligence', subability: 'Math',
                                                random: Rolls.new(1, 2, 3, 4, 5, 500))
    assert_equal 1, Fatal::AlternativeAbilities.analyze(pending['alternative_ability_attempts'].last)['pending']
    assert_includes Fatal::Domain::Character.from(pending).pending_decisions.map(&:id), :alternative_ability_illness_pending
    pending = Fatal::AlternativeAbilities.continue(pending, random: Rolls.new(1000))
    pending = Fatal::AlternativeAbilities.continue(pending, random: Rolls.new(700))
    result = Fatal::AlternativeAbilities.continue(pending, random: Rolls.new(600))
    assert_equal [500, 1000, 700, 600], result['alternative_ability_attempts'].last['illness_rolls']
    assert_equal [1000, 700, 600], result['mental_illnesses'].last['rolls']
    assert_equal %w[phobia pedophilia], Fatal::MentalIllnesses.result(result).last['items'].map { |item| item['id'] }
    assert Fatal::Rules.validate!(result)
  end

  def test_four_attempt_limit_and_underage_gate
    character = adult
    [500, 700, 600, 300].each do |illness|
      character = Fatal::AlternativeAbilities.start(character, group: 'Intelligence', subability: 'Math',
                                                    random: Rolls.new(1, 2, 3, 4, 5, illness))
    end
    assert_raises(Fatal::Error) do
      Fatal::AlternativeAbilities.start(character, group: 'Intelligence', subability: 'Math', random: Rolls.new)
    end
    child = adult
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    assert_raises(Fatal::Error) do
      Fatal::AlternativeAbilities.start(child, group: 'Intelligence', subability: 'Math', random: Rolls.new)
    end
  end

  def test_extra_illnesses_expose_the_book_limit_conflict
    character = adult
    character = Fatal::AlternativeAbilities.start(character, group: 'Wisdom', subability: 'Intuition',
                                                  random: Rolls.new(1, 2, 3, 4, 5, 1000))
    character = Fatal::AlternativeAbilities.continue(character, random: Rolls.new(500))
    character = Fatal::AlternativeAbilities.continue(character, random: Rolls.new(700))
    character = Fatal::AlternativeAbilities.start(character, group: 'Wisdom', subability: 'Intuition',
                                                  random: Rolls.new(1, 2, 3, 4, 5, 1000))
    character = Fatal::AlternativeAbilities.continue(character, random: Rolls.new(600))
    character = Fatal::AlternativeAbilities.continue(character, random: Rolls.new(300))
    character = Fatal::AlternativeAbilities.start(character, group: 'Wisdom', subability: 'Intuition',
                                                  random: Rolls.new(1, 2, 3, 4, 5, 250))
    assert_includes Fatal::Domain::Character.from(character).pending_decisions.map(&:id), :alternative_ability_illness_limit_conflict
    assert_includes Fatal::Sheet.render(character, locale: :en), 'more than four illnesses'
  end

  def test_constructor_override_and_later_attempt_follow_recorded_order
    original = adult
    first = Fatal::AlternativeAbilities.start(original, group: 'Intelligence', subability: 'Math',
                                              random: Rolls.new(10, 20, 30, 40, 50, 500))
    session = Fatal::Builder::CharacterSession.new(first, mode: :constructor)
    session.override_subability('Intelligence', 'Math', 150)
    assert_equal 150, session.character.abilities.base_scores['Intelligence']['Math']
    assert_equal original['abilities'], session.to_h['abilities']
    restored = JSON.parse(JSON.generate(session.to_h))
    assert_equal 150, Fatal::Domain::Character.from(restored).abilities.base_scores['Intelligence']['Math']
    later = Fatal::AlternativeAbilities.start(restored, group: 'Intelligence', subability: 'Math',
                                              random: Rolls.new(30, 40, 50, 60, 70, 700))
    assert_equal 109, Fatal::Domain::Character.from(later).abilities.base_scores['Intelligence']['Math']
    assert_equal original['ability_rolls'], later['ability_rolls']
    assert_equal 69, later['ability_override_history'].first['previous']
  end
end
