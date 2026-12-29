# frozen_string_literal: true
# pattern: Functional Core
# Reason: Calculates traits from stored rolls and explicitly supplied randomness.

require 'json'
require_relative 'strength'
require_relative '../effects/effect'

module Fatal
  # Demonic ancestry table, pp. 12-16; all 100 traits cataloged with Effect emission.
  class AnakimTraits
    CATALOG_PATH = File.expand_path('../../../data/anakim_traits.json', __dir__)
    ADULT_TRAITS = [1, 3, 14, 24, 25, 40].freeze
    OUT_OF_SCOPE_TRAITS = [3, 14].freeze

    def self.catalog
      @catalog ||= JSON.parse(File.read(CATALOG_PATH, encoding: 'UTF-8')).each_with_object({}) do |(k, v), acc|
        acc[k.to_i] = v.freeze
      end.freeze
    end

    # Emits standardized Fatal::Effects::Effect entries for Anakim traits on a character (pp. 13-16).
    def self.effects_for(character, occupation_level: 0)
      return [].freeze unless character['race'] == 'Anakim'

      rolls = character.fetch('anakim_traits', [])
      adult = Sexuality.adult?(character)
      list = []
      rolls.each_with_index do |roll, idx|
        spec = catalog[roll]
        next unless spec && !spec['out_of_scope']
        next if spec['adult'] && !adult

        if (res = spec['resistance'])
          kind, val = res
          target = kind == 'magic_per_level' ? 'immunity.magic_percent' : "resistance.#{kind}"
          eff_val = kind == 'magic_per_level' ? occupation_level.to_i * val : val
          list << Effects::Effect.new(
            id: "anakim_#{roll}_#{idx}_res",
            name: "Anakim Trait #{roll}",
            source_type: :race,
            source_id: "anakim_trait_#{roll}",
            target: target,
            operation: kind == 'nonmagical_weapons' ? :override : :add,
            value: eff_val,
            source_page: spec['source_page']
          )
        end

        if roll == 66
          list << Effects::Effect.new(
            id: "anakim_66_#{idx}_gore",
            name: 'Anakim Anatomical Knowledge',
            source_type: :race,
            source_id: 'anakim_trait_66',
            target: 'combat.graphic_gore_severity',
            operation: :add,
            value: 5,
            source_page: 15
          )
        elsif roll == 85 || roll == 89
          sub_target = roll == 85 ? 'combat.brawling_knee_damage_percent' : 'combat.brawling_punch_damage_percent'
          list << Effects::Effect.new(
            id: "anakim_#{roll}_#{idx}_brawl",
            name: "Anakim Trait #{roll}",
            source_type: :race,
            source_id: "anakim_trait_#{roll}",
            target: sub_target,
            operation: :add,
            value: 50,
            source_page: spec['source_page']
          )
        elsif roll == 92
          list << Effects::Effect.new(
            id: "anakim_92_#{idx}_heal",
            name: 'Anakim Accelerated Healing',
            source_type: :race,
            source_id: 'anakim_trait_92',
            target: 'healing.rate_percent',
            operation: :percent,
            value: 100,
            source_page: 16
          )
        end
      end
      list.freeze
    end

    ABILITY_DICE = {
      74 => { 'Enunciation' => 100 },
      78 => { 'Language' => 20, 'Math' => 20, 'Analytic' => 20, 'Spatial' => 20 },
      90 => { 'Language' => 100 }, 93 => { 'Agility' => 20 }, 94 => { 'Language' => 100 }
    }.transform_values(&:freeze).freeze
    PHYSICAL_DICE = {
      5 => { 'horn_inches' => [1, 8].freeze }.freeze, 45 => { 'tongue_bonus_percent' => [1, 100].freeze }.freeze,
      69 => { 'tail_inches' => [4, 12].freeze, 'tail_strength' => [1, 100].freeze }.freeze,
      97 => { 'wingspan_feet' => [2, 8].freeze }.freeze
    }.freeze
    MISC_DICE = {
      2 => { 'ability_penalty' => [2, 20].freeze }.freeze, 9 => { 'ability_penalty' => [3, 10].freeze }.freeze,
      12 => { 'ability_penalty' => [1, 10].freeze }.freeze, 17 => { 'ability_penalty' => [2, 10].freeze }.freeze,
      29 => { 'ability_penalty' => [2, 10].freeze }.freeze, 33 => { 'ability_penalty' => [1, 10].freeze }.freeze,
      73 => { 'ability_penalty' => [1, 10].freeze, 'head_bpp' => [1, 4].freeze }.freeze, 88 => { 'armor_bonus' => [1, 10].freeze }.freeze
    }.freeze
    PENALTY_ABILITIES = {
      2 => ['Common Sense'], 9 => ['Bodily Attractiveness'], 12 => ['Bodily Attractiveness', 'Facial'],
      17 => ['Facial'], 29 => ['Facial'], 33 => ['Facial'], 53 => ['Facial'],
      73 => %w[Facial Language Math Analytic Spatial]
    }.transform_values(&:freeze).freeze
    PASSIVE_EFFECTS = { 21 => 'pale_skin', 63 => 'animal_knowledge', 67 => 'corrosion_resistance', 71 => 'electricity_resistance',
                        75 => 'cold_resistance', 79 => 'fire_resistance', 92 => 'double_healing',
                        95 => 'nonmagical_immunity', 96 => 'supernatural_sight' }.freeze

    def self.generate(race:, random: Random.new, adult: true)
      return [] unless race == 'Anakim'

      allowed = adult ? (1..100).to_a : (1..100).reject { |roll| ADULT_TRAITS.include?(roll) }
      Array.new(random.rand(1..10)) { allowed.fetch(random.rand(1..allowed.length) - 1) }
    end

    def self.valid?(race:, rolls:)
      return false unless rolls.is_a?(Array)
      return rolls.empty? unless race == 'Anakim'

      (1..10).cover?(rolls.length) && rolls.all? { |roll| roll.is_a?(Integer) && (1..100).cover?(roll) }
    end

    def self.page(roll)
      return 13 if roll <= 29
      return 14 if roll <= 61
      return 15 if roll <= 85

      16
    end

    def self.generate_details(rolls, random: Random.new)
      rolls.map do |roll|
        dice = ABILITY_DICE[roll]
        dice&.transform_values { |sides| random.rand(1..sides) }
      end
    end

    def self.valid_details?(rolls, details)
      return false unless details.is_a?(Array) && details.size == rolls.size

      rolls.zip(details).all? do |roll, values|
        dice = ABILITY_DICE[roll]
        if dice
          values.is_a?(Hash) && values.keys.sort == dice.keys.sort && dice.all? do |ability, sides|
            values[ability].is_a?(Integer) && (1..sides).cover?(values[ability])
          end
        else
          values.nil?
        end
      end
    end

    def self.ability_modifiers(details)
      details.compact.each_with_object(Hash.new(0)) do |values, result|
        values.each { |ability, value| result[ability] += value }
      end
    end

    WISDOM_ABILITIES = ['Drive', 'Intuition', 'Common Sense', 'Reflection'].freeze

    def self.generate_wisdom(rolls, random: Random.new)
      rolls.map do |roll|
        WISDOM_ABILITIES.to_h { |name| [name, random.rand(1..20)] } if roll == 82
      end
    end

    def self.valid_wisdom?(character)
      values = character['anakim_wisdom_traits']
      rolls = character['anakim_traits']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.size == rolls.size &&
        rolls.zip(values).all? do |roll, item|
          item.nil? || (roll == 82 && item.is_a?(Hash) && item.keys.sort == WISDOM_ABILITIES.sort &&
            item.values.all? { |value| value.is_a?(Integer) && (1..20).cover?(value) })
        end
    end

    def self.missing_wisdom?(character)
      return false if character['version'] < 31

      character.fetch('anakim_traits', []).each_with_index.any? do |roll, index|
        roll == 82 && !character.fetch('anakim_wisdom_traits', [])[index]
      end
    end

    def self.roll_missing_wisdom(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_wisdom?(character)

      rolls = character.fetch('anakim_traits')
      values = (character['anakim_wisdom_traits'] || Array.new(rolls.length)).dup
      rolls.each_with_index do |roll, index|
        values[index] = WISDOM_ABILITIES.to_h { |name| [name, random.rand(1..20)] } if roll == 82 && values[index].nil?
      end
      updated = character.merge('anakim_wisdom_traits' => values)
      raise Error.new('errors.invalid_anakim_traits') unless valid_wisdom?(updated)

      updated
    end

    APPEARANCE_DICE = { 21 => ['Facial', 1].freeze, 81 => ['Kinetic', 2].freeze }.freeze

    def self.generate_appearance(rolls, random: Random.new)
      rolls.map do |roll|
        rule = APPEARANCE_DICE[roll]
        Array.new(rule[1]) { random.rand(1..10) } if rule
      end
    end

    def self.valid_appearance?(character)
      rolls = character['anakim_traits']
      values = character['anakim_appearance_traits']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.size == rolls.size &&
        rolls.zip(values).all? do |roll, dice|
          rule = APPEARANCE_DICE[roll]
          dice.nil? || (rule && dice.is_a?(Array) && dice.size == rule[1] &&
            dice.all? { |die| die.is_a?(Integer) && (1..10).cover?(die) })
        end
    end

    def self.missing_appearance?(character, ability: nil)
      return false if character['version'] < 31

      character.fetch('anakim_traits', []).each_with_index.any? do |roll, index|
        rule = APPEARANCE_DICE[roll]
        rule && (ability.nil? || rule[0] == ability) && !character.fetch('anakim_appearance_traits', [])[index]
      end
    end

    def self.roll_missing_appearance(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_appearance?(character)

      rolls = character.fetch('anakim_traits')
      values = (character['anakim_appearance_traits'] || Array.new(rolls.length)).dup
      rolls.each_with_index do |roll, index|
        rule = APPEARANCE_DICE[roll]
        values[index] = Array.new(rule[1]) { random.rand(1..10) } if rule && values[index].nil?
      end
      updated = character.merge('anakim_appearance_traits' => values)
      raise Error.new('errors.invalid_anakim_traits') unless valid_appearance?(updated)

      updated
    end

    NATURAL_WEAPON_DICE = { 65 => [1, 3].freeze, 81 => [3, 8].freeze }.freeze

    def self.generate_natural_weapons(rolls, random: Random.new)
      rolls.map do |roll|
        rule = NATURAL_WEAPON_DICE[roll]
        Array.new(rule[0]) { random.rand(1..rule[1]) } if rule
      end
    end

    def self.valid_natural_weapons?(character)
      rolls = character['anakim_traits']
      values = character['anakim_natural_weapon_traits']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.size == rolls.size &&
        rolls.zip(values).all? do |roll, dice|
          rule = NATURAL_WEAPON_DICE[roll]
          dice.nil? || (rule && dice.is_a?(Array) && dice.size == rule[0] &&
            dice.all? { |die| die.is_a?(Integer) && (1..rule[1]).cover?(die) })
        end
    end

    def self.missing_natural_weapons?(character)
      return false if character['version'] < 31

      character.fetch('anakim_traits', []).each_with_index.any? do |roll, index|
        NATURAL_WEAPON_DICE.key?(roll) && !character.fetch('anakim_natural_weapon_traits', [])[index]
      end
    end

    def self.roll_missing_natural_weapons(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_natural_weapons?(character)

      rolls = character.fetch('anakim_traits')
      values = (character['anakim_natural_weapon_traits'] || Array.new(rolls.length)).dup
      rolls.each_with_index do |roll, index|
        rule = NATURAL_WEAPON_DICE[roll]
        values[index] = Array.new(rule[0]) { random.rand(1..rule[1]) } if rule && values[index].nil?
      end
      updated = character.merge('anakim_natural_weapon_traits' => values)
      raise Error.new('errors.invalid_anakim_traits') unless valid_natural_weapons?(updated)

      updated
    end

    def self.elbow_weapon_profile(length)
      return nil unless length.is_a?(Integer) && (3..24).cover?(length)
      return { 'dice' => '1d12', 'type' => 'stabbing' } if length <= 8
      return { 'dice' => '1d20', 'type' => 'stabbing' } if length <= 16

      { 'dice' => '2d12', 'type' => 'hacking' }
    end

    SKILL_TRAITS = { 25 => ['sexual_adeptness', -1].freeze, 84 => ['hide', 1].freeze }.freeze

    def self.generate_skill_traits(rolls, adult:, random: Random.new)
      rolls.map { |roll| random.rand(1..10) if SKILL_TRAITS.key?(roll) && (roll != 25 || adult) }
    end

    def self.valid_skill_traits?(character)
      rolls = character['anakim_traits']
      values = character['anakim_skill_traits']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.size == rolls.size &&
        rolls.zip(values).all? do |roll, value|
          value.nil? || (SKILL_TRAITS.key?(roll) && value.is_a?(Integer) && (1..10).cover?(value))
        end
    end

    def self.missing_skill_traits?(character, skill: nil)
      return false if character['version'] < 31

      character.fetch('anakim_traits', []).each_with_index.any? do |roll, index|
        rule = SKILL_TRAITS[roll]
        rule && (roll != 25 || Sexuality.adult?(character)) && (skill.nil? || rule[0] == skill) &&
          !character.fetch('anakim_skill_traits', [])[index]
      end
    end

    def self.skill_trait_bonus(character, skill)
      return 0 if character['version'] < 31

      character.fetch('anakim_traits', []).each_with_index.sum do |roll, index|
        rule = SKILL_TRAITS[roll]
        next 0 unless rule && rule[0] == skill && (roll != 25 || Sexuality.adult?(character))

        (character.fetch('anakim_skill_traits', [])[index] || 0) * rule[1]
      end
    end

    def self.roll_missing_skill_traits(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_skill_traits?(character)

      rolls = character.fetch('anakim_traits')
      values = (character['anakim_skill_traits'] || Array.new(rolls.length)).dup
      rolls.each_with_index do |roll, index|
        next unless SKILL_TRAITS.key?(roll) && (roll != 25 || Sexuality.adult?(character)) && values[index].nil?

        values[index] = random.rand(1..10)
      end
      updated = character.merge('anakim_skill_traits' => values)
      raise Error.new('errors.invalid_anakim_traits') unless valid_skill_traits?(updated)

      updated
    end

    def self.generate_physical(rolls, random: Random.new)
      rolls.map do |roll|
        dice = PHYSICAL_DICE[roll]
        dice&.transform_values { |count, sides| Array.new(count) { random.rand(1..sides) }.sum }
      end
    end

    def self.valid_physical?(rolls, details)
      return false unless details.is_a?(Array) && details.size == rolls.size

      rolls.zip(details).all? do |roll, values|
        dice = PHYSICAL_DICE[roll]
        if dice
          values.is_a?(Hash) && values.keys.sort == dice.keys.sort && dice.all? do |key, (count, sides)|
            values[key].is_a?(Integer) && (count..count * sides).cover?(values[key])
          end
        else
          values.nil?
        end
      end
    end

    def self.tongue_multiplier(details)
      percent = details.compact.sum { |value| value.fetch('tongue_bonus_percent', 0) + (value.key?('tongue_bonus_percent') ? 200 : 0) }
      Rational(100 + percent, 100)
    end

    def self.physical_effects(values)
      if values.key?('tail_inches')
        inches = values.fetch('tail_inches')
        { 'tail_bpp' => Rational(inches, 12), 'prehensile' => inches > 12,
          'tail_lift' => Strength.lifting(values.fetch('tail_strength')).fetch('dead_lift') }
      elsif values.key?('wingspan_feet')
        span = values.fetch('wingspan_feet')
        { 'wings_bpp' => span, 'wing_weight' => span ** 2, 'flight' => span > 10 }
      else
        {}
      end
    end

    def self.misc_dice(roll, gender:)
      return { 'ability_penalty' => [gender == 'Male' ? 1 : 2, 10] } if roll == 53

      MISC_DICE[roll]
    end

    private_class_method :misc_dice

    def self.generate_misc(rolls, gender:, random: Random.new)
      rolls.map do |roll|
        misc_dice(roll, gender: gender)&.transform_values { |count, sides| Array.new(count) { random.rand(1..sides) }.sum }
      end
    end

    def self.valid_misc?(rolls, details, gender:)
      return false unless details.is_a?(Array) && details.size == rolls.size

      rolls.zip(details).all? do |roll, values|
        dice = misc_dice(roll, gender: gender)
        if dice
          values.is_a?(Hash) && values.keys.sort == dice.keys.sort && dice.all? do |key, (count, sides)|
            values[key].is_a?(Integer) && (count..count * sides).cover?(values[key])
          end
        else
          values.nil?
        end
      end
    end

    def self.penalty_modifiers(rolls, details)
      rolls.zip(details).each_with_object(Hash.new(0)) do |(roll, values), result|
        next unless values && values['ability_penalty']

        PENALTY_ABILITIES.fetch(roll).each { |ability| result[ability] -= values['ability_penalty'] }
      end
    end

    def self.misc_roll_at(character, index)
      saved = character['anakim_misc_backfill']
      return saved[index] if saved && !saved[index].nil?
      return nil if character['version'] < 34

      character.fetch('anakim_misc_traits')[index]
    end

    def self.missing_misc?(character, ability: nil, key: nil)
      return false if character['version'] < 31

      rolls = character.fetch('anakim_traits', [])
      rolls.each_index.any? do |index|
        roll = rolls[index]
        dice = misc_dice(roll, gender: character['gender']) || {}
        needed = if ability
                   PENALTY_ABILITIES.fetch(roll, []).include?(ability) && dice.key?('ability_penalty')
                 elsif key
                   dice.key?(key)
                 else
                   dice.key?('ability_penalty') || dice.key?('armor_bonus')
                 end
        needed && misc_roll_at(character, index).nil?
      end
    end

    def self.valid_misc_backfill?(character)
      rolls = character['anakim_traits']
      values = character['anakim_misc_backfill']
      return false unless character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.length == rolls.length

      rolls.zip(values).all? do |roll, value|
        next true if value.nil?

        dice = (misc_dice(roll, gender: character['gender']) || {}).reject { |key, _| key == 'head_bpp' }
        value.is_a?(Hash) && !dice.empty? && value.keys.sort == dice.keys.sort && dice.all? do |key, (count, sides)|
          value[key].is_a?(Integer) && (count..count * sides).cover?(value[key])
        end
      end
    end

    def self.roll_missing_misc(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_misc?(character)

      values = (character['anakim_misc_backfill'] || Array.new(character.fetch('anakim_traits').length)).dup
      character.fetch('anakim_traits').each_with_index do |roll, index|
        next if misc_roll_at(character, index)

        dice = (misc_dice(roll, gender: character['gender']) || {}).reject { |key, _| key == 'head_bpp' }
        values[index] = dice.transform_values { |count, sides| Array.new(count) { random.rand(1..sides) }.sum } unless dice.empty?
      end
      character.merge('anakim_misc_backfill' => values)
    end

    def self.misc_total(character, key)
      return 0 if character['version'] < 31
      return nil if missing_misc?(character, key: key)

      character.fetch('anakim_traits', []).each_index.sum { |index| misc_roll_at(character, index)&.fetch(key, 0) || 0 }
    end

    # Trait 73 grants 1d4 head BPP; older snapshots may lack that die (p. 15).
    def self.head_bpp_at(character, index)
      saved = character['anakim_head_bpp_backfill']
      return saved[index] if saved && !saved[index].nil?
      return nil if character['version'] < 34

      character.fetch('anakim_misc_traits', [])[index]&.fetch('head_bpp', nil)
    end

    def self.head_bpp_bonus(character)
      return 0 if character['version'] < 31

      indexes = character.fetch('anakim_traits', []).each_index.select { |index| character['anakim_traits'][index] == 73 }
      rolls = indexes.map { |index| head_bpp_at(character, index) }
      rolls.any?(&:nil?) ? nil : rolls.sum
    end

    def self.missing_head_bpp?(character)
      character['version'] >= 31 && head_bpp_bonus(character).nil?
    end

    def self.valid_head_bpp_backfill?(character)
      rolls = character['anakim_traits']
      values = character['anakim_head_bpp_backfill']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.length == rolls.length &&
        rolls.zip(values).all? do |roll, value|
          value.nil? || (roll == 73 && value.is_a?(Integer) && (1..4).cover?(value))
        end
    end

    def self.roll_missing_head_bpp(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_head_bpp?(character)

      values = (character['anakim_head_bpp_backfill'] || Array.new(character.fetch('anakim_traits').length)).dup
      character.fetch('anakim_traits').each_with_index do |roll, index|
        values[index] = random.rand(1..4) if roll == 73 && head_bpp_at(character, index).nil?
      end
      updated = character.merge('anakim_head_bpp_backfill' => values)
      raise Error.new('errors.invalid_anakim_traits') unless valid_head_bpp_backfill?(updated)

      updated
    end

    def self.generate_eyes(rolls, random: Random.new)
      rolls.map do |roll|
        next unless roll == 37

        { 'facial_penalty' => Array.new(3) { random.rand(1..10) }.sum,
          'vision_improvement' => random.rand(1..20) }
      end
    end

    def self.valid_eyes?(rolls, details)
      return false unless details.is_a?(Array) && details.size == rolls.size

      rolls.zip(details).all? do |roll, values|
        if roll == 37
          values.is_a?(Hash) && values.keys.sort == %w[facial_penalty vision_improvement] &&
            values['facial_penalty'].is_a?(Integer) && (3..30).cover?(values['facial_penalty']) &&
            values['vision_improvement'].is_a?(Integer) && (1..20).cover?(values['vision_improvement'])
        else
          values.nil?
        end
      end
    end

    def self.eye_roll_at(character, index)
      saved = character['anakim_eye_backfill']
      return saved[index] if saved && !saved[index].nil?
      return nil if character['version'] < 35

      character.fetch('anakim_eye_traits')[index]
    end

    def self.missing_eyes?(character)
      character['version'] >= 31 && character.fetch('anakim_traits', []).each_index.any? do |index|
        character['anakim_traits'][index] == 37 && eye_roll_at(character, index).nil?
      end
    end

    def self.valid_eye_backfill?(character)
      rolls = character['anakim_traits']
      values = character['anakim_eye_backfill']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.length == rolls.length &&
        rolls.zip(values).all? { |roll, value| value.nil? || (roll == 37 && valid_eyes?([37], [value])) }
    end

    def self.roll_missing_eyes(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_eyes?(character)

      values = (character['anakim_eye_backfill'] || Array.new(character.fetch('anakim_traits').length)).dup
      character.fetch('anakim_traits').each_with_index do |roll, index|
        values[index] = generate_eyes([37], random: random).first if roll == 37 && eye_roll_at(character, index).nil?
      end
      character.merge('anakim_eye_backfill' => values)
    end

    def self.generate_social(rolls, random: Random.new)
      rolls.map { |roll| roll == 62 ? random.rand(1..10) : nil }
    end

    def self.valid_social?(rolls, details)
      details.is_a?(Array) && details.size == rolls.size && rolls.zip(details).all? do |roll, value|
        roll == 62 ? value.is_a?(Integer) && (1..10).cover?(value) : value.nil?
      end
    end

    def self.social_roll_at(character, index)
      saved = character['anakim_social_backfill']
      return saved[index] if saved && !saved[index].nil?
      return nil if character['version'] < 36

      character.fetch('anakim_social_traits')[index]
    end

    def self.missing_social?(character)
      character['version'] >= 31 && character.fetch('anakim_traits', []).each_index.any? do |index|
        character['anakim_traits'][index] == 62 && social_roll_at(character, index).nil?
      end
    end

    def self.valid_social_backfill?(character)
      rolls = character['anakim_traits']
      values = character['anakim_social_backfill']
      character['version'] >= 31 && rolls.is_a?(Array) && values.is_a?(Array) && values.length == rolls.length &&
        rolls.zip(values).all? { |roll, value| value.nil? || (roll == 62 && value.is_a?(Integer) && (1..10).cover?(value)) }
    end

    def self.roll_missing_social(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.invalid_anakim_traits') unless missing_social?(character)

      values = (character['anakim_social_backfill'] || Array.new(character.fetch('anakim_traits').length)).dup
      character.fetch('anakim_traits').each_with_index do |roll, index|
        values[index] = random.rand(1..10) if roll == 62 && social_roll_at(character, index).nil?
      end
      character.merge('anakim_social_backfill' => values)
    end

    def self.social_skill_modifier(character, skill_id)
      return 0 unless %w[persuasion trickery].include?(skill_id) && character['version'] >= 31

      rolls = character.fetch('anakim_traits', [])
      values = rolls.each_index.select { |index| rolls[index] == 62 }.map { |index| social_roll_at(character, index) }
      return nil if values.any?(&:nil?)

      total = values.sum
      return 0 if total.zero?

      abilities = Rules.domain_for(character).abilities
      return nil unless %w[Rhetorical Enunciation Language].all? { |name| abilities.ability_resolved?(name) }

      scores = Rules.adjusted_abilities(character)
      qualified = scores['Charisma']['Rhetorical'] > 90 && scores['Dexterity']['Enunciation'] > 90 &&
                  scores['Intelligence']['Language'] > 90
      qualified ? total : -total
    end
  end
end
