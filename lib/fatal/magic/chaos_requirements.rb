# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static chaos ingredient catalog from JSON and formats references purely.

require 'json'

module Fatal
  # Individual chaos-spell components, pp. 501-503 and 897.
  class ChaosRequirements
    CASTERS = %w[sorcerer druid hierophant].freeze
    INGREDIENTS_PATH = File.expand_path('../../../data/ingredients.json', __dir__)
    SOUNDS = [[4, 'A'], [7, "A'"], [9, 'B'], [10, 'C'], [13, 'D'], [14, "D'"], [15, 'D^'], [19, 'E'], [24, "E'"], [26, 'F'], [28, 'G'], [30, 'H'], [31, "H'"], [34, 'I'], [37, "I'"], [39, 'J'], [41, 'K'], [43, 'L'], [44, "L'"], [46, 'M'], [48, 'N'], [49, "N'"], [52, 'O'], [53, "O'"], [55, 'P'], [56, 'Q'], [60, 'R'], [61, "R'"], [63, 'S'], [64, "S'"], [69, 'T'], [70, "T'"], [73, 'U'], [75, 'U^'], [77, "U'"], [78, 'V'], [79, 'W'], [80, 'X'], [82, 'Y'], [83, 'Z'], [84, "Z'"], [100, ' ']].freeze
    KEYS = %w[chant_check chant_dice chant_sounds ingredient_check ingredient_count ingredient_dice ingredient_threshold level name ritual_check].freeze

    def self.sound_for(roll)
      row = SOUNDS.find { |high, _| roll <= high }
      row ? row[1] : nil
    end

    def self.ingredient(number)
      return nil unless number.is_a?(Integer) && (1..2000).cover?(number)

      @ingredients ||= JSON.parse(File.read(INGREDIENTS_PATH, encoding: 'UTF-8'))
      @ingredients[number.to_s]
    end

    def self.valid?(data)
      data.is_a?(Hash) && (data.keys - CASTERS).empty? && data.values.all? do |entries|
        entries.is_a?(Array) && entries.length <= 10_000 && entries.all? { |entry| valid_entry?(entry) } && entries.map { |entry| [entry['name'].downcase, entry['level']] }.uniq.length == entries.length
      end
    end

    def self.valid_entry?(entry)
      return false unless entry.is_a?(Hash) && (entry.keys - (KEYS + ['ingredient_details'])).empty? && (KEYS - entry.keys).empty?
      name = entry['name']
      return false unless name.is_a?(String) && name == name.strip && (1..100).cover?(name.length) && !name.match?(/[[:cntrl:]|]/)
      return false unless entry['level'].is_a?(Integer) && (1..10).cover?(entry['level'])
      return false unless %w[chant_check ingredient_check ingredient_threshold ritual_check].all? { |key| die?(entry[key], 100) }

      dice = entry['chant_dice']
      sounds = entry['chant_sounds']
      return false unless dice.is_a?(Array) && sounds.is_a?(Array)
      if entry['chant_check'] <= 75
        return false unless dice.length == 3 && dice.all? { |roll| die?(roll, 10) } && sounds.length == 33 - dice.sum && sounds.all? { |roll| die?(roll, 100) }
      else
        return false unless dice.empty? && sounds.empty?
      end
      ingredients = entry['ingredient_dice']
      return false unless ingredients.is_a?(Array)
      if entry.key?('ingredient_details')
        details = entry['ingredient_details']
        return false unless details.is_a?(Array) && details.length == ingredients.length && details.all? do |list|
          list.is_a?(Array) && list.length <= 20 && list.all? do |item|
            item.is_a?(Hash) && item.keys.sort == %w[dice rolls sides] && item['dice'].is_a?(Integer) && (1..20).cover?(item['dice']) && item['sides'].is_a?(Integer) && (1..1000).cover?(item['sides']) && item['rolls'].is_a?(Array) && item['rolls'].length == item['dice'] && item['rolls'].all? { |roll| die?(roll, item['sides']) }
          end
        end
      end
      if entry['ingredient_check'] <= entry['ingredient_threshold']
        die?(entry['ingredient_count'], 4) && ingredients.length == entry['ingredient_count'] && ingredients.all? { |pair| pair.is_a?(Array) && pair.length == 2 && die?(pair[0], 1000) && die?(pair[1], 10) }
      else
        entry['ingredient_count'].nil? && ingredients.empty?
      end
    end

    private_class_method :valid_entry?

    def self.die?(roll, sides)
      roll.is_a?(Integer) && (1..sides).cover?(roll)
    end

    private_class_method :die?

    def self.roll_ingredient_details(ingredients, random:)
      ingredients.map do |number, thousand|
        reference = ingredient(number + (thousand > 5 ? 1000 : 0))
        (reference ? reference['description'] : '').scan(/\b(\d+)\s*d\s*(\d+)\b/i).map do |dice, sides|
          count = Integer(dice, 10)
          faces = Integer(sides, 10)
          raise Error.new('errors.invalid_chaos_requirements') unless (1..20).cover?(count) && (1..1000).cover?(faces)

          { 'dice' => count, 'sides' => faces, 'rolls' => Array.new(count) { random.rand(1..faces) } }
        end
      end
    end

    private_class_method :roll_ingredient_details

    def self.generate(character, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      raise Error.new('errors.invalid_chaos_requirements') unless CASTERS.include?(id)

      data = character.fetch('chaos_requirements', {}).dup
      entries = data.fetch(id, []).dup
      catalog = SpellBook.catalog.to_h { |spell| [spell['name'].downcase, spell] }
      SpellBook.entries(character).each do |spell|
        source = catalog[spell['name'].downcase]
        next unless source && source['magic'] == 'chaos' && source['level'] == spell['level'] && source['discipline'] == spell['discipline']
        previous = entries.index { |entry| entry['name'].casecmp?(spell['name']) && entry['level'] == spell['level'] }
        if previous
          unless entries[previous].key?('ingredient_details')
            entries[previous] = entries[previous].merge('ingredient_details' => roll_ingredient_details(entries[previous]['ingredient_dice'], random: random))
          end
          next
        end

        chant_check = random.rand(1..100)
        chant_dice = chant_check <= 75 ? Array.new(3) { random.rand(1..10) } : []
        sounds = chant_dice.empty? ? [] : Array.new(33 - chant_dice.sum) { random.rand(1..100) }
        threshold = random.rand(1..100)
        check = random.rand(1..100)
        count = check <= threshold ? random.rand(1..4) : nil
        ingredients = Array.new(count || 0) { [random.rand(1..1000), random.rand(1..10)] }
        entry = { 'name' => spell['name'], 'level' => spell['level'], 'chant_check' => chant_check, 'chant_dice' => chant_dice, 'chant_sounds' => sounds, 'ingredient_threshold' => threshold, 'ingredient_check' => check, 'ingredient_count' => count, 'ingredient_dice' => ingredients, 'ritual_check' => random.rand(1..100) }
        entry['ingredient_details'] = roll_ingredient_details(ingredients, random: random)
        entries << entry
      end
      data[id] = entries
      raise Error.new('errors.invalid_chaos_requirements') unless valid?(data)

      character.merge('chaos_requirements' => data)
    end

    def self.for_spell(character, spell)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      return nil unless CASTERS.include?(id)

      source = SpellBook.catalog.find { |item| item['name'].casecmp?(spell['name']) }
      return nil unless source && source['magic'] == 'chaos' && source['level'] == spell['level'] && source['discipline'] == spell['discipline']

      entry = character.fetch('chaos_requirements', {}).fetch(id, []).find do |item|
        item['name'].casecmp?(spell['name']) && item['level'] == spell['level']
      end
      return nil unless entry

      { 'chant' => entry['chant_check'] <= 75 ? entry['chant_sounds'].map { |roll| sound_for(roll) }.join : nil, 'ingredients' => entry['ingredient_dice'].map { |number, thousand| number + (thousand > 5 ? 1000 : 0) }, 'ingredient_details' => entry['ingredient_details'], 'ritual' => entry['ritual_check'] <= entry['level'] * 10 }
    end
  end
end
