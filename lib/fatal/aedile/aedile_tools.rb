# frozen_string_literal: true
# pattern: Functional Core
# Reason: Implements Chapter 15 & Appendix 6 Aedile tools, quick NPC stat methods, powerless check, and batch generation.

require_relative '../core/dice_engine'
require_relative '../rules'

module Fatal
  # Chapter 15 Conducting the Game & Appendix 6 Aedile Character utilities (pp. 773-784, 938-946).
  module AedileTools
    # Appendix 6 Elf stats on p. 942 are completely blank in the printed Corebook.
    APP6_ERRATUM = 'Appendix 6 p. 942 prints empty Elf NPC stat columns.'

    def self.quick_ability_score(mode:, dice_engine: Core::DiceEngine.new)
      case mode.to_sym
      when :fixed_100 then 100
      when :average then dice_engine.roll('2d10+89').total
      when :wide then dice_engine.roll('1d100+50').total
      else raise Error.new('errors.invalid_creation_mode')
      end
    end

    # Flags characters whose 5 main ability averages are < 90 (p. 776 Powerless Characters).
    def self.powerless?(character)
      adjusted = Rules.adjusted_abilities(character)
      means = Rules::ABILITIES.keys.map do |grp|
        subs = adjusted.fetch(grp)
        next nil if subs.values.any?(&:nil?)

        subs.values.sum.to_f / subs.size
      end
      return nil if means.any?(&:nil?)

      (means.sum / means.size) < 90.0
    end

    # Generates N Aedile NPCs/characters reproducibly with a base seed (pp. 780, 938).
    def self.generate_npc_batch(count:, race: nil, gender: nil, age_years: 20, seed: 1)
      raise Error.new('errors.invalid_creation_mode') unless count.is_a?(Integer) && (1..500).cover?(count)

      races = Rules::RACES.map(&:first)
      genders = %w[Male Female]
      rng = Random.new(seed)

      Array.new(count) do |i|
        chosen_race = race || races[rng.rand(races.size)]
        chosen_gender = gender || genders[rng.rand(genders.size)]
        Rules::Generator.new(random: Random.new(seed + i + 1)).generate(
          name: "AC-#{i + 1}",
          race: chosen_race,
          gender: chosen_gender,
          age_years: age_years
        )
      end
    end
  end
end
