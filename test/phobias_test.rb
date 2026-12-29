# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class PhobiasTest < Minitest::Test
  def test_all_470_phobias_loaded_and_adult_gate_enforced
    assert_equal 470, Fatal::Phobias.catalog.size
    assert_equal 'ablutophobia', Fatal::Phobias.lookup(1)['id']
    assert_equal 'polyphobia', Fatal::Phobias.lookup(368)['id']
    assert_equal 'zoophobia', Fatal::Phobias.lookup(470)['id']
    assert_nil Fatal::Phobias.lookup(471)

    child = Fatal::Rules::Generator.new(random: Random.new(12)).generate(name: 'Kid', race: 'Human', gender: 'Male', age_years: 10)
    updated = Fatal::Phobias.add(child, random: Random.new(12))
    entry = updated['phobias'].first
    primary_spec = Fatal::Phobias.catalog.fetch(entry['primary']['id'])
    refute primary_spec['adult']
    refute primary_spec['out_of_scope']

    Fatal::Rules.validate!(updated)
    effs = Fatal::Phobias.effects_for(updated)
    assert effs.any?
  end

  def test_polyphobia_expands_by_2d20
    # Seed or explicit check for polyphobia expansion
    adult = Fatal::Rules::Generator.new(random: Random.new(20)).generate(name: 'Adult', race: 'Human', gender: 'Female', age_years: 25)
    seq = [4, 68, 1, 1] + Array.new(2, [1, 1]).flatten # (4-1)*100 + 68 = 368 Polyphobia, then 2d20 = 1+1 = 2 extras
    stub = Class.new do
      def initialize(vals)
        @vals = vals.dup
      end

      def rand(_range)
        @vals.shift
      end
    end.new(seq)

    updated = Fatal::Phobias.add(adult, random: stub)
    entry = updated['phobias'].first
    assert_equal 'polyphobia', entry['primary']['id']
    assert_equal 2, entry['extra_count']
    assert_equal 2, entry['extras'].size
  end
end
