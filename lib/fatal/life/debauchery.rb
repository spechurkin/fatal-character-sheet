# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives adult scores from preserved rolls and explicit conditions.

module Fatal
  # Initial score and situational modifiers (p. 156).
  class Debauchery
    RACE_MODIFIERS = { 'Anakim' => 30, 'Bugbear' => 0, 'Dwarf' => -10, 'Elf' => -10, 'Human' => 0, 'Kobold' => 10, 'Ogre' => -10, 'Troll' => 10 }.freeze
    STATES = { 'sober' => nil, 'buzzing' => 10, 'intoxicated' => 20 }.freeze
    TABLES = { 'Male' => [[1, 'refuse'], [2, 'receive_manual'], [3, 'receive_oral'], [4, 'provide_vaginal'], [25, 'provide_manual'], [50, 'provide_oral'], [60, 'multiple_partners'], [70, 'provide_anal'], [80, 'give_pain'], [87, 'urinate_on_partner'], [90, 'bound'], [91, 'receive_pain'], [94, 'receive_urination'], [96, 'defecate_on_partner'], [97, 'receive_defecation'], [98, 'drink_urine'], [99, 'ingest_feces'], [100, 'anything']], 'Female' => [[5, 'refuse'], [10, 'provide_manual'], [15, 'provide_oral'], [20, 'provide_oral_swallow'], [25, 'receive_manual'], [55, 'receive_vaginal'], [60, 'receive_mammary'], [65, 'receive_oral'], [70, 'multiple_partners'], [72, 'give_pain'], [75, 'bound'], [91, 'receive_anal'], [93, 'urinate_on_partner'], [94, 'receive_pain'], [95, 'receive_urination'], [96, 'defecate_on_partner'], [97, 'receive_defecation'], [98, 'drink_urine'], [99, 'ingest_feces'], [100, 'anything']]
    }.transform_values { |rows| rows.each(&:freeze).freeze }.freeze

    def self.generate(character, random: Random.new)
      return nil unless Sexuality.adult?(character)

      { 'roll' => random.rand(1..100), 'state' => 'sober', 'state_rolls' => { 'buzzing' => nil, 'intoxicated' => nil } }
    end

    def self.valid?(data)
      return false unless data.is_a?(Hash) && data.keys.sort == %w[roll state state_rolls]
      return false unless data['roll'].is_a?(Integer) && (1..100).cover?(data['roll']) && STATES.key?(data['state'])

      rolls = data['state_rolls']
      rolls.is_a?(Hash) && rolls.keys.sort == %w[buzzing intoxicated] && %w[buzzing intoxicated].all? { |state| rolls[state].nil? || (rolls[state].is_a?(Integer) && (1..STATES.fetch(state)).cover?(rolls[state])) } && (data['state'] == 'sober' || !rolls[data['state']].nil?)
    end

    def self.roll_missing(character, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_debauchery') if character.key?('debauchery')

      character.merge('debauchery' => generate(character, random: random))
    end

    def self.set_state(character, state, random: Random.new)
      Rules.validate!(character)
      raise Error.new('errors.sexuality_adult_required') unless Sexuality.adult?(character)
      raise Error.new('errors.invalid_debauchery') unless STATES.key?(state) && character.key?('debauchery')

      data = character.fetch('debauchery')
      rolls = data.fetch('state_rolls').dup
      rolls[state] ||= random.rand(1..STATES.fetch(state)) unless state == 'sober'
      character.merge('debauchery' => data.merge('state' => state, 'state_rolls' => rolls))
    end

    def self.result(character)
      return nil unless Sexuality.adult?(character)

      data = character['debauchery']
      return { 'status' => 'missing_roll' }.freeze unless data
      mental_increase = MentalIllnesses.debauchery_increase(character)
      return { 'status' => 'mental_effects_unknown', 'roll' => data['roll'] }.freeze if mental_increase.nil?

      sexuality = Sexuality.result(character)
      return { 'status' => 'sexuality_unknown', 'roll' => data['roll'] }.freeze unless sexuality && %w[resolved conflict].include?(sexuality['status'])

      modifier = RACE_MODIFIERS.fetch(character.fetch('race').split(',').first)
      modifier -= 130 if sexuality['value'] == 'asexual'
      modifier += 5 if character['version'] >= 8 && OccupationSkills.occupation_id(character) == 'whore' # p. 311
      modifier += data['state_rolls'].fetch(data['state']) unless data['state'] == 'sober'
      score = ((data['roll'] + modifier).clamp(1, 100) + mental_increase).clamp(1, 100)
      band = TABLES.fetch(character.fetch('gender')).find { |maximum, _| score <= maximum }
      { 'status' => 'resolved', 'roll' => data['roll'], 'score' => score, 'state' => data['state'], 'band' => band.last }.freeze
    end
  end
end
