# frozen_string_literal: true
# pattern: Functional Core
# Reason: Computes racial skill bonuses and weapon choices purely.

require_relative '../core/i18n'
require_relative '../anatomy/age'

module Fatal
  # Skill bonuses listed in the racial descriptions, pp. 12 and 18-34.
  class RacialSkills
    DWARF_COMMON = { 'appraise' => 3, 'architecture' => 3, 'armorsmithing' => 3, 'blacksmithing' => 8, 'brass_smithing' => 3, 'climb' => 8, 'coppersmithing' => 3, 'direction_sense' => 3, 'divination_axinomancy' => 3, 'gemcutting' => 3, 'goldsmithing' => 3, 'mining' => 3, 'mountaineering' => 3, 'pewtersmithing' => 3, 'silversmithing' => 3, 'stonemasonry' => 3, 'weaponsmithing' => 3
    }.freeze
    ELF_COMMON = { 'contortion' => 3, 'dance' => 3, 'etiquette' => 3, 'herbalism' => 3, 'nature_plants' => 3, 'nature_trees' => 3, 'smell' => 3, 'tracking' => 3, 'tumble' => 3
    }.freeze
    BONUSES = { 'Anakim' => { 'brawling' => 3, 'intimidation' => 5, 'mangling' => 3, 'sexual_adeptness' => 5, 'trickery' => 3, 'wrestling' => 5 }, 'Bugbear' => { 'brawling' => 3, 'delousing' => 5, 'divination_anthropomancy' => 3, 'divination_dririmancy' => 3, 'law' => 3, 'sailing' => 3, 'search' => 3, 'shipwright' => 3, 'surgery' => 3, 'tracking' => 3, 'wrestling' => 3 }, 'Dwarf, Black' => DWARF_COMMON.merge('divination_cleromancy' => 3, 'gambling' => 3, 'trickery' => 3), 'Dwarf, Brown' => DWARF_COMMON.merge('cleaning' => 8, 'dance' => 3), 'Dwarf, White' => DWARF_COMMON.merge('dance' => 3), 'Elf, Dark' => ELF_COMMON.merge('trickery' => 5), 'Elf, Light' => ELF_COMMON.merge('climb' => 3), 'Human' => {}, 'Kobold' => { 'direction_sense' => 3, 'mining' => 3, 'trickery' => 3 }, 'Ogre' => { 'brawling' => 5, 'mangling' => 5, 'wrestling' => 3 }, 'Ogre, Cliff' => { 'brawling' => 5, 'climb' => 8, 'hurl' => 5, 'mangling' => 5, 'wrestling' => 3 }, 'Ogre, Gruagach' => { 'brawling' => 5, 'mangling' => 5, 'smell' => -5, 'wrestling' => 3 }, 'Ogre, Kinder-fresser' => { 'hide' => 5, 'mangling' => 3, 'persuasion' => 8, 'silence' => 5, 'trickery' => 5 }, 'Troll, Borbytingarna' => { 'blindfighting' => 5, 'brawling' => 5, 'direction_sense' => 5, 'disarm' => 3, 'mangling' => 5, 'wrestling' => 5 }, 'Troll, Hill' => { 'blindfighting' => 5, 'brawling' => 5, 'climb' => 5, 'direction_sense' => 3, 'mangling' => 5, 'taste' => 3, 'wrestling' => 3 }, 'Troll, Subterranean' => { 'blindfighting' => 5, 'brawling' => 5, 'direction_sense' => 3, 'mangling' => 5, 'sound' => 3, 'trickery' => 3, 'wrestling' => 5 }
    }.freeze
    SPECIFIC = { 'Elf, Dark' => [['musical_instrument', 'singing', 3]], 'Elf, Light' => [['musical_instrument', 'singing', 3]], 'Troll, Hill' => [['weapon_specific', 'claws', 5]]
    }.freeze
    WEAPON_CHOICES = %w[Anakim Bugbear Kobold].freeze

    def self.valid_weapon_choice?(character)
      choice = character['racial_weapon']
      return true if choice.nil?

      WEAPON_CHOICES.include?(character['race']) && choice.is_a?(String) && choice == choice.strip && !choice.empty? && choice.length <= 100 && !choice.match?(/[[:cntrl:]]/)
    end

    def self.choose_weapon(character, name)
      Rules.validate!(character)
      raise Error.new('errors.racial_weapon_unavailable') unless WEAPON_CHOICES.include?(character['race'])

      choice = name.to_s.strip
      updated = character.merge('racial_weapon' => choice.empty? ? nil : choice)
      raise Error.new('errors.invalid_racial_weapon') unless valid_weapon_choice?(updated)

      updated
    end

    def self.weapon_points(character, id, specialization)
      selected = character['racial_weapon']
      return 0 unless id == 'weapon_specific' && selected && specialization.is_a?(String)

      WeaponTraining.same_weapon?(selected, specialization) ? 5 : 0
    end

    def self.entries(character)
      race = character.fetch('race')
      entries = BONUSES.fetch(race).map { |id, bonus| [id, nil, bonus] } + SPECIFIC.fetch(race, [])
      if race == 'Anakim' && character['version'] >= 31 && character.fetch('anakim_traits').include?(63)
        entries += [['animal_conditioning', nil, 3], ['animal_handling', nil, 3]]
      end
      if race == 'Anakim' && character['version'] >= 31
        ['hide', 'sexual_adeptness'].each do |skill|
          trait_roll = skill == 'hide' ? 84 : 25
          next unless character.fetch('anakim_traits').include?(trait_roll)
          next if trait_roll == 25 && !Sexuality.adult?(character)

          entries << [skill, nil, AnakimTraits.skill_trait_bonus(character, skill)]
        end
      end
      if race == 'Ogre, Cliff' && character['racial_hurl_weapon']
        entries = entries.reject { |id, _, _| id == 'hurl' } + [['hurl', character['racial_hurl_weapon'], 5]]
      end
      return entries unless entries.any? { |id, _, _| id == 'sexual_adeptness' }

      age = character['version'] >= 4 ? character['age'] : nil
      adult = age && age['years'] >= 18 && !%w[infant child puberty].include?(Age.category(age, race: race))
      adult ? entries : entries.reject { |id, _, _| id == 'sexual_adeptness' }
    end

    def self.valid_hurl_weapon?(character)
      choice = character['racial_hurl_weapon']
      choice.nil? || (character['race'] == 'Ogre, Cliff' && choice.is_a?(String) && choice == choice.strip && !choice.empty? && choice.length <= 100 && !choice.match?(/[[:cntrl:]]/))
    end

    def self.choose_hurl_weapon(character, name)
      Rules.validate!(character)
      raise Error.new('errors.racial_weapon_unavailable') unless character['race'] == 'Ogre, Cliff'
      raise Error.new('errors.invalid_racial_weapon') unless name.is_a?(String)

      name = name.strip
      updated = character.merge('racial_hurl_weapon' => name.empty? ? nil : name)
      raise Error.new('errors.invalid_racial_weapon') unless valid_hurl_weapon?(updated)

      updated
    end

    def self.specialty_matches?(name, code)
      return name.nil? if code.nil?
      return false unless name.is_a?(String)

      names = [code] + I18n.locales.map { |locale| I18n.t(locale, "specialties.#{code}") }
      names.any? { |item| item.casecmp?(name) }
    end

    def self.positive_points(character, id, specialization: nil)
      entries(character).sum do |skill, code, value|
        matches = specialty_matches?(specialization, code) || (id == 'hurl' && WeaponTraining.same_weapon?(specialization, code))
        skill == id && matches ? [value, 0].max : 0
      end
    end

    def self.bonus(character, id, specialization: nil)
      entries(character).sum do |skill, code, value|
        matches = specialty_matches?(specialization, code) || (id == 'hurl' && WeaponTraining.same_weapon?(specialization, code))
        skill == id && matches ? value : 0
      end
    end
  end
end
