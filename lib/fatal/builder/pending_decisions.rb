# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives pending decisions from an immutable character snapshot.

module Fatal
  module Builder
    PendingDecision = Data.define(:id, :category, :severity, :source_page, :metadata)

    # Collects unresolved player choices, Referee rulings, lethal edge rolls, and book conflicts.
    module PendingDecisions
      def self.collect(character_or_hash)
        character = Domain::Character.from(character_or_hash)
        decisions = []
        collect_name(character, decisions)
        if AnakimTraits.missing_skill_traits?(character.snapshot.raw_data)
          page = AnakimTraits.missing_skill_traits?(character.snapshot.raw_data, skill: 'sexual_adeptness') ? 13 : 15
          decisions << PendingDecision.new(id: :anakim_skill_traits_missing, category: :legacy_backfill, severity: :warning, source_page: page, metadata: {}.freeze)
        end
        if AnakimTraits.missing_social?(character.snapshot.raw_data)
          decisions << PendingDecision.new(id: :anakim_social_traits_missing, category: :legacy_backfill, severity: :warning, source_page: 15, metadata: {}.freeze)
        end
        if AnakimTraits.missing_eyes?(character.snapshot.raw_data)
          decisions << PendingDecision.new(id: :anakim_eyes_missing, category: :legacy_backfill, severity: :warning, source_page: 14, metadata: {}.freeze)
        end
        if AnakimTraits.missing_misc?(character.snapshot.raw_data)
          raw = character.snapshot.raw_data
          index = raw.fetch('anakim_traits').each_index.find do |i|
            (AnakimTraits::PENALTY_ABILITIES.key?(raw['anakim_traits'][i]) || raw['anakim_traits'][i] == 88) && AnakimTraits.misc_roll_at(raw, i).nil?
          end
          decisions << PendingDecision.new(id: :anakim_misc_missing, category: :legacy_backfill, severity: :warning, source_page: AnakimTraits.page(raw['anakim_traits'][index]), metadata: {}.freeze)
        end
        if AnakimTraits.missing_natural_weapons?(character.snapshot.raw_data)
          decisions << PendingDecision.new(id: :anakim_natural_weapons_missing, category: :legacy_backfill, severity: :warning, source_page: 15, metadata: {}.freeze)
        end
        if AnakimTraits.missing_appearance?(character.snapshot.raw_data)
          page = AnakimTraits.missing_appearance?(character.snapshot.raw_data, ability: 'Facial') ? 13 : 15
          decisions << PendingDecision.new(id: :anakim_appearance_missing, category: :legacy_backfill, severity: :warning, source_page: page, metadata: {}.freeze)
        end
        if AnakimTraits.missing_wisdom?(character.snapshot.raw_data)
          decisions << PendingDecision.new(id: :anakim_wisdom_missing, category: :legacy_backfill, severity: :warning, source_page: 15, metadata: {}.freeze)
        end
        collect_vitality_and_body(character, decisions)
        collect_occupation_and_social(character, decisions)
        unless character.wealth.has_inventory?
          decisions << PendingDecision.new(id: :inventory_pending, category: :player_choice, severity: :info, source_page: 403, metadata: {}.freeze)
        else
          purchased = character.wealth.items.select { |item| item['purchased'] }
          if purchased.any? { |item| !item.key?('price_sp') }
            decisions << PendingDecision.new(id: :inventory_price_pending, category: :player_choice, severity: :warning, source_page: 403, metadata: {}.freeze)
          end
          funds = character.life_path.starting_funds_sp
          known_cost = Inventory.known_cost(purchased)
          if funds && known_cost > funds
            decisions << PendingDecision.new(id: :inventory_budget_exceeded, category: :referee_ruling, severity: :warning, source_page: 147, metadata: {}.freeze)
          end
        end
        collect_marital_status(character, decisions)
        collect_sexuality(character, decisions)
        collect_debauchery(character, decisions)
        collect_cup_size(character, decisions)
        collect_sexual_measurements(character, decisions)
        collect_vaginal_circumference(character, decisions)
        collect_anal_measurements(character, decisions)
        collect_hymen_resistance(character, decisions)
        collect_chest_measurements(character, decisions)
        collect_mental_illnesses(character, decisions)
        collect_skills_and_languages(character, decisions)
        collect_magic_and_conflicts(character, decisions)
        decisions.freeze
      end

      def self.collect_name(character, decisions)
        entry = character.snapshot.raw_data.fetch('name_roll_history', []).last
        return unless Names.pending_resolution?(entry)
        if entry.key?('candidates')
          troll = entry['race'] == 'Troll, Subterranean'
          page = troll ? 962 : (entry['roll'] <= 753 ? 955 : 956)
          id = troll ? :troll_name_conflict : :elf_name_conflict
          decisions << PendingDecision.new(id: id, category: :book_conflict, severity: :warning, source_page: page, metadata: { options: entry['candidates'] }.freeze)
          return
        end

        page = entry['rolls'][1] == 120 ? 950 : 951
        decisions << PendingDecision.new(id: :surname_conflict, category: :book_conflict, severity: :warning, source_page: page, metadata: { options: entry['surname_candidates'] }.freeze)
      end

      def self.collect_sexuality(character, decisions)
        sexuality = character.life_path.sexuality
        return unless sexuality && sexuality['status'] != 'resolved'

        status = sexuality['status']
        decisions << PendingDecision.new(id: "sexuality_#{status}".to_sym, category: status == 'conflict' ? :book_conflict : (status == 'outside_table' ? :referee_ruling : :player_choice), severity: %w[conflict outside_table].include?(status) ? :warning : :info, source_page: 155, metadata: {}.freeze
        )
      end

      def self.collect_marital_status(character, decisions)
        result = character.life_path.marital_status
        status = result['status']
        unless %w[resolved not_applicable age_unknown].include?(status)
          decisions << PendingDecision.new(id: "marital_status_#{status}".to_sym, category: :player_choice, severity: :info, source_page: 149, metadata: {}.freeze)
        end
        return unless result['age_conflict']

        decisions << PendingDecision.new(id: :marital_status_age_conflict, category: :referee_ruling, severity: :warning, source_page: 149, metadata: {}.freeze)
      end

      def self.collect_debauchery(character, decisions)
        result = character.life_path.debauchery
        return unless result && result['status'] != 'resolved'

        decisions << PendingDecision.new(id: "debauchery_#{result['status']}".to_sym, category: :player_choice, severity: :info, source_page: 156, metadata: {}.freeze
        )
      end

      def self.collect_cup_size(character, decisions)
        cup = character.anatomy.cup_size
        return unless cup && cup['status'] != 'resolved'

        status = cup['status']
        decisions << PendingDecision.new(id: "cup_size_#{status}".to_sym, category: %w[chest_ambiguous missing_body_features outside_table].include?(status) ? :referee_ruling : :player_choice, severity: %w[chest_ambiguous missing_body_features outside_table].include?(status) ? :warning : :info, source_page: %w[chest_ambiguous missing_body_features].include?(status) ? 45 : 50, metadata: {}.freeze
        )
      end

      def self.collect_sexual_measurements(character, decisions)
        result = character.anatomy.sexual_measurements
        return unless result && result['status'] != 'resolved'

        status = result['status']
        decisions << PendingDecision.new(id: "sexual_measurements_#{status}".to_sym, category: status == 'table_conflict' ? :book_conflict : :player_choice, severity: status == 'missing_roll' ? :info : :warning, source_page: status == 'crotch_scope_pending' || status == 'missing_body_features' ? 45 : 54, metadata: {}.freeze
        )
      end

      def self.collect_vaginal_circumference(character, decisions)
        result = character.anatomy.vaginal_circumference
        return unless result && result['status'] != 'resolved'

        status = result['status']
        decisions << PendingDecision.new(id: "vaginal_circumference_#{status}".to_sym, category: %w[missing_table_entry outside_table].include?(status) ? :referee_ruling : :player_choice, severity: %w[missing_table_entry outside_table].include?(status) ? :warning : :info, source_page: 51, metadata: {}.freeze
        )
      end

      def self.collect_anal_measurements(character, decisions)
        result = character.anatomy.anal_measurements
        return unless result && result['status'] != 'resolved'

        status = result['status']
        decisions << PendingDecision.new(id: "anal_measurements_#{status}".to_sym, category: status == 'outside_table' ? :referee_ruling : :player_choice, severity: status == 'outside_table' ? :warning : :info, source_page: 52, metadata: {}.freeze
        )
      end

      def self.collect_hymen_resistance(character, decisions)
        result = character.anatomy.hymen_resistance
        return unless result && result['status'] == 'missing_roll'

        decisions << PendingDecision.new(id: :hymen_resistance_missing_roll, category: :player_choice, severity: :info, source_page: 53, metadata: {}.freeze)
      end

      def self.collect_chest_measurements(character, decisions)
        result = character.anatomy.chest_measurements
        return unless result && result['status'] != 'resolved'

        status = result['status']
        decisions << PendingDecision.new(id: "chest_measurements_#{status}".to_sym, category: status == 'outside_table' ? :referee_ruling : :player_choice, severity: status == 'outside_table' ? :warning : :info, source_page: 50, metadata: {}.freeze)
      end

      def self.collect_mental_illnesses(character, decisions)
        attempts = character.snapshot.raw_data.fetch('alternative_ability_attempts', [])
        illness_count = attempts.sum do |entry|
          AlternativeAbilities.analyze(entry)['accepted_rolls'].count { |roll| roll < 999 }
        end
        if character.adult? && illness_count > AlternativeAbilities::LIMIT
          decisions << PendingDecision.new(id: :alternative_ability_illness_limit_conflict, category: :book_conflict, severity: :warning, source_page: 100, metadata: { count: illness_count }.freeze)
        end
        if character.adult? && (attempt = attempts.last)
          pending = AlternativeAbilities.analyze(attempt)['pending']
          if pending.positive?
            decisions << PendingDecision.new(id: :alternative_ability_illness_pending, category: :player_choice, severity: :warning, source_page: 100, metadata: { pending: pending }.freeze)
          end
        end
        (character.life_path.mental_illnesses || []).each_with_index do |episode, index|
          if episode['pending'].positive?
            decisions << PendingDecision.new(id: :mental_illness_roll_pending, category: :player_choice, severity: :info, source_page: 145, metadata: { episode: index }.freeze)
          end
          episode['items'].each_with_index do |item, item_index|
            decisions << PendingDecision.new(id: :mental_illness_effects_unresolved, category: :referee_ruling, severity: :warning, source_page: 145, metadata: { episode: index }.freeze)
            next unless item['id'] == 'anorexia_nervosa'
            next if character.snapshot.raw_data.fetch('mental_anorexia_rolls', []).any? { |entry| entry['episode'] == index && entry['item'] == item_index }

            decisions << PendingDecision.new(id: :anorexia_mortality_roll_pending, category: :player_choice, severity: :info, source_page: 131, metadata: { episode: index, item: item_index }.freeze)
          end
        end
      end

      def self.collect_vitality_and_body(character, decisions)
        anatomy = character.anatomy
        if character.supports?(:hair_details) && anatomy.has_age?
          if anatomy.hair_type.nil?
            decisions << PendingDecision.new(id: :hair_type_unresolved, category: :referee_ruling, severity: :warning, source_page: 46, metadata: {}.freeze)
          end
          if anatomy.hair_length&.first == 'unknown'
            decisions << PendingDecision.new(id: :hair_length_unresolved, category: :referee_ruling, severity: :warning, source_page: 45, metadata: {}.freeze)
          end
        end
        if anatomy.nonpositive_weight?
          decisions << PendingDecision.new(id: :nonpositive_weight, category: :lethal_roll, severity: :warning, source_page: 41, metadata: { weight_pounds: anatomy.current_body.fetch('weight_pounds') }.freeze
          )
        end
        if anatomy.has_body? && !anatomy.life_points.nil? && !anatomy.life_points.positive?
          decisions << PendingDecision.new(id: :nonpositive_life_points, category: :lethal_roll, severity: :warning, source_page: 472, metadata: { life_points: anatomy.life_points }.freeze
          )
        end
        if anatomy.has_body? && anatomy.life_points&.positive? && anatomy.head_face_percent.nil?
          decisions << PendingDecision.new(id: :head_face_proportion_pending, category: :referee_ruling, severity: :info, source_page: 44, metadata: {}.freeze
          )
        end
        if (feature = anatomy.facial_feature) && (feature['modifier'].nil? || feature['id'] == 'overlap_nose')
          decisions << PendingDecision.new(id: :facial_feature_conflict, category: :book_conflict, severity: :warning, source_page: 48, metadata: { feature_id: feature['id'] }.freeze
          )
        end
        (anatomy.allergies || []).each do |allergy|
          next unless allergy['type'] == 'mammals' && allergy['specific_species'] && allergy['species'].nil?

          decisions << PendingDecision.new(id: :mammal_allergy_species_pending, category: :player_choice, severity: :info, source_page: 58, metadata: { allergy_index: allergy['index'] }.freeze
          )
        end
      end

      def self.collect_occupation_and_social(character, decisions)
        occ = character.occupation
        return unless occ.supported?

        case occ.status
        when 'pending_choice'
          decisions << PendingDecision.new(id: :occupation_choice_pending, category: :player_choice, severity: :warning, source_page: 200, metadata: { option_count: occ.options.size }.freeze
          )
        when 'ambiguous'
          decisions << PendingDecision.new(id: :occupation_roll_overlap, category: :book_conflict, severity: :warning, source_page: 204, metadata: { roll: occ.result['roll'], options: occ.result['options'].dup.freeze }.freeze
          )
        when 'pending_review'
          decisions << PendingDecision.new(id: :occupation_restricted_review, category: :referee_ruling, severity: :warning, source_page: 203, metadata: {}.freeze
          )
        when 'no_eligible'
          decisions << PendingDecision.new(id: :occupation_no_eligible, category: :referee_ruling, severity: :warning, source_page: 200, metadata: {}.freeze
          )
        end
        if occ.racial_conflict?
          decisions << PendingDecision.new(id: :racial_vs_social_occupation_conflict, category: :referee_ruling, severity: :warning, source_page: 28, metadata: { racial_id: occ.racial_id, active_source: occ.source }.freeze
          )
        end
        (occ.requirements || []).each do |requirement|
          next unless requirement['status'] == 'unmet'

          page = OccupationRequirements.catalog.fetch(occ.id).fetch('source_page')
          if requirement['ability']
            metadata = { ability: requirement['ability'], current: requirement['current'], minimum: requirement['minimum'] }.freeze
            decisions << PendingDecision.new(id: :occupation_ability_unmet, category: :player_choice, severity: :warning, source_page: page, metadata: metadata)
          elsif (id = { 'bench_press_body_weight' => :occupation_bench_unmet, 'gladiator_culture_age' => :occupation_gladiator_age_unmet,
                        'chancellor_priesthood' => :occupation_priesthood_unmet }[requirement['type']])
            decisions << PendingDecision.new(id: id, category: :player_choice, severity: :warning, source_page: page, metadata: {}.freeze)
          end
        end
        if occ.id && (entry = OccupationRequirements.catalog[occ.id])
          page = entry.fetch('source_page')
          OccupationRequirements.restrictions(character.snapshot.raw_data, id: occ.id).each do |restriction|
            next unless restriction['status'] == 'unmet'

            case restriction['type']
            when 'race'
              decisions << PendingDecision.new(id: :occupation_race_unmet, category: :referee_ruling, severity: :warning, source_page: page, metadata: { race: restriction['current'] }.freeze)
            when 'gender'
              decisions << PendingDecision.new(id: :occupation_gender_unmet, category: :referee_ruling, severity: :warning, source_page: page, metadata: { required: restriction['required'] }.freeze)
            when 'disposition'
              decisions << PendingDecision.new(id: :occupation_disposition_unmet, category: :referee_ruling, severity: :warning, source_page: page, metadata: {}.freeze)
            when 'min_age'
              decisions << PendingDecision.new(id: :occupation_age_unmet, category: :referee_ruling, severity: :warning, source_page: page, metadata: { minimum: restriction['minimum'], current: restriction['current'] }.freeze)
            end
          end
        end
        if occ.id == 'gladiator' && (occ.requirements || []).any? { |requirement| requirement['type'] == 'gladiator_culture_age' && requirement['status'] == 'unknown' }
          decisions << PendingDecision.new(id: :gladiator_culture_age_unresolved, category: :referee_ruling, severity: :warning, source_page: 256, metadata: {}.freeze
          )
        end
        if occ.id == 'chancellor' && (occ.requirements || []).any? { |requirement| requirement['type'] == 'chancellor_priesthood' && requirement['status'] == 'unknown' }
          decisions << PendingDecision.new(id: :chancellor_priesthood_unresolved, category: :player_choice, severity: :warning, source_page: 229, metadata: {}.freeze)
        end
        if occ.weapons_pending?
          decisions << PendingDecision.new(id: :occupation_weapons_pending, category: :player_choice, severity: :info, source_page: 206, metadata: { occupation_id: occ.id }.freeze
          )
        end
        if occ.specialties_pending?
          decisions << PendingDecision.new(id: :occupation_specialties_pending, category: :player_choice, severity: :info, source_page: 206, metadata: { keys: occ.pending_specialty_keys }.freeze
          )
        end
        if occ.id == 'schoolmaster' && !(character.snapshot.raw_data['occupation_bonus_rulings'] || []).any? { |entry| entry['occupation'] == 'schoolmaster' && (!SkillLedger::ADULT_SKILLS.include?(entry['skill_id']) || character.adult?)
        }
          decisions << PendingDecision.new(id: :schoolmaster_subject_unresolved, category: :referee_ruling, severity: :warning, source_page: 294, metadata: {}.freeze)
        end
        if occ.id == 'courtesan' && character.adult? && !(character.snapshot.raw_data['occupation_bonus_rulings'] || []).any? { |entry| entry['occupation'] == 'courtesan' && entry['bonus'] == 3 }
          decisions << PendingDecision.new(id: :courtesan_music_unresolved, category: :referee_ruling, severity: :warning, source_page: 237, metadata: {}.freeze)
        end
        if occ.id == 'artist' && !OccupationSkills.artist_skill_available?(character.snapshot.raw_data)
          decisions << PendingDecision.new(id: :artist_skill_pending, category: :player_choice, severity: :info, source_page: 209, metadata: {}.freeze)
        end
      end

      def self.collect_skills_and_languages(character, decisions)
        raw = character.snapshot.raw_data
        if !raw['silence_rule'] && character.skills.invested_entries.any? { |entry| entry.id == 'silence' }
          decisions << PendingDecision.new(id: :silence_rule_pending, category: :book_conflict, severity: :warning, source_page: 378, metadata: { overview_page: 321 }.freeze)
        end
        if !raw.key?('sense_rolls')
          decisions << PendingDecision.new(id: :sense_rolls_missing, category: :player_choice, severity: :info, source_page: 379, metadata: {}.freeze)
        else
          Senses::IDS.each do |id|
            allocated = (raw['skill_allocations'] || []).select { |entry| entry['skill_id'] == id }.sum { |entry| entry['points'] }
            limit = raw.dig('sense_rolls', id, 'investment_limit_roll')
            next unless allocated > limit

            decisions << PendingDecision.new(id: :sense_investment_exceeded, category: :player_choice, severity: :warning, source_page: Senses::PAGES.fetch(id), metadata: { skill_id: id, allocated: allocated, limit: limit }.freeze)
          end
        end
        if RacialSkills::WEAPON_CHOICES.include?(character.race) && !character.snapshot.choice(:racial_weapon)
          decisions << PendingDecision.new(id: :racial_weapon_pending, category: :player_choice, severity: :info, source_page: 12, metadata: { race: character.race }.freeze
          )
        end
        if character.race == 'Ogre, Cliff' && !character.snapshot.choice(:racial_hurl_weapon)
          decisions << PendingDecision.new(id: :racial_hurl_pending, category: :player_choice, severity: :info, source_page: 28, metadata: {}.freeze
          )
        end
        if character.supports?(:native_language) && character.life_path.native_language.nil? && Languages::RACIAL.fetch(character.race) != 'none'
          decisions << PendingDecision.new(id: :native_language_pending, category: :player_choice, severity: :info, source_page: 89, metadata: { racial_family: Languages::RACIAL.fetch(character.race) }.freeze
          )
        end
        if character.skills.has_points? && character.skills.unspent_points.positive?
          decisions << PendingDecision.new(id: :unallocated_skill_points, category: :player_choice, severity: :info, source_page: 315, metadata: { unspent_points: character.skills.unspent_points }.freeze
          )
        end
        if character.supports?(:skill_allocations)
          allocations = raw['skill_allocations'] || []
          allocations.each do |entry|
            status = SkillLedger.practice_status(raw, entry)
            next if status == 'met'

            decisions << PendingDecision.new(id: status == 'unmet' ? :skill_previous_practice_unmet : :skill_previous_practice_unresolved, category: :player_choice, severity: status == 'unmet' ? :warning : :info, source_page: 315, metadata: { year: entry['year'], skill_id: entry['skill_id'], specialization: entry['specialization'] }.freeze)
          end
          allocations.map { |entry| entry['year'] }.uniq.each do |year|
            overflow = SkillLedger.unpracticed_occupation_overflow(raw, year)
            next unless overflow

            decisions << PendingDecision.new(id: :skill_practice_quota_overflow, category: :player_choice, severity: :warning, source_page: 315, metadata: { year: year, overflow: overflow['overflow'] }.freeze)
          end
          ambiguous_rounding = allocations.any? do |entry|
            quota = SkillLedger.occupation_quota(raw, entry['year'])
            quota && quota['min_required'] && quota['min_required'] != quota['max_required']
          end
          if ambiguous_rounding
            decisions << PendingDecision.new(id: :occupation_quota_rounding_unresolved, category: :referee_ruling, severity: :info, source_page: 315, metadata: {}.freeze)
          end
        end
        if character.occupation.supported? && !character.supports?(:occupation_percent_rolls) && character.life_path.year_records.any? { |yr| yr.allocations.any? }
          decisions << PendingDecision.new(id: :missing_occupation_quota_rolls, category: :legacy_backfill, severity: :info, source_page: 200, metadata: {}.freeze
          )
        end
        character.skills.invested_entries.each do |entry|
          if entry.occupation_unknown
            source = { 'doctor' => 242, 'interpreter' => 264, 'druid' => 246, 'courtesan' => 237, 'knight' => 268, 'mercenary' => 276, 'militiaman' => 277, 'soldier' => 300 }[character.occupation.id]
            if source
              decisions << PendingDecision.new(id: :occupation_bonus_unresolved, category: :referee_ruling, severity: :info, source_page: source, metadata: { skill_id: entry.id, specialization: entry.specialization }.freeze)
            end
          end
          next unless entry.id == 'weapon_specific' && entry.specialization

          if WeaponTraining.attack_type(raw, entry.specialization).nil?
            decisions << PendingDecision.new(id: :weapon_attack_type_pending, category: :player_choice, severity: :info, source_page: 394, metadata: { weapon: entry.specialization }.freeze
            )
          end
        end
      end

      def self.collect_magic_and_conflicts(character, decisions)
        grimoire = character.grimoire
        id = character.occupation.id
        known_spells = character.snapshot.raw_data.fetch('known_spells', {})
        if grimoire.caster? && !known_spells.key?(id)
          page = { 'druid' => 244, 'hierophant' => 262, 'chancellor' => 262, 'mage' => 272, 'sorcerer' => 301 }.fetch(id)
          decisions << PendingDecision.new(id: :spell_book_pending, category: :player_choice, severity: :info, source_page: page, metadata: { occupation_id: id }.freeze)
        end
        profile = case id
                  when 'mage' then grimoire.mage_magic
                  when 'sorcerer' then grimoire.sorcery
                  when 'druid' then grimoire.druid_magic
                  end
        if known_spells.key?(id) && profile && (expected = profile['known_spells']) && known_spells[id].length < expected
          page = { 'mage' => 273, 'sorcerer' => 302, 'druid' => 244 }.fetch(id)
          decisions << PendingDecision.new(id: :spell_count_shortfall, category: :player_choice, severity: :warning, source_page: page,
                                           metadata: { recorded: known_spells[id].length, expected: expected }.freeze)
        end
        if grimoire.magic_points&.empty? || grimoire.sorcery&.empty? || grimoire.druid_magic&.empty? || grimoire.mage_magic&.empty?
          decisions << PendingDecision.new(id: :magic_setup_pending, category: :player_choice, severity: :info, source_page: 512, metadata: { occupation_id: character.occupation.id }.freeze
          )
        end
        if grimoire.magic_points && !grimoire.magic_points.empty?
          id = character.occupation.id
          advancement = grimoire.priest? ? grimoire.priest_advancement : grimoire.wizard_advancement
          if advancement&.empty?
            decisions << PendingDecision.new(id: grimoire.priest? ? :priest_advancement_pending : :wizard_advancement_pending, category: :player_choice, severity: :info, source_page: { 'druid' => 244, 'hierophant' => 262, 'chancellor' => 262, 'mage' => 272, 'sorcerer' => 301 }.fetch(id), metadata: { occupation_id: id }.freeze
            )
          end
        end
        spells = grimoire.known_spells
        return if spells.empty?

        catalog = SpellBook.catalog.to_h { |entry| [entry['name'].downcase, entry] }
        spells.each do |spell|
          if spell['source_conflict']
            decisions << PendingDecision.new(id: :spell_source_conflict, category: :book_conflict, severity: :warning, source_page: spell['source_conflict']['page'], metadata: { spell_name: spell['name'] }.freeze)
          end
          pages = { 'catalog' => catalog.dig(spell['name'].downcase, 'page') || 503, 'discipline' => 507,
                    'ability' => { 'mage' => 273, 'sorcerer' => 302, 'druid' => 244, 'hierophant' => 262, 'chancellor' => 262 }.fetch(id),
                    'advancement' => { 'mage' => 272, 'sorcerer' => 301, 'druid' => 244, 'hierophant' => 262, 'chancellor' => 262 }.fetch(id) }
          pages.each do |kind, page|
            next unless spell["#{kind}_status"] == 'unmet'

            decisions << PendingDecision.new(id: "spell_#{kind}_unmet".to_sym, category: :player_choice, severity: :warning,
                                             source_page: page, metadata: { spell_name: spell['name'] }.freeze)
          end
        end
      end

      private_class_method :collect_name, :collect_vitality_and_body, :collect_occupation_and_social, :collect_marital_status, :collect_sexuality, :collect_debauchery, :collect_cup_size, :collect_sexual_measurements, :collect_vaginal_circumference, :collect_anal_measurements, :collect_hymen_resistance, :collect_chest_measurements, :collect_mental_illnesses, :collect_skills_and_languages, :collect_magic_and_conflicts
    end
  end
end
