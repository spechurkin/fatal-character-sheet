# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Projects character data and writes it through the JRuby PDFBox boundary.

require 'json'
require 'digest'
require_relative '../sheet'

module Fatal
  module Export
    # Partial original-sheet overlay; remaining fields are not yet mapped (pp. 837-838).
    module PdfTemplateOverlay
      MAP_PATH = File.expand_path('../../../data/sheet_coordinates.json', __dir__)
      MIN_FONT_SIZE = 6.0
      SAFE_TEMPLATE_SHA256 = '92ca5478718e561ee5bd13f998ba07426397320c53ed92e140f21f519d2fa91e'
      SAFE_TEMPLATE_SHA256_RU = 'e167288e5509676b7e38b92ae05954bdf12a5ee8a29cb4e56d9bd3ec89d0ccc5'
      SAFE_TEMPLATE_SHA256S = [SAFE_TEMPLATE_SHA256, SAFE_TEMPLATE_SHA256_RU].freeze
      Result = Data.define(:pdf, :issues)

      def self.entries(character, locale: :en, domain: nil, template_layout: 'en')
        language = I18n.resolve(locale)
        domain ||= Rules.domain_for(character, validate: true)
        map = JSON.parse(File.read(MAP_PATH, encoding: 'UTF-8'))
        layout_overrides = template_layout == 'ru' ? map.fetch('ru') : nil
        details = domain.snapshot.raw_data.fetch('character_details', {})
        body = domain.anatomy.current_body
        occupation = domain.occupation.id
        social = domain.life_path.has_social? ? domain.life_path.social_data : nil
        hair_type = domain.anatomy.hair_type
        sexuality = domain.anatomy.adult? ? domain.life_path.sexuality : nil
        debauchery = domain.anatomy.adult? ? domain.life_path.debauchery : nil
        piety = domain.life_path.piety
        facial = domain.anatomy.facial_feature
        marital = domain.life_path.marital_status
        hair_length = domain.anatomy.hair_length
        vision = domain.anatomy.vision
        thickness = hair_type && (hair_type['type'].start_with?('thin_balding_') ? 'thin_balding' : hair_type['type'].split('_').first)
        values = {
          'name' => domain.name, 'player_name' => details['player_name'], 'gender' => I18n.name(language, domain.gender),
          'race' => I18n.name(language, domain.race), 'homeland' => details['homeland'], 'religion' => details['religion'],
          'occupation' => occupation && I18n.t(language, "occupations.#{occupation}"), 'age' => domain.anatomy.age_years,
          'height' => body && format_number(body['height_inches'], language),
          'weight' => body && format_number(body['weight_pounds'], language),
          'breadth' => domain.anatomy.breadth && format_number(domain.anatomy.breadth, language),
          'bmi' => domain.anatomy.bmi && format_number(domain.anatomy.bmi, language),
          'eyes' => domain.anatomy.eye_color && I18n.t(language, "appearance.eyes.#{domain.anatomy.eye_color}"),
          'skin' => domain.anatomy.skin_color && I18n.t(language, "appearance.skin.#{domain.anatomy.skin_color}"),
          'hair_color' => domain.anatomy.hair_color && I18n.t(language, "appearance.hair.#{domain.anatomy.hair_color}"),
          'hair_type' => hair_type && I18n.t(language, "appearance.type.#{hair_type['type']}"),
          'hair_thickness' => thickness && I18n.t(language, "appearance.thickness.#{thickness}"),
          'hair_length' => hair_length && hair_length.first != 'unknown' && I18n.t(language, "appearance.length_short.#{hair_length.first}", value: hair_length.last),
          'facial_feature' => facial && "#{I18n.t(language, "facial_feature.#{facial['id']}")}#{' (?)' if facial['modifier'].nil? || facial['id'] == 'overlap_nose'}",
          'vision' => vision && I18n.t(language, "sheet.vision_short.#{vision['condition']}", distance: vision['distance_feet'], modifier: vision['modifier']),
          'marital_status' => marital && marital['status'] == 'resolved' && "#{I18n.t(language, "marital_status.#{marital['value']}")}#{' (?)' if marital['age_conflict']}",
          'attractive_feature' => feature_value(domain, 'attractive', language), 'repulsive_feature' => feature_value(domain, 'repulsive', language),
          'birth_status' => social && I18n.t(language, "sheet.birth_statuses.#{social['birth_status']}"),
          'social_class' => domain.life_path.social_class && I18n.t(language, "sheet.social_classes.#{domain.life_path.social_class}"),
          'birthplace' => domain.life_path.birthplace && I18n.t(language, "sheet.birthplaces.#{domain.life_path.birthplace}"),
          'siblings' => social && "#{social['brothers']} / #{social['sisters']}", 'birth_rank' => social && social['birth_rank'],
          'birth_month' => social && social['birthday_month'], 'birth_day' => social && social['birthday_day'],
          'birth_year' => domain.life_path.birthday_year_ky, 'level' => domain.occupation.estimated_level,
          'life_points' => life_points_value(domain, language), 'piety' => piety && piety['value'] && format_number(piety['value'], language),
          'base_current_armor' => domain.combat.base_armor,
          'sexuality' => sexuality && sexuality['status'] == 'resolved' && I18n.t(language, "sexuality.#{sexuality['value']}"),
          'debauchery' => debauchery && debauchery['status'] == 'resolved' && debauchery['score']
        }.merge(derived_values(domain, language)).merge(body_values(domain, language)).merge(disposition_values(domain, language))
        field_map = layout_overrides ? map.fetch('fields').merge(layout_overrides.fetch('fields')) : map.fetch('fields')
        fields = field_map.filter_map do |key, position|
          next if position['adult_only'] && !domain.anatomy.adult?
          next if !domain.anatomy.adult? && %w[foot_size fist_circumference head_circumference tongue_size handedness].include?(key)
          next if position['gender'] && position['gender'] != domain.gender

          value = values[key]
          position.merge('key' => key, 'value' => value.nil? || value == false ? '?' : value.to_s)
        end
        unless domain.anatomy.adult?
          { 'foot_size' => 'foot_fist', 'head_circumference' => 'head', 'tongue_size' => 'tongue', 'handedness' => 'handedness' }.each_with_index do |(key, label), index|
            y = 124 - index * 17
            fields << { 'key' => "minor_body.#{key}.label", 'value' => I18n.t(language, "export.print.#{label}"), 'page' => 1, 'x' => 66, 'y' => y, 'width' => 260, 'font_size' => 8 }
            fields << { 'key' => key, 'value' => (values[key] || '?').to_s, 'page' => 1, 'x' => 335, 'y' => y, 'width' => 180, 'font_size' => 8 }
          end
        end
        abilities = map.fetch('abilities')
        abilities.fetch('rows').each do |group, name, y|
          score = domain.abilities.ability_resolved?(name) ? domain.abilities.score(group, name) : '?'
          modifier = domain.abilities.skill_modifier(group, name)
          fields << { 'key' => "ability.#{name}", 'value' => score.to_s, 'page' => abilities['page'], 'x' => abilities['score_x'], 'y' => y, 'width' => abilities['score_width'], 'font_size' => abilities['font_size'] }
          fields << { 'key' => "modifier.#{name}", 'value' => modifier.nil? ? '?' : format('%+d', modifier), 'page' => abilities['page'], 'x' => abilities['modifier_x'], 'y' => y, 'width' => abilities['modifier_width'], 'font_size' => abilities['font_size'] }
        end
        skills = skill_fields(domain, map.fetch('skills'), language)
        fields.concat(skills)
        extra_skill_pages = [skills.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        languages = language_fields(domain, language, 11 + extra_skill_pages)
        fields.concat(languages)
        extra_pages = [fields.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        fields.concat(special_ability_fields(domain, language))
        fields.concat(spell_fields(domain, language, 11 + extra_pages, layout_overrides: layout_overrides))
        extra_pages = [fields.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        fields.concat(health_note_fields(domain, language, 11 + extra_pages, layout_overrides: layout_overrides))
        extra_pages = [fields.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        fields.concat(armor_fields(domain, language, 11 + extra_pages))
        extra_pages = [fields.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        fields.concat(weapon_fields(domain, language, 11 + extra_pages))
        extra_pages = [fields.map { |field| field.fetch('page') }.max.to_i - 10, 0].max
        fields.concat(inventory_fields(domain, language, 11 + extra_pages))
        fields.concat(body_point_fields(domain, language))
        fields.concat(encumbrance_fields(domain, language))
        fields.freeze
      end

      # The printed load ranges have gaps and 95% belongs to two ranges (pp. 469, 840).
      def self.encumbrance_fields(domain, locale)
        abilities = domain.abilities
        lifting = abilities.lifting if abilities.ability_resolved?('Strength')
        dead_lift = lifting && lifting['dead_lift']
        amount = ->(percent) { format_number(Rational(dead_lift * percent, 100), locale) }
        ranges = if dead_lift && dead_lift.positive?
                   ["<#{amount.call(25)}", "#{amount.call(26)}-#{amount.call(50)}",
                    "#{amount.call(51)}-#{amount.call(75)}", "#{amount.call(76)}-<#{amount.call(95)}"]
                 else
                   Array.new(4)
                 end
        body = domain.anatomy.current_body
        if lifting && body && body['weight_pounds'].positive?
          pull = format_number(lifting['dead_lift'] + body['weight_pounds'], locale)
          push = format_number(lifting['bench_press'] + body['weight_pounds'], locale)
          ranges << "#{pull} / #{push}"
        else
          ranges << nil
        end
        ranges.each_with_index.map do |value, index|
          text = value ? I18n.t(locale, 'export.pdf.encumbrance_weight', value: value) : '?'
          { 'key' => "encumbrance.#{%w[unencumbered light medium heavy pull_push][index]}", 'value' => text,
            'page' => 3, 'x' => 67 + index * 93.4, 'y' => 666, 'width' => 88, 'font_size' => 8 }
        end
      end

      # The original form does not provide an unlocated inventory column (p. 839).
      def self.inventory_fields(domain, locale, extra_page_start)
        items = domain.wealth.items
        columns = [42, 270, 315, 380, 445, 510, 570]
        headers = %w[item quantity unit_weight total_weight equipped unit_price]
        fields = []
        items.each_slice(45).with_index do |page_items, page_index|
          page = extra_page_start + page_index
          fields << { 'key' => "inventory.page.#{page_index}.title", 'value' => I18n.t(locale, 'export.print.inventory'),
                      'page' => page, 'template_page' => -1, 'x' => 42, 'y' => 744, 'width' => 528, 'font_size' => 13 }
          headers.each_with_index do |key, column|
            fields << { 'key' => "inventory.page.#{page_index}.header.#{key}", 'value' => I18n.t(locale, "export.pdf.inventory.#{key}"),
                        'page' => page, 'template_page' => -1, 'x' => columns[column], 'y' => 716,
                        'width' => columns[column + 1] - columns[column] - 4, 'font_size' => 8 }
          end
          page_items.each_with_index do |item, row|
            number = page_index * 45 + row
            weight = item['weight'].nil? ? nil : Rational(item['weight'].to_s)
            quantity = item.fetch('quantity')
            values = [Inventory.display_name(item, locale: locale), quantity, weight ? format_number(weight, locale) : '?',
                      weight ? format_number(weight * quantity, locale) : '?', I18n.t(locale, "ui.attack_check.#{item['equipped'] ? 'yes' : 'no'}"),
                      item.key?('price_sp') ? format_number(item['price_sp'], locale) : '?']
            values.each_with_index do |value, column|
              field = { 'key' => "inventory.#{number}.#{headers[column]}", 'value' => value.to_s, 'page' => page, 'template_page' => -1,
                        'x' => columns[column], 'y' => 694 - row * 14, 'width' => columns[column + 1] - columns[column] - 4, 'font_size' => 8 }
              if column.zero?
                field['y'] += 3
                field['font_size'] = 6
                field['max_lines'] = 2
              end
              fields << field
            end
          end
        end
        fields
      end

      # Use catalog facts and saved training; unresolved parameters remain unknown (pp. 433-440, 838).
      def self.weapon_fields(domain, locale, extra_page_start)
        catalog = WeaponTraining.melee_catalog
        missiles = WeaponTraining.missile_catalog
        items = domain.wealth.items.select do |item|
          id = item['catalog_id']
          (id&.start_with?('weapon_') && catalog.key?(id.delete_prefix('weapon_'))) || missiles.key?(id)
        end
        columns = [66.7, 116.1, 148.3, 183.2, 207.7, 239.2, 259.6, 291.8, 320.5, 349.2, 385.5, 416.3, 451.2, 491.0, 529.5]
        entries = domain.skills.invested_entries.select { |entry| %w[weapon_specific aim hurl].include?(entry.id) }
        items.each_with_index.flat_map do |item, index|
          page_index, row = index.divmod(9)
          page = page_index.zero? ? 1 : extra_page_start + page_index - 1
          name = Inventory.display_name(item, locale: locale)
          if (missile = missiles[item['catalog_id']])
            matching = entries.select { |entry| %w[aim hurl].include?(entry.id) && WeaponTraining.same_weapon?(entry.specialization, name) }
            skill = matching.one? ? matching.first : nil
            base = skill && skill.definition.base_modifier(domain.snapshot.raw_data)
            size = missile['size_inches_rule']&.match?(/\A\d+\z/) ? missile['size_inches_rule'] : nil
            range = missile['range_feet']
            values = [name, base, nil, missile['attack_type'], nil, size, weight_text(item['weight'], locale), nil,
                      (format_number(range, locale) if range), missile['delivery_penalty'], skill && skill.total_modifier,
                      missile['damage_dice'], nil, nil]
          else
            weapon = catalog.fetch(item.fetch('catalog_id').delete_prefix('weapon_'))
            matching = entries.select { |entry| entry.id == 'weapon_specific' && WeaponTraining.same_weapon?(entry.specialization, name) }
            profile = matching.one? ? matching.first.attack_profile : nil
            size = weapon['size_inches_rule']&.match?(/\A\d+\z/) ? weapon['size_inches_rule'] : nil
            dice = weapon.fetch('damage_dice').values.uniq
            damage = dice.one? ? dice.first : nil
            range = weapon['swing_fulcrum_range'] && "#{weapon['swing_fulcrum_range'].join('-')}%"
            strength = weapon['attack_type'] == 'A' ? 0 : (domain.abilities.melee_damage_percent if domain.abilities.ability_resolved?('Strength'))
            values = [name, profile && profile['base'], nil, weapon['attack_type'], nil, size, weight_text(item['weight'], locale),
                      ("#{weapon['swing_distribution_percent']}%" if weapon['swing_distribution_percent']), range, nil, profile && profile['total'], damage, strength && "#{strength}%", nil]
          end
          values.each_with_index.map do |value, column|
            field = { 'key' => "weapon.#{index}.#{%w[name modifier breadth type attacks size weight distribution fulcrum delivery check damage strength dp_damage][column]}",
                      'value' => value.nil? ? '?' : value.to_s, 'page' => page, 'x' => columns[column] + 1,
                      'y' => 472.2 - row * 12.75, 'width' => columns[column + 1] - columns[column] - 2, 'font_size' => 6 }
            if column.zero?
              field['y'] += 3
              field['max_lines'] = 2
            end
            field['template_page'] = 1 if page_index.positive?
            field
          end
        end
      end

      # The sheet uses B/H/P/S order for the four armor bonuses (pp. 455-467, 838, 846).
      def self.armor_fields(domain, locale, extra_page_start)
        items = domain.wealth.items.select { |item| item['equipped'] && Armor.catalog.key?(item['catalog_id']) }
        columns = [64.5, 169.5, 198.6, 235.9, 262.0, 295.6, 329.9, 372.3, 417.1, 451.4, 531.0]
        items.each_with_index.flat_map do |item, index|
          page_index, row = index.divmod(10)
          page = page_index.zero? ? 1 : extra_page_start + page_index - 1
          armor = Armor.catalog.fetch(item.fetch('catalog_id'))
          bonus = armor['armor_bonus'] && %w[brawling hacking pounding stabbing].map { |type| armor['armor_bonus'][type] || '?' }.join('/')
          maximum = armor['integrity_points']
          integrity = maximum && maximum - item.fetch('integrity_damage', 0)
          worn_count = item['equipped_side'] == 'both' ? 2 : 1
          side = item['equipped_side'] && I18n.t(locale, "ui.inventory.side.#{item['equipped_side']}")
          properties = ['B/H/P/S', side].compact.join(' ')
          values = [Inventory.display_name(item, locale: locale), '?', bonus || '?', integrity || '?', armor['agility'] * worn_count,
                    weight_text(item['weight'], locale, multiplier: worn_count), armor['hide'] * worn_count, armor['silence'] * worn_count, '?', properties]
          values.each_with_index.map do |value, column|
            field = { 'key' => "armor.#{index}.#{%w[name type bonus integrity agility weight hide silence spell_failure properties][column]}",
                      'value' => value.nil? ? '?' : value.to_s, 'page' => page, 'x' => columns[column] + 2,
                      'y' => 293.4 - row * 14.25, 'width' => columns[column + 1] - columns[column] - 4, 'font_size' => 6 }
            field['template_page'] = 1 if page_index.positive?
            field
          end
        end
      end

      # The original sheet has one LP field, so preserve both current and maximum values after injury (pp. 472-473, 837).
      def self.life_points_value(domain, locale)
        maximum = domain.anatomy.life_points
        return nil unless maximum
        return maximum unless domain.snapshot.raw_data.key?('wounds')

        current = Wounds.state(domain.snapshot.raw_data)&.fetch('life')
        return nil unless current
        return maximum if current == maximum

        value = current.to_r.denominator == 1 ? current.to_i : format_number(current, locale)
        "#{value} / #{maximum}"
      end

      def self.feature_value(domain, kind, locale)
        features = domain.anatomy.body_features
        return nil unless features

        _, id = BodyFeature.feature(features.fetch("#{kind}_roll"))
        return nil if !domain.adult? && BodyFeature::ADULT_FEATURES.include?(id)

        I18n.t(locale, "body_feature.#{id}")
      end

      # Repeat the original notes page when the recorded entries exceed its lines (pp. 58, 103-125, 840).
      def self.health_note_fields(domain, locale, extra_page_start, layout_overrides: nil)
        allergies = domain.anatomy.allergies
        allergy_lines = if allergies.nil?
                          ['?']
                        elsif allergies.empty?
                          [I18n.t(locale, 'sheet.allergies_none').strip]
                        else
                          allergies.map do |item|
                            if item['type'] == 'mammals'
                              suffix = item['species'] ? 'selected' : (item['specific_species'] ? 'species' : 'all')
                              I18n.t(locale, "sheet.allergy_mammals_#{suffix}", species: item['species'], distance: item['distance_feet']).strip
                            else
                              I18n.t(locale, "allergies.#{item['type']}")
                            end
                          end
                        end
        illnesses = (domain.life_path.mental_illnesses || []).flat_map do |episode|
          lines = episode['items'].map do |item|
            name = I18n.t(locale, "mental_illness.#{item['id']}")
            item['status'] == 'gender_conflict' ? "#{name} (?)" : name
          end
          lines << I18n.t(locale, 'sheet.mental_illness_pending', count: episode['pending']).strip if episode['pending'].positive?
          lines
        end
        note_layout = layout_overrides && layout_overrides.fetch('health_notes')
        [allergy_lines, illnesses].each_with_index.flat_map do |lines, category|
          lines.each_with_index.map do |value, index|
            page_index, line_index = index.divmod(3)
            page = page_index.zero? ? 3 : extra_page_start + page_index - 1
            first_x = category.zero? ? (note_layout ? note_layout.fetch('allergy_x') : 136) : (note_layout ? note_layout.fetch('mental_x') : 170)
            x = line_index.zero? ? first_x : 56
            field = { 'key' => "health_note.#{%w[allergy mental][category]}.#{index}", 'value' => value,
                      'page' => page, 'x' => x, 'y' => (category.zero? ? 432.5 : 389.3) - 14.4 * line_index,
                      'width' => 538 - x, 'font_size' => 8 }
            field['template_page'] = 3 if page_index.positive?
            field
          end
        end
      end

      # Only recorded spell data are projected; absent spell descriptions stay blank (pp. 503-635, 847).
      def self.spell_fields(domain, locale, extra_page_start, layout_overrides: nil)
        return [] unless domain.grimoire.caster?

        raw = domain.snapshot.raw_data
        baselines = [643.6, 488.9, 328.6, 170.1]
        spell_layout = layout_overrides && layout_overrides.fetch('spells')
        spells = visible_spells(domain)

        known = raw.fetch('known_spells', {}).key?(domain.occupation.id)
        counts = spells.map { |spell| spell.fetch('level') }.tally
        page_count = [(spells.length + 3) / 4, 1].max
        totals = page_count.times.flat_map do |page_index|
          page = page_index.zero? ? 10 : extra_page_start + page_index - 1
          10.times.map do |index|
            field = { 'key' => "spell_counts.#{page_index}.#{index + 1}", 'value' => known ? counts.fetch(index + 1, 0).to_s : '?',
                      'page' => page, 'x' => 199 + index * 36.1, 'y' => 708, 'width' => 26, 'font_size' => 8 }
            field['template_page'] = 10 if page_index.positive?
            field
          end
        end
        fields = spells.each_with_index.flat_map do |spell, index|
          page_index, row = index.divmod(4)
          page = page_index.zero? ? 10 : extra_page_start + page_index - 1
          name = SpellBook.display_name(spell.fetch('name'), locale: locale)
          discipline = I18n.t(locale, "magic.disciplines.#{spell.fetch('discipline')}")
          points = domain.supports?(:skill_allocations) ? spell.fetch('training_points').to_s : '?'
          card_shift = spell_layout && row >= 2 ? -1.1 : 0.0
          values = [
            [name, (spell_layout ? spell_layout.fetch('name_x') : 110) + card_shift, 0, spell_layout ? spell_layout.fetch('name_width') : 185],
            [discipline, (spell_layout ? spell_layout.fetch('discipline_x') : 350) + card_shift, 0, spell_layout ? spell_layout.fetch('discipline_width') : 180],
            [spell.fetch('level').to_s, (spell_layout ? spell_layout.fetch('level_x') : 112) + card_shift, -14.3, spell_layout ? spell_layout.fetch('level_width') : 65],
            [points, (spell_layout ? spell_layout.fetch('points_x') : 410) + card_shift, -86.1, spell_layout ? spell_layout.fetch('points_width') : 120]
          ]
          keys = %w[name discipline level points]
          if ChaosRequirements::CASTERS.include?(domain.occupation.id)
            components = ChaosRequirements.for_spell(raw, spell)
            none = I18n.t(locale, 'sheet.chaos_none')
            chant = components ? (components['chant'] || none) : '?'
            ingredients = components ? (components['ingredients'].empty? ? none : components['ingredients'].join(', ')) : '?'
            values.concat([
                            [chant, (spell_layout ? spell_layout.fetch('chant_x') : 120) + card_shift, -86.1, spell_layout ? spell_layout.fetch('chant_width') : 160],
                            [ingredients, (spell_layout ? spell_layout.fetch('ingredients_x') : 145) + card_shift, -100.4, spell_layout ? spell_layout.fetch('ingredients_width') : 380]
                          ])
            keys.concat(%w[chant ingredients])
          end
          values.each_with_index.map do |(value, x, offset, width), field_index|
            field = { 'key' => "spell.#{index}.#{keys[field_index]}", 'value' => value,
                      'page' => page, 'x' => x, 'y' => baselines[row] + offset + 2, 'width' => width, 'font_size' => 8 }
            field['template_page'] = 10 if page_index.positive?
            field
          end
        end
        totals + fields
      end

      def self.visible_spells(domain)
        catalog_by_name = SpellBook.catalog.to_h { |entry| [entry['name'].downcase, entry] }
        domain.grimoire.known_spells.reject do |spell|
          source = catalog_by_name[spell.fetch('name').downcase]
          source && (source['out_of_scope'] || (!domain.adult? && source['adult']))
        end
      end

      # Head and face share one pool, so separate values remain unresolved (pp. 44, 846).
      def self.body_point_fields(domain, locale)
        current = Wounds.state(domain.snapshot.raw_data)&.fetch('parts') || {}
        rows = [
          %w[head face upper_torso lower_torso groin right_upper_arm],
          %w[left_upper_arm right_lower_arm left_lower_arm right_hand left_hand right_upper_leg],
          %w[left_upper_leg right_lower_leg left_lower_leg right_foot left_foot]
        ]
        xs = [57, 137, 219, 300, 381, 462]
        ys = [140, 101, 62]
        fields = rows.each_with_index.flat_map do |parts, row|
          parts.each_with_index.map do |part, column|
            value = current[part]
            { 'key' => "body_points.current.#{part}", 'value' => value.nil? ? '?' : value.to_s,
              'page' => 9, 'x' => xs[column], 'y' => ys[row], 'width' => 73, 'font_size' => 9 }
          end
        end
        fields << { 'key' => 'body_points.head_face.label', 'value' => I18n.t(locale, 'sheet.head_face_pdf_label'),
                    'page' => 9, 'x' => 462, 'y' => 69, 'width' => 73, 'font_size' => 6 }
        fields << { 'key' => 'body_points.current.head_face', 'value' => current['head_face']&.to_s || '?',
                    'page' => 9, 'x' => 462, 'y' => 59, 'width' => 73, 'font_size' => 8 }
        diagram = {
          'face' => [204.0, 704.0], 'upper_torso' => [208.0, 643.3], 'lower_torso' => [206.7, 592.7],
          'groin' => [206.7, 538.0], 'right_upper_arm' => [121.3, 626.7], 'left_upper_arm' => [288.7, 630.7],
          'right_lower_arm' => [120.0, 562.0], 'left_lower_arm' => [290.0, 566.0],
          'right_hand' => [133.3, 503.3], 'left_hand' => [287.3, 512.7],
          'right_upper_leg' => [143.3, 459.3], 'left_upper_leg' => [268.7, 466.0],
          'right_lower_leg' => [150.0, 388.7], 'left_lower_leg' => [260.0, 387.3],
          'right_foot' => [165.3, 334.7], 'left_foot' => [254.7, 324.7]
        }
        diagram.each do |part, (x, y)|
          fields << { 'key' => "body_diagram.current.#{part}", 'value' => current[part]&.to_s || '?',
                      'page' => 9, 'x' => x, 'y' => y, 'width' => 16, 'font_size' => 6 }
        end
        raw = domain.snapshot.raw_data
        unarmored = domain.combat.unarmored_defense if domain.wealth.has_inventory? && !Armor.worn?(raw)
        diagram.merge('head' => [249.3, 738.7]).each do |part, (x, y)|
          %w[brawling hacking pounding stabbing].each_with_index do |type, index|
            fields << { 'key' => "body_diagram.armor.#{part}.#{type}", 'value' => unarmored&.to_s || '?',
                        'page' => 9, 'x' => x, 'y' => y - (index + 1) * 6.7, 'width' => 16, 'font_size' => 6 }
          end
        end
        fields
      end

      # Explicit language selections, not the race's suggested language (pp. 315, 839).
      def self.language_lists(domain, locale)
        spoken = [domain.life_path.native_language].compact
        spoken.concat(domain.life_path.trait_languages.map { |id| I18n.t(locale, "languages.trait.#{id}") })
        written = domain.life_path.druid_written_languages.map do |name|
          domain.life_path.druid_literacy_status == 'met' ? name : "#{name} (?)"
        end
        domain.skills.build_invested_entries(locale: locale).each do |entry|
          next unless entry.specialization && (entry.invested_points.positive? || entry.occupational_points.positive?)

          case entry.id
          when 'language_speak' then spoken << entry.specialization
          when 'language_read_write' then written << entry.specialization
          end
        end
        [spoken, written].map do |names|
          names.uniq do |name|
            trait = Languages::ANAKIM_LANGUAGES.values.find { |id| I18n.locales.any? { |lang| I18n.t(lang, "languages.trait.#{id}").casecmp?(name) } }
            trait || name.downcase
          end
        end
      end

      def self.language_fields(domain, locale, extra_page_start)
        language_lists(domain, locale).each_with_index.flat_map do |names, column|
          names.each_with_index.map do |name, index|
            page_index, line_index = index.divmod(8)
            field = { 'key' => "language.#{%w[spoken written][column]}.#{index}", 'value' => name,
                      'page' => page_index.zero? ? 2 : extra_page_start + page_index - 1,
                      'x' => column.zero? ? 84 : 318, 'y' => 713.0 - 12.77 * line_index, 'width' => 226, 'font_size' => 8 }
            field['template_page'] = 2 if page_index.positive?
            field
          end
        end
      end

      # The special-abilities table has ten rows in each column (pp. 13-15, 839).
      def self.special_ability_fields(domain, locale)
        lines = domain.anatomy.anakim_traits.flat_map do |roll|
          next [] if !domain.adult? && AnakimTraits::ADULT_TRAITS.include?(roll)

          label = I18n.t(locale, 'sheet.anakim_trait', roll: roll, page: AnakimTraits.page(roll)).strip
          effect = AnakimTraits::PASSIVE_EFFECTS[roll]
          effect ? [label, I18n.t(locale, "anakim_trait_effect.#{effect}").strip] : [label]
        end
        lines.each_with_index.map do |value, index|
          column, row = index.divmod(10)
          { 'key' => "special_ability.#{index}", 'value' => value, 'page' => 2,
            'x' => column.zero? ? 84 : 318, 'y' => 598 - row * 12.7, 'width' => 226, 'font_size' => 8 }
        end
      end

      # Specialized entries use the blank rows, never sharing an original skill row (pp. 315-316, 841-845).
      def self.skill_fields(domain, map, locale)
        raw = domain.snapshot.raw_data
        positions = map.fetch('rows').to_h { |row| [row.fetch('id'), row] }
        entries = domain.skills.build_invested_entries(locale: locale)
        invested = entries.flat_map do |entry|
          row = positions[entry.id]
          next [] unless row && !SkillLedger.specialized?(entry.id) && entry.definition.check?

          skill_values(raw, entry).each_with_index.map do |value, index|
            skill_field(map, row, entry.id, index, value)
          end
        end
        reference = domain.skills.unlisted_definitions.flat_map do |id, definition|
          row = positions[id]
          next [] unless row && !SkillLedger.specialized?(id) && definition.check?

          [skill_field(map, row, id, 1, definition.base_modifier(raw)),
           skill_field(map, row, id, 3, definition.learning_curve)]
        end
        specialized = entries.select { |entry| SkillLedger.specialized?(entry.id) }
        missing_invested = entries.select { |entry| !positions.key?(entry.id) && !SkillLedger.specialized?(entry.id) && entry.definition.check? }
        missing_reference = domain.skills.unlisted_definitions.select { |id, definition| !positions.key?(id) && !SkillLedger.specialized?(id) && definition.check? }
        supplemental = missing_invested.map { |entry| [entry.id, entry.definition, entry] } +
                       missing_reference.map { |id, definition| [id, definition, nil] }
        extra_entries = specialized.map { |entry| [entry.id, entry.definition, entry] } + supplemental
        extra_rows = map.fetch('specialization_rows')
        extra = extra_entries.each_with_index.flat_map do |(id, definition, entry), row_index|
          page_index, line_index = row_index.divmod(extra_rows.fetch('count'))
          page = page_index.zero? ? extra_rows.fetch('page') : 10 + page_index
          row = { 'page' => page, 'layout_page' => extra_rows.fetch('page'), 'y' => extra_rows.fetch('first_y') - line_index * extra_rows.fetch('step') }
          label = entry ? Sheet.skill_entry_values(entry, raw, locale: locale).fetch(:name) : I18n.t(locale, "skills.#{id}")
          related = definition.effective_abilities(raw)&.map { |name| I18n.name(locale, name) }&.join(', ') || '?'
          field_id = SkillLedger.specialized?(id) ? "specialization.#{row_index}" : "supplemental.#{id}"
          text_fields = [[label, extra_rows.fetch('name_x'), extra_rows.fetch('name_width')],
                         [related, extra_rows.fetch('related_x'), extra_rows.fetch('related_width')]].each_with_index.map do |(value, x, width), index|
            field = { 'key' => "skill.#{field_id}.#{%w[name related][index]}", 'value' => value,
                      'page' => row['page'], 'x' => x, 'y' => row['y'] + 1.5, 'width' => width, 'font_size' => 6 }
            field['template_page'] = row['layout_page'] if page_index.positive?
            field
          end
          numeric = if entry
                      skill_values(raw, entry).each_with_index.map { |value, index| skill_field(map, row, field_id, index, value) }
                    else
                      [skill_field(map, row, field_id, 1, definition.base_modifier(raw)),
                       skill_field(map, row, field_id, 3, definition.learning_curve)]
                    end
          text_fields + numeric
        end
        invested + reference + extra
      end

      def self.skill_values(raw, entry)
        base = entry.definition.base_modifier(raw)
        learning = SkillLedger.learning_for(raw, id: entry.id, specialization: entry.specialization) || {}
        curve = if !entry.definition.check?
                  nil
                elsif entry.total_points && entry.total_points >= 5
                  0
                elsif !entry.occupation_unknown
                  entry.definition.learning_curve(variant: learning['variant'], attempts: learning.fetch('attempts', 0), secondary_attempts: learning.fetch('secondary_attempts', 0))
                end
        [entry.total_modifier, base, (entry.total_points unless entry.occupation_unknown), curve]
      end

      def self.skill_field(map, row, id, index, value)
        columns = map.fetch('columns').fetch(row.fetch('layout_page', row.fetch('page')).to_s)
        field = { 'key' => "skill.#{id}.#{%w[total base points curve][index]}", 'value' => value.nil? ? '?' : value.to_s,
                  'page' => row.fetch('page'), 'x' => columns[index] + 2, 'y' => row.fetch('y') + 1.5,
                  'width' => columns[index + 1] - columns[index] - 4, 'font_size' => 6 }
        field['template_page'] = row['layout_page'] if row['page'] >= 11
        field
      end

      # Use adjusted scores and preserve ties in the original sheet fields (pp. 103, 125, 129, 838).
      def self.disposition_values(domain, locale)
        abilities = domain.abilities
        disposition = abilities.adjusted_disposition || {}
        profile = abilities.disposition_profile
        temperament = abilities.adjusted_temperament
        ranking = abilities.temperament_ranking
        {
          'ethical_points' => disposition['Ethicality'], 'moral_points' => disposition['Morality'],
          'disposition' => profile && I18n.t(locale, "disposition.ethicality.#{profile.ethicality}"),
          'disposition_morality' => profile && "/ #{I18n.t(locale, "disposition.morality.#{profile.morality}")}",
          'sanguine' => temperament['Sanguine'], 'choleric' => temperament['Choleric'],
          'melancholic' => temperament['Melancholic'], 'phlegmatic' => temperament['Phlegmatic'],
          'primary_temperament' => ranking && ranking['dominant'].map { |name| I18n.name(locale, name) }.join(' / '),
          'secondary_temperament' => ranking && !ranking['top_tie'] && ranking['secondary'].map { |name| I18n.name(locale, name) }.join(' / ')
        }
      end

      def self.body_values(domain, locale)
        anatomy = domain.anatomy
        body = anatomy.current_body
        sexual = anatomy.sexual_measurements || {}
        chest = anatomy.chest_measurements || {}
        anal = anatomy.anal_measurements || {}
        vaginal = anatomy.vaginal_circumference || {}
        cup = anatomy.cup_size || {}
        hymen = anatomy.hymen_resistance || {}
        number = ->(value) { format_number(value, locale) unless value.nil? }
        range = ->(values) { values.map { |value| number.call(value) }.join('-') if values }
        {
          # Fist circumference equals foot length (p. 55).
          'foot_size' => body && range.call(body['foot_inches']), 'fist_circumference' => body && range.call(body['foot_inches']),
          'head_circumference' => body && number.call(body['head_inches']), 'tongue_size' => number.call(anatomy.tongue_length),
          'handedness' => body && I18n.t(locale, "sheet.hand.#{body['handedness']}"),
          'manhood_length' => number.call(sexual['length_inches']), 'manhood_circumference' => number.call(sexual['circumference_inches']),
          'vaginal_depth' => number.call(sexual['depth_inches']), 'vaginal_circumference' => range.call(vaginal['range_inches']),
          'anal_circumference' => range.call(anal['range_inches']), 'areola_diameter' => number.call(chest['areola_inches']),
          'areola_hue' => chest['hue'] && I18n.t(locale, "chest.hue.#{chest['hue']}"),
          'nipple_length' => number.call(chest['nipple_inches']), 'cup_size' => cup['size'] && I18n.t(locale, "cup_size.#{cup['size']}"),
          'hymen_resistance' => hymen['value']
        }
      end

      def self.derived_values(domain, locale)
        abilities = domain.abilities
        movement = domain.combat.movement_profile
        lifting = abilities.lifting if abilities.ability_resolved?('Strength')
        damage = abilities.melee_damage_percent if abilities.ability_resolved?('Strength')
        health = abilities.health_details if abilities.ability_resolved?('Health')
        agility = abilities.agility_details if abilities.ability_resolved?('Agility')
        speech = abilities.enunciation_details if abilities.ability_resolved?('Enunciation')
        language_limit = domain.life_path.language_profile['language_limit']
        vocabulary = abilities.vocabulary_limit
        math = abilities.math_level
        assembly = abilities.object_assembly
        magic = domain.grimoire.magic_points
        threshold = domain.anatomy.unconscious_threshold
        {
          'sprint' => movement && format_number(movement['sprint'], locale),
          'melee_damage' => damage && "#{format('%+d', damage)}%",
          'clean_and_jerk' => lifting && lifting['clean_and_jerk'], 'bench_press' => lifting && lifting['bench_press'],
          'dead_lift' => lifting && lifting['dead_lift'],
          'health_intoxication' => health && format('%+d', health['intoxication_modifier']),
          'health_immunity' => health && "#{health['illness_immunity_percent']}%",
          'finger_precision' => abilities.ability_resolved?('Hand-Eye Coordination') && abilities.finger_precision&.to_s,
          'brawling_attacks' => agility && agility['brawling_attacks'].to_s, 'stand_seconds' => agility && agility['stand_seconds'],
          'sleep_recovery' => abilities.ability_resolved?('Reaction Speed') && abilities.sleep_recovery,
          'maximum_speech' => speech && speech['maximum_speech'],
          'casting_percent' => speech && (speech['casting_percent'] ? "#{format('%+d', speech['casting_percent'])}%" : I18n.t(locale, 'sheet.casting_unable').strip),
          'language_limit' => language_limit, 'vocabulary' => vocabulary && I18n.t(locale, "vocabulary_limit.#{vocabulary}"),
          'math_level' => math && I18n.t(locale, "math_level.#{math}"),
          'object_assembly' => assembly || (abilities.ability_resolved?('Spatial') && (1..6).cover?(abilities.score('Intelligence', 'Spatial')) && I18n.t(locale, 'sheet.object_assembly_unavailable').strip),
          'rest_hours' => abilities.rest_hours, 'unconscious_lp' => (threshold if threshold&.positive?),
          'magic_points' => magic && magic['maximum']
        }
      end

      def self.format_number(value, locale)
        format('%.2f', value).tr('.', I18n.t(locale, 'meta.decimal_separator'))
      end

      def self.weight_text(value, locale, multiplier: 1)
        return '?' if value.nil?

        format_number(Rational(value.to_s) * multiplier, locale)
      end

      def self.render(character, template:, font:, locale: :en)
        domain = Rules.domain_for(character, validate: true)
        adult = domain.anatomy.adult?
        template_bytes = File.binread(template.to_s)
        template_sha256 = Digest::SHA256.hexdigest(template_bytes)
        if !adult && !SAFE_TEMPLATE_SHA256S.include?(template_sha256)
          raise Fatal::Error.new('errors.pdf_template_unsupported')
        end
        template_layout = template_sha256 == SAFE_TEMPLATE_SHA256_RU ? 'ru' : 'en'

        require 'java'
        java_import 'org.apache.pdfbox.Loader'
        java_import 'org.apache.pdfbox.pdmodel.PDPageContentStream'
        java_import 'org.apache.pdfbox.pdmodel.PDPage'
        java_import 'org.apache.pdfbox.pdmodel.common.PDRectangle'
        java_import 'org.apache.pdfbox.pdmodel.font.PDType0Font'
        java_import 'org.apache.pdfbox.pdmodel.PDDocument'
        java_import 'org.apache.pdfbox.rendering.PDFRenderer'
        java_import 'org.apache.pdfbox.pdmodel.graphics.image.LosslessFactory'
        source = Loader.loadPDF(template_bytes.to_java_bytes)
        document = source
        issues = []
        begin
          raise ArgumentError, 'unexpected sheet page count' unless document.number_of_pages == 11
          document.pages.each do |page|
            box = page.media_box
            raise ArgumentError, 'unexpected sheet page size' unless box.width == 612.0 && box.height == 792.0
          end
          document = sanitized_template(source) unless adult

          typeface = PDType0Font.load(document, java.io.File.new(font.to_s))
          visible_spells(domain).each_with_index do |spell, index|
            statuses = %w[catalog_status discipline_status ability_status advancement_status].map { |key| spell.fetch(key) }
            issues << { 'field' => "spell.#{index}.requirements", 'reason' => 'unmet' }.freeze if statuses.include?('unmet')
            issues << { 'field' => "spell.#{index}.requirements", 'reason' => 'unresolved' }.freeze if (statuses - %w[met unmet]).any?
          end
          fields = entries(character, locale: locale, domain: domain, template_layout: template_layout)
          notes = domain.snapshot.raw_data.fetch('character_details', {})['notes']
          if notes
            extra_page_start = [fields.map { |field| field.fetch('page') }.max || 10, 10].max + 1
            fields += note_fields(notes, typeface, extra_page_start, issues)
          end
          fields_by_page = fields.group_by { |entry| entry.fetch('page') }
          fields_by_page.keys.select { |page| page >= 11 }.sort.each do |page|
            template_page = fields_by_page.fetch(page).first.fetch('template_page')
            template_page == -1 ? document.add_page(PDPage.new(PDRectangle::LETTER)) : document.import_page(document.get_page(template_page))
          end
          fields_by_page.each do |page, fields|
            stream = PDPageContentStream.new(document, document.get_page(page), PDPageContentStream::AppendMode::APPEND, true, true)
            begin
              fields.each { |field| write_field(stream, typeface, field, issues) }
            ensure
              stream.close
            end
          end
          language = I18n.resolve(locale)
          decisions = domain.pending_decisions.map { |decision| Builder::DecisionGuide.label(decision, locale: language) }
          summary = Sheet.render(character, locale: language)
          summary = "#{I18n.t(language, 'ui.creation.title')}\n#{decisions.join("\n")}\n\n#{summary}" unless decisions.empty?
          append_summary(document, typeface, summary, language, issues)
          output = java.io.ByteArrayOutputStream.new
          document.save(output)
          Result.new(pdf: output.to_byte_array.to_a.pack('c*'), issues: issues.freeze)
        ensure
          begin
            document.close
          ensure
            source.close unless source.equal?(document)
          end
        end
      end

      # Use the full-width lines below the notes heading and repeat the original page (p. 840).
      def self.note_fields(notes, typeface, extra_page_start, issues)
        summary_lines(notes, typeface, issues, width: 480, field: 'notes').each_with_index.map do |line, index|
          page_index, row = index.divmod(19)
          field = { 'key' => "notes.#{index}", 'value' => line, 'page' => page_index.zero? ? 3 : extra_page_start + page_index - 1,
                    'x' => 56, 'y' => 317.3 - row * 14.4, 'width' => 480, 'font_size' => 8 }
          field['template_page'] = 3 if page_index.positive?
          field
        end
      end

      def self.sanitized_template(source)
        document = PDDocument.new
        renderer = PDFRenderer.new(source)
        masks = { 0 => [[73.2, 625.3, 197.4, 17.3]], 1 => [[62, 53, 470, 91]],
                  3 => [[53, 355, 488, 47]], 7 => [[54.8, 453.6, 484.4, 26.2]] }
        begin
          11.times do |index|
            image = renderer.renderImageWithDPI(index, 144)
            graphics = image.create_graphics
            begin
              graphics.color = java.awt.Color::WHITE
              masks.fetch(index, []).each { |x, y, width, height| graphics.fill_rect(x * 2, (792 - y - height) * 2, width * 2, height * 2) }
            ensure
              graphics.dispose
            end
            page = PDPage.new(PDRectangle::LETTER)
            document.add_page(page)
            stream = PDPageContentStream.new(document, page)
            begin
              stream.draw_image(LosslessFactory.createFromImage(document, image), 0, 0, 612, 792)
            ensure
              stream.close
              image.flush
            end
          end
          document
        rescue StandardError
          document.close
          raise
        end
      end

      def self.append_summary(document, typeface, sheet, locale, issues)
        summary_lines(sheet, typeface, issues).each_slice(56) do |lines|
          page = PDPage.new(PDRectangle::LETTER)
          document.add_page(page)
          stream = PDPageContentStream.new(document, page, PDPageContentStream::AppendMode::APPEND, true, true)
          begin
            write_field(stream, typeface, { 'key' => 'summary.title', 'value' => I18n.t(locale, 'export.print.details'),
                                            'x' => 42, 'y' => 748, 'width' => 528, 'font_size' => 12 }, issues)
            lines.each_with_index do |line, index|
              next if line.empty?

              write_field(stream, typeface, { 'key' => 'summary.text', 'value' => line, 'x' => 42, 'y' => 724 - index * 11.5,
                                              'width' => 528, 'font_size' => 8 }, issues)
            end
          ensure
            stream.close
          end
        end
      end

      def self.safe_glyph_width(char, typeface, size)
        typeface.get_string_width(char) * size / 1000.0
      rescue StandardError
        nil
      end

      def self.replacement_entry(typeface, size)
        width = safe_glyph_width('?', typeface, size)
        width ? ['?', width] : ['', 0.0]
      end

      def self.sanitize_field_text(text, typeface, field_key, issues)
        normalized = text.to_s.gsub(/\r\n|\r|\n|\t|[[:cntrl:]]/, ' ')
        replacement, = replacement_entry(typeface, 8)
        unsupported = false
        result = +''
        normalized.each_char do |character|
          if safe_glyph_width(character, typeface, 8)
            result << character
          else
            unsupported = true
            result << replacement
          end
        end
        issues << { 'field' => field_key, 'reason' => 'unsupported_character' }.freeze if unsupported
        result
      end

      def self.summary_lines(sheet, typeface, issues, width: 528, field: 'summary.text')
        widths = {}
        fallback = replacement_entry(typeface, 8)
        unsupported = false
        lines = []
        sheet.each_line(chomp: true) do |source|
          sanitized = source.gsub(/[[:cntrl:]]/, ' ')
          line = +''
          line_width = 0.0
          sanitized.each_char do |character|
            entry = widths[character] ||= begin
                                            glyph_width = safe_glyph_width(character, typeface, 8)
                                            if glyph_width
                                              [character, glyph_width]
                                            else
                                              unsupported = true
                                              fallback
                                            end
                                          end
            if line_width + entry[1] > width && !line.empty?
              separator = line.rindex(' ')
              if separator && separator.positive?
                lines << line[0..separator]
                line = +line[(separator + 1)..]
                line_width = line.each_char.sum { |ch| widths.fetch(ch, fallback)[1] }
              else
                lines << line
                line = +''
                line_width = 0.0
              end
              if line_width + entry[1] > width && !line.empty?
                lines << line
                line = +''
                line_width = 0.0
              end
            end
            line << entry[0]
            line_width += entry[1]
          end
          lines << line
        end
        issues << { 'field' => field, 'reason' => 'unsupported_character' }.freeze if unsupported
        lines
      end

      def self.write_field(stream, typeface, field, issues)
        return write_wrapped_field(stream, typeface, field, issues) if field['max_lines']

        text = sanitize_field_text(field.fetch('value'), typeface, field.fetch('key'), issues)
        return if text.empty?

        size = field.fetch('font_size').to_f
        width = safe_glyph_width(text, typeface, size)
        return unless width

        size = (size * field.fetch('width') / width * 100).floor / 100.0 if width > field.fetch('width')
        if size < MIN_FONT_SIZE
          issues << { 'field' => field.fetch('key'), 'reason' => 'overflow' }.freeze
          return
        end
        stream.begin_text
        stream.set_font(typeface, size)
        stream.new_line_at_offset(field.fetch('x'), field.fetch('y'))
        stream.show_text(text)
        stream.end_text
      end

      def self.write_wrapped_field(stream, typeface, field, issues)
        lines = []
        text = sanitize_field_text(field.fetch('value'), typeface, field.fetch('key'), issues)
        return if text.empty?

        size = field.fetch('font_size')
        text.split.each do |word|
          candidate = lines.empty? ? word : "#{lines.last} #{word}"
          candidate_width = safe_glyph_width(candidate, typeface, size)
          word_width = safe_glyph_width(word, typeface, size)
          return unless candidate_width && word_width

          if candidate_width <= field.fetch('width')
            lines.empty? ? lines << candidate : lines[-1] = candidate
          elsif word_width <= field.fetch('width')
            lines << word
          else
            issues << { 'field' => field.fetch('key'), 'reason' => 'overflow' }.freeze
            return
          end
        end
        if lines.length > field.fetch('max_lines')
          issues << { 'field' => field.fetch('key'), 'reason' => 'overflow' }.freeze
          return
        end
        line_height = field.fetch('line_height', 6)
        lines.each_with_index do |line, index|
          write_field(stream, typeface, field.reject { |key, _| key == 'max_lines' || key == 'line_height' }.merge('value' => line, 'y' => field.fetch('y') - index * line_height), issues)
        end
      end

      private_class_method :append_summary, :armor_fields, :body_point_fields, :body_values, :derived_values, :disposition_values, :encumbrance_fields, :feature_value, :format_number, :health_note_fields, :inventory_fields, :language_fields, :language_lists, :life_points_value, :note_fields, :replacement_entry, :safe_glyph_width, :sanitize_field_text, :skill_field, :skill_fields, :skill_values, :special_ability_fields, :spell_fields, :summary_lines, :visible_spells, :weapon_fields, :weight_text, :write_field, :write_wrapped_field
    end
  end
end
