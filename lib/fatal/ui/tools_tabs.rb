# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Builds fully localized JavaFX Dice Roller, Campaigns, Aedile, Compendium, Event Log, and Settings tabs.

module Fatal
  module UI
    # Builds and wires interactive tool tabs for dice rolling, campaigns, compendium, Aedile tools, history, and settings.
    class ToolsTabs
      QUICK_DICE = %w[1d4 1d6 1d8 1d10 1d12 1d20 1d100 1d1000 3d10 2d100 10d100/5].freeze

      COMPENDIUM_LIMIT = 250

      def initialize(host)
        @host = host
        @dice_history = []
        @history_filter = :all
        @aedile_npcs = []
        @last_comp_adult = nil
        @comp_searched = false
      end

      def self.advance_tracker_effects(tracker, clock:, added_rounds:)
        return tracker if tracker.nil?

        return Combat::CombatTracker.new(
          round: tracker.round, turn_index: tracker.turn_index,
          clock: clock, combatants: tracker.combatants, events: tracker.events
        ) unless added_rounds.positive?

        new_events = tracker.events.dup
        updated_combatants = tracker.combatants.map do |combatant|
          updated_effects, tick_events = Effects::EffectEngine.advance(combatant.effects, rounds: added_rounds)
          tick_events.each do |ev|
            new_events << {
              'type' => "effect_#{ev.type}",
              'round' => tracker.round,
              'combatant_id' => combatant.id,
              'effect_id' => ev.effect_id,
              'target' => ev.target,
              'amount' => ev.amount
            }.freeze
          end
          combatant.with(effects: updated_effects)
        end
        Combat::CombatTracker.new(
          round: tracker.round, turn_index: tracker.turn_index,
          clock: clock, combatants: updated_combatants, events: new_events
        )
      end

      def self.filter_history_entries(entries, filter)
        expected = case filter
                   when :rolls then :roll
                   when :combat then :combat
                   else nil
                   end
        entries.reverse.select do |entry|
          next true if expected.nil?

          entry.is_a?(Hash) && entry[:category] == expected
        end
      end

      def self.normalize_inventory_item(entry:, spec:, race: nil)
        catalog_id = entry.kind == :weapons_melee ? "weapon_#{entry.id}" : entry.id
        known_catalog = Inventory.catalog.key?(catalog_id)
        weight_r = if Armor.catalog.key?(entry.id) && race
                     Armor.weight_for(entry.id, race: race)
                   elsif spec['weight'].nil?
                     nil
                   else
                     Rational(spec['weight'].to_s)
                   end
        raise Error.new('errors.invalid_inventory') if weight_r.nil?

        canonical_name = if spec['name'].is_a?(String) && !spec['name'].strip.empty?
                           spec['name'].strip
                         elsif entry.kind == :weapons_melee
                           I18n.t(:en, "weapons.#{entry.id}")
                         elsif known_catalog
                           I18n.t(:en, "equipment.#{catalog_id}")
                         else
                           I18n.t(:en, "equipment.#{entry.id}")
                         end
        item = {
          'name' => canonical_name,
          'quantity' => 1,
          'weight' => weight_r.to_f,
          'equipped' => false,
          'purchased' => false
        }
        item['price_sp'] = spec['price_sp'] unless spec['price_sp'].nil?
        item['catalog_id'] = catalog_id if known_catalog
        item
      end

      def snapshot_state
        {
          dice_history: @dice_history.map(&:dup),
          history_filter: @history_filter,
          dice_expr: @dice_expr&.text.to_s,
          dice_seed: @dice_seed&.text.to_s,
          dice_th: @dice_th&.text.to_s,
          dice_cmp_index: @dice_cmp&.selection_model&.selected_index,
          dice_result: capture_result_card(@dice_result_card),
          camp_name: @camp_name&.text.to_s,
          camp_notes: @camp_notes&.text.to_s,
          camp_result: capture_result_card(@camp_result_card),
          comp_query: @comp_query&.text.to_s,
          comp_kind: @comp_kind ? @comp_kinds[@comp_kind.selection_model.selected_index] : :all,
          comp_detail: capture_result_card(@comp_detail_card),
          aedile_mode_index: @aedile_mode&.selection_model&.selected_index,
          aedile_count: @aedile_count&.text.to_s,
          aedile_race_index: @aedile_race&.selection_model&.selected_index,
          aedile_gender_index: @aedile_gender&.selection_model&.selected_index,
          aedile_age: @aedile_age&.text.to_s,
          aedile_seed: @aedile_seed&.text.to_s,
          aedile_npcs: @aedile_npcs.dup,
          aedile_result: capture_result_card(@aedile_result_card)
        }
      end

      def restore_state(snapshot)
        return unless snapshot.is_a?(Hash)

        @dice_history = Array(snapshot[:dice_history]).map(&:dup)
        render_dice_history_grid
        @history_filter = snapshot[:history_filter] || :all
        sync_history_filter_styles
        refresh_history

        @dice_expr.text = snapshot[:dice_expr] if @dice_expr && snapshot[:dice_expr]
        @dice_seed.text = snapshot[:dice_seed] if @dice_seed && snapshot[:dice_seed]
        @dice_th.text = snapshot[:dice_th] if @dice_th && snapshot[:dice_th]
        if @dice_cmp && snapshot[:dice_cmp_index].is_a?(Integer) && snapshot[:dice_cmp_index] >= 0
          @dice_cmp.selection_model.select(snapshot[:dice_cmp_index])
        end
        restore_result_card(@dice_result_card, snapshot[:dice_result])

        @camp_name.text = snapshot[:camp_name] if @camp_name && snapshot[:camp_name]
        @camp_notes.text = snapshot[:camp_notes] if @camp_notes && snapshot[:camp_notes]
        restore_result_card(@camp_result_card, snapshot[:camp_result])

        if @comp_kind && snapshot[:comp_kind] && (k_idx = @comp_kinds.index(snapshot[:comp_kind]))
          @comp_kind.selection_model.select(k_idx)
        end
        @comp_query.text = snapshot[:comp_query] if @comp_query && snapshot[:comp_query]
        search_compendium_ui if (!@comp_query&.text.to_s.strip.empty?) || (snapshot[:comp_kind] && snapshot[:comp_kind] != :all)
        restore_result_card(@comp_detail_card, snapshot[:comp_detail]) if snapshot[:comp_detail] && !@comp_searched

        restore_combo_index(@aedile_mode, snapshot[:aedile_mode_index])
        @aedile_count.text = snapshot[:aedile_count] if @aedile_count && snapshot[:aedile_count]
        restore_combo_index(@aedile_race, snapshot[:aedile_race_index])
        restore_combo_index(@aedile_gender, snapshot[:aedile_gender_index])
        @aedile_age.text = snapshot[:aedile_age] if @aedile_age && snapshot[:aedile_age]
        @aedile_seed.text = snapshot[:aedile_seed] if @aedile_seed && snapshot[:aedile_seed]
        @aedile_npcs = Array(snapshot[:aedile_npcs])
        render_aedile_npc_grid unless @aedile_npcs.empty?
        restore_result_card(@aedile_result_card, snapshot[:aedile_result])
      end

      def build(store:, state:, index:)
        @store = store
        @state = state
        @index = index
        {
          campaigns: campaigns_tab,
          aedile: aedile_tab,
          compendium: compendium_tab,
          dice: dice_tab,
          history: history_tab,
          settings: settings_tab
        }
      end

      def refresh_history
        return unless @history_grid

        items = self.class.filter_history_entries(@state[:events], @history_filter)
        rows = items.first(120).map do |entry|
          if entry.is_a?(Hash)
            [entry[:time] || '-', entry[:message].to_s]
          elsif entry.to_s =~ /\A\[(\d{2}:\d{2}:\d{2})\]\s*(.*)\z/
            [Regexp.last_match(1), Regexp.last_match(2)]
          else
            ['-', entry.to_s]
          end
        end
        BookTheme.populate_table(@history_grid, [t('ui.workspace.table.time'), t('ui.workspace.table.event')], rows, empty_text: t('ui.workspace.history.empty'), grow_col: 1)
      end

      def sync_compendium_adult_gate
        return unless @comp_grid && @comp_detail_card

        adult = @host.active_adult?
        return if @last_comp_adult == adult

        @last_comp_adult = adult
        if @comp_searched
          search_compendium_ui
        elsif !adult
          BookTheme.update_result_card(@comp_detail_card, title: t('ui.workspace.compendium.inspector_title'), summary: t('ui.workspace.compendium.select_hint'))
        end
      end

      def refresh_campaign
        clock = @state[:campaign].world_clock
        if @camp_rounds_kpi
          @camp_rounds_kpi[:value].text = clock.elapsed_rounds.to_s
          @camp_hours_kpi[:value].text = clock.elapsed_hours.to_s
          @camp_days_kpi[:value].text = clock.elapsed_days.to_s
        end
        if @camp_result_card
          BookTheme.update_result_card(
            @camp_result_card,
            badge: @state[:campaign].name,
            badge_variant: :solid,
            summary: "#{t('ui.workspace.campaigns.active')}: #{@state[:campaign].name}\n#{t('ui.workspace.campaigns.clock_line', rounds: clock.elapsed_rounds, hours: clock.elapsed_hours, days: clock.elapsed_days)}"
          )
        end
        if @camp_meta_box
          camp = @state[:campaign]
          @camp_meta_box.children.set_all(BookTheme.kv_list([
                                                              [t('ui.workspace.campaigns.party_label'), camp.party_ids.empty? ? '-' : camp.party_ids.join(', ')],
                                                              [t('ui.workspace.campaigns.npc_label'), camp.npc_ids.size.to_s],
                                                              [t('ui.workspace.campaigns.treasure_label'), camp.treasure_log.size.to_s]
                                                            ]))
        end
        refresh_campaign_list
      end

      private

      def campaigns_tab
        @camp_rounds_kpi = BookTheme.kpi_card(t('ui.workspace.campaigns.rounds_kpi'), '0')
        @camp_hours_kpi = BookTheme.kpi_card(t('ui.workspace.campaigns.hours_kpi'), '0')
        @camp_days_kpi = BookTheme.kpi_card(t('ui.workspace.campaigns.days_kpi'), '0')

        @camp_name = field_input(prompt: t('ui.workspace.campaigns.name_prompt'), id: 'camp-name', text: @state[:campaign].name)
        @camp_notes = TextArea.new
        @camp_notes.id = 'camp-notes'
        @camp_notes.prompt_text = t('ui.workspace.campaigns.notes_prompt')
        @camp_notes.pref_row_count = 3
        @camp_notes.wrap_text = true
        @camp_notes.text = @state[:campaign].notes
        @camp_meta_box = VBox.new(4.0)
        @camp_result_card = BookTheme.result_card(t('ui.workspace.campaigns.clock_title'), summary_id: 'camp-output', empty_text: '-')
        @camp_list_grid = GridPane.new
        @camp_list_grid.id = 'camp-list-grid'

        save_btn = @host.ui_button('ui.workspace.campaigns.save', id: 'camp-save', primary: true) { save_campaign_ui }
        add_party_btn = @host.ui_button('ui.workspace.campaigns.add_party', id: 'camp-add-party') { add_active_party_ui }
        r_btn = @host.ui_button('ui.workspace.campaigns.adv_round', id: 'clock-adv-round') { advance_clock_ui(rounds: 1) }
        r10_btn = @host.ui_button('ui.workspace.campaigns.adv_10_rounds', id: 'clock-adv-10-rounds') { advance_clock_ui(rounds: 10) }
        h_btn = @host.ui_button('ui.workspace.campaigns.adv_hour', id: 'clock-adv-hour') { advance_clock_ui(hours: 1) }
        d_btn = @host.ui_button('ui.workspace.campaigns.adv_day', id: 'clock-adv-day') { advance_clock_ui(days: 1) }

        refresh_campaign
        content = vbox(
          BookTheme.equal_grid([@camp_rounds_kpi[:card], @camp_hours_kpi[:card], @camp_days_kpi[:card]], columns: 3),
          BookTheme.action_flow(@camp_name, save_btn, add_party_btn, r_btn, r10_btn, h_btn, d_btn),
          @camp_result_card[:card],
          BookTheme.section_box(t('ui.workspace.campaigns.details_header'), @camp_meta_box, @camp_notes),
          BookTheme.section_box(t('ui.workspace.campaigns.saved_table'), @camp_list_grid)
        )
        tab('ui.workspace.tabs.campaigns', 'tab-campaigns', BookTheme.scrollable(content))
      end

      def refresh_campaign_list
        return unless @camp_list_grid

        list = @store.list_campaigns
        rows = list.map do |cid|
          btn = BookTheme.compact_button(t('ui.workspace.characters.load'), primary: true) do
            loaded = @store.load_campaign(cid)
            @state[:campaign] = loaded
            @camp_name.text = loaded.name
            @camp_notes.text = loaded.notes if @camp_notes
            if loaded.tracker.is_a?(Hash)
              @state[:tracker] = Combat::CombatTracker.from_h(loaded.tracker)
            end
            refresh_campaign
            @host.refresh(@host.active_character)
            @host.record_event(t('ui.workspace.campaigns.loaded_event', name: loaded.name))
          rescue StandardError => e
            @host.ui_error(e)
          end
          [cid, btn]
        end
        BookTheme.populate_table(@camp_list_grid, [t('ui.workspace.table.campaign'), t('ui.workspace.table.actions')], rows, empty_text: t('ui.workspace.campaigns.empty'))
      end

      def add_active_party_ui
        char = @host.require_character
        saved_id = @host.active_workspace_char_id.to_s.strip
        member_id = saved_id.empty? ? char['name'].to_s.strip : saved_id
        raise Error.new('errors.invalid_campaign') if member_id.empty?

        @state[:campaign] = @state[:campaign].add_party_member(member_id)
        refresh_campaign
        @host.record_event(t('ui.workspace.campaigns.added_party_event', name: member_id))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def save_campaign_ui
        tracker_data = @state[:tracker]&.combatants&.any? ? @state[:tracker].to_h : nil
        updated = @state[:campaign].with(
          name: @camp_name.text.to_s.strip,
          notes: @camp_notes ? @camp_notes.text.to_s : @state[:campaign].notes,
          tracker: tracker_data
        )
        @state[:campaign] = updated
        @store.save_campaign(updated)
        refresh_campaign
        @host.record_event(t('ui.workspace.campaigns.saved_event', name: updated.name))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def advance_clock_ui(rounds: 0, hours: 0, days: 0)
        before_rounds = @state[:campaign].world_clock.elapsed_rounds
        res = @state[:campaign].world_clock.advance(
          rounds: rounds, hours: hours, days: days,
          effects: @state[:effects], character: @host.active_character,
          rule_settings: @host.rule_settings
        )
        added_rounds = res.clock.elapsed_rounds - before_rounds
        @state[:campaign] = @state[:campaign].with(world_clock: res.clock)
        @state[:effects] = res.effects
        @state[:tracker] = self.class.advance_tracker_effects(@state[:tracker], clock: res.clock, added_rounds: added_rounds) if @state[:tracker]
        @host.apply_character(res.character, note: nil) if res.character && res.days_crossed.positive?
        refresh_campaign
        @host.record_event(t('ui.workspace.campaigns.advanced_event', rounds: rounds, hours: hours, days: days, crossed: res.days_crossed))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def aedile_tab
        @aedile_mode = ComboBox.new
        @aedile_mode.id = 'aedile-mode'
        @aedile_modes = %w[fixed_100 average wide]
        @aedile_modes.each { |m| @aedile_mode.items.add(t("ui.workspace.aedile.modes.#{m}")) }
        @aedile_mode.selection_model.select(0)
        @aedile_count = field_input(prompt: t('ui.workspace.aedile.count_prompt'), id: 'aedile-batch-count', text: '3')
        @aedile_count.pref_column_count = 4
        @aedile_race = ComboBox.new
        @aedile_race.id = 'aedile-npc-race'
        @aedile_race_keys = [nil] + Fatal::Rules::RACES.map(&:first)
        @aedile_race.items.add(@host.display('Random'))
        @aedile_race_keys[1..].each { |r| @aedile_race.items.add(@host.display(r)) }
        @aedile_race.selection_model.select(@aedile_race_keys.index('Human') || 0)

        @aedile_gender = ComboBox.new
        @aedile_gender.id = 'aedile-npc-gender'
        @aedile_gender_keys = [nil, 'Male', 'Female']
        @aedile_gender.items.add(@host.display('Random'))
        @aedile_gender.items.add(@host.display('Male'))
        @aedile_gender.items.add(@host.display('Female'))
        @aedile_gender.selection_model.select(0)

        @aedile_age = field_input(prompt: t('ui.workspace.generator.use_age_prompt'), id: 'aedile-npc-age', text: '20')
        @aedile_age.pref_column_count = 4
        @aedile_seed = field_input(prompt: t('ui.workspace.dice.seed_prompt'), id: 'aedile-npc-seed', text: '')
        @aedile_seed.pref_column_count = 6

        @aedile_result_card = BookTheme.result_card(t('ui.workspace.aedile.result_title'), summary_id: 'aedile-output', empty_text: '-')
        @aedile_npc_grid = GridPane.new
        @aedile_npc_grid.id = 'aedile-npc-grid'
        BookTheme.populate_table(@aedile_npc_grid, npc_table_headers, [], empty_text: t('ui.workspace.aedile.no_npcs'), grow_col: 1)

        roll_btn = @host.ui_button('ui.workspace.aedile.roll_ability', id: 'aedile-roll-ability') { aedile_roll_ability }
        npc_lvl_btn = @host.ui_button('ui.workspace.aedile.roll_npc_level', id: 'aedile-roll-npc-level') { aedile_roll_npc_level }
        batch_btn = @host.ui_button('ui.workspace.aedile.batch_npc', id: 'aedile-batch-run', primary: true) { aedile_batch_run }
        pwr_btn = @host.ui_button('ui.workspace.aedile.powerless', id: 'aedile-powerless-check') { aedile_powerless_check }

        content = vbox(
          BookTheme.action_flow(@aedile_mode, roll_btn, npc_lvl_btn, pwr_btn),
          BookTheme.action_flow(@aedile_race, @aedile_gender, @aedile_age, @aedile_seed, @aedile_count, batch_btn),
          @aedile_result_card[:card],
          BookTheme.section_box(t('ui.workspace.aedile.npc_table'), @aedile_npc_grid)
        )
        tab('ui.workspace.tabs.aedile', 'tab-aedile', BookTheme.scrollable(content))
      end

      def aedile_roll_ability
        mode = @aedile_modes[@aedile_mode.selection_model.selected_index] || 'fixed_100'
        mode_label = t("ui.workspace.aedile.modes.#{mode}")
        score = AedileTools.quick_ability_score(mode: mode.to_sym)
        summary = t('ui.workspace.aedile.ability_result', mode: mode_label, score: score)
        BookTheme.update_result_card(
          @aedile_result_card,
          badge: score.to_s,
          badge_variant: :solid,
          dice: [score],
          summary: summary
        )
        @host.publish_roll(title: t('ui.workspace.aedile.roll_ability'), dice: [score], total: score, badge: mode_label, variant: :solid)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def aedile_roll_npc_level
        race = (@host.active_character || {})['race'] || 'Human'
        lvl = SocialRules.roll_npc_level(race: race)
        val = lvl ? lvl.to_s : t('ui.workspace.common.unresolved')
        summary = t('ui.workspace.aedile.npc_level_result', race: @host.display(race), level: val)
        BookTheme.update_result_card(
          @aedile_result_card,
          badge: t('ui.workspace.aedile.level_badge', level: val),
          badge_variant: :ok,
          summary: summary
        )
        @host.publish_roll(title: t('ui.workspace.aedile.roll_npc_level'), total: val, badge: @host.display(race), variant: :ok)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def aedile_batch_run
        count = Integer(@aedile_count.text.to_s.strip, 10)
        race = @aedile_race ? @aedile_race_keys[@aedile_race.selection_model.selected_index] : nil
        gender = @aedile_gender ? @aedile_gender_keys[@aedile_gender.selection_model.selected_index] : nil
        age_txt = @aedile_age ? @aedile_age.text.to_s.strip : '20'
        age_years = age_txt.empty? ? 20 : Integer(age_txt, 10)
        seed_txt = @aedile_seed ? @aedile_seed.text.to_s.strip : ''
        seed = seed_txt.empty? ? Random.new_seed : Integer(seed_txt, 10)
        npcs = AedileTools.generate_npc_batch(count: count, race: race, gender: gender, age_years: age_years, seed: seed)
        @aedile_npcs = npcs
        summary = npcs.each_with_index.map { |c, i| "#{i + 1}. #{c['name']} (#{@host.display(c['race'])}, #{@host.display(c['gender'])})" }.join("\n")
        BookTheme.update_result_card(
          @aedile_result_card,
          badge: t('ui.workspace.aedile.npc_count_badge', count: npcs.size),
          badge_variant: :solid,
          summary: summary
        )
        render_aedile_npc_grid
        @host.record_event(t('ui.workspace.aedile.batch_event', count: npcs.size))
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_creation_mode'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def render_aedile_npc_grid
        return unless @aedile_npc_grid

        rows = @aedile_npcs.each_with_index.map do |npc, idx|
          btn = BookTheme.compact_button(t('ui.workspace.generator.load_char'), primary: true) do
            @host.bind_workspace_character_id(nil)
            @host.apply_character(npc, note: t('ui.workspace.aedile.loaded_npc_event', name: npc['name']))
          end
          [idx + 1, npc['name'], @host.display(npc['race']), @host.display(npc['gender']), npc.dig('age', 'years') || '?', btn]
        end
        BookTheme.populate_table(@aedile_npc_grid, npc_table_headers, rows, empty_text: t('ui.workspace.aedile.no_npcs'), grow_col: 1)
      end

      def aedile_powerless_check
        char = @host.require_character
        flag = AedileTools.powerless?(char)
        answer = t(flag ? 'ui.workspace.common.yes' : 'ui.workspace.common.no')
        badge_txt = t(flag ? 'ui.workspace.aedile.powerless_yes' : 'ui.workspace.aedile.powerless_no')
        BookTheme.update_result_card(
          @aedile_result_card,
          badge: badge_txt,
          badge_variant: flag ? :warn : :ok,
          summary: t('ui.workspace.aedile.powerless_result', answer: answer)
        )
      rescue StandardError => e
        @host.ui_error(e)
      end

      def compendium_tab
        @comp_kind = ComboBox.new
        @comp_kind.id = 'compendium-kind'
        @comp_kinds = [:all] + Compendium::Index::KINDS
        @comp_kinds.each do |k|
          label = k == :all ? t('ui.workspace.compendium.all_kinds') : t("ui.workspace.compendium.kinds.#{k}")
          @comp_kind.items.add(label)
        end
        @comp_kind.selection_model.select(0)
        @comp_kind.set_on_action { search_compendium_ui }

        @comp_query = field_input(prompt: t('ui.workspace.compendium.query_prompt'), id: 'compendium-query', text: '')
        HBox.set_hgrow(@comp_query, Priority::ALWAYS)
        @comp_query.set_on_action { search_compendium_ui }
        @comp_count_label = BookTheme.classed(Label.new('-'), 'result-body')
        @comp_count_label.id = 'compendium-results'

        @comp_detail_card = BookTheme.result_card(t('ui.workspace.compendium.inspector_title'), summary_id: 'compendium-detail', empty_text: t('ui.workspace.compendium.select_hint'))
        @comp_grid = GridPane.new
        @comp_grid.id = 'compendium-grid'
        BookTheme.populate_table(@comp_grid, compendium_headers, [], empty_text: t('ui.workspace.compendium.select_hint'), grow_col: 1)

        search_btn = @host.ui_button('ui.workspace.compendium.search', id: 'compendium-search', primary: true) { search_compendium_ui }
        clear_btn = @host.ui_button('ui.tray.clear', id: 'compendium-clear') do
          @comp_query.text = ''
          @comp_kind.selection_model.select(0)
          search_compendium_ui
        end
        search_row = hbox(@comp_kind, @comp_query, search_btn, clear_btn)
        search_row.alignment = Pos::CENTER_LEFT
        content = vbox(
          search_row,
          @comp_count_label,
          @comp_detail_card[:card],
          BookTheme.section_box(t('ui.workspace.compendium.results_table'), @comp_grid)
        )
        tab('ui.workspace.tabs.compendium', 'tab-compendium', BookTheme.scrollable(content))
      end

      def search_compendium_ui
        kind_sel = @comp_kinds[@comp_kind.selection_model.selected_index] || :all
        kind = kind_sel == :all ? nil : kind_sel
        q = @comp_query.text.to_s.strip
        adult = @host.active_adult?
        @last_comp_adult = adult
        @comp_searched = true
        matches = @index.search(kind: kind, query: q.empty? ? nil : q, locale: @host.locale, adult: adult)
        preview = matches.first(5).map(&:name).join(', ')
        shown = [matches.size, COMPENDIUM_LIMIT].min
        count_text = "#{t('ui.workspace.compendium.count', count: matches.size)} #{preview}".strip
        count_text = "#{count_text} | #{t('ui.workspace.compendium.truncated', shown: shown, total: matches.size)}" if matches.size > COMPENDIUM_LIMIT
        @comp_count_label.text = count_text

        rows = matches.first(COMPENDIUM_LIMIT).map do |entry|
          actions = BookTheme.action_flow(
            BookTheme.compact_button(t('ui.workspace.actions.inspect'), primary: true) { inspect_compendium_entry(entry) },
            (%i[equipment_common armor weapons_melee equipment_missile food_beverages barding].include?(entry.kind) ? BookTheme.compact_button(t('ui.workspace.compendium.add_to_inv')) { add_compendium_to_inventory(entry) } : nil)
          )
          [t("ui.workspace.compendium.kinds.#{entry.kind}"), entry.name, entry.source_page ? t('ui.workspace.common.page_ref', page: entry.source_page) : '-', actions]
        end
        BookTheme.populate_table(@comp_grid, compendium_headers, rows, empty_text: t('ui.workspace.compendium.no_matches'), grow_col: 1)
        if matches.first
          inspect_compendium_entry(matches.first)
        else
          BookTheme.update_result_card(@comp_detail_card, title: t('ui.workspace.compendium.inspector_title'), summary: t('ui.workspace.compendium.no_matches'))
        end
      rescue StandardError => e
        @host.ui_error(e)
      end

      def inspect_compendium_entry(entry)
        return if !@host.active_adult? && (entry.tags.include?('adult') || (entry.data.is_a?(Hash) && entry.data['adult']))

        refs = @index.references_for(kind: entry.kind, id: entry.id, adult: @host.active_adult?)
        kind_label = t("ui.workspace.compendium.kinds.#{entry.kind}")
        lines = [t('ui.workspace.compendium.meta_line', kind: kind_label, page: entry.source_page || '?')]
        merged = {}
        merged.merge!(entry.data) if entry.data.is_a?(Hash)
        merged.merge!(refs) if refs.is_a?(Hash)

        display_keys = %w[weight price_sp level discipline magic_points range duration attack_type general_type type]
        display_keys.each do |k|
          val = merged[k]
          next if val.nil? || (val.respond_to?(:empty?) && val.empty?)

          formatted = format_compendium_value(k, val)
          lines << "#{t("ui.workspace.compendium.fields.#{k}")}: #{formatted}"
        end

        BookTheme.update_result_card(
          @comp_detail_card,
          title: entry.name,
          badge: kind_label,
          badge_variant: :solid,
          summary: lines.join("\n")
        )
      end

      def format_compendium_value(key, value)
        case key
        when 'discipline'
          localize_optional("magic.disciplines.#{value}", value)
        when 'range'
          Fatal::SpellBook.display_range(value, locale: @host.locale)
        when 'duration'
          Fatal::SpellBook.display_duration(value, locale: @host.locale)
        when 'attack_type'
          localize_optional("ui.attack_check.type.#{value}", value)
        when 'general_type'
          localize_optional("weapon_types.#{value}", value)
        when 'type'
          localize_optional("alchemy.poison_types.#{value}", value)
        else
          value.is_a?(Array) ? value.join(', ') : value.to_s
        end
      end

      def localize_optional(key, fallback)
        val = Fatal::I18n.t(@host.locale, key)
        val == key ? fallback.to_s : val
      end

      def add_compendium_to_inventory(entry)
        char = @host.require_character
        spec = entry.data.is_a?(Hash) ? entry.data : {}
        item = self.class.normalize_inventory_item(entry: entry, spec: spec, race: char['race'])
        updated = Inventory.replace(char, char.fetch('inventory', []).map(&:dup) + [item])
        @host.apply_character(updated, note: t('ui.workspace.compendium.added_event', name: entry.name))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def dice_tab
        quick_flow = BookTheme.action_flow(
          QUICK_DICE.map do |expr|
            BookTheme.compact_button(expr, style_class: 'dice-preset-btn') do
              @dice_expr.text = expr
              roll_dice_ui
            end
          end
        )

        presets_flow = BookTheme.action_flow(
          BookTheme.compact_button(t('ui.workspace.dice.hit_location')) { roll_hit_location_ui },
          BookTheme.compact_button(t('ui.workspace.dice.fumble')) { roll_fumble_preset_ui },
          BookTheme.compact_button(t('ui.workspace.dice.disease')) { roll_disease_preset_ui },
          BookTheme.compact_button(t('ui.workspace.dice.alcohol')) { roll_alcohol_preset_ui },
          BookTheme.compact_button(t('ui.workspace.dice.phobia')) { roll_phobia_preset_ui }
        )

        @dice_expr = field_input(prompt: '3d10+5', id: 'dice-expr', text: '3d10+5')
        @dice_seed = field_input(prompt: t('ui.workspace.dice.seed_prompt'), id: 'dice-seed', text: '')
        @dice_seed.pref_column_count = 8
        @dice_th = field_input(prompt: t('ui.workspace.dice.th_prompt'), id: 'dice-th', text: '')
        @dice_th.pref_column_count = 5
        @dice_cmp = ComboBox.new
        @dice_cmp.id = 'dice-cmp'
        %w[>= <= > < ==].each { |op| @dice_cmp.items.add(op) }
        @dice_cmp.selection_model.select(0)

        @dice_result_card = BookTheme.result_card(t('ui.workspace.dice.result_title'), summary_id: 'dice-output', empty_text: '-')
        @dice_history_grid = GridPane.new
        @dice_history_grid.id = 'dice-history-grid'
        BookTheme.populate_table(@dice_history_grid, dice_history_headers, [], empty_text: t('ui.tray.no_rolls'), grow_col: 3)

        roll_btn = @host.ui_button('ui.workspace.dice.roll', id: 'dice-roll-button', primary: true) { roll_dice_ui }
        @dice_expr.set_on_action { roll_dice_ui }

        content = vbox(
          BookTheme.section_box(t('ui.workspace.dice.quick_bar'), quick_flow),
          BookTheme.section_box(t('ui.workspace.dice.presets_bar'), presets_flow),
          BookTheme.section_box(
            t('ui.workspace.dice.custom_bar'),
            BookTheme.action_flow(@dice_expr, @dice_seed, @dice_th, @dice_cmp, roll_btn)
          ),
          @dice_result_card[:card],
          BookTheme.section_box(t('ui.workspace.dice.history_title'), @dice_history_grid)
        )
        tab('ui.workspace.tabs.dice', 'tab-dice', BookTheme.scrollable(content))
      end

      def roll_dice_ui
        expr = @dice_expr.text.to_s.strip
        seed_txt = @dice_seed.text.to_s.strip
        seed = seed_txt.empty? ? nil : Integer(seed_txt, 10)
        th_txt = @dice_th.text.to_s.strip
        engine = Core::DiceEngine.new(seed: seed)

        if th_txt.empty?
          res = engine.roll(expr)
          dice_vals = res.rolls.map(&:value)
          summary = t('ui.workspace.dice.summary', expr: res.expression, total: res.total, modifier: res.modifier, dice: dice_vals.join(', '))
          record_dice_result(title: res.expression, badge: res.total.to_s, variant: :solid, dice: dice_vals, summary: summary, expr: res.expression)
        else
          th = Integer(th_txt, 10)
          op = (@dice_cmp.selection_model.selected_item || '>=').to_sym
          chk = engine.check(expression: expr, target: th, comparison: op)
          res = chk.roll_result
          dice_vals = res.rolls.map(&:value)
          status = t(chk.success? ? 'ui.workspace.common.success' : 'ui.workspace.common.fail')
          summary = t('ui.workspace.dice.check_summary', expr: res.expression, op: op, target: th, total: chk.total, status: status)
          record_dice_result(title: "#{res.expression} #{op} #{th}", badge: "#{chk.total} (#{status})", variant: chk.success? ? :ok : :fail, dice: dice_vals, summary: summary, expr: res.expression)
        end
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_dice_expression'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_hit_location_ui
        race = (@host.active_character || {})['race'] || 'Human'
        roll = Core::DiceEngine.new.roll('1d100').total
        hit = Vitality.hit_location(race: race, roll: roll)
        zone = hit ? hit.fetch('zone') : 'upper_torso'
        z_name = localize_zone(zone)
        record_dice_result(
          title: t('ui.workspace.dice.hit_location'),
          badge: z_name,
          variant: :solid,
          dice: [roll],
          summary: t('ui.workspace.dice.hit_location_result', sides: 100, roll: roll, zone: z_name),
          category: :combat
        )
      end

      def roll_fumble_preset_ui
        r = Core::DiceEngine.new.roll('1d100').total
        res = Combat::CombatRules.resolve_fumble(r)
        cause = t("ui.workspace.combat.fumble_causes.#{res['cause']}")
        record_dice_result(
          title: t('ui.workspace.dice.fumble'),
          badge: "d100: #{r}",
          variant: :fail,
          dice: [r],
          summary: t('ui.workspace.combat.fumble_result', page: res['source_page'], roll: r, cause: cause),
          category: :combat
        )
      end

      def roll_disease_preset_ui
        res = Diseases.roll
        disease_name = localize_optional("diseases.#{res['id']}", res['name'] || res['id'].to_s.tr('_', ' ').capitalize)
        record_dice_result(
          title: t('ui.workspace.dice.disease'),
          badge: "d100: #{res['roll']}",
          variant: :warn,
          dice: [res['roll']],
          summary: t('ui.workspace.health.disease_result', name: disease_name, page: res['source_page'] || '?', extra: '')
        )
      end

      def roll_alcohol_preset_ui
        char = @host.require_character
        health = Rules.adjusted_abilities(char).dig('Physique', 'Health')
        res = Intoxication.roll_alcohol_check(race: char['race'], gender: char['gender'], health_score: health)
        raise Error.new('errors.invalid_ability') unless res

        status = t(res['passed'] ? 'ui.workspace.health.sober' : 'ui.workspace.health.intoxicated')
        record_dice_result(
          title: t('ui.workspace.dice.alcohol'),
          badge: status,
          variant: res['passed'] ? :ok : :fail,
          dice: res['dice'],
          summary: t('ui.workspace.health.alcohol_result', page: res['source_page'], total: res['total'], threshold: res['threshold'], status: status)
        )
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_phobia_preset_ui
        char = @host.require_character
        drive = Rules.adjusted_abilities(char).dig('Wisdom', 'Drive')
        res = Phobias.trigger_check(drive_score: drive)
        raise Error.new('errors.invalid_ability') unless res

        status = t(res['passed'] ? 'ui.workspace.dice.phobia_resisted' : 'ui.workspace.dice.phobia_triggered')
        record_dice_result(
          title: t('ui.workspace.dice.phobia'),
          badge: status,
          variant: res['passed'] ? :ok : :fail,
          dice: res['dice'],
          summary: t('ui.workspace.dice.phobia_result', page: res['source_page'], total: res['total'], threshold: res['threshold'], status: status)
        )
      rescue StandardError => e
        @host.ui_error(e)
      end

      def record_dice_result(title:, badge:, variant:, dice:, summary:, expr: nil, category: :roll)
        BookTheme.update_result_card(@dice_result_card, title: title, badge: badge, badge_variant: variant, dice: dice, summary: summary)
        @host.publish_roll(title: title, dice: dice, total: badge, badge: expr ? t('ui.workspace.tabs.dice') : nil, variant: variant, expr: expr)
        @dice_history.unshift({ title: title, dice: dice.join(', '), badge: badge, summary: summary, expr: expr })
        @dice_history = @dice_history.first(25)
        render_dice_history_grid
        @host.record_event(summary, category: category)
      end

      def render_dice_history_grid
        return unless @dice_history_grid

        rows = @dice_history.map do |item|
          reroll_node = if item[:expr]
                          BookTheme.compact_button(t('ui.workspace.dice.reroll')) do
                            @dice_expr.text = item[:expr]
                            roll_dice_ui
                          end
                        else
                          '-'
                        end
          [item[:title], item[:dice], item[:badge], item[:summary], reroll_node]
        end
        BookTheme.populate_table(@dice_history_grid, dice_history_headers, rows, empty_text: t('ui.tray.no_rolls'), grow_col: 3)
      end

      def history_tab
        @history_grid = GridPane.new
        @history_grid.id = 'history-grid'

        @history_filter_btns = {}
        all_btn = @host.ui_button('ui.workspace.history.filter_all', id: 'history-filter-all') { set_history_filter(:all) }
        rolls_btn = @host.ui_button('ui.workspace.history.filter_rolls', id: 'history-filter-rolls') { set_history_filter(:rolls) }
        combat_btn = @host.ui_button('ui.workspace.history.filter_combat', id: 'history-filter-combat') { set_history_filter(:combat) }
        @history_filter_btns = { all: all_btn, rolls: rolls_btn, combat: combat_btn }
        clear_btn = @host.ui_button('ui.workspace.history.clear', id: 'history-clear') do
          @state[:events].clear
          refresh_history
        end

        sync_history_filter_styles
        refresh_history
        content = vbox(
          BookTheme.action_flow(all_btn, rolls_btn, combat_btn, clear_btn),
          BookTheme.section_box(t('ui.workspace.history.table_title'), @history_grid)
        )
        tab('ui.workspace.tabs.history', 'tab-history', BookTheme.scrollable(content))
      end

      def set_history_filter(filter)
        @history_filter = filter
        sync_history_filter_styles
        refresh_history
      end

      def sync_history_filter_styles
        return unless @history_filter_btns

        @history_filter_btns.each do |key, btn|
          if key == @history_filter
            btn.style_class.add('active-filter') unless btn.style_class.contains('active-filter')
          else
            btn.style_class.remove('active-filter')
          end
        end
      end

      def settings_tab
        rs = @host.rule_settings
        @set_falling = option_combo('setting-falling', 'falling', Core::RuleSettings::FALLING_OPTIONS, rs.falling_human_terminal)
        @set_tourmaline = option_combo('setting-tourmaline', 'tourmaline', Core::RuleSettings::TOURMALINE_OPTIONS, rs.green_tourmaline_sp)
        @set_enc_gap = option_combo('setting-encumbrance-gap', 'encumbrance', Core::RuleSettings::ENCUMBRANCE_GAP_OPTIONS, rs.encumbrance_gap_policy)
        @set_calendar = option_combo('setting-calendar', 'calendar', Core::RuleSettings::CALENDAR_OPTIONS, rs.calendar_month_days)
        @set_coin_weight = option_combo('setting-coin-weight', 'coin_weight', Core::RuleSettings::COIN_WEIGHT_OPTIONS, rs.coin_weight_policy)

        form_grid = GridPane.new
        form_grid.hgap = 12
        form_grid.vgap = 8
        c0 = ColumnConstraints.new
        c0.hgrow = Priority::NEVER
        c1 = ColumnConstraints.new
        c1.hgrow = Priority::ALWAYS
        c1.fill_width = true
        form_grid.column_constraints.add_all(c0, c1)
        [
          [t('ui.workspace.settings.falling_label'), @set_falling],
          [t('ui.workspace.settings.tourmaline_label'), @set_tourmaline],
          [t('ui.workspace.settings.encumbrance_gap_label'), @set_enc_gap],
          [t('ui.workspace.settings.calendar_label'), @set_calendar],
          [t('ui.workspace.settings.coin_weight_label'), @set_coin_weight]
        ].each_with_index do |(label_txt, combo), idx|
          lbl = BookTheme.classed(Label.new(label_txt), 'field-label')
          lbl.label_for = combo
          lbl.min_width = 250
          combo.pref_width = 430
          combo.max_width = Float::INFINITY
          form_grid.add(lbl, 0, idx)
          form_grid.add(combo, 1, idx)
        end

        apply_rules_btn = @host.ui_button('ui.workspace.settings.apply_rules', id: 'settings-apply-rules', primary: true) { apply_rule_settings_ui }
        export_btn = @host.ui_button('ui.actions.export_html', id: 'settings-export-html') { @host.export_html }

        @settings_note = BookTheme.classed(Label.new(t('ui.workspace.settings.adult_gate_note')), 'kv-val')
        @settings_note.id = 'settings-info'
        @settings_note.wrap_text = true
        @settings_player_note = BookTheme.classed(Label.new(t('ui.workspace.settings.player_rules_note')), 'kv-val')
        @settings_player_note.id = 'settings-player-note'
        @settings_player_note.wrap_text = true
        @settings_kv_box = VBox.new(4.0)
        refresh_settings_info

        rules_box = BookTheme.section_box(
          t('ui.workspace.settings.rule_overrides_header'),
          form_grid,
          BookTheme.action_flow(apply_rules_btn, export_btn)
        )
        rules_box.id = 'settings-rules-box'
        @host.register_aedile_node(rules_box)
        @host.register_player_node(@settings_player_note)
        info_box = BookTheme.section_box(t('ui.workspace.settings.info_header'), @settings_note, @settings_player_note, @settings_kv_box)
        tab('ui.workspace.tabs.settings', 'tab-settings', BookTheme.scrollable(vbox(rules_box, info_box)))
      end

      def option_combo(id, group, options, current)
        cb = ComboBox.new
        cb.id = id
        options.each { |opt| cb.items.add(t("ui.workspace.settings.options.#{group}.#{opt}")) }
        cb.selection_model.select(options.index(current) || 0)
        cb
      end

      def apply_rule_settings_ui
        updated = Core::RuleSettings.new(
          falling_human_terminal: Core::RuleSettings::FALLING_OPTIONS[@set_falling.selection_model.selected_index] || :table_8d8,
          green_tourmaline_sp: Core::RuleSettings::TOURMALINE_OPTIONS[@set_tourmaline.selection_model.selected_index] || :table_1000,
          encumbrance_gap_policy: Core::RuleSettings::ENCUMBRANCE_GAP_OPTIONS[@set_enc_gap.selection_model.selected_index] || :unresolved,
          calendar_month_days: Core::RuleSettings::CALENDAR_OPTIONS[@set_calendar.selection_model.selected_index] || :unresolved,
          coin_weight_policy: Core::RuleSettings::COIN_WEIGHT_OPTIONS[@set_coin_weight.selection_model.selected_index] || :coins_240_per_lb
        )
        @host.update_rule_settings(updated)
        refresh_settings_info
      rescue StandardError => e
        @host.ui_error(e)
      end

      def refresh_settings_info
        rs = @host.rule_settings
        pairs = [
          [t('ui.workspace.settings.falling_label'), t("ui.workspace.settings.options.falling.#{rs.falling_human_terminal}")],
          [t('ui.workspace.settings.tourmaline_label'), t("ui.workspace.settings.options.tourmaline.#{rs.green_tourmaline_sp}")],
          [t('ui.workspace.settings.encumbrance_gap_label'), t("ui.workspace.settings.options.encumbrance.#{rs.encumbrance_gap_policy}")],
          [t('ui.workspace.settings.calendar_label'), t("ui.workspace.settings.options.calendar.#{rs.calendar_month_days}")],
          [t('ui.workspace.settings.coin_weight_label'), t("ui.workspace.settings.options.coin_weight.#{rs.coin_weight_policy}")],
          [t('ui.workspace.settings.workspace_dir_label'), @store.root_dir],
          [t('ui.workspace.settings.compendium_count_label'), Compendium::Index::KINDS.size.to_s]
        ]
        @settings_kv_box.children.set_all(BookTheme.kv_list(pairs))
      end

      def localize_zone(zone)
        key = %w[head face].include?(zone.to_s) ? "sheet.armor_zone.#{zone}" : "body_parts.#{zone}"
        t(key)
      end

      def npc_table_headers
        ['#', t('ui.workspace.table.name'), t('ui.workspace.table.race'), t('ui.workspace.table.gender'), t('ui.workspace.table.age'), t('ui.workspace.table.actions')]
      end

      def compendium_headers
        [t('ui.workspace.table.category'), t('ui.workspace.table.name'), t('ui.workspace.table.page'), t('ui.workspace.table.actions')]
      end

      def dice_history_headers
        [t('ui.workspace.table.expression'), t('ui.workspace.table.dice'), t('ui.workspace.table.result'), t('ui.workspace.table.details'), t('ui.workspace.table.actions')]
      end

      def tab(key, id, content)
        t_obj = Tab.new(t(key))
        t_obj.id = id
        t_obj.content = content
        t_obj
      end

      def vbox(*children)
        box = VBox.new(16.0)
        box.padding = Insets.new(18, 22, 22, 22)
        box.children.add_all(*children)
        box
      end

      def hbox(*children)
        box = HBox.new(10.0)
        box.children.add_all(*children)
        box
      end

      def field_input(prompt:, id:, text: '')
        tf = TextField.new
        tf.id = id
        tf.prompt_text = prompt
        tf.text = text
        tf
      end

      def restore_combo_index(combo, index)
        return unless combo && index.is_a?(Integer) && index >= 0 && index < combo.items.size

        combo.selection_model.select(index)
      end

      def capture_result_card(handle)
        return nil unless handle

        variant = %i[ok warn fail solid neutral].find { |v| handle[:badge].style_class.contains("badge-#{v}") } || :neutral
        {
          title: handle[:title].text.to_s,
          badge: handle[:badge].visible? ? handle[:badge].text.to_s : nil,
          badge_variant: variant,
          dice: handle[:dice_pane].visible? ? handle[:dice_pane].children.map { |n| n.text.to_s } : [],
          summary: handle[:summary].text.to_s
        }
      end

      def restore_result_card(handle, data)
        return unless handle && data.is_a?(Hash)

        BookTheme.update_result_card(
          handle,
          title: data[:title],
          badge: data[:badge],
          badge_variant: data[:badge_variant] || :neutral,
          dice: data[:dice] || [],
          summary: data[:summary].to_s
        )
      end

      def t(key, **values)
        @host.send(:t, key, **values)
      end
    end
  end
end
