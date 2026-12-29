# frozen_string_literal: true
# pattern: Functional Core
# Reason: Formats the existing sheet and domain values as self-contained, printable HTML.

require 'cgi'
require_relative '../sheet'

module Fatal
  module Export
    module PrintableHTML
      def self.render(character, locale: :en)
        language = I18n.resolve(locale)
        sheet = Sheet.render(character, locale: language)
        domain = Rules.domain_for(character, validate: true)
        title = sheet.lines.first.to_s.strip
        title = I18n.t(language, 'sheet.unnamed') if title.empty?
        tables = [identity_table(domain, language), body_table(domain, language), body_points_table(domain, language), adult_body_table(domain, language), ability_table(domain, language), disposition_table(domain, language), temperament_table(domain, language),
                  skill_table(domain, language), reference_skill_table(domain, language),
                  inventory_table(domain, language), spell_table(domain, language), extended_summary_table(domain, language)].compact.join("\n")
        <<~HTML
          <!DOCTYPE html>
          <html lang="#{escape(language)}">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>#{escape(title)}</title>
            <style>
              @page { size: A4; margin: 12mm; }
              body { margin: 0 auto; max-width: 210mm; padding: 1rem; color: #111; background: #fff; font-family: sans-serif; }
              h1 { font-size: 1.4rem; } h2 { font-size: 1.1rem; margin-top: 1.5rem; }
              table { width: 100%; border-collapse: collapse; table-layout: auto; margin: .5rem 0 1rem; }
              caption { text-align: left; font-weight: bold; margin-bottom: .35rem; }
              th, td { border: 1px solid #666; padding: .3rem; text-align: left; overflow-wrap: anywhere; }
              thead { display: table-header-group; } tr { break-inside: avoid; }
              pre { margin: 0; font: 10pt/1.35 ui-monospace, Consolas, monospace; white-space: pre-wrap; overflow-wrap: anywhere; }
              @media print { body { max-width: none; padding: 0; } }
            </style>
          </head>
          <body><main>
            <h1>#{escape(title)}</h1>
            #{pending_decisions(domain, language)}
            #{tables}
            <h2>#{escape(I18n.t(language, 'export.print.details'))}</h2>
            <pre>#{escape(sheet)}</pre>
          </main></body>
          </html>
        HTML
      end

      # Head and face share a pool pending the choice described in the sheet (pp. 44, 846).
      def self.body_points_table(domain, locale)
        maximum = domain.anatomy.body_parts || {}
        current = Wounds.state(domain.snapshot.raw_data)&.fetch('parts') || {}
        rows = (Vitality::PARTS + ['head_face']).map do |part|
          cells([I18n.t(locale, "body_parts.#{part}"), maximum.fetch(part, '?'), current.fetch(part, '?')], row_header: true)
        end
        table(locale, 'export.print.body_points', %w[export.print.body_part export.print.maximum_points export.print.current_points], rows)
      end

      def self.pending_decisions(domain, locale)
        decisions = domain.pending_decisions
        return '' if decisions.empty?

        entries = decisions.map do |decision|
          "<li>#{escape(Builder::DecisionGuide.label(decision, locale: locale))}</li>"
        end.join
        "<section><h2>#{escape(I18n.t(locale, 'ui.creation.title'))}</h2><ul>#{entries}</ul></section>"
      end

      def self.identity_table(domain, locale)
        details = domain.snapshot.raw_data.fetch('character_details', {})
        occupation = domain.occupation.id
        social_class = domain.life_path.social_class
        category = domain.anatomy.age_category
        rows = [
          ['export.print.character_name', domain.name.empty? ? I18n.t(locale, 'sheet.unnamed') : domain.name],
          ['export.print.player_name', details.fetch('player_name', '?')],
          ['export.print.race', I18n.name(locale, domain.race)],
          ['export.print.gender', I18n.name(locale, domain.gender)],
          ['export.print.occupation_name', occupation ? I18n.t(locale, "occupations.#{occupation}") : '?'],
          ['export.print.homeland', details.fetch('homeland', '?')],
          ['export.print.religion', details.fetch('religion', '?')],
          ['export.print.age', domain.anatomy.age_years || '?'],
          ['export.print.age_category', category ? I18n.t(locale, "sheet.age_categories.#{category}") : '?'],
          ['export.print.social_class', social_class ? I18n.t(locale, "sheet.social_classes.#{social_class}") : '?']
        ]
        pairs_table(locale, 'export.print.identity', rows)
      end

      def self.body_table(domain, locale)
        anatomy = domain.anatomy
        body = anatomy.current_body
        skin = domain.supports?(:appearance) ? I18n.t(locale, "appearance.skin.#{anatomy.skin_color}") : '?'
        rows = [
          ['export.print.height', body ? decimal(body.fetch('height_inches'), locale, 2) : '?'],
          ['export.print.weight', body ? decimal(body.fetch('weight_pounds'), locale, 2) : '?'],
          ['export.print.breadth', anatomy.breadth ? decimal(anatomy.breadth, locale, 2) : '?'],
          ['export.print.bmi', anatomy.bmi ? decimal(anatomy.bmi, locale, 1) : '?'],
          ['export.print.foot_fist', body ? range(body.fetch('foot_inches'), locale) : '?'],
          ['export.print.head', body ? decimal(body.fetch('head_inches'), locale, 2) : '?'],
          ['export.print.handedness', body ? I18n.t(locale, "sheet.hand.#{body.fetch('handedness')}") : '?'],
          ['export.print.tongue', anatomy.tongue_length ? decimal(anatomy.tongue_length, locale, 2) : '?'],
          ['export.print.skin', skin],
          ['export.print.life_points', anatomy.life_points || '?'],
          ['export.print.unconscious', anatomy.unconscious_threshold || '?']
        ]
        pairs_table(locale, 'export.print.body', rows)
      end

      # Optional adult measurements retain unresolved results (pp. 50-54).
      def self.adult_body_table(domain, locale)
        anatomy = domain.anatomy
        return nil unless anatomy.adult?

        sexual = anatomy.sexual_measurements || {}
        chest = anatomy.chest_measurements || {}
        anal = anatomy.anal_measurements || {}
        rows = [
          ['export.print.areola', measurement(chest['areola_inches'], locale)],
          ['export.print.nipple', measurement(chest['nipple_inches'], locale)],
          ['export.print.anal_depth', measurement(anal['depth_inches'], locale)],
          ['export.print.anal_circumference', range(anal['range_inches'], locale)]
        ]
        if domain.gender == 'Male'
          rows.concat([
                        ['export.print.genital_length', measurement(sexual['length_inches'], locale)],
                        ['export.print.genital_circumference', measurement(sexual['circumference_inches'], locale)]
                      ])
        else
          vaginal = anatomy.vaginal_circumference || {}
          cup = anatomy.cup_size || {}
          hymen = anatomy.hymen_resistance || {}
          rows.concat([
                        ['export.print.vaginal_depth', measurement(sexual['depth_inches'], locale)],
                        ['export.print.vaginal_circumference', range(vaginal['range_inches'], locale)],
                        ['export.print.cup', cup['size'] ? I18n.t(locale, "cup_size.#{cup['size']}") : '?'],
                        ['export.print.hymen', hymen['value'] || '?']
                      ])
        end
        pairs_table(locale, 'export.print.adult_body', rows)
      end

      def self.measurement(value, locale)
        value.nil? ? '?' : decimal(value, locale, 2)
      end

      def self.range(values, locale)
        values ? values.map { |value| decimal(value, locale, 2) }.join(' - ') : '?'
      end

      def self.pairs_table(locale, caption, rows)
        entries = rows.map { |key, value| cells([I18n.t(locale, key), value], row_header: true) }
        table(locale, caption, %w[export.print.field export.print.value], entries)
      end

      def self.decimal(value, locale, precision)
        format("%.#{precision}f", value).tr('.', I18n.t(locale, 'meta.decimal_separator'))
      end

      def self.ability_table(domain, locale)
        abilities = domain.abilities
        rows = Rules::ABILITIES.flat_map do |group, names|
          heading = "<tr><th scope=\"rowgroup\" colspan=\"4\">#{escape(I18n.name(locale, group))}</th></tr>"
          [heading] + names.map do |name|
            base = abilities.base_scores.fetch(group).fetch(name)
            adjusted = abilities.ability_resolved?(name) ? abilities.score(group, name) : '?'
            modifier = abilities.skill_modifier(group, name)
            cells([I18n.name(locale, name), base, adjusted, modifier.nil? ? '?' : format('%+d', modifier)], row_header: true)
          end
        end
        table(locale, 'export.print.abilities', %w[export.print.ability export.print.base export.print.adjusted export.print.modifier], rows)
      end

      # Disposition and temperament use saved rolls and current effects (pp. 103, 125, 129).
      def self.disposition_table(domain, locale)
        abilities = domain.abilities
        base = domain.supports?(:disposition) ? abilities.base_disposition : {}
        adjusted = abilities.adjusted_disposition || {}
        profile = abilities.disposition_profile
        rows = %w[Ethicality Morality].map do |name|
          key = name.downcase
          description = profile ? I18n.t(locale, "disposition.#{key}.#{profile.public_send(key)}") : '?'
          cells([I18n.t(locale, "sheet.#{key}"), base.fetch(name, '?'), adjusted.fetch(name, '?'), description], row_header: true)
        end
        table(locale, 'sheet.disposition', %w[export.print.field export.print.base export.print.adjusted export.print.description], rows)
      end

      def self.temperament_table(domain, locale)
        abilities = domain.abilities
        base = abilities.base_temperament
        adjusted = abilities.adjusted_temperament
        rows = Rules::TEMPERAMENTS.map do |name|
          cells([I18n.name(locale, name), base.fetch(name), adjusted[name] || '?'], row_header: true)
        end
        content = table(locale, 'sheet.temperament', %w[export.print.field export.print.base export.print.adjusted], rows)
        ranking = abilities.temperament_ranking
        return "#{content}<p>#{escape(I18n.t(locale, 'sheet.temperament_unresolved'))}</p>" unless ranking

        dominant = ranking['dominant'].map { |name| I18n.name(locale, name) }.join(' / ')
        key = ranking['top_tie'] ? 'sheet.temperament_top_tie' : 'sheet.temperament_dominant'
        notes = [I18n.t(locale, key, value: dominant)]
        unless ranking['top_tie']
          secondary = ranking['secondary'].map { |name| I18n.name(locale, name) }.join(' / ')
          key = ranking['secondary'].length > 1 ? 'sheet.temperament_secondary_tie' : 'sheet.temperament_secondary'
          notes << I18n.t(locale, key, value: secondary)
        end
        content + notes.map { |note| "<p>#{escape(note)}</p>" }.join
      end

      def self.skill_table(domain, locale)
        entries = domain.skills.build_invested_entries(locale: locale)
        return nil if entries.empty?

        rows = entries.map do |entry|
          values = Sheet.skill_entry_values(entry, domain.snapshot.raw_data, locale: locale)
          cells(values.values_at(:name, :points, :racial, :occupational, :modifier), row_header: true)
        end
        table(locale, 'export.print.skills', %w[export.print.skill export.print.points export.print.racial export.print.occupation export.print.modifier], rows)
      end

      def self.reference_skill_table(domain, locale)
        definitions = domain.skills.unlisted_definitions
        return nil if definitions.empty?

        rows = definitions.map do |id, definition|
          values = Sheet.unlisted_skill_values(id, definition, domain.snapshot.raw_data, locale: locale)
          cells(values.values_at(:name, :related, :base, :curve, :specialty), row_header: true)
        end
        table(locale, 'export.print.reference_skills', %w[export.print.skill export.print.related export.print.modifier export.print.curve export.print.specialty], rows)
      end

      def self.inventory_table(domain, locale)
        wealth = domain.wealth
        return nil unless wealth.has_inventory?

        rows = wealth.items.map do |item|
          weight = item['weight'].nil? ? nil : Rational(item['weight'].to_s)
          quantity = item.fetch('quantity')
          price = item.key?('price_sp') ? decimal(item['price_sp'], locale, 2) : '?'
          equipped = I18n.t(locale, "ui.attack_check.#{item['equipped'] ? 'yes' : 'no'}")
          purchased = I18n.t(locale, "ui.attack_check.#{item['purchased'] ? 'yes' : 'no'}")
          cells([Inventory.display_name(item, locale: locale), quantity, weight ? decimal(weight, locale, 2) : '?',
                 weight ? decimal(weight * quantity, locale, 2) : '?', price, equipped, purchased], row_header: true)
        end
        items = table(locale, 'export.print.inventory', %w[export.print.item export.print.quantity export.print.unit_weight export.print.total_weight export.print.unit_price export.print.equipped export.print.purchased], rows)
        has_nil_weight = wealth.items.any? { |item| item['weight'].nil? }
        inv_weight = has_nil_weight ? nil : wealth.inventory_weight
        carried_weight = has_nil_weight && !domain.snapshot.raw_data.key?('carried_weight') ? nil : wealth.carried_weight
        totals = [
          ['export.print.inventory_weight', measurement(inv_weight, locale)],
          ['export.print.carried_weight', measurement(carried_weight, locale)],
          ['export.print.purchases', measurement(wealth.purchase_cost_sp, locale)],
          ['export.print.balance', measurement(wealth.remaining_funds_sp, locale)]
        ]
        items + pairs_table(locale, 'export.print.inventory_totals', totals)
      end

      def self.spell_table(domain, locale)
        catalog_by_name = SpellBook.catalog.to_h { |entry| [entry['name'].downcase, entry] }
        spells = domain.grimoire.known_spells.reject do |spell|
          source = catalog_by_name[spell.fetch('name').downcase]
          source && (source['out_of_scope'] || (!domain.adult? && source['adult']))
        end
        return nil if spells.empty?

        rows = spells.map do |spell|
          review = I18n.t(locale, 'export.print.spell_review',
                          discipline: I18n.t(locale, "sheet.requirement_status.#{spell.fetch('discipline_status')}"),
                          abilities: I18n.t(locale, "sheet.requirement_status.#{spell.fetch('ability_status')}"),
                          advancement: I18n.t(locale, "sheet.requirement_status.#{spell.fetch('advancement_status')}"),
                          catalog: I18n.t(locale, "sheet.spell_catalog_status.#{spell.fetch('catalog_status')}"))
          cells([SpellBook.display_name(spell.fetch('name'), locale: locale), I18n.t(locale, "magic.disciplines.#{spell.fetch('discipline')}"),
                 spell.fetch('level'), spell.fetch('training_points'), review], row_header: true)
        end
        table(locale, 'export.print.spells', %w[export.print.spell export.print.discipline export.print.level export.print.points export.print.spell_checks], rows)
      end

      def self.extended_summary_table(domain, locale)
        raw = domain.snapshot.raw_data
        pairs = []
        if raw['purse'].is_a?(Hash)
          purse_txt = Currency::COINS.map { |d| "#{raw['purse'].fetch(d, 0)} #{I18n.t(locale, "export.print.coins.#{d}")}" }.join(', ')
          pairs << ['export.print.purse', purse_txt]
        end
        if raw['advancement'].is_a?(Hash)
          adv = raw['advancement']
          pairs << ['export.print.advancement', I18n.t(locale, 'export.print.advancement_summary',
                                                       level: adv.fetch('level', 1),
                                                       ap: adv.fetch('ap', 0),
                                                       sp: adv.fetch('unspent_sp', 0))]
        end
        phobia_names = format_phobias(raw['phobias'], domain.adult?, locale)
        pairs << ['export.print.phobias', phobia_names.join(', ')] unless phobia_names.empty?
        if raw['diseases'].is_a?(Array) && !raw['diseases'].empty?
          diseases = raw['diseases'].filter_map { |d| format_disease(d, locale) }
          pairs << ['export.print.diseases', diseases.join(', ')] unless diseases.empty?
        end
        if raw['magical_items'].is_a?(Array) && !raw['magical_items'].empty?
          items = raw['magical_items'].filter_map { |m| format_magical_item(m, locale) }
          pairs << ['export.print.magical_items', items.join(', ')] unless items.empty?
        end
        return nil if pairs.empty?

        pairs_table(locale, 'export.print.extended_summary', pairs)
      end

      # Traverses Appendix 4 primary + extras shape and enforces out_of_scope/adult gates (pp. 887-896).
      def self.format_phobias(entries, adult, locale)
        return [] unless entries.is_a?(Array)

        entries.flat_map do |entry|
          items = entry.is_a?(Hash) && entry.key?('primary') ? [entry['primary'], *Array(entry['extras'])].compact : [entry]
          items.filter_map do |item|
            id = item.is_a?(Hash) ? item['id'] : item.to_s
            next if id.nil? || id.to_s.empty?

            spec = Phobias.catalog[id.to_s]
            next if spec && (spec['out_of_scope'] || (!adult && spec['adult']))

            fallback = spec ? spec.fetch('name') : ((item.is_a?(Hash) && item['name']) || id.to_s)
            localized_or_fallback(locale, "phobias.#{id}", fallback)
          end
        end
      end

      def self.format_disease(entry, locale)
        id = entry.is_a?(Hash) ? (entry['id'] || entry['name']) : entry.to_s
        return nil if id.nil? || id.to_s.empty?

        fallback = entry.is_a?(Hash) ? (entry['name'] || id.to_s) : id.to_s
        localized_or_fallback(locale, "diseases.#{id}", fallback)
      end

      def self.format_magical_item(entry, locale)
        raw_name = entry.is_a?(Hash) ? (entry['name'] || entry['id']) : entry.to_s
        return nil if raw_name.nil? || raw_name.to_s.empty?

        id = (entry.is_a?(Hash) && entry['id']) || raw_name.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
        localized_or_fallback(locale, "magical_items.#{id}", raw_name.to_s)
      end

      def self.localized_or_fallback(locale, key, fallback)
        translated = I18n.t(locale, key)
        translated == key ? fallback : translated
      end

      def self.table(locale, caption, headers, rows)
        titles = headers.map { |key| "<th scope=\"col\">#{escape(I18n.t(locale, key))}</th>" }.join
        "<table><caption>#{escape(I18n.t(locale, caption))}</caption><thead><tr>#{titles}</tr></thead><tbody>#{rows.join}</tbody></table>"
      end

      def self.cells(values, row_header: false)
        content = values.each_with_index.map do |value, index|
          index.zero? && row_header ? "<th scope=\"row\">#{escape(value)}</th>" : "<td>#{escape(value)}</td>"
        end.join
        "<tr>#{content}</tr>"
      end

      def self.escape(value)
        CGI.escapeHTML(value.to_s)
      end

      private_class_method :pending_decisions, :identity_table, :body_table, :body_points_table, :adult_body_table, :measurement, :range, :pairs_table, :decimal, :ability_table, :disposition_table, :temperament_table, :skill_table,
                           :reference_skill_table, :inventory_table, :spell_table, :extended_summary_table, :format_phobias, :format_disease, :format_magical_item, :localized_or_fallback, :table, :cells, :escape
    end
  end
end
