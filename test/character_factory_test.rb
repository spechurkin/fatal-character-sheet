# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class CharacterFactoryTest < Minitest::Test
  def test_random_and_hybrid_modes_are_reproducible_by_seed
    c1 = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 2026, name: 'Test')
    c2 = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 2026, name: 'Test')
    assert_equal c1.to_h, c2.to_h

    hybrid = Fatal::Builder::CharacterFactory.create(
      mode: :hybrid,
      seed: 99,
      race: 'Dwarf, White',
      gender: 'Female',
      age_years: 40,
      abilities: { 'Physique' => { 'Strength' => 140 } }
    )
    assert_equal 'Dwarf, White', hybrid.race
    assert_equal 'Female', hybrid.gender
    assert_equal 40, hybrid.anatomy.age_years
    assert_equal 140, hybrid.abilities.base_scores.fetch('Physique').fetch('Strength')
  end

  def test_guided_and_manual_sessions_respect_strict_vs_constructor_modes
    guided = Fatal::Builder::CharacterFactory.create(mode: :guided, seed: 11, race: 'Human', gender: 'Male', age_years: 22)
    assert_equal :strict, guided.mode
    assert_equal 'errors.strict_mode_override', assert_raises(Fatal::Error) { guided.override_subability('Physique', 'Strength', 150) }.key

    manual = Fatal::Builder::CharacterFactory.create(
      mode: :manual,
      seed: 11,
      race: 'Human',
      gender: 'Male',
      age_years: 22,
      overrides: { 'Physique' => { 'Strength' => 155 } }
    )
    assert_equal :constructor, manual.mode
    assert manual.overridden?
    assert_equal 155, manual.character.abilities.base_scores.fetch('Physique').fetch('Strength')
  end

  def test_npc_and_batch_generation
    npc = Fatal::Builder::CharacterFactory.create(mode: :npc, seed: 303, race: 'Kobold', gender: 'Male')
    assert_equal 'Kobold', npc.race
    assert Fatal::Rules.validate!(npc.to_h)

    batch_a = Fatal::Builder::CharacterFactory.generate_batch(count: 5, seed: 777, race: 'Human', gender: 'Random')
    batch_b = Fatal::Builder::CharacterFactory.generate_batch(count: 5, seed: 777, race: 'Human', gender: 'Random')
    assert_equal 5, batch_a.size
    assert_equal batch_a.map(&:to_h), batch_b.map(&:to_h)
    assert_equal 5, batch_a.map { |c| c.abilities.base_scores }.uniq.size
  end

  def test_invalid_mode_raises_fatal_error
    err = assert_raises(Fatal::Error) { Fatal::Builder::CharacterFactory.create(mode: :unknown) }
    assert_equal 'errors.invalid_creation_mode', err.key

    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.create(mode: :batch)
    }.key
    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.generate_batch(count: 2, seed: 1, mode: :guided)
    }.key
    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.create(mode: :random, seed: 1, abilities: { 'Physique' => { 'Strength' => 120 } })
    }.key
    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.create(mode: :npc, seed: 1, overrides: { 'Physique' => { 'Strength' => 120 } })
    }.key
    assert_equal 'errors.strict_mode_override', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.create(mode: :guided, seed: 11, race: 'Human', gender: 'Male', age_years: 22, occupation_id: 'knight')
    }.key
    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.create(mode: :random, seed: 1, overrides: nil)
    }.key
    [0, -1, 1001, 1.5, '3', nil].each do |bad_count|
      assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
        Fatal::Builder::CharacterFactory.generate_batch(count: bad_count, seed: 1)
      }.key, bad_count.inspect
    end
    assert_equal 'errors.invalid_creation_mode', assert_raises(Fatal::Error) {
      Fatal::Builder::CharacterFactory.generate_batch(count: 2, seed: 'bad')
    }.key
  end

  def test_all_batch_modes_strict_choice_and_extreme_age_or_adult_pins
    %i[random hybrid npc].each do |batch_mode|
      a = Fatal::Builder::CharacterFactory.generate_batch(count: 2, seed: 55, mode: batch_mode, race: 'Human', gender: 'Female', age_years: 22)
      b = Fatal::Builder::CharacterFactory.generate_batch(count: 2, seed: 55, mode: batch_mode, race: 'Human', gender: 'Female', age_years: 22)
      assert_equal a.map(&:to_h), b.map(&:to_h), batch_mode.to_s
    end

    choice_seed = (1..40).find do |seed|
      cand = Fatal::Builder::CharacterFactory.create(mode: :guided, seed: seed, race: 'Human', gender: 'Male', age_years: 10)
      Fatal::Occupation.mode(cand.to_h) == 'choice' && Fatal::Occupation.options(cand.to_h).include?('baker')
    end
    refute_nil choice_seed
    guided_ok = Fatal::Builder::CharacterFactory.create(mode: :guided, seed: choice_seed, race: 'Human', gender: 'Male', age_years: 10, occupation_id: 'baker')
    assert_equal 'baker', guided_ok.character.occupation.id

    infant = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 7, race: 'Human', gender: 'Female', age_years: 0)
    assert_equal 0, infant.anatomy.age_years
    refute infant.adult?

    elf = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 7, race: 'Elf, Light', gender: 'Female', age_years: 300)
    assert_equal 300, elf.anatomy.age_years

    %i[random manual hybrid npc].each do |mode|
      assert_equal 'errors.invalid_occupation', assert_raises(Fatal::Error) {
        Fatal::Builder::CharacterFactory.create(mode: mode, seed: 7, race: 'Human', gender: 'Female', age_years: 10, occupation_id: 'courtesan')
      }.key, mode.to_s
    end
  end

  def test_occupation_pin_works_for_adult_manual_hybrid_and_npc_characters
    adult = Fatal::Builder::CharacterFactory.create(
      mode: :hybrid,
      seed: 11,
      race: 'Human',
      gender: 'Male',
      age_years: 22,
      occupation_id: 'knight'
    )
    assert_equal 'knight', adult.occupation.id
    assert Fatal::Rules.validate!(adult.to_h)
  end
end
