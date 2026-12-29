# frozen_string_literal: true
# pattern: Functional Core
# Reason: Interprets explicitly requested rolls without mutating character data.

require_relative '../effects/effect'

module Fatal
  # Random mental illness table, continuation rolls, and mechanical Effects (pp. 131-145).
  class MentalIllnesses
    ROLL_SIDES = 1000
    OUT_OF_SCOPE_IDS = %w[pedophilia raptophilia].freeze
    # Onset/bout metadata and fixed modifiers (pp. 131-145).
    SKILL_MODIFIERS = {
      'generalized_anxiety' => [['skill.all_performance', -10, 136].freeze].freeze,
      'oniomania' => [['skill.haggling', -5, 139].freeze].freeze
    }.freeze
    ABILITY_MODIFIERS = {
      'schizophrenia' => [['Analytic', -40, 142].freeze, ['Common Sense', -40, 142].freeze].freeze
    }.freeze

    def self.out_of_scope?(id)
      OUT_OF_SCOPE_IDS.include?(id)
    end

    def self.effects_for(character)
      episodes = result(character)
      return [].freeze unless episodes

      list = []
      episodes.each_with_index do |episode, ep_idx|
        episode['items'].each_with_index do |item, item_idx|
          id = item['id']
          next if out_of_scope?(id) || item['status'] == 'gender_conflict'

          SKILL_MODIFIERS.fetch(id, []).each do |(target, val, page)|
            list << Effects::Effect.new(
              id: "mental_#{id}_#{ep_idx}_#{item_idx}_#{target}",
              name: "Mental Illness: #{id}",
              source_type: :mental_illness,
              source_id: id,
              target: target,
              operation: :add,
              value: val,
              source_page: page
            )
          end

          ABILITY_MODIFIERS.fetch(id, []).each do |(ability, val, page)|
            list << Effects::Effect.new(
              id: "mental_#{id}_#{ep_idx}_#{item_idx}_#{ability}",
              name: "Mental Illness: #{id}",
              source_type: :mental_illness,
              source_id: id,
              target: "sub_ability.#{ability}",
              operation: :add,
              value: val,
              source_page: page
            )
          end
        end
      end
      list.freeze
    end

    TABLE = [[1, 'abasiophilia'], [2, 'acrotomophilia'], [11, 'anorexia_nervosa'], [50, 'antisocial_personality'], [51, 'autoabasiophilia'], [91, 'avoidant_personality'], [100, 'bipolar'], [120, 'borderline_personality'], [122, 'callomania'], [123, 'choreomania'], [128, 'coprophilia'], [133, 'dementia'], [140, 'dependent_personality'], [145, 'depersonalization'], [250, 'depression'], [255, 'dissociative_fugue'], [260, 'dissociative_identity'], [265, 'eleuthomania'], [270, 'egomania'], [275, 'erotomania'], [280, 'erotophonophilia'], [285, 'esthesiomania'], [300, 'exhibitionism'], [305, 'formicophilia'], [310, 'frotteurism'], [330, 'generalized_anxiety'], [335, 'histrionic_personality'], [340, 'hypersomnia'], [345, 'hypoxyphilia'], [350, 'intermittent_explosive'], [370, 'kleptomania'], [390, 'mania'], [395, 'megalomania'], [400, 'narcissistic_personality'], [405, 'narratophilia'], [410, 'necrophilia'], [420, 'noctomania'], [450, 'nymphomania'], [460, 'obsessive_compulsive_disorder'], [470, 'obsessive_compulsive_personality'], [475, 'oniomania'], [480, 'onomatomania'], [500, 'panic_disorder'], [550, 'paranoia'], [570, 'paranoid_personality'], [590, 'pathological_gambling'], [600, 'pedophilia'], [700, 'phobia'], [710, 'post_traumatic_stress'], [730, 'psychosis'], [760, 'pyromania'], [800, 'raptophilia'], [849, 'satyromania'], [864, 'schizoid_personality'], [894, 'schizophrenia'], [899, 'scoptophilia'], [924, 'sexual_masochism'], [949, 'sexual_sadism'], [971, 'sleepwalking'], [973, 'somnophilia'], [975, 'trichotillomania'], [977, 'urophilia'], [978, 'vaginismus'], [979, 'vomerophilia'], [989, 'voyeurism'], [998, 'zoophilia']
    ].map(&:freeze).freeze
    GENDER = { 'nymphomania' => 'Female', 'vaginismus' => 'Female', 'satyromania' => 'Male' }.freeze
    # Debauchery increases, with 100 representing an increase to 100 (pp. 133-144). Out-of-scope and unverified entries remain nil.
    DEBAUCHERY_EFFECTS = { 'coprophilia' => 97, 'erotomania' => 5, 'erotophonophilia' => 25, 'exhibitionism' => 5, 'formicophilia' => 100, 'frotteurism' => 5, 'hypoxyphilia' => 25, 'narratophilia' => 10, 'necrophilia' => 100, 'nymphomania' => 25, 'satyromania' => 25, 'scoptophilia' => 5, 'sexual_masochism' => 90, 'sexual_sadism' => 70, 'somnophilia' => 25, 'urophilia' => 97, 'vomerophilia' => 100, 'voyeurism' => 5, 'zoophilia' => 25
    }.freeze
    # Temperament dice and unresolved multiple-score effects (pp. 131-144).
    TEMPERAMENT_DICE = { 'anorexia_nervosa' => [['Melancholic', 2, 1]], 'antisocial_personality' => [['Choleric', 3, 1], ['Melancholic', 2, 1]], 'avoidant_personality' => [['Sanguine', 2, -1]], 'borderline_personality' => [['Melancholic', 2, 1]], 'depression' => [['Melancholic', 2, 1], ['Sanguine', 2, -1]], 'erotophonophilia' => [['Choleric', 2, 1]], 'intermittent_explosive' => [['Choleric', 2, 1]], 'paranoia' => [['Sanguine', 2, -1]], 'paranoid_personality' => [['Sanguine', 2, -1], ['Choleric', 2, 1]], 'post_traumatic_stress' => [['Sanguine', 1, -1]], 'schizoid_personality' => [['Phlegmatic', 2, 1], ['Sanguine', 2, -1], ['Choleric', 2, -1], ['Melancholic', 2, -1]], 'sexual_sadism' => [['Choleric', 2, 1], ['Sanguine', 2, -1]], 'vaginismus' => [['Sanguine', 1, -1]]
    }.transform_values { |rules| rules.each(&:freeze).freeze }.freeze
    TEMPERAMENT_UNRESOLVED = { 'bipolar' => %w[Choleric Melancholic].freeze, 'depersonalization' => %w[Sanguine Choleric Melancholic].freeze, 'dissociative_identity' => %w[Sanguine Choleric Melancholic Phlegmatic].freeze, 'obsessive_compulsive_personality' => %w[Choleric Melancholic].freeze, }.freeze

    def self.valid?(data)
      return false unless data.is_a?(Array)

      data.all? do |episode|
        episode.is_a?(Hash) && episode.keys == ['rolls'] && episode['rolls'].is_a?(Array) && !episode['rolls'].empty? && valid_rolls?(episode['rolls'])
      end
    end

    def self.valid_rolls?(rolls)
      pending = 1
      rolls.all? do |roll|
        next false unless pending.positive? && roll.is_a?(Integer) && (1..ROLL_SIDES).cover?(roll)

        pending += roll == 1000 ? 1 : (roll == 999 ? 0 : -1)
        true
      end
    end

    private_class_method :valid_rolls?

    def self.add(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)

      episodes = character.fetch('mental_illnesses', []).map(&:dup)
      episodes << { 'rolls' => [random.rand(1..ROLL_SIDES)] }
      character.merge('mental_illnesses' => episodes)
    end

    def self.continue_roll(character, index:, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)
      episodes = character.fetch('mental_illnesses', [])
      unless index.is_a?(Integer) && index >= 0 && index < episodes.length && interpret(episodes[index], character['gender'])['pending'].positive?
        raise Error.new('errors.invalid_mental_illness')
      end

      updated = episodes.map(&:dup)
      updated[index] = { 'rolls' => episodes[index].fetch('rolls') + [random.rand(1..ROLL_SIDES)] }
      character.merge('mental_illnesses' => updated)
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character)

      character.fetch('mental_illnesses', []).map { |episode| interpret(episode, character.fetch('gender')) }.freeze
    end

    def self.anorexia?(character)
      (result(character) || []).any? { |episode| episode['items'].any? { |item| item['id'] == 'anorexia_nervosa' } }
    end

    # Anorexia mortality and conditional time roll (p. 131).
    def self.valid_anorexia_rolls?(character)
      entries = character['mental_anorexia_rolls']
      return false unless entries.is_a?(Array) && entries.all? { |entry| entry.is_a?(Hash) }
      return false unless entries.uniq { |entry| [entry['episode'], entry['item']] }.length == entries.length

      entries.all? do |entry|
        next false unless entry.keys.sort == %w[episode item risk weeks]
        episode, index, risk, weeks = entry.values_at('episode', 'item', 'risk', 'weeks')
        next false unless episode.is_a?(Integer) && episode >= 0 && index.is_a?(Integer) && index >= 0
        next false unless risk.is_a?(Integer) && (1..100).cover?(risk)
        next false unless risk <= 20 ? weeks.is_a?(Integer) && (1..100).cover?(weeks) : weeks.nil?

        record = character.fetch('mental_illnesses', [])[episode]
        record && interpret(record, character['gender'])['items'][index]&.fetch('id') == 'anorexia_nervosa'
      end
    end

    def self.roll_anorexia_mortality(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)

      entries = character.fetch('mental_anorexia_rolls', []).map(&:dup)
      result(character).each_with_index do |episode, episode_index|
        episode['items'].each_with_index do |item, item_index|
          next unless item['id'] == 'anorexia_nervosa'
          next if entries.any? { |entry| entry['episode'] == episode_index && entry['item'] == item_index }

          risk = random.rand(1..100)
          entries << { 'episode' => episode_index, 'item' => item_index, 'risk' => risk, 'weeks' => risk <= 20 ? random.rand(1..100) : nil }
        end
      end
      character.merge('mental_anorexia_rolls' => entries)
    end

    def self.debauchery_increase(character)
      episodes = result(character)
      return nil unless episodes && episodes.none? { |episode| episode['pending'].positive? }

      items = episodes.flat_map { |episode| episode['items'] }
      ids = items.map { |item| item['id'] }
      return nil if ids.uniq.length != ids.length || items.any? { |item| item['status'] == 'gender_conflict' }
      return nil if ids.any? { |id| out_of_scope?(id) }
      return nil unless ids.all? { |id| DEBAUCHERY_EFFECTS.key?(id) }

      ids.sum { |id| DEBAUCHERY_EFFECTS.fetch(id) }
    end

    def self.valid_temperament_rolls?(character)
      entries = character['mental_temperament_rolls']
      return false unless entries.is_a?(Array) && entries.all? { |entry| entry.is_a?(Hash) }
      return false unless entries.uniq { |entry| [entry['episode'], entry['item'], entry.fetch('effect', 0)] }.length == entries.length

      entries.all? do |entry|
        next false unless [%w[dice episode item], %w[dice effect episode item]].include?(entry.keys.sort)
        episode, index, dice = entry.values_at('episode', 'item', 'dice')
        next false unless episode.is_a?(Integer) && episode >= 0 && index.is_a?(Integer) && index >= 0
        record = character.fetch('mental_illnesses', [])[episode]
        next false unless record
        item = interpret(record, character['gender'])['items'][index]
        effect = entry.fetch('effect', 0)
        next false unless effect.is_a?(Integer) && effect >= 0
        rule = item && TEMPERAMENT_DICE.fetch(item['id'], [])[effect]
        rule && dice.is_a?(Array) && dice.length == rule[1] && dice.all? { |die| die.is_a?(Integer) && (1..20).cover?(die) }
      end
    end

    def self.roll_temperament(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.mental_illness_adult_required') unless Sexuality.adult?(character)

      entries = character.fetch('mental_temperament_rolls', []).map(&:dup)
      result(character).each_with_index do |episode, episode_index|
        episode['items'].each_with_index do |item, item_index|
          rules = TEMPERAMENT_DICE[item['id']]
          next unless rules && item['status'] != 'gender_conflict'

          rules.each_with_index do |rule, effect|
            next if entries.any? { |entry| entry['episode'] == episode_index && entry['item'] == item_index && entry.fetch('effect', 0) == effect }

            entry = { 'episode' => episode_index, 'item' => item_index, 'dice' => Array.new(rule[1]) { random.rand(1..20) } }
            entry['effect'] = effect if rules.length > 1
            entries << entry
          end
        end
      end
      character.merge('mental_temperament_rolls' => entries)
    end

    def self.temperament_modifiers(character)
      modifiers = Rules::TEMPERAMENTS.to_h { |name| [name, 0] }
      episodes = result(character)
      return modifiers unless episodes

      entries = character.fetch('mental_temperament_rolls', [])
      episodes.each_with_index do |episode, episode_index|
        modifiers.transform_values! { nil } if episode['pending'].positive?
        episode['items'].each_with_index do |item, item_index|
          TEMPERAMENT_DICE.fetch(item['id'], []).each_with_index do |rule, effect|
            name, _, sign = rule
            entry = entries.find { |value| value['episode'] == episode_index && value['item'] == item_index && value.fetch('effect', 0) == effect }
            modifiers[name] = entry && item['status'] != 'gender_conflict' && modifiers[name] ? modifiers[name] + sign * entry['dice'].sum : nil
          end
          TEMPERAMENT_UNRESOLVED.fetch(item['id'], []).each { |name| modifiers[name] = nil }
        end
      end
      modifiers
    end

    def self.interpret(episode, gender)
      pending = 1
      items = []
      episode.fetch('rolls').each do |roll|
        if roll == 999
          next
        elsif roll == 1000
          pending += 1
        else
          pending -= 1
          id = TABLE.find { |maximum, _| roll <= maximum }.last
          items << { 'id' => id, 'roll' => roll, 'status' => GENDER.key?(id) && GENDER[id] != gender ? 'gender_conflict' : 'effects_unresolved' }.freeze
        end
      end
      { 'rolls' => episode.fetch('rolls'), 'items' => items.freeze, 'pending' => pending }.freeze
    end

    private_class_method :interpret
  end
end
