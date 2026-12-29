# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates racial languages, native choices, and vocabulary capacity purely.

require_relative '../core/i18n'

module Fatal
  # Racial language descriptions and language-capacity table, pp. 12–34, 89 and 360.
  class Languages
    RACIAL = { 'Anakim' => 'sapian', 'Bugbear' => 'kobold_buggeric', 'Dwarf, Black' => 'dwarven', 'Dwarf, Brown' => 'dwarven_sapian', 'Dwarf, White' => 'dwarven', 'Elf, Dark' => 'elven', 'Elf, Light' => 'elven', 'Human' => 'sapian', 'Kobold' => 'kobold', 'Ogre' => 'ogre_cigan', 'Ogre, Cliff' => 'ogre_cigan', 'Ogre, Gruagach' => 'ogre_gruagan', 'Ogre, Kinder-fresser' => 'sapian', 'Troll, Borbytingarna' => 'none', 'Troll, Hill' => 'none', 'Troll, Subterranean' => 'troll'
    }.freeze
    LIMITS = [[18, 0], [66, 1], [96, 2], [126, 3], [150, 4], [174, 5], [198, 6], [222, 7], [246, 8], [270, 9], [294, 10], [300, 11]].freeze
    ANAKIM_LANGUAGES = { 90 => 'demonic', 94 => 'underworld' }.freeze

    def self.capacity(score)
      return nil unless score.is_a?(Integer) && (1..300).cover?(score)

      LIMITS.find { |maximum, _| score <= maximum }.last
    end

    def self.recorded(character)
      names = [character['native_language']].compact
      if character['version'] >= 6
        names.concat(character.fetch('skill_allocations').filter_map do |entry|
          entry['specialization'] if %w[language_speak language_read_write].include?(entry['skill_id'])
        end)
      end
      names.concat(druid_written(character))
      names.concat(trait_languages(character).map { |id| I18n.t(:en, "languages.trait.#{id}") })
      names.uniq { |name| language_key(name) }
    end

    def self.trait_languages(character)
      return [] if character['version'] < 31 || character['race'] != 'Anakim'

      character.fetch('anakim_traits').filter_map { |roll| ANAKIM_LANGUAGES[roll] }.uniq
    end

    def self.language_key(name)
      id = ANAKIM_LANGUAGES.values.find do |item|
        I18n.locales.any? { |locale| I18n.t(locale, "languages.trait.#{item}").casecmp?(name) }
      end
      id || name.downcase
    end

    private_class_method :language_key

    def self.valid_native?(character)
      name = character['native_language']
      name.nil? || (name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/))
    end

    def self.choose_native(character, name)
      Rules.validate!(character)
      raise Error.new('errors.invalid_native_language') unless name.is_a?(String)

      name = name.strip
      updated = character.merge('native_language' => name.empty? ? nil : name)
      raise Error.new('errors.invalid_native_language') unless valid_native?(updated)

      updated
    end

    def self.native_speech?(character, id, specialization)
      native = character['native_language']
      id == 'language_speak' && native.is_a?(String) && specialization.is_a?(String) && native.casecmp?(specialization)
    end

    def self.valid_druid_written?(names)
      names.is_a?(Array) && names.length <= 11 && names.all? do |name|
        name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
      end && names.map { |name| language_key(name) }.uniq.length == names.length
    end

    def self.druid_written(character)
      return [] unless character['version'] >= 8 && Occupation.result(character)['id'] == 'druid'

      character.fetch('druid_written_languages', [])
    end

    def self.druid_literacy_status(character)
      names = druid_written(character)
      return 'unknown' if names.empty?
      return 'unknown' unless Rules.domain_for(character).abilities.ability_resolved?('Intelligence')

      limit = capacity(Rules.averages(character, adjusted: true).fetch('Intelligence'))
      return 'unknown' unless limit && names.length <= limit && character['age']['years'] >= Occupation.work_start_age(character)

      'met'
    end

    def self.choose_druid_written(character, names)
      Rules.validate!(character)
      raise Error.new('errors.invalid_druid_languages') unless character['version'] >= 8 && Occupation.result(character)['id'] == 'druid'
      raise Error.new('errors.invalid_druid_languages') unless names.is_a?(Array) && names.all? { |name| name.is_a?(String) }

      names = names.map(&:strip).reject(&:empty?)
      abilities = Rules.domain_for(character).abilities
      limit = capacity(Rules.averages(character, adjusted: true).fetch('Intelligence')) if abilities.ability_resolved?('Intelligence')
      raise Error.new('errors.invalid_druid_languages') unless valid_druid_written?(names) && (names.empty? || (limit && names.length <= limit))

      character.merge('druid_written_languages' => names)
    end

    def self.profile(character)
      scores = Rules.adjusted_abilities(character)
      intelligence = Rules.averages(character, adjusted: true).fetch('Intelligence')
      abilities = Rules.domain_for(character).abilities
      language_limit = capacity(scores.fetch('Intelligence').fetch('Language')) if abilities.ability_resolved?('Language')
      intelligence_limit = capacity(intelligence) if abilities.ability_resolved?('Intelligence')
      { 'racial' => RACIAL.fetch(character.fetch('race')), 'language_limit' => language_limit, 'intelligence_limit' => intelligence_limit, 'recorded' => recorded(character) }
    end
  end
end
