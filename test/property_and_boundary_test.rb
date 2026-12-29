# frozen_string_literal: true

require 'minitest/autorun'
require 'benchmark'
require_relative '../lib/fatal/sheet'

class PropertyAndBoundaryTest < Minitest::Test
  def test_factory_seed_reproducibility
    a = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 999, name: 'SeedTest', race: 'Human', gender: 'Male', age_years: 20)
    b = Fatal::Builder::CharacterFactory.create(mode: :random, seed: 999, name: 'SeedTest', race: 'Human', gender: 'Male', age_years: 20)
    assert_equal a.snapshot.raw_data, b.snapshot.raw_data
  end

  def test_strict_adult_gate_across_subsystems
    minor = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: 'Minor', race: 'Human', gender: 'Female', age_years: 12)
    assert_equal false, Fatal::Sexuality.adult?(minor)

    adult_spell = Fatal::SpellBook.catalog.find { |s| s['adult'] && !s['out_of_scope'] }
    if adult_spell
      res = Fatal::SpellCaster.cast(character: minor, spell_name: adult_spell['name'], current_mp: 500)
      assert_equal 'blocked', res.status
    end

    adult_rme = Fatal::RandomMagicalEffects.catalog.values.find { |e| e['adult'] && !e['out_of_scope'] }
    if adult_rme
      rme_res = Fatal::RandomMagicalEffects.trigger(character: minor, id: adult_rme['id'])
      assert_equal true, rme_res.blocked
      assert_equal true, rme_res.adult_gated
    end

    assert_raises(Fatal::Error) { Fatal::Advancement.add_occupation(minor.merge('advancement' => { 'level' => 2, 'occupations' => { 'farmer' => 2 } }), new_occupation_id: 'courtesan') }
  end

  def test_legacy_v1_schema_remains_readable
    legacy_v1 = {
      'version' => 1,
      'name' => 'Legacy',
      'race' => 'Human',
      'gender' => 'Male',
      'abilities' => Fatal::Rules::ABILITIES.transform_values { |subs| subs.to_h { |s| [s, 100] } },
      'temperament' => Fatal::Rules::TEMPERAMENTS.to_h { |t| [t, 50] }
    }
    Fatal::Rules.validate!(legacy_v1)
    rendered = Fatal::Sheet.render(legacy_v1, locale: :en)
    assert_includes rendered, 'Legacy'
  end

  def test_performance_bounds_compendium_and_batch_generation
    idx_time = Benchmark.realtime { Fatal::Compendium::Index.new.search(query: 'sword') }
    assert idx_time < 5.0, "Compendium indexing took too long: #{idx_time}"

    batch_time = Benchmark.realtime { Fatal::AedileTools.generate_npc_batch(count: 25, race: 'Human', gender: 'Male', seed: 1) }
    assert batch_time < 5.0, "25 NPC batch generation took too long: #{batch_time}"
  end
end
