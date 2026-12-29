# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Preserves Fatal::Sheet.render (pure) alongside Fatal::Sheet.read/write (file I/O) public contract for existing callers and tests.

require 'json'
require 'tempfile'
require_relative 'rules'
require_relative 'core/i18n'

module Fatal
  module Sheet
    def self.render(character, locale: :en, rule_settings: nil)
      domain = Rules.domain_for(character, validate: true, rule_settings: rule_settings)
      raw = domain.snapshot.raw_data
      t = ->(key) { I18n.t(locale, key) }
      translate = ->(name) { I18n.name(locale, name) }
      decimal = ->(value, precision) { format("%.#{precision}f", value).tr('.', t.call('meta.decimal_separator')) }
      name = domain.name.empty? ? t.call('sheet.unnamed') : domain.name
      lines = [I18n.t(locale, 'sheet.title', name: name), I18n.t(locale, 'sheet.identity', race: translate.call(domain.race), gender: translate.call(domain.gender)), '', t.call('sheet.notice'), '']
      default_settings = Core::RuleSettings.default.to_h
      non_default_settings = domain.rule_settings.to_h.reject { |key, value| default_settings[key] == value }
      unless non_default_settings.empty?
        overrides = non_default_settings.map { |key, value| "#{key}=#{value}" }.join(', ')
        lines << I18n.t(locale, 'sheet.rule_settings_note', overrides: overrides)
        lines << ''
      end
      lines << I18n.t(locale, 'sheet.race_roll', value: raw['race_roll']) if raw.key?('race_roll')
      lines << I18n.t(locale, 'sheet.gender_roll', value: raw['gender_roll']) if raw.key?('gender_roll')
      if domain.name.empty? && raw['gender'] == 'Female' && raw['race'].start_with?('Ogre')
        lines << t.call('sheet.ogre_female_name_unavailable')
      end
      raw.fetch('name_roll_history', []).each do |entry|
        pending_key = if entry.key?('candidates')
                        entry['candidates'].empty? ? 'sheet.elf_name_gap' : 'sheet.elf_name_conflict'
                      else
                        entry.key?('surname_candidates') ? 'sheet.name_conflict' : 'sheet.name_reroll'
                      end
        result = entry['result'] || t.call(pending_key)
        lines << I18n.t(locale, 'sheet.name_roll', race: translate.call(entry['race']), gender: translate.call(entry['gender']), roll: entry.key?('rolls') ? entry['rolls'].join(', ') : entry['roll'], result: result)
        if entry['candidates'] && !entry['candidates'].empty? && entry['result'].nil?
          lines << I18n.t(locale, 'sheet.elf_name_candidates', value: entry['candidates'].join(', '))
        end
        if entry['surname_candidates'] && entry['result'].nil?
          lines << I18n.t(locale, 'sheet.name_candidates', value: entry['surname_candidates'].join(', '))
        end
      end
      raw.fetch('character_details', {}).each do |key, value|
        lines << I18n.t(locale, "sheet.character_details.#{key}", value: value)
      end
      if (clock = raw['game_time'])
        lines << I18n.t(locale, 'sheet.game_time', days: clock['elapsed_days'])
        pending = clock['entries'].count { |entry| entry['status'] == 'unresolved' }
        lines << I18n.t(locale, 'sheet.game_time_unresolved', count: pending) if pending.positive?
        lines << ''
      end
      raw.fetch('initiative_checks', []).each do |entry|
        result = Initiative.result(raw, entry)
        number = ->(value) { value.nil? ? '?' : (value.denominator == 1 ? value.to_i : decimal.call(value, 2)) }
        lines << I18n.t(locale, 'sheet.initiative_entry', mode: t.call("ui.initiative.mode.#{entry['mode']}"), roll: entry['roll'], total: number.call(result['total']))
        if entry['weapon_id'] && entry['attack_kind'] == 'missile'
          lines << I18n.t(locale, 'sheet.initiative_weapon', value: t.call("equipment.#{entry['weapon_id']}"))
        end
        if entry['melee_weapon_id']
          lines << I18n.t(locale, 'sheet.melee_weapon', value: t.call("equipment.weapon_#{entry['melee_weapon_id']}"))
        end
        if (melee = Initiative.melee_result(domain, entry))
          lines << I18n.t(locale, 'sheet.melee_delivery', status: t.call("sheet.melee_status.#{melee.status}"), delivery: number.call(melee.delivery), attack: number.call(melee.attack_penalty))
          lines << t.call('sheet.melee_reach_penalty_unknown') if melee.reach_penalty_unknown
        end
        if entry['mode'] == 'individual'
          lines << I18n.t(locale, 'sheet.initiative_breakdown', reaction: number.call(result['reaction']), breadth: number.call(result['breadth']), reach: number.call(result['reach']), delivery: number.call(result['delivery']), movement: number.call(result['movement']))
        end
      end
      if domain.supports?(:piety)
        piety = domain.life_path.piety
        if piety['value']
          lines << I18n.t(locale, 'sheet.piety', value: decimal.call(piety['value'], 2))
        else
          reasons = piety['unknown'].map { |reason| t.call("sheet.piety_unknown.#{reason}") }.join(', ')
          lines << I18n.t(locale, 'sheet.piety_unresolved', reasons: reasons)
        end
        lines << ''
      end
      if domain.supports?(:social)
        social = domain.life_path.social_data
        lines << t.call('sheet.social').upcase
        lines << I18n.t(locale, 'sheet.birthday', month: social['birthday_month'], day: social['birthday_day'], year: domain.life_path.birthday_year_ky)
        lines << I18n.t(locale, 'sheet.birth_status', value: t.call("sheet.birth_statuses.#{social['birth_status']}"))
        if domain.life_path.social_row
          lines << I18n.t(locale, 'sheet.social_class', value: t.call("sheet.social_classes.#{domain.life_path.social_class}"))
          lines << I18n.t(locale, 'sheet.starting_funds', value: domain.life_path.starting_funds_sp)
          coin_weights = domain.life_path.starting_coin_weights
          lines << I18n.t(locale, 'sheet.starting_coin_weight', ounce: decimal.call(coin_weights['ounce_rule'], 4), pound: decimal.call(coin_weights['pound_rule'], 4))
          lines << I18n.t(locale, 'sheet.education', value: t.call(domain.life_path.literate? ? 'sheet.literate' : 'sheet.illiterate'))
          lines << I18n.t(locale, 'sheet.birthplace', value: t.call("sheet.birthplaces.#{domain.life_path.birthplace}"))
        else
          lines << t.call('sheet.no_social_table')
        end
        lines << I18n.t(locale, 'sheet.siblings', brothers: social['brothers'], sisters: social['sisters'])
        lines << I18n.t(locale, 'sheet.birth_rank', rank: social['birth_rank'], total: social['brothers'] + social['sisters'] + 1)
        marital = domain.life_path.marital_status
        if marital['status'] == 'resolved'
          lines << I18n.t(locale, 'sheet.marital_status', value: t.call("marital_status.#{marital.fetch('value')}"), roll: marital.fetch('roll'))
          lines << t.call('sheet.marital_status_age_conflict') if marital['age_conflict']
        else
          lines << t.call("sheet.marital_status_#{marital.fetch('status')}")
        end
        lines << ''
      end
      if domain.supports?(:occupation)
        occ = domain.occupation
        result = occ.result
        describe_occupation = lambda do |item|
          case item['status']
          when 'selected'
            !domain.adult? && OccupationProfiles.adult?(item['id']) ? t.call('sheet.occupation_status.no_eligible') : t.call("occupations.#{item['id']}")
          when 'ambiguous'
            options = domain.adult? ? item.fetch('options') : item.fetch('options').reject { |id| OccupationProfiles.adult?(id) }
            if options.empty?
              t.call('sheet.occupation_status.no_eligible')
            else
              names = options.map { |id| t.call("occupations.#{id}") }.join(' / ')
              I18n.t(locale, 'sheet.occupation_ambiguous', roll: item['roll'], names: names)
            end
          else
            t.call("sheet.occupation_status.#{item['status']}")
          end
        end
        description = describe_occupation.call(result)
        lines << I18n.t(locale, 'sheet.occupation', value: description)
        if occ.overridden?
          lines << I18n.t(locale, 'sheet.occupation_overridden', value: describe_occupation.call(occ.rule_result))
        end
        if occ.racial_roll
          racial_id = occ.racial_id
          if domain.adult? || !OccupationProfiles.adult?(racial_id)
            lines << I18n.t(locale, 'sheet.racial_occupation', roll: occ.racial_roll, value: t.call("occupations.#{racial_id}"))
          end
          social_occ = occ.social_result
          lines << I18n.t(locale, 'sheet.social_occupation', value: describe_occupation.call(social_occ))
          lines << t.call('sheet.racial_occupation_conflict') if occ.racial_conflict?
          lines << I18n.t(locale, 'sheet.occupation_source', value: t.call("ui.occupation_source.#{occ.source}"))
        end
        years = occ.experience_years
        if occ.id == 'druid'
          lines << I18n.t(locale, 'sheet.druid_training_age', age: occ.work_start_age)
          lines << t.call('sheet.druid_training_incomplete') if years&.negative?
          lines << t.call('sheet.druid_skill_limits')
        end
        if domain.grimoire.priest?
          effect = domain.grimoire.priest_piety_effect
          lines << (effect ? I18n.t(locale, 'sheet.priest_piety_effect', value: format('%+d', effect)) : t.call('sheet.priest_piety_unknown'))
        end
        if occ.estimated_level
          lines << I18n.t(locale, 'sheet.occupation_estimate', years: years, level: occ.estimated_level)
        end
        if occ.id && (domain.adult? || !OccupationProfiles.adult?(occ.id))
          lines.concat(occupation_requirement_lines(raw, id: occ.id, locale: locale))
        end
        magic = domain.grimoire.magic_points
        lines << t.call('sheet.hierophant_magic_conditional') if %w[hierophant chancellor].include?(occ.id)
        if magic&.empty?
          lines << t.call('sheet.magic_points_pending')
        elsif magic
          lines << I18n.t(locale, 'sheet.magic_points', level: magic['level'], maximum: magic['maximum'], awake: magic['awake'], asleep: magic['asleep'])
        end
        sorcery = domain.grimoire.sorcery
        if sorcery&.empty?
          lines << t.call('sheet.sorcery_pending')
        elsif sorcery
          disciplines = sorcery['disciplines'].map { |id| t.call("magic.disciplines.#{id}") }.join(', ')
          lines << I18n.t(locale, 'sheet.sorcery', disciplines: disciplines, count: sorcery['known_spells'])
        end
        druid = domain.grimoire.druid_magic
        if druid&.empty?
          lines << t.call('sheet.druid_magic_pending')
        elsif druid
          disciplines = druid['disciplines'].map { |id| t.call("magic.disciplines.#{id}") }.join(', ')
          lines << I18n.t(locale, 'sheet.druid_magic', disciplines: disciplines, count: druid['known_spells'])
          lines << I18n.t(locale, 'sheet.druid_spells_recorded', count: SpellBook.entries(raw).length)
          lines << t.call('sheet.druid_discipline_conflict')
        end
        priest_advancement = domain.grimoire.priest_advancement
        if priest_advancement&.empty?
          lines << t.call('sheet.priest_advancement_pending')
        elsif priest_advancement
          lines << I18n.t(locale, 'sheet.priest_advancement', level: priest_advancement['level'])
          priest_advancement['attempts'].each do |attempt|
            lines << I18n.t(locale, 'sheet.wizard_advancement_attempt', occupation: attempt['occupation_level'], spell: attempt['spell_level'], roll: attempt['roll'], chance: attempt['chance'])
          end
          lines << t.call('sheet.wizard_advancement_beyond_table') if priest_advancement['beyond_table']
        end
        mage = domain.grimoire.mage_magic
        if mage&.empty?
          lines << t.call('sheet.mage_magic_pending')
        elsif mage
          disciplines = mage['disciplines'].map { |id| t.call("magic.disciplines.#{id}") }.join(', ')
          lines << I18n.t(locale, 'sheet.mage_magic', disciplines: disciplines, count: mage['known_spells'])
          lines << I18n.t(locale, 'sheet.mage_spells_recorded', count: SpellBook.entries(raw).length)
          lines << t.call('sheet.mage_spells_current_intelligence') if mage['intelligence_based']
          if mage['specialty']
            lines << I18n.t(locale, 'sheet.mage_specialty', discipline: t.call("magic.disciplines.#{mage['specialty']}"))
            lines << t.call('sheet.mage_specialty_conflict')
          end
          learning = domain.grimoire.mage_learning_chances
          if learning['status'] == 'known'
            lines << I18n.t(locale, 'sheet.mage_learning_heading', intelligence: learning['intelligence'], modifier: format('%+d', learning['modifier']))
            learning['chances'].each do |entry|
              lines << I18n.t(locale, 'sheet.mage_learning_chance', level: entry['spell_level'], base: entry['base'], chance: entry['chance'])
              if entry['with_bonus']
                lines << I18n.t(locale, 'sheet.mage_learning_bonus', chance: entry['with_bonus'])
              end
            end
          else
            lines << t.call("sheet.mage_learning_#{learning['status']}")
          end
        end
        advancement = domain.grimoire.wizard_advancement
        if advancement&.empty?
          lines << t.call('sheet.wizard_advancement_pending')
        elsif advancement
          lines << I18n.t(locale, 'sheet.wizard_advancement', level: advancement['level'])
          advancement['attempts'].each do |attempt|
            lines << I18n.t(locale, 'sheet.wizard_advancement_attempt', occupation: attempt['occupation_level'], spell: attempt['spell_level'], roll: attempt['roll'], chance: attempt['chance'])
          end
          if (alternative = advancement['with_bonus'])
            lines << I18n.t(locale, 'sheet.wizard_advancement_bonus', level: alternative['level'])
            alternative['attempts'].each do |attempt|
              lines << I18n.t(locale, 'sheet.wizard_advancement_attempt', occupation: attempt['occupation_level'], spell: attempt['spell_level'], roll: attempt['roll'], chance: attempt['chance'])
            end
          end
          lines << t.call('sheet.wizard_advancement_beyond_table') if advancement['beyond_table'] || advancement.dig('with_bonus', 'beyond_table')
        end
        spell_requirements = domain.grimoire.spell_requirements
        if spell_requirements
          heading = domain.grimoire.priest? ? 'sheet.priest_spell_requirements_heading' : 'sheet.spell_requirements_heading'
          lines << t.call(heading)
          spell_requirements.each do |level|
            details = level['requirements'].map do |requirement|
              I18n.t(locale, 'sheet.spell_ability', ability: translate.call(requirement['ability']), current: requirement['current'] || '?', minimum: requirement['minimum'])
            end.join(', ')
            lines << I18n.t(locale, 'sheet.spell_requirement_level', level: level['level'], details: details, status: t.call("sheet.requirement_status.#{level['status']}"))
          end
        end
        hidden_spells = if domain.adult?
                          nil
                        else
                          SpellBook.catalog.each_with_object({}) do |item, map|
                            map[item['name'].to_s.downcase.gsub(/\s+/, ' ').strip] = true if item['adult'] || item['out_of_scope']
                          end
                        end
        known_spells = domain.grimoire.known_spells
        known_spells = known_spells.reject { |spell| hidden_spells[spell['name'].to_s.downcase.gsub(/\s+/, ' ').strip] } if hidden_spells
        unless known_spells.empty?
          lines << t.call('sheet.known_spells_manual')
          lines << t.call('sheet.hierophant_spells_unverified') if %w[hierophant chancellor].include?(occ.id)
          known_spells.each do |spell|
            lines << I18n.t(locale, 'sheet.known_spell', name: SpellBook.display_name(spell['name'], locale: locale), discipline: t.call("magic.disciplines.#{spell['discipline']}"), level: spell['level'], discipline_status: t.call("sheet.requirement_status.#{spell['discipline_status']}"), ability_status: t.call("sheet.requirement_status.#{spell['ability_status']}"), advancement_status: t.call("sheet.requirement_status.#{spell['advancement_status']}"), catalog_status: t.call("sheet.spell_catalog_status.#{spell['catalog_status']}"), points: spell['training_points'])
            if ChaosRequirements::CASTERS.include?(occ.id)
              components = ChaosRequirements.for_spell(raw, spell)
              if components
                chant = components['chant'].nil? ? t.call('sheet.chaos_none') : components['chant']
                ingredients = components['ingredients'].empty? ? t.call('sheet.chaos_none') : components['ingredients'].join(', ')
                lines << I18n.t(locale, 'sheet.chaos_components', chant: chant, ingredients: ingredients, ritual: t.call("sheet.chaos_ritual.#{components['ritual']}"))
                components['ingredients'].each_with_index do |number, index|
                  ingredient = ChaosRequirements.ingredient(number)
                  next unless ingredient

                  if domain.adult?
                    lines << I18n.t(locale, 'sheet.chaos_ingredient', number: number, page: ingredient['page'], description: ingredient['description'])
                    details = components['ingredient_details']
                    if details
                      details[index].each do |roll|
                        lines << I18n.t(locale, 'sheet.chaos_ingredient_roll', dice: roll['dice'], sides: roll['sides'], rolls: roll['rolls'].join(' + '), total: roll['rolls'].sum)
                      end
                    elsif ingredient['description'].match?(/\b\d+\s*d\s*\d+\b/i)
                      lines << t.call('sheet.chaos_ingredient_roll_pending')
                    end
                  else
                    lines << I18n.t(locale, 'sheet.chaos_ingredient_reference', number: number, page: ingredient['page'])
                  end
                end
              else
                lines << t.call('sheet.chaos_components_pending')
              end
            end
            if (conflict = spell['source_conflict'])
              lines << I18n.t(locale, 'sheet.spell_source_conflict', page: conflict['page'], level: conflict['level'], discipline: t.call("magic.disciplines.#{conflict['discipline']}"), index_page: conflict['index_page'], index_level: conflict['index_level'], index_discipline: t.call("magic.disciplines.#{conflict['index_discipline']}"))
              if conflict['magic'] && conflict['index_magic']
                lines << I18n.t(locale, 'sheet.spell_magic_conflict', page: conflict['page'], magic: t.call("magic.types.#{conflict['magic']}"), index_page: conflict['index_page'], index_magic: t.call("magic.types.#{conflict['index_magic']}"))
              end
            end
          end
        end
        learning_history = domain.grimoire.mage_learning_history
        learning_history = learning_history.reject { |attempt| hidden_spells[attempt['name'].to_s.downcase.gsub(/\s+/, ' ').strip] } if hidden_spells
        if learning_history.any?
          lines << t.call('sheet.mage_learning_history')
          learning_history.each do |attempt|
            status = attempt['roll'] <= attempt['chance'] ? 'success' : 'failure'
            lines << I18n.t(locale, 'sheet.mage_learning_attempt', name: SpellBook.display_name(attempt['name'], locale: locale), level: attempt['level'], occupation: attempt['occupational_level'], intelligence: attempt['intelligence'], roll: attempt['roll'], chance: attempt['chance'], status: t.call("sheet.mage_learning_status.#{status}"), learning_bonus: t.call("sheet.mage_learning_bonus_choice.#{attempt['learning_bonus']}"), advancement_bonus: t.call("sheet.mage_learning_bonus_choice.#{attempt['advancement_bonus']}"))
          end
        end
        lines << t.call('sheet.occupation_limits')
        lines << t.call('sheet.occupation_skills_pending') if occ.id && !occ.skills_complete?
        lines << ''
      end
      measurements = domain.anatomy.sexual_measurements
      if measurements
        status = measurements.fetch('status')
        if domain.gender == 'Male' && (measurements['length_inches'] || measurements['circumference_inches'])
          length = measurements['length_inches'] ? decimal.call(measurements['length_inches'], 2) : '?'
          circumference = measurements['circumference_inches'] ? decimal.call(measurements['circumference_inches'], 2) : '?'
          lines << I18n.t(locale, 'sheet.manhood_measurements', length: length, circumference: circumference, length_roll: measurements.fetch('length_roll'), circumference_roll: measurements.fetch('circumference_roll'))
          lines << t.call("sheet.sexual_measurements_#{status}") unless status == 'resolved'
        elsif status == 'resolved'
          lines << I18n.t(locale, 'sheet.vaginal_depth', value: decimal.call(measurements.fetch('depth_inches'), 2))
        else
          lines << t.call("sheet.sexual_measurements_#{status}")
        end
      end
      chest = domain.anatomy.chest_measurements
      if chest
        if chest['status'] == 'missing_roll'
          lines << t.call('sheet.chest_measurements_missing_roll')
        else
          areola = chest['areola_inches'] ? decimal.call(chest['areola_inches'], 2) : '?'
          nipple = chest['nipple_inches'] ? decimal.call(chest['nipple_inches'], 2) : '?'
          lines << I18n.t(locale, 'sheet.chest_measurements', areola: areola, nipple: nipple, hue: t.call("chest.hue.#{chest.fetch('hue')}"), inversion: t.call("chest.inversion.#{chest.fetch('inversion')}"))
          lines << t.call('sheet.chest_measurements_outside_table') if chest['status'] == 'outside_table'
        end
        lines << t.call('sheet.chest_modifier_unknown') if chest['attractiveness_modifier'].nil?
      end
      hymen = domain.anatomy.hymen_resistance
      if hymen
        if hymen['status'] == 'resolved'
          lines << I18n.t(locale, 'sheet.hymen_resistance', value: hymen.fetch('value'))
          lines << t.call('sheet.hymen_absent_at_birth') if hymen['absent_at_birth']
        else
          lines << t.call('sheet.hymen_resistance_missing_roll')
        end
      end
      anal = domain.anatomy.anal_measurements
      if anal
        status = anal.fetch('status')
        lines << I18n.t(locale, 'sheet.anal_depth', value: decimal.call(anal.fetch('depth_inches'), 2)) if anal['depth_inches']
        if status == 'resolved'
          low, high = anal.fetch('range_inches')
          lines << I18n.t(locale, 'sheet.anal_circumference', low: low, high: high, roll: anal.fetch('roll'), adjusted: anal.fetch('adjusted'))
        elsif status == 'missing_roll'
          lines << t.call('sheet.anal_measurements_missing_roll')
        elsif status == 'missing_factors'
          lines << I18n.t(locale, 'sheet.anal_measurements_missing_factors', roll: anal.fetch('roll'))
        else
          lines << I18n.t(locale, 'sheet.anal_measurements_outside_table', roll: anal.fetch('roll'), adjusted: anal.fetch('adjusted'))
        end
      end
      vaginal = domain.anatomy.vaginal_circumference
      if vaginal
        status = vaginal.fetch('status')
        if status == 'resolved'
          low, high = vaginal.fetch('range_inches')
          lines << I18n.t(locale, 'sheet.vaginal_circumference_result', low: low, high: high, roll: vaginal.fetch('roll'), adjusted: vaginal.fetch('adjusted'))
        elsif status == 'missing_roll'
          lines << t.call('sheet.vaginal_circumference_missing_roll')
        elsif status == 'missing_factors'
          lines << I18n.t(locale, 'sheet.vaginal_circumference_missing_factors', roll: vaginal.fetch('roll'))
        else
          lines << I18n.t(locale, "sheet.vaginal_circumference_#{status}", roll: vaginal.fetch('roll'), adjusted: vaginal.fetch('adjusted'))
        end
      end
      cup = domain.anatomy.cup_size
      if cup
        status = cup.fetch('status')
        if status == 'resolved'
          lines << I18n.t(locale, 'sheet.cup_size_result', size: t.call("cup_size.#{cup.fetch('size')}"), roll: cup.fetch('roll'), adjusted: cup.fetch('adjusted'), modifier: format('%+d', cup.fetch('attractiveness_modifier')))
        elsif status == 'missing_roll'
          lines << t.call('sheet.cup_size_missing_roll')
        elsif status == 'missing_factors'
          lines << I18n.t(locale, 'sheet.cup_size_missing_factors', roll: cup.fetch('roll'))
        else
          lines << I18n.t(locale, "sheet.cup_size_#{status}", roll: cup.fetch('roll'), adjusted: cup.fetch('adjusted'))
        end
        lines << t.call('sheet.cup_size_modifier_unknown') unless status == 'resolved'
      end
      sexuality = domain.life_path.sexuality
      if sexuality
        status = sexuality.fetch('status')
        if status == 'resolved'
          lines << I18n.t(locale, 'sheet.sexuality_result', value: t.call("sexuality.#{sexuality.fetch('value')}"), roll: sexuality.fetch('roll'), adjusted: sexuality.fetch('adjusted'))
        elsif status == 'missing_roll'
          lines << t.call('sheet.sexuality_missing_roll')
        elsif status == 'missing_cup_size'
          lines << I18n.t(locale, 'sheet.sexuality_missing_cup_size', roll: sexuality.fetch('roll'))
        else
          lines << I18n.t(locale, "sheet.sexuality_#{status}", roll: sexuality.fetch('roll'), adjusted: sexuality.fetch('adjusted'))
        end
        lines << ''
      end
      debauchery = domain.life_path.debauchery
      if debauchery
        case debauchery.fetch('status')
        when 'resolved'
          lines << I18n.t(locale, 'sheet.debauchery_result', score: debauchery.fetch('score'), roll: debauchery.fetch('roll'), state: t.call("debauchery.state.#{debauchery.fetch('state')}"), band: t.call("debauchery.band.#{debauchery.fetch('band')}"))
        when 'missing_roll'
          lines << t.call('sheet.debauchery_missing_roll')
        else
          lines << I18n.t(locale, "sheet.debauchery_#{debauchery.fetch('status')}", roll: debauchery.fetch('roll'))
        end
        lines << ''
      end
      illnesses = domain.life_path.mental_illnesses
      if illnesses && !illnesses.empty?
        lines << t.call('sheet.mental_illnesses')
        illnesses.each_with_index do |episode, episode_index|
          episode['items'].each_with_index do |item, item_index|
            lines << I18n.t(locale, 'sheet.mental_illness_entry', name: t.call("mental_illness.#{item.fetch('id')}"), roll: item.fetch('roll'))
            lines << t.call('sheet.mental_illness_gender_conflict') if item['status'] == 'gender_conflict'
            if item['id'] == 'anorexia_nervosa'
              entry = domain.snapshot.raw_data.fetch('mental_anorexia_rolls', []).find { |value| value['episode'] == episode_index && value['item'] == item_index }
              if !entry
                lines << t.call('sheet.anorexia_risk_pending')
              elsif entry['weeks']
                lines << I18n.t(locale, 'sheet.anorexia_risk_fatal', risk: entry['risk'], weeks: entry['weeks'])
              else
                lines << I18n.t(locale, 'sheet.anorexia_risk_nonfatal', risk: entry['risk'])
              end
            end
          end
          lines << I18n.t(locale, 'sheet.mental_illness_pending', count: episode['pending']) if episode['pending'].positive?
        end
        lines << t.call('sheet.mental_illness_effects_pending')
        lines << ''
      end
      phobia_entries = raw['phobias']
      if phobia_entries.is_a?(Array) && !phobia_entries.empty?
        phobia_lines = []
        phobia_entries.each do |entry|
          primary = entry['primary']
          primary_spec = primary && Phobias.catalog[primary['id']]
          next unless primary_spec && !primary_spec['out_of_scope']
          next if !domain.adult? && primary_spec['adult']

          phobia_key = "phobias.#{primary['id']}"
          phobia_name = t.call(phobia_key)
          phobia_name = primary_spec.fetch('name') if phobia_name == phobia_key
          phobia_lines << I18n.t(locale, 'sheet.phobia_entry', name: phobia_name, roll: primary['roll'], page: primary['source_page'] || primary_spec['source_page'])
          entry.fetch('extras', []).each do |extra|
            extra_spec = Phobias.catalog[extra['id']]
            next unless extra_spec && !extra_spec['out_of_scope']
            next if !domain.adult? && extra_spec['adult']

            extra_key = "phobias.#{extra['id']}"
            extra_name = t.call(extra_key)
            extra_name = extra_spec.fetch('name') if extra_name == extra_key
            phobia_lines << I18n.t(locale, 'sheet.phobia_extra', name: extra_name, roll: extra['roll'], page: extra['source_page'] || extra_spec['source_page'])
          end
        end
        unless phobia_lines.empty?
          lines << t.call('sheet.phobias')
          lines.concat(phobia_lines)
          lines << ''
        end
      end
      language_profile = domain.life_path.language_profile
      lines << I18n.t(locale, 'sheet.racial_language', value: t.call("languages.racial.#{language_profile['racial']}"))
      lines << I18n.t(locale, 'sheet.native_language', value: domain.life_path.native_language) if domain.life_path.native_language
      druid_languages = domain.life_path.druid_written_languages
      unless druid_languages.empty?
        lines << I18n.t(locale, 'sheet.druid_written_languages', names: druid_languages.join(', '), status: t.call("sheet.requirement_status.#{domain.life_path.druid_literacy_status}"))
        lines << t.call('sheet.druid_written_check')
      end
      domain.life_path.trait_languages.each do |id|
        lines << I18n.t(locale, 'sheet.trait_language', value: t.call("languages.trait.#{id}"))
      end
      limit = language_profile['language_limit']
      if limit
        lines << I18n.t(locale, 'sheet.language_capacity', value: limit, recorded: language_profile['recorded'].length)
        lines << t.call('sheet.language_capacity_exceeded') if language_profile['recorded'].length > limit
      else
        lines << t.call('sheet.language_capacity_unknown')
      end
      if language_profile['intelligence_limit'] != limit
        alternate = language_profile['intelligence_limit'] || '?'
        lines << I18n.t(locale, 'sheet.language_capacity_conflict', value: alternate)
      end
      lines << ''
      if domain.anatomy.anakim_traits.any?
        lines << t.call('sheet.anakim_traits')
        domain.anatomy.anakim_traits.each_with_index do |roll, index|
          next if !domain.adult? && AnakimTraits::ADULT_TRAITS.include?(roll)

          lines << I18n.t(locale, 'sheet.anakim_trait', roll: roll, page: AnakimTraits.page(roll))
          effect = AnakimTraits::PASSIVE_EFFECTS[roll]
          lines << t.call("anakim_trait_effect.#{effect}") if effect
          if roll == 62
            value = AnakimTraits.social_roll_at(raw, index)
            total = AnakimTraits.social_skill_modifier(raw, 'persuasion')
            if value && total
              value = total.negative? ? -value : value
              lines << I18n.t(locale, 'sheet.anakim_social_skill', value: format('%+d', value))
            else
              lines << t.call('sheet.anakim_skill_trait_missing')
            end
          end
          details = domain.snapshot.roll(:anakim_trait_details)[index] if domain.supports?(:anakim_trait_details)
          (details || {}).each do |ability, value|
            lines << I18n.t(locale, 'sheet.anakim_trait_ability', ability: translate.call(ability), value: format('%+d', value))
          end
          if (skill_rule = AnakimTraits::SKILL_TRAITS[roll])
            value = raw.fetch('anakim_skill_traits', [])[index]
            if value
              lines << I18n.t(locale, 'sheet.anakim_skill_trait', skill: t.call("skills.#{skill_rule[0]}"), value: format('%+d', value * skill_rule[1]))
            else
              lines << t.call('sheet.anakim_skill_trait_missing')
            end
          end
          if AnakimTraits::NATURAL_WEAPON_DICE.key?(roll)
            dice = raw.fetch('anakim_natural_weapon_traits', [])[index]
            if dice
              length = dice.sum
              lines << I18n.t(locale, "sheet.anakim_natural_weapon.#{roll}", length: length, rolls: dice.join(', '))
              if roll == 81
                profile = AnakimTraits.elbow_weapon_profile(length)
                lines << I18n.t(locale, 'sheet.anakim_elbow_damage', dice: profile['dice'], type: t.call("sheet.anakim_damage_type.#{profile['type']}"))
              end
            else
              lines << t.call('sheet.anakim_natural_weapon_missing')
            end
          end
          if (appearance_rule = AnakimTraits::APPEARANCE_DICE[roll])
            dice = raw.fetch('anakim_appearance_traits', [])[index]
            if dice
              lines << I18n.t(locale, 'sheet.anakim_trait_ability', ability: translate.call(appearance_rule[0]), value: format('%+d', -dice.sum))
              lines << I18n.t(locale, 'sheet.anakim_appearance_dice', value: dice.join(', '))
            else
              lines << t.call('sheet.anakim_appearance_missing')
            end
          end
          if roll == 82
            wisdom = raw.fetch('anakim_wisdom_traits', [])[index]
            if wisdom
              wisdom.each do |ability, value|
                lines << I18n.t(locale, 'sheet.anakim_trait_ability', ability: translate.call(ability), value: format('%+d', value))
              end
            else
              lines << t.call('sheet.anakim_wisdom_missing')
            end
          end
          misc = AnakimTraits.misc_roll_at(raw, index)
          eyes = AnakimTraits.eye_roll_at(raw, index) if roll == 37
          if eyes
            lines << I18n.t(locale, 'sheet.anakim_trait_ability', ability: translate.call('Facial'), value: format('%+d', -eyes['facial_penalty']))
            lines << I18n.t(locale, 'sheet.anakim_vision_improvement', value: eyes['vision_improvement'])
          end
          if misc && misc['ability_penalty']
            AnakimTraits::PENALTY_ABILITIES.fetch(roll).each do |ability|
              lines << I18n.t(locale, 'sheet.anakim_trait_ability', ability: translate.call(ability), value: format('%+d', -misc['ability_penalty']))
            end
          end
          head_bonus = AnakimTraits.head_bpp_at(raw, index) if roll == 73
          if head_bonus
            lines << I18n.t(locale, 'sheet.anakim_head_bpp', value: head_bonus)
          elsif roll == 73
            lines << t.call('sheet.anakim_head_bpp_missing')
          end
          if misc && misc['armor_bonus']
            lines << I18n.t(locale, 'sheet.anakim_armor_bonus', value: misc['armor_bonus'])
          end
          physical = domain.snapshot.roll(:anakim_physical_traits)[index] if domain.supports?(:anakim_physical_traits)
          (physical || {}).each do |key, value|
            lines << I18n.t(locale, "sheet.anakim_physical.#{key}", value: value)
          end
          effects = AnakimTraits.physical_effects(physical) if physical
          if effects && effects['wings_bpp']
            lines << I18n.t(locale, 'sheet.anakim_wing_weight', value: effects['wing_weight'])
            lines << I18n.t(locale, 'sheet.anakim_wing_bpp', value: effects['wings_bpp'])
            lines << t.call(effects['flight'] ? 'sheet.anakim_flight_available' : 'sheet.anakim_flight_unavailable')
          elsif effects && effects['tail_bpp']
            lines << I18n.t(locale, 'sheet.anakim_tail_bpp', value: decimal.call(effects['tail_bpp'], 2))
            lines << t.call('sheet.anakim_tail_rounding') unless effects['tail_bpp'].denominator == 1
            lines << t.call(effects['prehensile'] ? 'sheet.anakim_tail_grasp' : 'sheet.anakim_tail_no_grasp')
            lines << I18n.t(locale, 'sheet.anakim_tail_lift', value: effects['tail_lift'])
          end
        end
        lines << t.call('sheet.anakim_traits_pending')
        lines << ''
      end
      if domain.anatomy.has_body?
        anatomy = domain.anatomy
        has_age = anatomy.has_age?
        category = anatomy.age_category
        if has_age
          lines << I18n.t(locale, 'sheet.age', years: anatomy.age_years, category: t.call("sheet.age_categories.#{category}"))
          lines << I18n.t(locale, 'sheet.age_choice', value: raw['age_choice']) if raw.key?('age_choice')
          if (rolls = anatomy.original_age_rolls)
            key = rolls['source'] == 'chosen' ? 'sheet.age_chosen_rolls' : 'sheet.age_original_rolls'
            lines << I18n.t(locale, key, race: translate.call(rolls['race']), gender: translate.call(rolls['gender']), dice: rolls['age_dice'].join(', '), extension: rolls['lifespan_extension_percent'], forest: rolls['elf_forest_roll'] || '-')
          end
          if anatomy.lifespan_extension_percent.positive?
            lines << I18n.t(locale, 'sheet.lifespan_extension', value: anatomy.lifespan_extension_percent)
          end
          if anatomy.elf_forest_roll
            lines << I18n.t(locale, 'sheet.elf_lifespan', value: anatomy.elf_lifespan)
          end
        end
        body = anatomy.current_body
        number = ->(value) { has_age ? decimal.call(value, 2) : value }
        lines << t.call(has_age ? 'sheet.body_at_age' : 'sheet.body').upcase
        lines << I18n.t(locale, 'sheet.body_foot_backfill', roll: raw['body_foot_roll']) if raw.key?('body_foot_roll')
        choices = raw.fetch('body_choices', {})
        if choices['height_inches']
          lines << I18n.t(locale, 'sheet.body_height_choice', value: choices['height_inches'])
        end
        if choices['weight_pounds']
          lines << I18n.t(locale, 'sheet.body_weight_choice', value: choices['weight_pounds'])
        end
        if (rolls = anatomy.original_rolls)
          lines << I18n.t(locale, 'sheet.body_original_dice', race: translate.call(rolls['race']), gender: translate.call(rolls['gender']), height: rolls['height_dice'].join(', '), weight: rolls['weight_dice'].join(', '))
          lines << I18n.t(locale, 'sheet.body_original_tables', foot: rolls['foot_roll'], head: rolls['head_roll'], direction: rolls['head_direction_roll'], fraction: rolls['head_fraction_roll'], handedness: rolls['handedness_roll'])
        end
        lines << I18n.t(locale, 'sheet.height', value: number.call(body['height_inches']))
        lines << I18n.t(locale, 'sheet.breadth', value: decimal.call(anatomy.breadth, 2))
        movement = domain.combat.movement_profile
        if movement
          lines << I18n.t(locale, 'sheet.movement', sprint: decimal.call(movement['sprint'], 2), run: decimal.call(movement['run'], 2), brisk: decimal.call(movement['brisk_jog'], 2), jog: decimal.call(movement['jog'], 2), walk: decimal.call(movement['walk'], 2), hands: decimal.call(movement['hands_knees'], 2), prone: decimal.call(movement['prone'], 2))
        else
          lines << t.call('sheet.movement_unknown')
        end
        mobility = domain.combat.injury_mobility
        if raw['agility_order']
          order = raw['agility_order'].map { |stage| t.call("ui.agility_order.stage.#{stage}") }.join(' → ')
          lines << I18n.t(locale, 'sheet.agility_order', order: order)
        end
        if raw['leg_agility_stacking']
          lines << I18n.t(locale, 'sheet.agility_stacking', value: t.call("ui.agility_order.stacking.#{raw['leg_agility_stacking']}"))
        end
        if mobility == 'walk'
          lines << I18n.t(locale, 'sheet.injury_mobility.walk', value: movement ? decimal.call(movement['walk'], 2) : '?')
        elsif mobility == 'crawl'
          lines << I18n.t(locale, 'sheet.injury_mobility.crawl', hands: movement ? decimal.call(movement['hands_knees'], 2) : '?', prone: movement ? decimal.call(movement['prone'], 2) : '?', walk: movement ? decimal.call(movement['walk'], 2) : '?')
        elsif mobility == 'unresolved'
          lines << t.call('sheet.injury_mobility.unresolved')
        end
        injury_factor = Wounds.agility_factor(raw)
        if injury_factor != 1
          agility = domain.abilities.effective_agility
          lines << (agility ? I18n.t(locale, 'sheet.injury_mobility.agility', value: agility) : t.call('sheet.injury_mobility.agility_unresolved'))
        end
        lines << I18n.t(locale, 'sheet.weight', value: number.call(body['weight_pounds']))
        lines << t.call('sheet.invalid_weight') if anatomy.nonpositive_weight?
        press = domain.abilities.bench_press
        damage = domain.abilities.melee_damage_percent
        lines << I18n.t(locale, 'sheet.melee_damage_strength', value: damage.nil? ? '?' : format('%+d', damage))
        lines << I18n.t(locale, 'sheet.bench_press', value: press || '?')
        if domain.wealth.has_inventory?
          lines << t.call('sheet.inventory')
          lines << t.call('sheet.inventory_manual_total') if domain.wealth.manual_total_mismatch?
          items = domain.wealth.items
          items.each do |item|
            lines << I18n.t(locale, 'sheet.inventory_item', name: Inventory.display_name(item, locale: locale), quantity: item['quantity'], weight: decimal.call(item['weight'], 2))
            lines << t.call('sheet.armor_equipped') if item['equipped']
            if item['equipped_side']
              lines << I18n.t(locale, 'sheet.armor_equipped_side', side: t.call("ui.inventory.side.#{item['equipped_side']}"))
            end
            if (armor = Armor.catalog[item['catalog_id']])
              if item.key?('integrity_damage')
                maximum = armor['integrity_points']
                lines << I18n.t(locale, 'sheet.armor_integrity', current: maximum - item['integrity_damage'], maximum: maximum)
                lines << t.call('sheet.armor_destroyed') if item['integrity_damage'] == maximum
              end
              if (bonuses = armor['armor_bonus'])
                key = if Armor.active?(item) && armor.key?('face_bonus')
                        'sheet.armor_head_reference_equipped'
                      elsif Armor.active?(item)
                        'sheet.armor_piece_reference_equipped'
                      elsif armor.key?('face_bonus')
                        'sheet.armor_head_reference'
                      else
                        'sheet.shield_reference'
                      end
                lines << I18n.t(locale, key, b: bonuses['brawling'], h: bonuses['hacking'], p: bonuses['pounding'], s: bonuses['stabbing'], agility: armor['agility'], hide: armor['hide'], silence: armor['silence'], ip: armor['integrity_points'])
              else
                lines << I18n.t(locale, 'sheet.armor_suit_reference', agility: armor['agility'], hide: armor['hide'], silence: armor['silence'])
                lines << I18n.t(locale, 'sheet.armor_components', value: t.call("armor.components.#{armor.fetch('component_note')}"))
                lines << I18n.t(locale, 'sheet.armor_fit_reference', percent: armor['fit_percent']) if armor['fit_percent']
              end
              if (face = armor['face_bonus'])
                lines << I18n.t(locale, 'sheet.armor_face_reference', b: face['brawling'] || '-', h: face['hacking'] || '-', p: face['pounding'] || '-', s: face['stabbing'] || '-')
              end
              if armor['hand_eye_penalty']
                lines << I18n.t(locale, 'sheet.armor_hand_eye_reference', value: armor['hand_eye_penalty'])
              end
              if armor['vision_sound_penalty']
                lines << I18n.t(locale, 'sheet.armor_vision_sound_reference', value: armor['vision_sound_penalty'])
              end
              if item['equipped'] && armor.key?('shield_coverage')
                lines << t.call('sheet.armor_shield_direction')
                if (target = item['shield_target'])
                  zone = %w[head face].include?(target) ? t.call("sheet.armor_zone.#{target}") : t.call("body_parts.#{target}")
                  lines << I18n.t(locale, 'sheet.armor_shield_target', zone: zone, mode: t.call("ui.inventory.shield_mode.#{item['shield_mode']}"))
                end
              end
              lines << t.call('sheet.shield_reference_price')
            end
          end
          if items.any? { |item| item['purchased'] }
            spent = domain.wealth.purchase_cost_sp
            balance = domain.wealth.remaining_funds_sp
            if spent && balance
              lines << I18n.t(locale, 'sheet.purchase_balance', spent: decimal.call(spent, 2), balance: decimal.call(balance, 2))
            else
              lines << t.call('sheet.purchase_balance_unknown')
            end
          end
          if items.any? { |item| item.key?('price_sp') }
            key = items.all? { |item| item.key?('price_sp') } ? 'sheet.inventory_cost' : 'sheet.inventory_known_cost'
            lines << I18n.t(locale, key, value: decimal.call(domain.wealth.known_cost_sp, 2))
          end
        end
        if domain.wealth.carried_weight
          factor = domain.combat.encumbrance_factor
          if factor && movement
            lines << I18n.t(locale, 'sheet.loaded_movement', weight: decimal.call(domain.wealth.carried_weight, 2), percent: (factor * 100).to_i, sprint: decimal.call(domain.combat.loaded_sprint, 2))
            loaded_agility = domain.combat.loaded_agility
            lines << I18n.t(locale, 'sheet.loaded_agility', value: decimal.call(loaded_agility, 2)) if loaded_agility
          else
            lines << t.call('sheet.loaded_movement_unknown')
          end
        end
        lifts = domain.abilities.lifting
        if lifts
          lines << I18n.t(locale, 'sheet.lifting', clean: lifts['clean_and_jerk'], dead: lifts['dead_lift'])
          unless anatomy.nonpositive_weight?
            lines << I18n.t(locale, 'sheet.push_pull', push: decimal.call(press + body['weight_pounds'], 2), pull: decimal.call(lifts['dead_lift'] + body['weight_pounds'], 2))
          end
        end
        lines << t.call('sheet.bench_press_anomaly') if domain.abilities.bench_press_anomaly?
        bmi = anatomy.bmi
        lines << I18n.t(locale, 'sheet.bmi', value: decimal.call(bmi, 1)) if bmi
        lines << I18n.t(locale, 'sheet.foot_fist', min: number.call(body['foot_inches'][0]), max: number.call(body['foot_inches'][1]))
        lines << I18n.t(locale, 'sheet.head', value: decimal.call(body['head_inches'], 2))
        lines << I18n.t(locale, 'sheet.handedness', value: t.call("sheet.hand.#{body['handedness']}"))
        armor = domain.combat.unarmored_defense
        lines << I18n.t(locale, 'sheet.base_armor', value: domain.combat.base_armor)
        if Armor.worn?(raw)
          lines << (armor ? I18n.t(locale, 'sheet.base_defense_equipped', value: armor) : t.call('sheet.base_defense_equipped_unresolved'))
        else
          lines << (armor ? I18n.t(locale, 'sheet.unarmored', value: armor) : t.call('sheet.unarmored_unresolved'))
        end
        if (protection = domain.combat.zonal_protection)
          zones = (protection.fetch('covered_zones') + protection.fetch('front_covered_zones')).uniq
          zones.each do |zone|
            values = protection.fetch(zone)
            zone_label = %w[head face].include?(zone) ? t.call("sheet.armor_zone.#{zone}") : t.call("body_parts.#{zone}")
            lines << I18n.t(locale, 'sheet.armor_zonal', zone: zone_label, b: values['brawling'] || '?', h: values['hacking'] || '?', p: values['pounding'] || '?', s: values['stabbing'] || '?')
            if protection['front_covered_zones'].include?(zone)
              frontal = protection.fetch('front').fetch(zone)
              lines << I18n.t(locale, 'sheet.armor_zonal_front', zone: zone_label, b: frontal['brawling'] || '?', h: frontal['hacking'] || '?', p: frontal['pounding'] || '?', s: frontal['stabbing'] || '?')
            end
          end
          lines << I18n.t(locale, 'sheet.armor_zonal_limits', penalty: protection['agility_penalty'])
        end
        reaction = domain.combat.reaction_initiative_modifier
        lines << (reaction ? I18n.t(locale, 'sheet.initiative_reaction', value: format('%+d', reaction)) : t.call('sheet.initiative_unresolved'))
        raw.fetch('attack_checks', []).each_with_index do |entry, index|
          zone_key = %w[head face].include?(entry['zone']) ? "sheet.armor_zone.#{entry['zone']}" : "body_parts.#{entry['zone']}"
          lines << I18n.t(locale, 'sheet.attack_check_history', zone: t.call(zone_key), type: t.call("ui.attack_check.type.#{entry['type']}"), natural: entry['natural'], total: entry['total'], base: entry['base_armor'] || '?', armor: entry['current_armor'] || '?', outcome: t.call("ui.attack_check.outcome.#{entry['outcome']}"))
          lines << I18n.t(locale, 'sheet.attack_check_dice', dice: entry['dice'].join(', ')) if entry.key?('dice')
          if entry['weapon_damage_dice']
            value = WeaponDamage.exact(entry['weapon_damage_profile'], entry['weapon_damage_dice'], edge: entry['weapon_damage_edge'])
            exact = value.denominator == 1 ? value.to_i : "#{value.numerator}/#{value.denominator}"
            lines << I18n.t(locale, 'sheet.weapon_damage_roll', dice: entry['weapon_damage_dice'].join(', '), value: exact)
            lines << t.call('sheet.weapon_damage_dull') if entry['weapon_damage_edge'] == 'dull'
          end
          if (integrity = entry['armor_integrity'])
            lines << I18n.t(locale, 'sheet.armor_integrity_event', name: t.call("equipment.#{integrity['catalog_id']}"), damage: integrity['damage'], current: integrity['maximum'] - integrity['after'])
          end
          if (adjustment = entry['melee_adjustment'])
            lines << I18n.t(locale, 'sheet.attack_melee_adjustment', total: adjustment['input_total'], penalty: adjustment['penalty'])
          end
          if entry['weapon_magic']
            lines << I18n.t(locale, 'sheet.attack_weapon_magic', value: t.call("ui.attack_check.weapon_magic.#{entry['weapon_magic']}"))
          end
          if entry.key?('armor_layers')
            layers = entry['armor_layers'].map { |id| t.call("equipment.#{id}") }
            lines << I18n.t(locale, 'sheet.attack_armor_layers', layers: layers.empty? ? t.call('ui.armor_damage.none') : layers.join(', '))
          end
          approval = if entry['natural_hit'].nil?
                       'pending'
                     else
                       entry['natural_hit'] ? 'yes' : 'no'
                     end
          boundary = entry['boundary'] ? t.call("ui.attack_check.outcome.#{entry['boundary']}") : t.call('ui.attack_check.pending')
          lines << I18n.t(locale, 'sheet.attack_check_choices', shield: t.call("ui.attack_check.#{entry['shield_applies'] ? 'yes' : 'no'}"), approval: t.call("ui.attack_check.#{approval}"), boundary: boundary)
          wound = raw.fetch('wounds', []).find { |item| item['attack_index'] == index }
          lines << I18n.t(locale, 'sheet.attack_check_damage', value: wound['damage']) if wound
          if wound && (head_trace = wound['head_resistance'])
            key = head_trace['applied'] ? 'sheet.head_resistance.applied' : 'sheet.head_resistance.excluded'
            lines << I18n.t(locale, key, value: head_trace['input_damage'])
          end
          if wound && (trace = wound['armor_damage'])
            modifiers = trace['modifiers'].map { |value| format('%+d%%', value) }
            stacking = trace['stacking'] ? t.call("ui.armor_damage.stacking.#{trace['stacking']}") : t.call('ui.armor_damage.not_needed')
            rounding = trace['rounding'] ? t.call("ui.armor_damage.rounding.#{trace['rounding']}") : t.call('ui.armor_damage.not_needed')
            lines << I18n.t(locale, 'sheet.armor_damage_trace', raw: trace['raw_damage'], modifiers: modifiers.empty? ? t.call('ui.armor_damage.none') : modifiers.join(', '), stacking: stacking, rounding: rounding)
          end
        end
        life = anatomy.life_points
        if life
          lines << I18n.t(locale, 'sheet.life_points', value: life)
          if raw.key?('wounds')
            wounds = Wounds.state(raw)
            if wounds
              current_life = wounds['life']
              current_life = current_life.denominator == 1 ? current_life.to_i : decimal.call(current_life, 2)
              lines << I18n.t(locale, 'sheet.wounds.current', life: current_life, status: t.call("sheet.wounds.status.#{wounds['status']}"))
              raw.fetch('wounds', []).each do |wound|
                next unless wound['stabilization']

                check = Wounds.stabilization(raw, check: wound['stabilization'])
                lines << I18n.t(locale, 'sheet.stabilization.check', dice: check['dice'].join(', '), modifier: check['modifier'] || '?', total: check['total'] || '?', outcome: t.call("sheet.stabilization.#{check['initial_outcome']}"))
                check['retries'].each_with_index do |retry_check, index|
                  lines << I18n.t(locale, 'sheet.stabilization.retry', round: index + 1, dice: retry_check['dice'].join(', '), total: retry_check['total'] || '?', outcome: t.call("sheet.stabilization.#{retry_check['outcome']}"))
                end
                if wound['stabilization']['bleeding_interval']
                  lines << I18n.t(locale, 'sheet.stabilization.bleeding_interval', minutes: wound['stabilization']['bleeding_interval'])
                end
                wound['stabilization'].fetch('bleeding_intervals', []).each_with_index do |minutes, index|
                  lines << I18n.t(locale, 'sheet.stabilization.next_interval', number: index + 2, minutes: minutes)
                end
                wound['stabilization'].fetch('bleeding_losses', []).each do |loss|
                  lines << I18n.t(locale, 'sheet.stabilization.bleeding_loss', round: loss['round'], order: t.call("sheet.stabilization.bleeding_order.#{loss['order']}"))
                end
                if check['coma']
                  key = wound['stabilization'].key?('coma_rolls') ? 'sheet.stabilization.coma_recorded' : 'sheet.stabilization.coma'
                  lines << t.call(key)
                end
              end
              raw.fetch('natural_healing', []).each do |event|
                lines << I18n.t(locale, 'sheet.healing.event', days: event['days'], percent: Wounds::HEALING_PERCENT.fetch(event['category']), potential: event['potential_life'])
                lines << t.call('sheet.healing.stabilized') if event['stabilized']
                lines << t.call('sheet.healing.anakim_double') if event.key?('healing_trait_index')
              end
            else
              lines << t.call('sheet.wounds.unresolved')
            end
          end
          threshold = anatomy.unconscious_threshold
          if threshold&.positive?
            lines << I18n.t(locale, 'sheet.unconscious_threshold', value: threshold)
          elsif threshold == 0
            lines << t.call('sheet.unconscious_no_positive_threshold')
          end
          parts = anatomy.body_parts
          if parts
            lines << t.call('sheet.body_part_points')
            parts.each { |part, value| lines << I18n.t(locale, 'sheet.body_part_entry', name: t.call("body_parts.#{part}"), value: value) }
            if raw.key?('wounds') && (current = Wounds.state(raw))
              current['parts'].each do |part, value|
                next if value == parts[part]

                lines << I18n.t(locale, 'sheet.wounds.part', name: t.call("body_parts.#{part}"), value: value)
              end
              current['unusable'].each do |part|
                lines << I18n.t(locale, 'sheet.wounds.unusable', name: t.call("body_parts.#{part}"))
              end
              lines << t.call('sheet.wounds.penalties_pending') if current['unusable'].any? { |part| Wounds.limb?(part) }
              current['severe'].each do |injury|
                lines << I18n.t(locale, "sheet.wounds.severe.#{injury['effect']}", name: t.call("body_parts.#{injury['part']}"))
              end
            end
            lines << t.call('sheet.head_face_unresolved') unless anatomy.head_face_percent
            if anatomy.head_face_percent
              lines << I18n.t(locale, 'sheet.head_face_choice', percent: anatomy.head_face_percent)
            end
            lines << t.call('sheet.body_proportion_conflict') unless domain.race.start_with?('Dwarf, ', 'Ogre', 'Troll, ')
          else
            lines << t.call('sheet.nonpositive_life')
          end
        else
          lines << t.call('sheet.life_points_unresolved')
        end
        if domain.supports?(:appearance)
          lines << I18n.t(locale, 'sheet.skin_color', value: t.call("appearance.skin.#{anatomy.skin_color}"))
          lines << I18n.t(locale, 'sheet.hair_color', value: t.call("appearance.hair.#{anatomy.hair_color}"))
          if domain.supports?(:hair_details)
            aged_color = anatomy.aged_hair_color
            lines << t.call("appearance.age_color.#{aged_color}") if aged_color
            length, length_roll = anatomy.hair_length
            lines << I18n.t(locale, "appearance.length.#{length}", value: length_roll)
            hair_type = anatomy.hair_type
            if hair_type
              lines << I18n.t(locale, 'sheet.hair_type', value: t.call("appearance.type.#{hair_type['type']}"), modifier: format('%+d', hair_type['modifier']))
              lines << t.call('sheet.hair_type_ruling') unless (1..100).cover?(hair_type['roll'])
            else
              lines << t.call('appearance.type.unknown')
            end
          end
        end
        if domain.supports?(:vision)
          vision_roll = anatomy.effective_vision_roll
          vision = anatomy.vision
          lines << (vision ? I18n.t(locale, "sheet.vision.#{vision['condition']}", distance: vision['distance_feet'], modifier: vision['modifier']) : t.call('sheet.vision.unresolved'))
          lines << t.call('sheet.vision.supernatural') if anatomy.supernatural_vision?
          if anatomy.low_light_vision? && vision_roll
            lines << t.call('sheet.vision.low_light')
            Vision::LOW_LIGHT_LEVELS.each do |condition, percent|
              range = Vision.recognition_distance(roll: vision_roll, light_percent: percent)
              lines << I18n.t(locale, 'sheet.vision.low_light_distance', condition: t.call("sheet.vision.lighting.#{condition}"), distance: decimal.call(range, 2))
            end
          end
        end
        if domain.supports?(:eye_roll)
          lines << I18n.t(locale, 'sheet.eye_color', value: t.call("appearance.eyes.#{anatomy.eye_color}"))
        end
        if domain.supports?(:facial_feature)
          feature = anatomy.facial_feature
          modifier = feature['modifier'] ? format('%+d', feature['modifier']) : '?'
          lines << I18n.t(locale, 'sheet.facial_feature', value: t.call("facial_feature.#{feature['id']}"), modifier: modifier)
          lines << t.call('sheet.facial_feature_ambiguous') if feature['modifier'].nil? || feature['id'] == 'overlap_nose'
        end
        if domain.supports?(:body_features)
          features = anatomy.body_features
          %w[attractive repulsive].each do |kind|
            _, id, ability = BodyFeature.feature(features.fetch("#{kind}_roll"))
            next if !domain.adult? && BodyFeature::ADULT_FEATURES.include?(id)

            value = features.fetch("#{kind}_modifier") * (kind == 'attractive' ? 1 : -1)
            lines << I18n.t(locale, "sheet.body_feature.#{kind}", feature: t.call("body_feature.#{id}"), ability: translate.call(ability), modifier: format('%+d', value))
            extra = features.fetch("#{kind}_extra") * (kind == 'attractive' ? 1 : -1)
            if domain.adult? && id == 'crotch' && domain.gender == 'Male'
              lines << I18n.t(locale, 'sheet.body_feature.male_extra', modifier: format('%+d', extra))
            elsif domain.adult? && id == 'chest' && domain.gender == 'Female'
              lines << I18n.t(locale, 'sheet.body_feature.female_extra', modifier: format('%+d', extra))
            end
          end
        end
        if domain.supports?(:tongue_roll)
          lines << I18n.t(locale, 'sheet.tongue_length', value: number.call(anatomy.tongue_length))
        end
        if domain.supports?(:allergies)
          allergies = anatomy.allergies
          if allergies.nil?
            lines << t.call('sheet.allergies_unresolved')
          elsif allergies.empty?
            lines << t.call('sheet.allergies_none')
          else
            lines << t.call('sheet.allergies')
            allergies.each do |allergy|
              if allergy['type'] == 'mammals'
                key = if allergy['species']
                        'sheet.allergy_mammals_selected'
                      elsif allergy['specific_species']
                        'sheet.allergy_mammals_species'
                      else
                        'sheet.allergy_mammals_all'
                      end
                lines << I18n.t(locale, key, distance: allergy['distance_feet'], species: allergy['species'])
              else
                lines << I18n.t(locale, 'sheet.allergy_entry', value: t.call("allergies.#{allergy['type']}"))
              end
            end
            lines << t.call('sheet.allergies_duplicates') if allergies.map { |entry| entry['type'] }.uniq.length != allergies.length
          end
        end
        lines << ''
      end
      if domain.skills.has_points?
        lines << I18n.t(locale, 'sheet.skill_points', value: domain.skills.total_age_points, spent: domain.skills.spent_points)
        lines << ''
      end
      if domain.supports?(:occupation)
        early = domain.life_path.early_occupation_allocations
        unless early.empty?
          lines << t.call('sheet.early_occupation_warning')
          early.each do |entry|
            skill_name = t.call("skills.#{entry['skill_id']}")
            skill_name = "#{skill_name} (#{entry['specialization']})" if entry['specialization']
            lines << I18n.t(locale, 'sheet.early_occupation_entry', year: entry['year'], name: skill_name, points: entry['points'])
          end
          lines << ''
        end
        allocated_years = domain.life_path.year_records.select { |yr| yr.allocations.any? }
        allocated_years.each do |yr|
          quota = yr.occupation_quota
          next unless quota

          if quota['status'] == 'missing_roll'
            lines << I18n.t(locale, 'sheet.occupation_quota_missing', year: yr.year)
          else
            required = quota['required'] || "#{quota['min_required']}-#{quota['max_required']}"
            lines << I18n.t(locale, 'sheet.occupation_quota', year: yr.year, percent: quota['percent'], required: required, known: quota['known'], uncertain: quota['uncertain'], status: t.call("ui.skills.quota_status.#{quota['status']}"))
          end
          overflow = SkillLedger.unpracticed_occupation_overflow(raw, yr.year)
          if overflow
            lines << I18n.t(locale, 'sheet.skill_practice_overflow', year: yr.year, points: overflow['points'], required: overflow['required'], overflow: overflow['overflow'])
          end
        end
        lines << '' unless allocated_years.empty?
      end
      if domain.supports?(:skill_allocations)
        raw.fetch('skill_allocations').each do |entry|
          status = SkillLedger.practice_status(raw, entry)
          next if status == 'met'

          name = t.call("skills.#{entry['skill_id']}")
          name = "#{name} (#{entry['specialization']})" if entry['specialization']
          lines << I18n.t(locale, 'sheet.skill_previous_practice', year: entry['year'], name: name, status: t.call("sheet.requirement_status.#{status}"))
        end
      end
      skill_entries = domain.skills.build_invested_entries(locale: locale)
      unless skill_entries.empty?
        lines << t.call('sheet.skills')
        skill_entries.each do |entry|
          id = entry.id
          specialty = entry.specialization
          lines << I18n.t(locale, 'sheet.skill_entry', **skill_entry_values(entry, raw, locale: locale))
          if %w[hide silence].include?(id) && Armor.worn?(raw)
            contextual = entry.armor_context_modifier
            lines << I18n.t(locale, 'sheet.armor_skill_conditional', value: contextual.nil? ? '?' : format('%+d', contextual))
          end
          if (sense = domain.snapshot.raw_data.dig('sense_rolls', id))
            lines << I18n.t(locale, 'sheet.sense_investment_limit', initial: sense['initial_rolls'].sum, limit: sense['investment_limit_roll'])
          end
          lines << t.call("sheet.skill_note.#{id}") if %w[carving dismemberment impaling juggling mangling mounted_archery].include?(id)
          if id == 'silence'
            lines << I18n.t(locale, 'sheet.silence_rule', value: t.call("ui.skills.silence_rule.#{raw['silence_rule'] || 'unknown'}"))
            lines << t.call('sheet.silence_conflict')
          end
          if (spell = entry.spell_effect)
            lines << I18n.t(locale, 'sheet.specific_spell_effect', parameters: spell['parameter_percent'], casting: format('%+d', spell['casting_time_percent']))
            lines << t.call('sheet.specific_spell_limits')
          end
          effect = entry.armor_effect
          if effect && effect['status'] == 'unknown_type'
            lines << t.call('sheet.armor_type_unknown')
          elsif effect
            lines << I18n.t(locale, 'sheet.armor_training_effect', armor: effect['armor'], seconds: effect['seconds'])
            lines << t.call('sheet.armor_general_over_limit') if effect['over_limit']
          end
          weapon_effect = entry.weapon_effect
          if weapon_effect
            case weapon_effect['status']
            when 'unknown_type'
              lines << t.call('sheet.weapon_type_unknown')
            when 'incomplete'
              lines << I18n.t(locale, 'sheet.weapon_training_incomplete', remaining: weapon_effect['remaining'])
            when 'trained'
              lines << I18n.t(locale, 'sheet.weapon_training_effect', bonus: weapon_effect['bonus'])
            end
          end
          if (profile = entry.attack_profile)
            base = profile['base'].nil? ? '?' : format('%+d', profile['base'])
            lines << I18n.t(locale, 'sheet.weapon_attack_profile', type: profile['type'], base: base, attacks: profile['extra_attacks'])
            general_penalty = profile['general_penalty'].nil? ? '?' : format('%+d', profile['general_penalty'])
            lines << I18n.t(locale, 'sheet.weapon_learning_penalties', combats: profile['combats'], specific: format('%+d', profile['specific_penalty']), general: general_penalty)
            if profile['total']
              lines << I18n.t(locale, 'sheet.weapon_attack_total', value: format('%+d', profile['total']))
            elsif profile['category']
              lines << t.call('sheet.weapon_attack_total_unresolved')
            end
          end
          entry.requirements.each do |requirement|
            lines << requirement_text(requirement, locale: locale, specialization: specialty)
          end
        end
        lines << t.call('sheet.skill_limits')
        lines << ''
      end
      remaining_skills = domain.skills.unlisted_definitions
      unless remaining_skills.empty?
        lines << t.call('sheet.unlisted_skills')
        remaining_skills.each do |id, definition|
          lines << I18n.t(locale, 'sheet.unlisted_skill_entry', **unlisted_skill_values(id, definition, raw, locale: locale))
          if %w[hide silence].include?(id) && Armor.worn?(raw)
            contextual = Skill.new(definition: definition).total_modifier(raw, armor_applicable: true)
            lines << I18n.t(locale, 'sheet.armor_skill_conditional', value: contextual.nil? ? '?' : format('%+d', contextual))
          end
          lines << t.call("sheet.skill_note.#{id}") if %w[carving dismemberment impaling juggling mangling mounted_archery].include?(id)
          if id == 'silence'
            lines << I18n.t(locale, 'sheet.silence_rule', value: t.call("ui.skills.silence_rule.#{raw['silence_rule'] || 'unknown'}"))
            lines << t.call('sheet.silence_conflict')
          end
        end
        lines << ''
      end
      if RacialSkills::WEAPON_CHOICES.include?(domain.race) && !domain.snapshot.choice(:racial_weapon)
        lines << t.call('sheet.racial_weapon_pending')
        lines << ''
      end
      if domain.race == 'Ogre, Cliff' && !domain.snapshot.choice(:racial_hurl_weapon)
        lines << t.call('sheet.racial_hurl_pending')
      end
      lines << t.call('sheet.occupation_weapon_pending') if domain.occupation.weapons_pending?
      lines << t.call('sheet.occupation_specialties_pending') if domain.occupation.specialties_pending?
      means = domain.abilities.adjusted_averages
      adjusted = domain.abilities.adjusted_scores
      if domain.abilities.skill_modifier('Physique', 'Physical Fitness').nil?
        lines << t.call('sheet.fitness_attractiveness_unknown')
      end
      lines << t.call('sheet.values')
      if domain.adult?
        attempts = raw.fetch('alternative_ability_attempts', [])
        attempts.each_with_index do |attempt, index|
          lines << I18n.t(locale, 'sheet.alternative_ability', number: index + 1, ability: translate.call(attempt['subability']), dice: attempt['dice'].join(', '), value: AlternativeAbilities.score(attempt), rolls: attempt['illness_rolls'].join(', '))
          lines << t.call('sheet.alternative_ability_pending') if AlternativeAbilities.analyze(attempt)['pending'].positive?
        end
        count = attempts.sum { |attempt| AlternativeAbilities.analyze(attempt)['accepted_rolls'].count { |roll| roll < 999 } }
        lines << t.call('sheet.alternative_ability_conflict') if count > AlternativeAbilities::LIMIT
      end
      Rules::ABILITIES.each do |ability, names|
        mean = means.fetch(ability)
        group_modifier = domain.abilities.group_modifier(ability)
        group_display = group_modifier.nil? ? '?' : format('%+d', group_modifier)
        mean_display = domain.abilities.ability_resolved?(ability) ? mean : '?'
        lines << "#{translate.call(ability).upcase}  #{mean_display} / #{group_display}"
        names.each do |sub_name|
          score = adjusted[ability][sub_name]
          modifier = domain.abilities.skill_modifier(ability, sub_name)
          display_modifier = modifier.nil? ? '?' : format('%+d', modifier)
          score_display = domain.abilities.ability_resolved?(sub_name) ? score : '?'
          lines << format('  %-28s %3d / %3s / %s', translate.call(sub_name), domain.abilities.base_scores[ability][sub_name], score_display, display_modifier)
          raw.fetch('ability_override_history', []).each do |override|
            next unless override['group'] == ability && override['subability'] == sub_name

            lines << I18n.t(locale, 'sheet.ability_manual_override', previous: override['previous'], value: override['value'], attempts: override['after_attempt'])
          end
          if domain.abilities.original_rolls
            dice = domain.abilities.original_rolls.fetch(ability).fetch(sub_name)
            lines << I18n.t(locale, 'sheet.ability_original_rolls', dice: dice.join(', '))
          end
          if ability == 'Charisma' && sub_name != 'Rhetorical'
            description = domain.abilities.charisma_description(sub_name)
            lines << I18n.t(locale, 'sheet.charisma_description', value: description ? t.call("charisma_description.#{description}") : '?')
          end
        end
        if ability == 'Physique'
          health = domain.abilities.health_details
          if health
            lines << I18n.t(locale, 'sheet.health_intoxication', value: format('%+d', health['intoxication_modifier']))
            lines << I18n.t(locale, 'sheet.health_immunity', value: health['illness_immunity_percent'])
          end
        elsif ability == 'Dexterity'
          precision = domain.abilities.finger_precision
          lines << I18n.t(locale, 'sheet.finger_precision', value: precision.to_s) if precision
          details = domain.abilities.agility_details
          if details
            lines << I18n.t(locale, 'sheet.agility_details', attacks: details['brawling_attacks'].to_s, seconds: details['stand_seconds'])
          end
          recovery = domain.abilities.sleep_recovery
          lines << I18n.t(locale, 'sheet.sleep_recovery', value: recovery) unless recovery.nil?
          speech = domain.abilities.enunciation_details
          if speech
            lines << I18n.t(locale, 'sheet.maximum_speech', value: speech['maximum_speech'])
            casting = speech['casting_percent']
            lines << (casting.nil? ? t.call('sheet.casting_unable') : I18n.t(locale, 'sheet.casting_time', value: format('%+d', casting)))
          end
        elsif ability == 'Charisma'
          speech = domain.abilities.average_speech
          if speech
            key = speech.length == 1 ? 'sheet.average_speech' : 'sheet.average_speech_choices'
            lines << I18n.t(locale, key, value: speech.join(' / '))
          end
        elsif ability == 'Intelligence'
          vocabulary = domain.abilities.vocabulary_limit
          lines << I18n.t(locale, 'sheet.vocabulary_limit', value: vocabulary ? t.call("vocabulary_limit.#{vocabulary}") : '?')
          math = domain.abilities.math_level
          lines << I18n.t(locale, 'sheet.math_potential', value: t.call("math_level.#{math}")) if math
          lines << I18n.t(locale, 'sheet.math_potential', value: '?') unless domain.abilities.ability_resolved?('Math')
          spatial = adjusted[ability]['Spatial']
          assembly = domain.abilities.object_assembly
          if assembly
            lines << I18n.t(locale, 'sheet.object_assembly', value: assembly)
          elsif !domain.abilities.ability_resolved?('Spatial')
            lines << I18n.t(locale, 'sheet.object_assembly', value: '?')
          elsif (1..6).cover?(spatial)
            lines << t.call('sheet.object_assembly_unavailable')
          end
        elsif ability == 'Wisdom'
          hours = domain.abilities.rest_hours
          lines << I18n.t(locale, 'sheet.rest_hours', value: hours) unless hours.nil?
          example = domain.abilities.common_sense_example
          lines << I18n.t(locale, 'sheet.common_sense_example', value: t.call("common_sense_example.#{example}")) if example
          memory = domain.abilities.earliest_memory
          lines << I18n.t(locale, "sheet.memory.#{memory[0]}", value: memory[1]) if memory
          if memory && memory[0] == 'age_years' && domain.anatomy.has_age? && domain.anatomy.age_years < memory[1]
            lines << t.call('sheet.memory_age_conflict')
          end
        end
        lines << ''
      end
      lines << t.call('sheet.disposition').upcase
      disposition = domain.abilities.adjusted_disposition
      if disposition
        lines << format('  %-28s %3d / %3d', t.call('sheet.ethicality'), domain.abilities.base_disposition['Ethicality'], disposition['Ethicality'])
        lines << format('  %-28s %3d / %3d', t.call('sheet.morality'), domain.abilities.base_disposition['Morality'], disposition['Morality'])
        profile = domain.abilities.disposition_profile
        if profile
          lines << I18n.t(locale, 'sheet.disposition_profile', ethicality: t.call("disposition.ethicality.#{profile.ethicality}"), morality: t.call("disposition.morality.#{profile.morality}"))
        end
      else
        lines << "  #{t.call('sheet.legacy')}"
      end
      lines << ''
      lines << t.call('sheet.temperament').upcase
      temperament = domain.abilities.adjusted_temperament
      Rules::TEMPERAMENTS.each do |temp_name|
        lines << format('  %-28s %3d / %3s', translate.call(temp_name), domain.abilities.base_temperament[temp_name], temperament[temp_name] || '?')
      end
      ranking = domain.abilities.temperament_ranking
      dominant = ranking && ranking['dominant'].map { |temp_name| translate.call(temp_name) }.join(' / ')
      if !ranking
        lines << t.call('sheet.temperament_unresolved')
      elsif ranking['top_tie']
        lines << I18n.t(locale, 'sheet.temperament_top_tie', value: dominant)
      else
        lines << I18n.t(locale, 'sheet.temperament_dominant', value: dominant)
        secondary = ranking['secondary'].map { |temp_name| translate.call(temp_name) }.join(' / ')
        key = ranking['secondary'].length > 1 ? 'sheet.temperament_secondary_tie' : 'sheet.temperament_secondary'
        lines << I18n.t(locale, key, value: secondary)
      end
      lines.join("\n") + "\n"
    end

    def self.occupation_requirement_lines(character, id:, locale:)
      requirements = OccupationRequirements.evaluate(character, id: id)
      restrictions = OccupationRequirements.restrictions(character, id: id)
      if requirements.nil?
        lines = []
        spell_rows = restrictions.select { |entry| entry['type'] == 'spell_level_1' }
        lines << I18n.t(locale, 'sheet.occupation_ability_unknown') if spell_rows.empty?
        spell_rows.each do |requirement|
          status = I18n.t(locale, "sheet.requirement_status.#{requirement['status']}")
          lines << I18n.t(locale, 'sheet.occupation_ability_requirement', ability: I18n.name(locale, requirement['ability']), minimum: requirement['minimum'], current: requirement['current'] || '?', status: status)
        end
        return lines.concat(occupation_restriction_lines(restrictions, locale: locale))
      end

      lines = requirements.empty? ? [I18n.t(locale, 'sheet.occupation_ability_none')] : requirements.map do |requirement|
        status = I18n.t(locale, "sheet.requirement_status.#{requirement['status']}")
        if requirement['type'] == 'bench_press_body_weight'
          weight = requirement['minimum']
          weight = weight&.positive? ? format('%.2f', weight).tr('.', I18n.t(locale, 'meta.decimal_separator')) : '?'
          I18n.t(locale, 'sheet.occupation_bench_requirement', current: requirement['current'] || '?', weight: weight, status: status)
        elsif requirement['type'] == 'gladiator_culture_age'
          I18n.t(locale, 'sheet.occupation_gladiator_culture_age', status: status)
        elsif requirement['type'] == 'chancellor_priesthood'
          I18n.t(locale, 'sheet.occupation_chancellor_priesthood', status: status)
        else
          I18n.t(locale, 'sheet.occupation_ability_requirement', ability: I18n.name(locale, requirement['ability']), minimum: requirement['minimum'], current: requirement['current'] || '?', status: status)
        end
      end
      lines << I18n.t(locale, 'sheet.bench_press_anomaly') if requirements.any? { |requirement| requirement['anomalous'] }
      pending = OccupationRequirements.catalog.fetch(id)['unresolved']
      lines << I18n.t(locale, "sheet.occupation_ability_pending.#{pending}") if pending && !%w[bench_press_body_weight gladiator_culture_age chancellor_priesthood].include?(pending)
      lines.concat(occupation_restriction_lines(restrictions, locale: locale))
      lines
    end

    def self.occupation_restriction_lines(restrictions, locale:)
      restrictions.filter_map do |entry|
        status = I18n.t(locale, "sheet.requirement_status.#{entry['status']}")
        case entry['type']
        when 'race'
          if entry['allowed_races']
            races = entry['allowed_races'].map { |name| I18n.name(locale, name) }.join(', ')
            I18n.t(locale, 'sheet.occupation_race_allowed', races: races, status: status)
          else
            races = entry['excluded_races'].map { |name| I18n.name(locale, name) }.join(', ')
            I18n.t(locale, 'sheet.occupation_race_excluded', races: races, status: status)
          end
        when 'gender'
          I18n.t(locale, 'sheet.occupation_gender_requirement', gender: I18n.name(locale, entry['required']), status: status)
        when 'disposition'
          I18n.t(locale, 'sheet.occupation_disposition_requirement', status: status)
        when 'min_age'
          I18n.t(locale, 'sheet.occupation_min_age_requirement', minimum: entry['minimum'], current: entry['current'] || '?', status: status)
        end
      end
    end

    def self.requirement_text(requirement, locale:, specialization: nil)
      value = requirement['minimum']
      description = case requirement['type']
                    when 'skill_modifier'
                      I18n.t(locale, 'sheet.requirement_skill', name: I18n.t(locale, "skills.#{requirement['skill_id']}"), value: value)
                    when 'ability_score'
                      I18n.t(locale, 'sheet.requirement_ability', name: I18n.name(locale, requirement['ability']), value: value)
                    when 'literacy'
                      I18n.t(locale, 'sheet.requirement_literacy')
                    when 'creation_points'
                      I18n.t(locale, 'sheet.requirement_points', value: value)
                    when 'weapon_points'
                      I18n.t(locale, 'sheet.requirement_weapon', name: specialization || I18n.t(locale, 'sheet.specialty_unknown'), value: value)
                    when 'caster_occupation'
                      I18n.t(locale, 'sheet.requirement_caster')
                    else
                      I18n.t(locale, 'sheet.requirement_manual')
                    end
      I18n.t(locale, 'sheet.requirement_line', requirement: description, status: I18n.t(locale, "sheet.requirement_status.#{requirement['status']}"))
    end

    def self.skill_entry_values(entry, raw, locale:)
      id = entry.id
      specialty = entry.specialization
      label = I18n.t(locale, "skills.#{id}")
      label = "#{label} (#{specialty})" if specialty
      label = "#{label} (#{I18n.t(locale, 'sheet.specialty_unknown')})" if specialty.nil? && SkillLedger.specialized?(id)
      modifier = if entry.native_speech
                   I18n.t(locale, 'sheet.native_no_check')
                 elsif %w[armor_general_type armor_specific].include?(id) && specialty
                   I18n.t(locale, 'sheet.armor_no_check')
                 elsif !entry.definition.check?
                   I18n.t(locale, 'sheet.no_skill_check')
                 elsif entry.total_modifier.nil?
                   '?'
                 else
                   format('%+d', entry.total_modifier)
                 end
      { name: label, points: entry.invested_points, racial: AnakimTraits.missing_skill_traits?(raw, skill: id) ? '?' : format('%+d', entry.racial_bonus), occupational: entry.occupation_unknown ? '?' : entry.occupational_points, modifier: modifier }
    end

    def self.unlisted_skill_values(id, definition, raw, locale:)
      base = definition.base_modifier(raw)
      curve = definition.learning_curve
      related = definition.effective_abilities(raw)&.map { |ability| I18n.name(locale, ability) }&.join(', ') || '?'
      { name: I18n.t(locale, "skills.#{id}"), related: related, base: !definition.check? ? I18n.t(locale, 'sheet.no_skill_check') : (base.nil? ? '?' : format('%+d', base)), curve: curve.nil? ? '?' : curve, specialty: SkillLedger.specialized?(id) ? I18n.t(locale, 'sheet.unlisted_specialty_required') : '' }
    end

    def self.read(path)
      Rules.validate!(JSON.parse(File.read(path, encoding: 'UTF-8')))
    end

    def self.write(path, character)
      raw = character.is_a?(Domain::Character) ? character.to_h : character
      Rules.validate!(raw)
      write_text(path, JSON.pretty_generate(raw))
    end

    def self.write_text(path, text)
      write_binary(path, text.encode('UTF-8'))
    end

    def self.write_binary(path, data)
      target = File.expand_path(path)
      target = File.realpath(target) if File.symlink?(target)
      mode = File.stat(target).mode & 0o777 if File.file?(target)
      Tempfile.create(['.fatal-save-', '.tmp'], File.dirname(target)) do |file|
        file.binmode
        file.write(data)
        file.chmod(mode) if mode
        file.flush
        file.fsync
        file.close
        File.rename(file.path, target)
      end
      data.bytesize
    end
  end
end
