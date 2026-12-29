# frozen_string_literal: true
# pattern: Functional Core
# Reason: Loads disease catalog and evaluates disease rolls, immunity checks, and Effect emissions purely.

require 'json'
require_relative '../effects/effect'
require_relative 'ability_details'

module Fatal
  # Diseases catalog, 1d100 table, Health illness-immunity checks, and progression effects (pp. 63-67, 82).
  module Diseases
    DATA_PATH = File.expand_path('../../../data/diseases.json', __dir__)

    def self.catalog
      @catalog ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8')).each_with_object({}) do |(id, spec), acc|
        acc[id] = spec.freeze
      end.freeze
    end

    def self.for_roll(roll)
      return nil unless roll.is_a?(Integer) && (1..100).cover?(roll)

      id, spec = catalog.find do |_, entry|
        lo, hi = entry.fetch('roll_range')
        (lo..hi).cover?(roll)
      end
      id && spec.merge('id' => id).freeze
    end

    def self.roll(random: Random.new)
      value = random.rand(1..100)
      for_roll(value).merge('roll' => value).freeze
    end

    # Checks Health Illness Immunity % (p. 82).
    def self.immunity_check(health_score:, random: Random.new)
      details = AbilityDetails.health(health_score)
      return nil unless details

      chance = details.fetch('illness_immunity_percent')
      roll_val = random.rand(1..100)
      {
        'roll' => roll_val,
        'immunity_percent' => chance,
        'resisted' => roll_val <= chance,
        'source_page' => 82
      }.freeze
    end

    # Emits mechanical Effects for active character diseases (e.g. measles brain damage, paralysis, movement loss).
    def self.effects_for(character)
      entries = character['diseases'] || []
      return [].freeze if entries.empty?

      list = []
      entries.each_with_index do |entry, idx|
        id = entry['id']
        next unless catalog.key?(id)

        if entry['int_wis_loss'].is_a?(Integer) && entry['int_wis_loss'].positive?
          %w[Language Math Analytic Spatial Drive Intuition Common\ Sense Reflection].each do |ab|
            list << Effects::Effect.new(
              id: "disease_#{id}_#{idx}_#{ab.downcase.gsub(/\s+/, '_')}",
              name: "Disease: #{id}",
              source_type: :disease,
              source_id: id,
              target: "sub_ability.#{ab}",
              operation: :add,
              value: -entry['int_wis_loss'],
              source_page: catalog.fetch(id).fetch('source_page')
            )
          end
        end

        if id == 'muscular_dystrophy'
          list << Effects::Effect.new(
            id: "disease_muscular_dystrophy_#{idx}_walk",
            name: 'Muscular Dystrophy Mobility Restriction',
            source_type: :disease,
            source_id: id,
            target: 'action.walk',
            operation: :restrict,
            value: 1,
            source_page: 66
          )
        end
      end
      list.freeze
    end

    def self.valid?(data)
      return false unless data.is_a?(Array)

      data.all? do |entry|
        entry.is_a?(Hash) && entry['id'].is_a?(String) && catalog.key?(entry['id']) &&
          (entry['int_wis_loss'].nil? || (entry['int_wis_loss'].is_a?(Integer) && (0..100).cover?(entry['int_wis_loss'])))
      end
    end
  end
end
