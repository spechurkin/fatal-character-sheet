# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads static JSON catalogs from disk and provides pure search, filtering, and cross-reference lookups.

require 'json'

module Fatal
  module Compendium
    # Searchable, filterable cross-referenced index over Corebook catalogs.
    class Index
      KINDS = %i[
        races skills occupations weapons_melee equipment_missile
        equipment_common armor spells ingredients phobias diseases anakim_traits
        magical_items random_magical_effects gems corrosives herbs poisons
        food_beverages vehicles_siege barding
      ].freeze

      # Ingredients referencing minors sexually or sexual violence are always excluded from catalog views.
      OUT_OF_SCOPE_INGREDIENTS = %w[272 357 913 1102 1313 1388 1556 1558 1569 1571 1581 1585 1586].freeze
      SAFE_HOMONYM_INGREDIENTS = %w[1501 1502].freeze
      ADULT_INGREDIENT_PATTERN = /(manhood|phall|penis|pussy|cock\b|cunt|clit|testic|scrot|ball\s*sack|anal\b|anus|rectum|prostate|ejacul|masturb|fornicat|copulat|bestial|zoophil|pedophil|molest|\brape\b|rapist|sodomy|incest|virgin|whore|harlot|prostitut|brothel|concubine|orgasm|orgy|trollop|smegma|semen|sperm|menstru|pubic|crotch|hymen|labia|vulva|vagina|ovary|uterus|womb|cervix|nipple|breast|areola|foreskin|condom|chastity|adulter|sexual|intercourse|dildo|fetus|foetus|\bcum\b|genital|slut|nympho|satyro|necrophil|wench|twat|naked|hermaphrod|miscarri|castrat|\bass\b)/i

      Entry = Data.define(:kind, :id, :name, :source_page, :tags, :data)

      def initialize(common_path: Inventory::CATALOG_PATH, ingredients_path: ChaosRequirements::INGREDIENTS_PATH)
        @common_path = common_path
        @ingredients_path = ingredients_path
        @entries_by_locale = {}
        @safe_entries_by_locale = {}
      end

      def entries(locale: :en, adult: false)
        key = I18n.resolve(locale)
        full = (@entries_by_locale[key] ||= build_entries(key))
        return full if adult

        @safe_entries_by_locale[key] ||= full.reject { |entry| entry.tags.include?('adult') }.freeze
      end

      def search(query: nil, kind: nil, page: nil, sort_by: :name, locale: :en, adult: false)
        list = entries(locale: locale, adult: adult)
        if kind
          kind_sym = kind.is_a?(String) ? kind.to_sym : kind
          list = list.select { |entry| entry.kind == kind_sym }
        end
        if page
          list = list.select { |entry| entry.source_page == page }
        end
        if query && !query.to_s.strip.empty?
          needle = query.to_s.strip.downcase
          list = list.select do |entry|
            entry.name.downcase.include?(needle) ||
              entry.id.downcase.include?(needle) ||
              entry.tags.any? { |tag| tag.downcase.include?(needle) }
          end
        end
        case sort_by
        when :page then list.sort_by { |e| [e.source_page || 10_000, e.name] }
        when :kind then list.sort_by { |e| [e.kind.to_s, e.name] }
        else list.sort_by { |e| [e.name.downcase, e.id] }
        end
      end

      def find(kind:, id:, locale: :en, adult: false)
        kind_sym = kind.is_a?(String) ? kind.to_sym : kind
        id_str = id.to_s
        entries(locale: locale, adult: adult).find { |entry| entry.kind == kind_sym && entry.id == id_str }
      end

      def references_for(kind:, id:, adult: false)
        kind_sym = kind.is_a?(String) ? kind.to_sym : kind
        id_str = id.to_s
        return {}.freeze unless %i[occupations skills weapons_melee spells].include?(kind_sym)
        return {}.freeze unless find(kind: kind_sym, id: id_str, locale: :en, adult: adult)

        case kind_sym
        when :occupations
          skills = OccupationSkills::POINTS[id_str] || OccupationSkills::PARTIAL[id_str] || {}
          reqs = OccupationRequirements.catalog[id_str]
          {
            'skill_bonuses' => skills.dup.freeze,
            'requirements' => reqs&.dup&.freeze,
            'fixed_weapon' => OccupationSkills::FIXED_WEAPONS[id_str],
            'fixed_weapons' => OccupationSkills::FIXED_WEAPON_SETS[id_str],
            'specialties' => OccupationSkills::SPECIALTY_POINTS[id_str]&.dup&.freeze
          }.freeze
        when :skills
          granted_by = (OccupationSkills::POINTS.keys + OccupationSkills::PARTIAL.keys).uniq.select do |occ_id|
            (OccupationSkills::POINTS[occ_id] || OccupationSkills::PARTIAL[occ_id] || {}).key?(id_str)
          end
          {
            'granted_by_occupations' => granted_by.sort.freeze,
            'abilities' => SkillDefinition.catalog[id_str]&.abilities
          }.freeze
        when :weapons_melee
          weapon = WeaponTraining.melee_catalog[id_str]
          { 'general_type' => weapon && weapon['general_type'], 'attack_type' => weapon && weapon['attack_type'] }.freeze
        when :spells
          spell = SpellBook.catalog.find { |s| s['name'] == id_str }
          {
            'discipline' => spell && spell['discipline'],
            'magic' => spell && spell['magic'],
            'level' => spell && spell['level'],
            'magic_points' => spell && spell['magic_points'],
            'range' => spell && spell['range'],
            'duration' => spell && spell['duration']
          }.freeze
        else
          {}.freeze
        end
      end

      private

      def build_entries(locale)
        list = []
        build_races(list, locale)
        build_skills(list, locale)
        build_occupations(list, locale)
        build_weapons_and_equipment(list, locale)
        build_armor(list, locale)
        build_spells(list, locale)
        build_ingredients(list, locale)
        build_phobias(list, locale)
        build_diseases(list, locale)
        build_anakim_traits(list, locale)
        build_magical_items(list, locale)
        build_random_magical_effects(list, locale)
        build_gems(list, locale)
        build_corrosives(list, locale)
        build_herbs(list, locale)
        build_poisons(list, locale)
        build_food_beverages(list, locale)
        build_vehicles_siege(list, locale)
        build_barding(list, locale)
        list.freeze
      end

      def build_races(list, locale)
        Rules::RACES.each do |race_name, max_roll|
          id = race_name.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
          list << Entry.new(
            kind: :races,
            id: id,
            name: I18n.name(locale, race_name),
            source_page: 9,
            tags: [race_name.split(',').first, 'race'].freeze,
            data: { 'canonical_name' => race_name, 'max_roll' => max_roll }.freeze
          )
        end
      end

      def build_skills(list, locale)
        SkillDefinition.catalog.each do |id, definition|
          list << Entry.new(
            kind: :skills,
            id: id,
            name: I18n.t(locale, "skills.#{id}"),
            source_page: definition.source_page,
            tags: (definition.abilities || []).dup.freeze,
            data: { 'name' => definition.name, 'learning_curve' => definition.learning_curve, 'abilities' => definition.abilities }.freeze
          )
        end
      end

      def build_occupations(list, locale)
        names = Occupation.data.fetch('names')
        (names.keys + ['slave']).uniq.each do |id|
          profile = OccupationProfiles.for(id)
          list << Entry.new(
            kind: :occupations,
            id: id,
            name: I18n.t(locale, "occupations.#{id}"),
            source_page: profile&.fetch('source_page', 203) || 203,
            tags: ['occupation', profile && profile['adult'] ? 'adult' : 'general'].freeze,
            data: (profile || { 'canonical_name' => names[id] || 'Slave' }).freeze
          )
        end
      end

      def build_weapons_and_equipment(list, locale)
        WeaponTraining.melee_catalog.each do |id, item|
          tags = [item['attack_type'], item['general_type']].compact
          list << Entry.new(
            kind: :weapons_melee,
            id: id,
            name: I18n.t(locale, "weapons.#{id}"),
            source_page: item['source_page'],
            tags: tags.freeze,
            data: item
          )
        end
        WeaponTraining.missile_catalog.each do |id, item|
          tags = [item['attack_type'], 'missile'].compact
          list << Entry.new(
            kind: :equipment_missile,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: item['source_page'],
            tags: tags.freeze,
            data: item
          )
        end
        common = load_json(@common_path)
        common.each do |id, item|
          list << Entry.new(
            kind: :equipment_common,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: item['source_page'],
            tags: ['equipment'].freeze,
            data: item
          )
        end
      end

      def build_armor(list, locale)
        Armor.catalog.each do |id, item|
          list << Entry.new(
            kind: :armor,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: item['source_page'],
            tags: ['armor'].freeze,
            data: item
          )
        end
      end

      def build_spells(list, locale)
        SpellBook.catalog.each do |spell|
          next if spell['out_of_scope']

          list << Entry.new(
            kind: :spells,
            id: spell.fetch('name'),
            name: SpellBook.display_name(spell.fetch('name'), locale: locale),
            source_page: spell['page'],
            tags: [
              spell['magic'],
              spell['discipline'],
              spell['adult'] ? 'adult' : 'general',
              I18n.t(locale, "magic.disciplines.#{spell['discipline']}"),
              I18n.t(locale, "magic.types.#{spell['magic']}")
            ].compact.freeze,
            data: spell
          )
        end
      end

      def build_ingredients(list, locale)
        load_json(@ingredients_path).each do |id, item|
          next if OUT_OF_SCOPE_INGREDIENTS.include?(id)

          description = item.fetch('description')
          list << Entry.new(
            kind: :ingredients,
            id: id,
            name: localized_or_fallback(locale, "ingredients.#{id}", description),
            source_page: item['page'],
            tags: ['ingredient', adult_ingredient?(id, description) ? 'adult' : 'general'].freeze,
            data: item
          )
        end
      end

      def build_phobias(list, locale)
        Phobias.catalog.each do |id, spec|
          next if spec['out_of_scope']

          list << Entry.new(
            kind: :phobias,
            id: id,
            name: localized_or_fallback(locale, "phobias.#{id}", spec.fetch('name')),
            source_page: spec.fetch('source_page'),
            tags: ['phobia', spec['adult'] ? 'adult' : 'general'].freeze,
            data: spec
          )
        end
      end

      def build_diseases(list, locale)
        Diseases.catalog.each do |id, spec|
          list << Entry.new(
            kind: :diseases,
            id: id,
            name: I18n.t(locale, "diseases.#{id}"),
            source_page: spec.fetch('source_page'),
            tags: ['disease', spec['contagious'] ? 'contagious' : 'non_contagious'].freeze,
            data: spec
          )
        end
      end

      def build_anakim_traits(list, locale)
        AnakimTraits.catalog.each do |roll, spec|
          next if spec['out_of_scope']

          adult_trait = spec['adult'] || AnakimTraits::ADULT_TRAITS.include?(roll)
          list << Entry.new(
            kind: :anakim_traits,
            id: spec.fetch('id'),
            name: I18n.t(locale, 'ui.workspace.compendium.anakim_trait_name', id: roll),
            source_page: spec.fetch('source_page'),
            tags: ['anakim', spec.fetch('category'), adult_trait ? 'adult' : 'general'].freeze,
            data: spec
          )
        end
      end

      def build_magical_items(list, locale)
        MagicalItems.named_items.each do |item|
          next if item['out_of_scope']

          id = item.fetch('name').downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
          list << Entry.new(
            kind: :magical_items,
            id: id,
            name: localized_or_fallback(locale, "magical_items.#{id}", item.fetch('name')),
            source_page: item['page'],
            tags: ['magical_item', item['adult'] ? 'adult' : 'general'].freeze,
            data: item
          )
        end
      end

      def build_random_magical_effects(list, locale)
        RandomMagicalEffects.catalog.each do |id, entry|
          next if entry['out_of_scope']

          list << Entry.new(
            kind: :random_magical_effects,
            id: id.to_s,
            name: I18n.t(locale, 'ui.workspace.compendium.rme_prefix', id: id, text: entry.fetch('text')[0, 60]),
            source_page: entry['page'],
            tags: ['random_magical_effect', entry['adult'] ? 'adult' : 'general'].freeze,
            data: entry
          )
        end
      end

      def build_gems(list, locale)
        Combat::Treasure::GEMS_TABLE.each do |range, id, weight_expr, value_sp|
          list << Entry.new(
            kind: :gems,
            id: id,
            name: I18n.t(locale, "gems.#{id}"),
            source_page: 768,
            tags: ['gem', 'treasure', range.to_s].freeze,
            data: { 'range' => range.to_s, 'weight_expr' => weight_expr, 'value_per_carat_sp' => value_sp }.freeze
          )
        end
      end

      def build_corrosives(list, locale)
        Alchemy::NaturalSubstances::CORROSIVES.each do |id, spec|
          list << Entry.new(
            kind: :corrosives,
            id: id,
            name: I18n.t(locale, "alchemy.substances.#{id}"),
            source_page: 790,
            tags: ['corrosive', spec.fetch('kind')].freeze,
            data: spec
          )
        end
      end

      def build_herbs(list, locale)
        Alchemy::NaturalSubstances::HERBS.each do |id, spec|
          list << Entry.new(
            kind: :herbs,
            id: id,
            name: I18n.t(locale, "alchemy.substances.#{id}"),
            source_page: spec.fetch('page'),
            tags: ['herb', 'medicinal'].freeze,
            data: spec
          )
        end
      end

      def build_poisons(list, locale)
        Alchemy::NaturalSubstances::POISONS.each do |id, spec|
          list << Entry.new(
            kind: :poisons,
            id: id,
            name: I18n.t(locale, "alchemy.substances.#{id}"),
            source_page: spec.fetch('page'),
            tags: ['poison', spec.fetch('type')].freeze,
            data: spec
          )
        end
      end

      def build_food_beverages(list, locale)
        Combat::EquipmentCatalogs.food_beverages.each do |id, spec|
          list << Entry.new(
            kind: :food_beverages,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: spec.fetch('page'),
            tags: [spec.fetch('category'), spec['alcoholic'] ? 'alcoholic' : 'provisions'].freeze,
            data: spec
          )
        end
      end

      def build_vehicles_siege(list, locale)
        Combat::EquipmentCatalogs.vehicles_siege.each do |id, spec|
          list << Entry.new(
            kind: :vehicles_siege,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: spec.fetch('page'),
            tags: ['warfare', spec.fetch('category')].freeze,
            data: spec
          )
        end
      end

      def build_barding(list, locale)
        Combat::EquipmentCatalogs.barding.each do |id, spec|
          list << Entry.new(
            kind: :barding,
            id: id,
            name: I18n.t(locale, "equipment.#{id}"),
            source_page: spec.fetch('page'),
            tags: ['armor', 'barding', 'horse'].freeze,
            data: spec
          )
        end
      end

      def load_json(path)
        JSON.parse(File.read(path, encoding: 'UTF-8'))
      rescue SystemCallError, JSON::ParserError
        raise Fatal::Error.new('errors.catalog_missing', path: File.basename(path.to_s))
      end

      def localized_or_fallback(locale, key, fallback)
        translated = I18n.t(locale, key)
        translated == key ? fallback : translated
      end

      def adult_ingredient?(id, description)
        return false if SAFE_HOMONYM_INGREDIENTS.include?(id)

        description.to_s.match?(ADULT_INGREDIENT_PATTERN)
      end
    end
  end
end
