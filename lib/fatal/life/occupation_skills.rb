# frozen_string_literal: true
# pattern: Functional Core
# Reason: Maps occupational bonus skills and specialist overrides purely.

module Fatal
  # Verified entries from the occupation descriptions; absent entries remain unknown.
  class OccupationSkills
    FIXED_WEAPONS = { 'butcher' => 'cleaver', 'cabinetmaker' => 'knife', 'carpenter' => 'knife', 'cartwright' => 'knife', 'cooper' => 'knife', 'cutler' => 'knife', 'fletcher' => 'knife', 'hewer' => 'shovel', 'marbler' => 'pick', 'mason' => 'pick', 'miner' => 'pick', 'carver' => 'knife', 'public_executioner' => 'berdeesh'
    }.freeze
    FIXED_WEAPON_SETS = { 'barber' => %w[scissors knife].freeze, 'doctor' => %w[scissors speculum razor scalpel needle lancet].freeze }.freeze # p. 242
    WEAPON_COUNTS = { 'acrobat' => 1, 'assassin' => 1, 'bandit' => 2, 'berserker' => 2, 'bounty_hunter' => 2, 'druid' => 1, 'gladiator' => 4, 'hunter' => 1, 'knight' => 2, 'mercenary' => 3, 'militiaman' => 1, 'ranger' => 2, 'ruffian' => 1, 'soldier' => 2, 'spy' => 1
    }.freeze
    CHOSEN_WEAPONS = WEAPON_COUNTS.keys.freeze
    ARTIST_SKILLS = %w[painting sculpture].freeze # p. 209
    UNSPECIFIED_ARMOR = { 'knight' => 'armor_general_type', 'mercenary' => 'armor_general_type',
                          'militiaman' => 'armor_specific', 'soldier' => 'armor_general_type' }.freeze # pp. 268, 276-277, 300
    SPECIALTY_POINTS = { 'acrobat' => { 'aim' => 3 }, 'assassin' => { 'aim' => 3 }, 'bandit' => { 'aim' => 3 }, 'bard' => { 'musical_instrument' => 3 }, 'berserker' => { 'hurl' => 3 }, 'bounty_hunter' => { 'aim' => 3 }, 'ranger' => { 'aim' => 3 }, 'chancellor' => { 'religion_specific' => 5 }, # p. 229
                         'druid' => { 'musical_instrument' => 0 }, 'knight' => { 'armor_general_type' => 0, 'armor_specific' => 3, 'religion_specific' => 3, 'weapon_general_type' => 3 }, 'mercenary' => { 'armor_general_type' => 0, 'armor_specific' => 3, 'weapon_general_type' => 3 }, 'militiaman' => { 'armor_specific' => 0, 'weapon_general_type' => 3 }, 'musician_minstrel' => { 'musical_instrument' => 5 }, 'sage' => { 'musical_instrument' => 3 }, # pp. 268, 276-277, 292
                         'soldier' => { 'armor_general_type' => 0, 'armor_specific' => 3, 'weapon_general_type' => 3 } # p. 300
    }.freeze
    # Adult occupation skills are listed on pp. 224, 237, 310 and 312.
    POINTS = { 'animal_conditioner' => { 'animal_conditioning' => 5, 'animal_handling' => 5, 'grooming' => 3 }, 'appraiser' => { 'appraise' => 5 }, 'armorer' => { 'armorsmithing' => 5, 'blacksmithing' => 8, 'haggling' => 3 }, 'baker' => { 'cooking' => 5, 'haggling' => 3, 'smell' => 3 }, 'bandit' => { 'aim' => 3, 'hide' => 3, 'silence' => 3, 'tracking' => 5 }, 'bard' => { 'acting_drama' => 3, 'comedy_buffoonery' => 3, 'comedy_pun' => 3, 'dance' => 3, 'history_legendary' => 3, 'history_local' => 3, 'music_counterpoint' => 3, 'music_theory' => 3, 'persuasion' => 3, 'storytelling' => 3 }, 'barber' => { 'haggling' => 3 }, 'beggar' => { 'haggling' => 3 }, 'berserker' => { 'animal_handling' => 3, 'brawling' => 5, 'dismemberment' => 3, 'hunting' => 3, 'hurl' => 3, 'intimidation' => 5, 'mangling' => 3, 'nature_animals' => 3, 'tanning' => 3, 'tracking' => 3, 'trapping' => 3, 'wilderness_lore' => 3, 'wrestling' => 3 }, 'blacksmith' => { 'blacksmithing' => 5, 'haggling' => 3 }, 'bladesmith' => { 'haggling' => 3, 'weaponsmithing' => 5 }, 'bookbinder' => { 'bookbinding' => 5, 'haggling' => 3 }, 'bailiff' => { 'etiquette' => 3, 'law' => 3 }, 'barrister' => { 'acting_drama' => 3, 'etiquette' => 5, 'haggling' => 5, 'law' => 5, 'logic' => 3, 'persuasion' => 5, 'remember_detail' => 5, 'storytelling' => 5, 'trickery' => 5 }, 'beadle' => {}, 'bounty_hunter' => { 'aim' => 3, 'brawling' => 3, 'direction_sense' => 3, 'intimidation' => 3, 'rope_use' => 3, 'search' => 3, 'sight' => 3, 'sprint' => 3, 'tracking' => 8, 'wrestling' => 3 }, 'bowyer' => { 'bowyer' => 5, 'haggling' => 3 }, 'brazier' => { 'brass_smithing' => 5, 'haggling' => 3 }, 'brewer' => { 'brewing' => 5, 'haggling' => 3, 'taste' => 3 }, 'brotheler' => { 'cosmetics' => 3, 'haggling' => 3, 'intimidation' => 3 }, 'brickmaker' => { 'brickmaking' => 5, 'haggling' => 3 }, 'butcher' => { 'haggling' => 3 }, 'cabinetmaker' => { 'carpentry' => 5, 'haggling' => 3 }, 'carpenter' => { 'carpentry' => 5, 'haggling' => 3 }, 'carter_teamster' => { 'direction_sense' => 3 }, 'cartwright' => { 'carpentry' => 5, 'haggling' => 3 }, 'carver' => {}, 'chambermaid' => { 'cleaning' => 5 }, 'chancellor' => { 'etiquette' => 5, 'religion_cultural' => 5 }, 'chandler' => { 'candlemaking' => 5, 'haggling' => 3 }, 'charioteer' => { 'charioteering' => 3 }, 'cheesemaker' => { 'cheesemaking' => 5, 'haggling' => 3 }, # pp. 230, 336
               'chieftain' => { 'intimidation' => 3 }, 'claspmaker' => { 'blacksmithing' => 3, 'haggling' => 3 }, 'clerk' => { 'law' => 3 }, 'clockmaker' => { 'clockmaking' => 5, 'haggling' => 3 }, 'cobbler' => { 'haggling' => 3 }, 'collier' => { 'haggling' => 3 }, 'cook' => { 'cooking' => 5, 'smell' => 3, 'taste' => 5 }, 'cooper' => { 'carpentry' => 3, 'haggling' => 3 }, 'coppersmith' => { 'coppersmithing' => 5, 'haggling' => 3 }, 'cowherd' => { 'animal_conditioning' => 5, 'animal_handling' => 5 }, 'cupbearer' => { 'etiquette' => 5 }, 'cutler' => { 'bladesmithing' => 5, 'carpentry' => 3, 'haggling' => 3 }, # p. 238
               'dairymaid' => { 'milking' => 5, 'haggling' => 3 }, 'dancer' => { 'dance' => 5 }, 'delouser' => { 'delousing' => 5, 'haggling' => 3 }, 'dicemaker' => { 'carving' => 5 }, # p. 240
               'dockwalloper' => {}, 'draper' => { 'haggling' => 3, 'weaving' => 5 }, 'dyer' => { 'dying' => 5, 'haggling' => 3 }, 'enameler' => { 'enameling' => 5, 'haggling' => 3 }, 'engineer' => { 'architecture' => 5, 'math_geometry' => 5, 'math_trigonometry' => 5 }, 'engraver' => { 'engraving' => 5, 'haggling' => 3 }, 'farmer' => { 'agriculture' => 5 }, 'fisherman' => { 'fishing' => 5 }, 'fishmonger' => { 'haggling' => 5 }, 'fletcher' => { 'fletching' => 5, 'haggling' => 3 }, 'forester' => { 'foresting' => 5 }, 'fuller' => { 'haggling' => 3, 'tailoring' => 5 }, 'furrier' => { 'haggling' => 3, 'tailoring' => 3 }, 'gardener' => { 'agriculture' => 5, 'haggling' => 3 }, 'gemcutter' => { 'gemcutting' => 5, 'haggling' => 3 }, 'gilder' => { 'goldsmithing' => 3, 'haggling' => 3 }, 'glassblower' => { 'glassblowing' => 10, 'haggling' => 5 }, 'girdler' => { 'girdlemaking' => 5, 'haggling' => 3 }, 'glover' => { 'glovemaking' => 5, 'haggling' => 3 }, 'goldsmith' => { 'goldsmithing' => 5, 'haggling' => 3 }, 'grocer' => { 'haggling' => 3 }, 'groom' => { 'grooming' => 5 }, 'hatter' => { 'haggling' => 3, 'hatmaking' => 5 }, 'healer' => { 'anatomy' => 3 }, 'herbalist' => { 'haggling' => 5, 'herbalism' => 5, 'nature_mycology' => 5, 'nature_plants' => 5, 'nature_trees' => 5 }, 'hewer' => { 'hewing' => 5 }, 'hunter' => { 'hunting' => 5 }, 'inkmaker' => { 'haggling' => 3, 'inkmaking' => 5 }, 'innkeeper_hosteler' => { 'haggling' => 3 }, 'ironmonger' => { 'haggling' => 3 }, 'jeweler' => { 'appraise' => 5, 'haggling' => 3 }, 'juggler' => { 'juggling' => 5 }, 'knacker' => { 'haggling' => 3, 'saddlemaking' => 5 }, 'laborer' => {}, 'lacemaker' => { 'cleaning' => 5 }, 'laundress' => { 'cleaning' => 5, 'smell' => 3 }, 'linkboy' => { 'direction_sense' => 5 }, 'locksmith' => { 'locksmithing' => 5, 'lock_picking' => 5, 'haggling' => 3 }, 'mage' => { 'bookbinding' => 3, 'research_library' => 3, 'spellcasting_familiarity' => 3, 'symbology' => 3 }, 'marbler' => { 'haggling' => 3, 'stonemasonry' => 5 }, 'mason' => { 'haggling' => 3, 'stonemasonry' => 5 }, 'messenger' => { 'sprint' => 5 }, 'miller' => { 'milling' => 5, 'haggling' => 3 }, 'minter' => { 'blacksmithing' => 5, 'minting' => 5 }, 'miner' => { 'appraise' => 3, 'mining' => 5 }, 'money_lender' => { 'haggling' => 5, 'intimidation' => 5 }, 'mountaineer' => { 'mountaineering' => 5 }, 'musician_minstrel' => { 'music_counterpoint' => 5, 'music_theory' => 5 }, 'navigator' => { 'constellations' => 5, 'sailing' => 5 }, 'papermaker' => { 'haggling' => 3, 'papermaking' => 5 }, 'pawnshopman' => { 'haggling' => 5 }, 'perfumer' => { 'haggling' => 3, 'perfumemaking' => 5, 'smell' => 5 }, 'pewterer' => { 'haggling' => 3, 'pewtersmithing' => 5 }, 'potter' => { 'haggling' => 3, 'pottery' => 5 }, 'poulterer' => { 'haggling' => 3 }, 'public_executioner' => { 'dismemberment' => 5 }, 'pursemaker' => { 'haggling' => 3, 'pursemaking' => 5 }, 'ranger' => { 'aim' => 3, 'animal_handling' => 3, 'climb' => 3, 'constellations' => 3, 'direction_sense' => 5, 'fishing' => 3, 'hunting' => 3, 'nature_animals' => 3, 'nature_beasts' => 3, 'nature_birds' => 3, 'nature_fish' => 3, 'nature_geography' => 3, 'nature_humanoids' => 3, 'nature_mycology' => 3, 'nature_plants' => 3, 'nature_trees' => 3, 'search' => 3, 'sight' => 3, 'sound' => 3, 'sprint' => 3 }, 'reeve' => { 'haggling' => 3 }, 'ropemaker' => { 'haggling' => 3, 'ropemaking' => 5 }, 'ruffian' => { 'brawling' => 5, 'hide' => 3, 'intimidation' => 5 }, 'saddler' => { 'haggling' => 3, 'saddlemaking' => 5 }, 'sailmaker' => { 'haggling' => 3, 'sailmaking' => 5 }, 'pick_pocket_cutpurse' => { 'appraise' => 3, 'hide' => 5, 'pick_pocket' => 8, 'silence' => 3, 'sprint' => 5, 'touch' => 5 }, 'sailor' => { 'sailing' => 5 }, 'scribe' => { 'forgery' => 5, 'transcribing' => 5 }, 'sheather' => { 'haggling' => 3, 'sheathmaking' => 5 }, 'shepherd' => { 'animal_conditioning' => 5, 'animal_handling' => 5 }, 'sheriff' => { 'haggling' => 3, 'intimidation' => 3 }, 'shipwright' => { 'haggling' => 3, 'shipwright' => 5 }, 'silversmith' => { 'haggling' => 3, 'silversmithing' => 5 }, 'skinner' => { 'haggling' => 5, 'skinning' => 5 }, 'slave_trader' => { 'haggling' => 5, 'intimidation' => 3 }, 'soapmaker' => { 'haggling' => 3, 'soapmaking' => 5 }, 'sorcerer' => { 'divination_astrology' => 3, 'spellcasting_combat' => 3, 'cosmos_general_planes' => 3, 'constellations' => 3 }, 'spy' => { 'disguise' => 3, 'forgery' => 3, 'hide' => 3, 'read_lips' => 5, 'remember_detail' => 5, 'sight' => 5, 'silence' => 3, 'sound' => 3 }, 'squire' => {}, 'stabler' => { 'animal_conditioning' => 5, 'animal_handling' => 5, 'grooming' => 3 }, 'swineherd' => { 'animal_conditioning' => 5, 'animal_handling' => 5 }, 'tailor' => { 'haggling' => 3, 'tailoring' => 5 }, 'tanner' => { 'haggling' => 3, 'tanning' => 5 }, 'tavernkeeper' => { 'haggling' => 3, 'taste' => 3 }, 'thatcher' => { 'haggling' => 3, 'thatching' => 5 }, 'tilemaker' => { 'haggling' => 3, 'tilemaking' => 5 }, 'tinker' => { 'haggling' => 3, 'tinkering' => 5 }, 'trapper' => { 'haggling' => 3, 'trapping' => 5 }, 'vintner' => { 'haggling' => 3, 'taste' => 5 }, 'wainwright' => { 'haggling' => 3, 'wainwrighting' => 5 }, 'weaponsmith' => { 'blacksmithing' => 3, 'haggling' => 3, 'weaponsmithing' => 5 }, 'weaver_embroiderer' => { 'haggling' => 3, 'weaving' => 5 }, 'wench' => { 'haggling' => 3 }, 'wheelwright' => { 'haggling' => 3, 'wheelwrighting' => 5 }, 'whore' => { 'acting_drama' => 3, 'contortion' => 3, 'cosmetics' => 3, 'haggling' => 3, 'massage' => 3, 'seduction' => 5, 'sexual_adeptness' => 5 }, 'wine_crier' => { 'smell' => 3, 'taste' => 5 }
    }.freeze

    # Fixed components of entries that also require choices or unimplemented skills.
    PARTIAL = { 'acrobat' => { 'aim' => 3, 'animal_handling' => 3, 'balance' => 8, 'climb' => 3, 'juggling' => 5, 'jump' => 5, 'rope_use' => 3 }, 'assassin' => { 'aim' => 3, 'disguise' => 3, 'haggling' => 3, 'hide' => 3, 'silence' => 3, 'toxicology' => 5 }, 'baron_baroness' => { 'cartography' => 3, 'etiquette' => 3, 'genealogy' => 3, 'heraldry' => 5, 'history_cultural' => 3, 'history_local' => 3, 'history_military' => 3, 'law' => 5 }, # p. 216
                'courtesan' => { 'acting_drama' => 3, 'cleaning' => 3, 'contortion' => 3, 'cooking' => 3, 'cosmetics' => 5, 'dance' => 5, 'etiquette' => 3, 'massage' => 5, 'seduction' => 5, 'sexual_adeptness' => 5, 'storytelling' => 3, 'weaving' => 3 }, 'doctor' => { 'anatomy' => 3, 'diagnosing' => 3, 'divination_astrology' => 0, 'divination_numerology' => 0, 'surgery' => 3 }, # p. 242
                'duke_duchess' => { 'cartography' => 3, 'etiquette' => 3, 'genealogy' => 3, 'heraldry' => 5, 'history_cultural' => 3, 'history_local' => 3, 'history_military' => 3, 'law' => 5 }, 'druid' => { 'agriculture' => 3, 'anatomy' => 3, 'animal_handling' => 5, 'appraise' => 3, 'constellations' => 3, 'cosmos_general_planes' => 5, 'direction_sense' => 3, 'herbalism' => 5, 'history_cultural' => 3, 'history_legendary' => 3, 'history_local' => 3, 'history_military' => 3, 'math_fundamental' => 5, 'nature_animals' => 5, 'nature_beasts' => 5, 'nature_birds' => 5, 'nature_fish' => 5, 'nature_geography' => 5, 'nature_humanoids' => 5, 'nature_minerals' => 5, 'nature_mycology' => 5, 'nature_plants' => 5, 'nature_trees' => 5, 'persuasion' => 3, 'philosophy' => 3, 'religion_cultural' => 8, 'riding' => 3, 'ritual_complex' => 5, 'symbology' => 3, 'toxicology' => 3, 'tracking' => 3, 'weather_prediction' => 5, 'wilderness_lore' => 5 }, 'gladiator' => { 'dismemberment' => 3, 'impaling' => 3, 'mangling' => 3 }, 'interpreter' => {}, # Language, Speak has no stated point bonus (p. 264).
                'king_queen' => { 'cartography' => 3, 'etiquette' => 3, 'genealogy' => 3, 'heraldry' => 5, 'history_cultural' => 3, 'history_local' => 3, 'history_military' => 3, 'law' => 5 }, # p. 267
                'knight' => { 'cartography' => 3, 'heraldry' => 5, 'history_military' => 3, 'mounted_archery' => 3, 'riding' => 3 }, 'lord_lady' => { 'cartography' => 3, 'etiquette' => 3, 'genealogy' => 3, 'heraldry' => 5, 'history_cultural' => 3, 'history_local' => 3, 'history_military' => 3, 'law' => 5 }, 'mercenary' => { 'blindfighting' => 3, 'haggling' => 3 }, 'militiaman' => { 'blindfighting' => 3, 'disarm' => 3, 'law' => 3 }, 'prince_princess' => { 'cartography' => 3, 'etiquette' => 3, 'genealogy' => 3, 'heraldry' => 5, 'history_cultural' => 3, 'history_local' => 3, 'history_military' => 3, 'law' => 5 }, 'sage' => { 'anatomy' => 3, 'appraise' => 5, 'architecture' => 3, 'bookbinding' => 3, 'cartography' => 3, 'chemistry' => 3, 'constellations' => 3, 'cosmos_general_planes' => 3, 'etiquette' => 3, 'glassblowing' => 3, 'heraldry' => 3, 'herbalism' => 3, 'history_cultural' => 3, 'history_legendary' => 3, 'history_local' => 5, 'history_military' => 3, 'law' => 3, 'logic' => 5, 'math_fundamental' => 8, 'math_algebra' => 5, 'math_geometry' => 3, 'math_trigonometry' => 3, 'music_theory' => 5, 'music_counterpoint' => 3, 'nature_animals' => 3, 'nature_beasts' => 3, 'nature_birds' => 3, 'nature_fish' => 3, 'nature_geography' => 3, 'nature_humanoids' => 3, 'nature_minerals' => 3, 'nature_mycology' => 3, 'nature_plants' => 3, 'nature_trees' => 3, 'papermaking' => 3, 'philosophy' => 5, 'religion_cultural' => 3, 'remember_detail' => 3, 'research_library' => 5, 'ritual_complex' => 5, 'symbology' => 3, 'teaching' => 5, 'toxicology' => 5 }, # p. 292
                'schoolmaster' => { 'teaching' => 5 }, 'soldier' => { 'history_military' => 3 }, }.freeze

    def self.complete?(character)
      return false unless character['version'] >= 8

      result = Occupation.result(character)
      if result['status'] == 'selected' && result['id'] == 'artist'
        return artist_skill_available?(character)
      end
      if result['status'] == 'selected' && (armor_id = UNSPECIFIED_ARMOR[result['id']])
        armor = specialties(character)[armor_id]
        return false if armor && bonus_ruling_for(character, armor_id, armor).nil?
      end

      result['status'] == 'selected' && POINTS.key?(result['id']) && !weapons_pending?(character) && (SPECIALTY_POINTS.fetch(result['id'], {}).keys - specialties(character).keys).empty?
    end

    def self.occupation_id(character)
      return nil if character['version'] < 8

      result = Occupation.result(character)
      result['id'] if result['status'] == 'selected'
    end

    def self.valid_weapon_choice?(character)
      choice = character['occupation_weapon']
      return true if choice.nil?
      return false unless choice.is_a?(Hash) && choice.keys.sort == %w[occupation weapon]

      name = choice['weapon']
      CHOSEN_WEAPONS.include?(choice['occupation']) && name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
    end

    def self.valid_weapon_choices?(character)
      choice = character['occupation_weapons']
      return true if choice.nil?
      return false unless choice.is_a?(Hash) && choice.keys.sort == %w[occupation weapons]

      limit = WEAPON_COUNTS[choice['occupation']]
      names = choice['weapons']
      limit && names.is_a?(Array) && names.length.between?(1, limit) && names.all? { |name| name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/) } && names.map(&:downcase).uniq.length == names.length
    end

    def self.choose_weapon(character, name)
      choose_weapons(character, [name.to_s])
    end

    def self.choose_weapons(character, names)
      Rules.validate!(character)
      occupation = occupation_id(character)
      raise Error.new('errors.occupation_weapon_unavailable') unless CHOSEN_WEAPONS.include?(occupation)

      raise Error.new('errors.invalid_occupation_weapon') unless names.is_a?(Array) && names.all? { |name| name.is_a?(String) }

      names = names.map(&:strip).reject(&:empty?)
      choice = names.empty? ? nil : { 'occupation' => occupation, 'weapons' => names }
      # Clear the old single-choice field to avoid reviving a stale choice.
      updated = character.merge('occupation_weapon' => nil, 'occupation_weapons' => choice)
      raise Error.new('errors.invalid_occupation_weapon') unless valid_weapon_choices?(updated)
      updated
    end

    def self.weapons(character)
      occupation = occupation_id(character)
      return [[FIXED_WEAPONS[occupation], true]] if FIXED_WEAPONS.key?(occupation)
      return FIXED_WEAPON_SETS[occupation].map { |name| [name, true] } if FIXED_WEAPON_SETS.key?(occupation)

      choices = character['occupation_weapons']
      return choices['weapons'].map { |name| [name, false] } if choices && choices['occupation'] == occupation
      choice = character['occupation_weapon']
      return [[choice['weapon'], false]] if choice && choice['occupation'] == occupation

      []
    end

    def self.weapon(character)
      weapons(character).first
    end

    def self.weapons_pending?(character)
      count = WEAPON_COUNTS[occupation_id(character)]
      count && weapons(character).length < count
    end

    def self.weapon_points(character, id, specialization)
      return 0 unless id == 'weapon_specific' && specialization.is_a?(String)
      return bonus_ruling_for(character, id, specialization) || 5 if doctor_weapon?(character, id, specialization)

      matches = weapons(character).any? do |name, localized|
        localized ? RacialSkills.specialty_matches?(specialization, name) : WeaponTraining.same_weapon?(name, specialization)
      end
      matches ? 5 : 0
    end

    def self.doctor_weapon?(character, id, specialization)
      return false unless occupation_id(character) == 'doctor' && id == 'weapon_specific' && specialization.is_a?(String)

      FIXED_WEAPON_SETS.fetch('doctor').any? { |name| RacialSkills.specialty_matches?(specialization, name) }
    end

    def self.valid_specialties?(character)
      data = character['occupation_specialties']
      return true if data.nil?
      return false unless data.is_a?(Hash) && data.keys.sort == %w[choices occupation]

      allowed = SPECIALTY_POINTS[data['occupation']]
      choices = data['choices']
      allowed && choices.is_a?(Hash) && (choices.keys - allowed.keys).empty? && choices.values.all? do |name|
        name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/)
      end
    end

    def self.choose_specialties(character, choices)
      Rules.validate!(character)
      occupation = occupation_id(character)
      raise Error.new('errors.occupation_specialties_unavailable') unless SPECIALTY_POINTS.key?(occupation)
      raise Error.new('errors.invalid_occupation_specialties') unless choices.is_a?(Hash) && choices.values.all? { |v| v.is_a?(String) }

      names = choices.transform_values(&:strip).reject { |_id, name| name.empty? }
      updated = character.merge('occupation_specialties' => { 'occupation' => occupation, 'choices' => names })
      raise Error.new('errors.invalid_occupation_specialties') unless valid_specialties?(updated)

      updated
    end

    def self.specialties(character)
      if occupation_id(character) == 'artist'
        id = character['occupation_artist_skill']
        return { id => character['occupation_artist_specialization'] } if artist_skill_available?(character) && SkillLedger.specialized?(id)

        return {}
      end
      data = character['occupation_specialties']
      return {} unless data && data['occupation'] == occupation_id(character)

      data.fetch('choices')
    end

    def self.specialty_points(character, id, specialization)
      if occupation_id(character) == 'schoolmaster' && SkillLedger.specialized?(id)
        return bonus_ruling_for(character, id, specialization) || 0
      end
      if occupation_id(character) == 'courtesan' && id == 'musical_instrument' && specialization.is_a?(String)
        return bonus_ruling_for(character, id, specialization) || 0
      end
      if occupation_id(character) == 'interpreter' && id == 'language_speak' && specialization.is_a?(String)
        return bonus_ruling_for(character, id, specialization) || 0
      end
      return 0 unless specialty_matches?(character, id, specialization)
      return 5 if occupation_id(character) == 'artist'
      return bonus_ruling_for(character, id, specialization) || 0 if occupation_id(character) == 'druid' && id == 'musical_instrument'
      return bonus_ruling_for(character, id, specialization) || 0 if UNSPECIFIED_ARMOR[occupation_id(character)] == id

      SPECIALTY_POINTS.fetch(occupation_id(character)).fetch(id)
    end

    def self.specialty_matches?(character, id, specialization)
      name = specialties(character)[id]
      return false unless name && specialization.is_a?(String)

      if id == 'armor_general_type'
        type = ArmorTraining.general_type(name)
        return type == ArmorTraining.general_type(specialization) if type
      end
      SkillLedger::WEAPON_SPECIALIZATIONS.include?(id) ? WeaponTraining.same_weapon?(name, specialization) : name.casecmp?(specialization)
    end

    def self.specialty_bonus_unknown?(character, id, specialization)
      if occupation_id(character) == 'courtesan' && bonus_ruling_key('courtesan', id, specialization)
        return bonus_ruling_for(character, id, specialization).nil?
      end
      return bonus_ruling_for(character, id, specialization).nil? if occupation_id(character) == 'interpreter' && id == 'language_speak' && specialization.is_a?(String)
      return bonus_ruling_for(character, id, specialization).nil? if occupation_id(character) == 'doctor' && %w[divination_astrology divination_numerology].include?(id) && specialization.nil?
      return bonus_ruling_for(character, id, specialization).nil? if UNSPECIFIED_ARMOR[occupation_id(character)] == id && specialty_matches?(character, id, specialization)

      occupation_id(character) == 'druid' && id == 'musical_instrument' && specialty_matches?(character, id, specialization) && bonus_ruling_for(character, id, specialization).nil?
    end

    def self.generic_points(character, id)
      occupation = occupation_id(character)
      return 0 if SPECIALTY_POINTS.fetch(occupation, {}).key?(id)
      if occupation == 'schoolmaster' && id != 'teaching' && !SkillLedger.specialized?(id)
        return bonus_ruling_for(character, id, nil) || 0
      end
      if occupation == 'courtesan' && %w[music_counterpoint music_theory].include?(id)
        return bonus_ruling_for(character, id, nil) || 0
      end
      if occupation == 'doctor' && %w[divination_astrology divination_numerology].include?(id)
        return bonus_ruling_for(character, id, nil) || 0
      end

      (points(character) || {}).fetch(id, 0)
    end

    def self.occupational_skill?(character, id, specialization)
      if occupation_id(character) == 'schoolmaster' && bonus_ruling_key('schoolmaster', id, specialization)
        return !bonus_ruling_for(character, id, specialization).nil?
      end
      if occupation_id(character) == 'courtesan' && bonus_ruling_key('courtesan', id, specialization)
        return bonus_ruling_for(character, id, specialization) == 3
      end
      return true if doctor_weapon?(character, id, specialization)
      return true if occupation_id(character) == 'interpreter' && id == 'language_speak' && specialization.is_a?(String)
      return true if occupation_id(character) == 'doctor' && %w[divination_astrology divination_numerology].include?(id) && specialization.nil?

      generic_points(character, id).positive? || weapon_points(character, id, specialization).positive? || specialty_matches?(character, id, specialization)
    end

    def self.bonus_ruling_key(occupation, id, specialization)
      if occupation == 'schoolmaster' && id != 'teaching' && SkillDefinition.catalog.key?(id)
        if SkillLedger.specialized?(id)
          if specialization.is_a?(String) && specialization == specialization.strip && !specialization.empty? && specialization.length <= 100 && !specialization.match?(/[[:cntrl:]]/)
            return [occupation, id, specialization.downcase]
          end
        elsif specialization.nil?
          return [occupation, id, nil]
        end
      elsif occupation == 'courtesan' && %w[music_counterpoint music_theory].include?(id) && specialization.nil?
        return [occupation, id, nil]
      elsif occupation == 'doctor' && id == 'weapon_specific' && specialization.is_a?(String)
        code = FIXED_WEAPON_SETS.fetch('doctor').find { |name| RacialSkills.specialty_matches?(specialization, name) }
        return [occupation, id, code] if code
      elsif occupation == 'doctor' && %w[divination_astrology divination_numerology].include?(id) && specialization.nil?
        return [occupation, id, nil]
      elsif (occupation == 'interpreter' && id == 'language_speak') || (%w[druid courtesan].include?(occupation) && id == 'musical_instrument') || (UNSPECIFIED_ARMOR.key?(occupation) && UNSPECIFIED_ARMOR[occupation] == id)
        if specialization.is_a?(String) && specialization == specialization.strip && !specialization.empty? && specialization.length <= 100 && !specialization.match?(/[[:cntrl:]]/)
          return [occupation, id, specialization.downcase]
        end
      end
      nil
    end

    def self.valid_bonus_rulings?(entries)
      return false unless entries.is_a?(Array) && entries.length <= 10_000

      keys = {}
      entries.all? do |entry|
        next false unless entry.is_a?(Hash) && entry.keys.sort == %w[bonus occupation skill_id specialization]
        key = bonus_ruling_key(entry['occupation'], entry['skill_id'], entry['specialization'])
        next false unless key && entry['bonus'].is_a?(Integer) && (0..1000).cover?(entry['bonus'])
        next false if entry['occupation'] == 'courtesan' && ![0, 3].include?(entry['bonus'])
        next false if keys[key]

        keys[key] = true
        true
      end
    end

    def self.bonus_ruling_for(character, id, specialization)
      if occupation_id(character) == 'schoolmaster' && SkillLedger::ADULT_SKILLS.include?(id) && !Sexuality.adult?(character)
        return nil
      end

      key = bonus_ruling_key(occupation_id(character), id, specialization)
      return nil unless key

      entries = character.fetch('occupation_bonus_rulings', [])
      entry = entries.find do |item|
        bonus_ruling_key(item['occupation'], item['skill_id'], item['specialization']) == key
      end
      if !entry && id == 'armor_general_type' && (type = ArmorTraining.general_type(specialization))
        entry = entries.find do |item|
          item['occupation'] == key[0] && item['skill_id'] == id && ArmorTraining.general_type(item['specialization']) == type
        end
      end
      entry && entry['bonus']
    end

    def self.choose_bonus_ruling(character, id:, specialization:, bonus:)
      Rules.validate!(character)
      key = bonus_ruling_key(occupation_id(character), id, specialization)
      raise Error.new('errors.invalid_occupation') unless key && (bonus.nil? || (bonus.is_a?(Integer) && (0..1000).cover?(bonus)))

      if key[0] == 'schoolmaster' && SkillLedger::ADULT_SKILLS.include?(id) && !Sexuality.adult?(character)
        raise Error.new('errors.invalid_occupation')
      end
      raise Error.new('errors.invalid_occupation') if key[0] == 'courtesan' && !bonus.nil? && ![0, 3].include?(bonus)

      entries = character.fetch('occupation_bonus_rulings', []).reject do |entry|
        same_key = bonus_ruling_key(entry['occupation'], entry['skill_id'], entry['specialization']) == key
        type = ArmorTraining.general_type(specialization) if id == 'armor_general_type'
        same_type = type && entry['occupation'] == key[0] && entry['skill_id'] == id && ArmorTraining.general_type(entry['specialization']) == type
        same_key || same_type
      end
      entries << { 'occupation' => key[0], 'skill_id' => key[1], 'specialization' => key[2], 'bonus' => bonus } unless bonus.nil?
      character.merge('occupation_bonus_rulings' => entries)
    end

    def self.valid_artist_data?(character)
      id = character['occupation_artist_skill']
      name = character['occupation_artist_specialization']
      return name.nil? if id.nil?
      return false unless id.is_a?(String) && SkillDefinition.catalog.key?(id)
      return name.nil? unless SkillLedger.specialized?(id)

      name.nil? || (name.is_a?(String) && name == name.strip && !name.empty? && name.length <= 100 && !name.match?(/[[:cntrl:]]/))
    end

    def self.artist_skill_available?(character)
      id = character['occupation_artist_skill']
      return false unless id && valid_artist_data?(character)
      return false if SkillLedger::ADULT_SKILLS.include?(id) && !Sexuality.adult?(character)

      !SkillLedger.specialized?(id) || !character['occupation_artist_specialization'].nil?
    end

    def self.choose_artist_skill(character, id, specialization: nil)
      Rules.validate!(character)
      raise Error.new('errors.invalid_occupation') unless occupation_id(character) == 'artist'
      name = specialization.to_s.strip
      name = nil if name.empty?
      updated = character.merge('occupation_artist_skill' => id, 'occupation_artist_specialization' => name)
      raise Error.new('errors.invalid_occupation') unless valid_artist_data?(updated)
      if id && (!artist_skill_available?(updated))
        raise Error.new('errors.invalid_occupation')
      end

      updated
    end

    def self.points(character)
      return nil unless character['version'] >= 8

      result = Occupation.result(character)
      return nil unless result['status'] == 'selected'
      if result['id'] == 'artist'
        art = character['occupation_artist_skill']
        return nil unless artist_skill_available?(character)

        return SkillLedger.specialized?(art) ? {} : { art => 5 }
      end

      POINTS[result['id']] || PARTIAL[result['id']]
    end
  end
end
