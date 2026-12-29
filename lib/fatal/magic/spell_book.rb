# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static spell catalogs from JSON and resolves localized spell names purely.

require_relative '../core/i18n'
require_relative 'spell_requirements'
require 'json'

module Fatal
  # Recorded spells and random mage selection from the checked catalog.
  class SpellBook
    CASTERS = (MagicPoints::CASTERS + %w[druid hierophant chancellor]).freeze
    CATALOG_PATH = File.expand_path('../../../data/spell_catalog.json', __dir__)
    CONFLICTS_PATH = File.expand_path('../../../data/spell_conflicts.json', __dir__)

    def self.catalog
      @catalog ||= JSON.parse(File.read(CATALOG_PATH, encoding: 'UTF-8'))
    end

    def self.conflicts
      @conflicts ||= JSON.parse(File.read(CONFLICTS_PATH, encoding: 'UTF-8'))
    end

    def self.key_for(name)
      name.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
    end

    def self.known_names_by_key
      @known_names_by_key ||= (catalog + conflicts).to_h { |spell| [key_for(spell['name']), spell['name']] }.freeze
    end

    def self.display_name(name, locale:)
      key = key_for(name)
      known_names_by_key.key?(key) ? I18n.t(locale, "spells.#{key}") : name.to_s
    end

    def self.display_range(value, locale:)
      key = key_for(value)
      translated = I18n.t(locale, "spell_ranges.#{key}")
      translated == "spell_ranges.#{key}" ? value.to_s : translated
    end

    def self.display_duration(value, locale:)
      key = key_for(value)
      translated = I18n.t(locale, "spell_durations.#{key}")
      translated == "spell_durations.#{key}" ? value.to_s : translated
    end

    def self.canonical_name(name, locale: nil)
      text = name.to_s.strip
      return text if text.empty?

      key = key_for(text)
      return known_names_by_key[key] if known_names_by_key.key?(key)

      folded = text.downcase
      locales = ([locale ? I18n.resolve(locale) : nil] + I18n.locales).compact.uniq
      locales.each do |code|
        canonical = canonical_names_for_locale(code)[folded]
        return canonical if canonical
      end
      text
    end

    def self.canonical_names_for_locale(code)
      @canonical_names_by_locale ||= {}
      @canonical_names_by_locale[code] ||= known_names_by_key.to_h do |id, canonical|
        [I18n.t(code, "spells.#{id}").downcase, canonical]
      end.freeze
    end

    private_class_method :canonical_names_for_locale

    def self.catalog_for(character, adult: nil)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      return [] unless CASTERS.include?(id)

      profile = case id
                when 'mage' then MageMagic.result(character)
                when 'sorcerer' then Sorcery.result(character)
                when 'druid' then DruidMagic.result(character)
                end
      disciplines = profile && profile['disciplines']
      magic = id == 'mage' ? 'ceremonial' : 'chaos'
      allow_adult = Sexuality.adult?(character) && adult != false
      catalog.select do |spell|
        spell['magic'] == magic &&
          !spell['out_of_scope'] &&
          (allow_adult || !spell['adult']) &&
          (!disciplines || disciplines.include?(spell['discipline']))
      end
    end

    def self.valid?(data)
      data.is_a?(Hash) && (data.keys - CASTERS).empty? && data.values.all? do |entries|
        entries.is_a?(Array) && entries.length <= 10_000 && entries.all? do |entry|
          entry.is_a?(Hash) && entry.keys.sort == %w[discipline level name] && entry['name'].is_a?(String) && entry['name'] == entry['name'].strip && (1..100).cover?(entry['name'].length) && !entry['name'].match?(/[[:cntrl:]|]/) && Sorcery::DISCIPLINES.include?(entry['discipline']) && entry['level'].is_a?(Integer) && (1..10).cover?(entry['level'])
        end && entries.map { |entry| entry['name'].downcase }.uniq.length == entries.length
      end
    end

    def self.replace(character, entries:)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      raise Error.new('errors.invalid_spell_book') unless CASTERS.include?(id)

      data = character.fetch('known_spells', {}).merge(id => entries)
      raise Error.new('errors.invalid_spell_book') unless valid?(data)

      character.merge('known_spells' => data)
    end

    def self.entries(character)
      return [] if character['version'] < 8

      id = Occupation.result(character)['id']
      return [] unless CASTERS.include?(id)

      character.fetch('known_spells', {}).fetch(id, [])
    end

    def self.generate_mage(character, bonus: false, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      magic = MagicPoints.result(character)
      profile = MageMagic.result(character)
      advancement = WizardAdvancement.result(character)
      path = bonus ? advancement && advancement['with_bonus'] : advancement
      unless id == 'mage' && magic && magic['level'] && magic['level'] > 1 && profile && profile['known_spells'] && path && path['level'] && !path['beyond_table'] && [true, false].include?(bonus)
        raise Error.new('errors.spell_generation_unavailable')
      end

      select_missing(character, count: profile['known_spells'], max_level: path['level'], random: random)
    end

    def self.generate_druid(character, random: Random.new)
      Rules.validate!(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      profile = DruidMagic.result(character)
      advancement = DruidAdvancement.result(character)
      unless id == 'druid' && profile && profile['known_spells'] && advancement && advancement['level'] && !advancement['beyond_table']
        raise Error.new('errors.druid_spell_generation_unavailable')
      end

      select_missing(character, count: profile['known_spells'], max_level: advancement['level'], random: random)
    end

    def self.select_missing(character, count:, max_level:, random:)
      existing = entries(character).map(&:dup)
      used = existing.to_h { |entry| [entry['name'].downcase, true] }
      candidates = catalog_for(character).select { |spell| spell['level'] <= max_level && !used[spell['name'].downcase] }
      needed = [count - existing.length, 0].max
      [needed, candidates.length].min.times do
        selected = candidates.delete_at(random.rand(0...candidates.length))
        existing << selected.slice('name', 'discipline', 'level')
      end
      replace(character, entries: existing)
    end

    private_class_method :select_missing

    def self.review(character)
      id = Occupation.result(character)['id'] if character['version'] >= 8
      profile = case id
                when 'mage' then MageMagic.result(character)
                when 'sorcerer' then Sorcery.result(character)
                when 'druid' then DruidMagic.result(character)
                end
      disciplines = profile && profile['disciplines']
      requirements = SpellRequirements.evaluate(character)
      advancement = PriestAdvancement::FIELDS.key?(id) ? PriestAdvancement.result(character) : WizardAdvancement.result(character)
      skill_points = character['version'] >= 6 ? SkillLedger.summary(character) : {}
      catalog_by_name = catalog.to_h { |spell| [spell['name'].downcase, spell] }
      conflicts_by_name = conflicts.to_h { |spell| [spell['name'].downcase, spell] }
      entries(character).map do |entry|
        points = skill_points.sum do |(skill, name), amount|
          skill == 'spellcasting_specific' && name && (name.casecmp?(entry['name']) || canonical_name(name).casecmp?(entry['name'])) ? amount : 0
        end
        source = catalog_by_name[entry['name'].downcase]
        conflict = conflicts_by_name[entry['name'].downcase]
        expected_magic = id == 'mage' ? 'ceremonial' : 'chaos'
        catalog_status = if conflict
                           'conflict'
                         elsif !source
                           'unknown'
                         elsif source['level'] == entry['level'] && source['discipline'] == entry['discipline'] && source['magic'] == expected_magic
                           'met'
                         else
                           'unmet'
                         end
        paths = advancement && advancement['level'] ? [advancement, advancement['with_bonus']].compact : []
        statuses = paths.map do |path|
          if entry['level'] <= path['level']
            'met'
          elsif path['beyond_table']
            'unknown'
          else
            'unmet'
          end
        end
        advancement_status = statuses.uniq.one? ? statuses.first : 'unknown'
        discipline_status = if %w[hierophant chancellor].include?(id)
                              'unknown'
                            elsif disciplines
                              disciplines.include?(entry['discipline']) ? 'met' : 'unmet'
                            else
                              'unknown'
                            end
        entry.merge('catalog_status' => catalog_status, 'source_conflict' => conflict, 'discipline_status' => discipline_status, 'ability_status' => requirements ? requirements[entry['level'] - 1]['status'] : 'unknown', 'advancement_status' => advancement_status, 'training_points' => points)
      end
    end
  end
end
