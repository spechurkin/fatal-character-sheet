# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Appendix 4 phobia rolling, Polyphobia expansion, adult gating, and trigger checks purely.

require 'json'
require_relative '../core/skill_modifier'
require_relative '../effects/effect'

module Fatal
  # Appendix 4: Phobias (pp. 141, 887-896).
  module Phobias
    DATA_PATH = File.expand_path('../../../data/phobias.json', __dir__)

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).each_with_object({}) do |(id, spec), acc|
        acc[id] = spec.freeze
      end.freeze
    end

    def self.by_roll
      @by_roll ||= catalog.each_with_object({}) do |(id, spec), acc|
        acc[spec.fetch('roll')] = spec.merge('id' => id).freeze
      end.freeze
    end

    def self.lookup(roll)
      by_roll[roll]
    end

    # Rolls (1d6 - 1)*100 + 1d100 -> 1..600; 471..600 trigger reroll (pp. 887, 896).
    def self.roll_single(adult:, random: Random.new)
      history = []
      loop do
        hundreds = random.rand(1..6) - 1
        tens_ones = random.rand(1..100)
        value = (hundreds * 100) + tens_ones
        history << value
        next if value > 470

        entry = lookup(value)
        next if entry.fetch('out_of_scope')
        next if !adult && entry.fetch('adult')

        return { 'roll' => value, 'id' => entry.fetch('id'), 'history' => history.freeze, 'source_page' => entry.fetch('source_page') }.freeze
      end
    end

    # Generates phobia roll structure; Polyphobia (368) grants 2d20 additional phobias (p. 894).
    def self.generate(adult:, random: Random.new)
      primary = roll_single(adult: adult, random: random)
      extras = []
      if primary.fetch('id') == 'polyphobia'
        count = random.rand(1..20) + random.rand(1..20)
        count.times { extras << roll_single(adult: adult, random: random) }
      end
      {
        'primary' => primary,
        'extra_count' => extras.size,
        'extras' => extras.freeze
      }.freeze
    end

    def self.valid?(data)
      return false unless data.is_a?(Array)

      data.all? do |entry|
        next false unless entry.is_a?(Hash) && entry['primary'].is_a?(Hash)
        p_id = entry['primary']['id']
        next false unless p_id.is_a?(String) && catalog.key?(p_id) && !catalog.fetch(p_id).fetch('out_of_scope')

        extras = entry['extras']
        extras.is_a?(Array) && extras.all? { |ex| ex.is_a?(Hash) && catalog.key?(ex['id']) && !catalog.fetch(ex['id']).fetch('out_of_scope') }
      end
    end

    def self.add(character, random: Random.new)
      Rules.validate!(character)
      adult = Sexuality.adult?(character)
      list = character.fetch('phobias', []).map(&:dup)
      list << generate(adult: adult, random: random)
      character.merge('phobias' => list)
    end

    def self.trigger_check(drive_score:, th: 17, random: Random.new)
      mod = SkillModifier.for(drive_score)
      return nil unless mod

      dice = Array.new(3) { random.rand(1..10) }
      total = dice.sum + mod
      { 'dice' => dice.freeze, 'modifier' => mod, 'total' => total, 'threshold' => th, 'passed' => total >= th, 'source_page' => 141 }.freeze
    end

    def self.effects_for(character)
      entries = character['phobias'] || []
      return [].freeze if entries.empty?

      adult = Sexuality.adult?(character)
      entries.each_with_index.flat_map do |entry, idx|
        items = [entry['primary']] + entry.fetch('extras', [])
        items.filter_map do |item|
          spec = catalog[item['id']]
          next unless spec && !spec.fetch('out_of_scope')
          next if !adult && spec.fetch('adult')

          Effects::Effect.new(
            id: "phobia_#{item['id']}_#{idx}",
            name: spec.fetch('name'),
            source_type: :mental_illness,
            source_id: item['id'],
            target: "phobia.#{item['id']}",
            operation: :restrict,
            value: 1,
            source_page: spec.fetch('source_page')
          )
        end
      end.freeze
    end
  end
end
