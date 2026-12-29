# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static strength-lifting catalog from JSON and evaluates lifting tables purely.

require 'json'

module Fatal
  # Bench press in pounds, Strength table pp. 77–80. The printed 871–876 row is anomalous.
  class Strength
    DATA_PATH = File.expand_path('../../../data/strength_lifting.json', __dir__)

    def self.data
      @data ||= JSON.parse(File.read(DATA_PATH, encoding: 'UTF-8'))
    end

    def self.melee_damage_percent(score)
      return nil unless score.is_a?(Integer) && (1..1200).cover?(score)

      data.fetch('damage_percent').fetch((score - 1) / 6)
    end

    def self.lifting(score)
      return nil unless score.is_a?(Integer) && (1..1200).cover?(score)

      rows = data.fetch('pounds')
      values = rows.fetch((score - 1) / 6)
      { 'clean_and_jerk' => values[0], 'bench_press' => values[1], 'dead_lift' => values[2] }
    end

    def self.bench_press(score)
      lifting(score)&.fetch('bench_press')
    end

    def self.bench_press_anomaly?(score)
      score.is_a?(Integer) && (871..876).cover?(score)
    end
  end
end
