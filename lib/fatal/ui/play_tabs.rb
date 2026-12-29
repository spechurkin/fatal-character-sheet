# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Builds the 2-column monochrome GhoulApp-style character sheet and fully localized play, combat, health, equipment, magic, generator, and roster tabs.

require 'securerandom'

module Fatal
  module UI
    # Builds and wires interactive tabs for live character play, combat resolution, and rolling.
    class PlayTabs
      DASH_SKILLS_LIMIT = 18
      DASH_LOADOUT_LIMIT = 10

      def initialize(host)
        @host = host
        @skills_show_all = false
        @roster_cache = {}
        @char_mp_keys = {}.compare_by_identity
        @last_mp_char_key = nil
        @last_mp_char_sig = nil
        @econ_selected_inv_index = nil
        @econ_selected_char_key = nil
        @econ_catalog_race = nil
        @spell_adult_flag = nil
        @generated_batch = []
      end

      def self.adult_character?(character)
        !character.nil? && Sexuality.adult?(character)
      end

      def self.eligible_spell_names(adult:)
        SpellBook.catalog.reject { |s| s['out_of_scope'] || (!adult && s['adult']) }.map { |s| s['name'] }
      end

      def self.eligible_occupation_ids(age_years:)
        allow_adult = age_years.is_a?(Integer) && age_years >= 18
        ids = Occupation.all_ids
        allow_adult ? ids : ids.reject { |id| OccupationProfiles.adult?(id) }
      end

      def self.next_combatant_id_for(combatants, prefix)
        pattern = /\A#{Regexp.escape(prefix)}_(\d+)\z/
        max_num = combatants.filter_map do |c|
          c.id =~ pattern ? Regexp.last_match(1).to_i : nil
        end.max || 0
        "#{prefix}_#{max_num + 1}"
      end

      def self.compute_equipment_weight_rational(catalog_id:, spec:, race:)
        if catalog_id && Armor.catalog.key?(catalog_id)
          Armor.weight_for(catalog_id, race: race || 'Human')
        elsif spec['weight'].nil?
          nil
        else
          Rational(spec['weight'].to_s)
        end
      end

      def self.character_mp_signature(character)
        return nil unless character.is_a?(Hash)

        [character['race'], character['gender'], character['ability_rolls'], character['body_rolls']]
      end

      def snapshot_state
        {
          skills_show_all: @skills_show_all,
          skills_filter: @skills_filter&.text.to_s,
          skill_check_id: @skill_check_combo ? @skill_check_ids[@skill_check_combo.selection_model.selected_index] : nil,
          skill_check_th: @skill_check_th&.text.to_s,
          skill_check_sit: @skill_check_sit&.text.to_s,
          adv_bp: @adv_bp&.text.to_s,
          adv_cohesiveness: @adv_cohesiveness&.text.to_s,
          adv_task: @adv_task&.text.to_s,
          adv_occ: @adv_occ&.text.to_s,
          skill_result: capture_result_card(@skill_result_card),
          dash_ability_th: @dash_ability_th&.text.to_s,
          dash_ability_mod: @dash_ability_mod&.text.to_s,
          dash_ability_result: capture_result_card(@dash_ability_card),
          char_id: @char_id_field&.text.to_s,
          gen_mode_index: @gen_mode&.selection_model&.selected_index,
          gen_race_index: @gen_race&.selection_model&.selected_index,
          gen_gender_index: @gen_gender&.selection_model&.selected_index,
          gen_occ_id: @gen_occupation ? @gen_occupation_keys[@gen_occupation.selection_model.selected_index] : nil,
          gen_age: @gen_age&.text.to_s,
          gen_seed: @gen_seed&.text.to_s,
          gen_count: @gen_count&.text.to_s,
          generated_batch: @generated_batch.dup,
          gen_result: capture_result_card(@gen_result_card),
          health_alchemy_index: @alchemy_combo&.selection_model&.selected_index,
          health_result: capture_result_card(@health_result_card),
          econ_selected_inv_index: @econ_selected_inv_index,
          econ_selected_char_key: @econ_selected_char_key,
          econ_sp: @econ_sp&.text.to_s,
          econ_catalog_index: @econ_catalog_combo&.selection_model&.selected_index,
          econ_result: capture_result_card(@econ_result_card),
          magic_spell_name: @spell_combo ? @spell_names[@spell_combo.selection_model.selected_index] : nil,
          magic_chaos_index: @chaos_level&.selection_model&.selected_index,
          magic_timing_index: @magic_timing&.selection_model&.selected_index,
          magic_result: capture_result_card(@magic_result_card),
          last_mp_char_key: @last_mp_char_key,
          last_mp_char_sig: @last_mp_char_sig,
          combat_atk_index: @combat_atk_select&.selection_model&.selected_index,
          combat_def_index: @combat_def_select&.selection_model&.selected_index,
          combat_zone_index: @combat_atk_zone&.selection_model&.selected_index,
          combat_type_index: @combat_atk_type&.selection_model&.selected_index,
          combat_dmg: @combat_atk_dmg&.text.to_s,
          combat_mod: @combat_atk_mod&.text.to_s,
          falling_ft: @falling_ft&.text.to_s,
          atk_lp: @atk_lp&.text.to_s,
          def_lp: @def_lp&.text.to_s,
          warfare_home_adv: @warfare_home_adv ? @warfare_home_adv.selected? : false,
          warfare_fort_index: @warfare_fort&.selection_model&.selected_index,
          combat_result: capture_result_card(@combat_result_card)
        }
      end

      def restore_state(snapshot)
        return unless snapshot.is_a?(Hash)

        @last_mp_char_key = snapshot[:last_mp_char_key]
        @last_mp_char_sig = snapshot[:last_mp_char_sig]

        @skills_show_all = !!snapshot[:skills_show_all]
        @skills_scope_btn.text = t(@skills_show_all ? 'ui.workspace.skills.scope_invested' : 'ui.workspace.skills.scope_all') if @skills_scope_btn
        @skills_filter.text = snapshot[:skills_filter] if @skills_filter && snapshot[:skills_filter]
        if @skill_check_combo && snapshot[:skill_check_id] && (idx = @skill_check_ids.index(snapshot[:skill_check_id]))
          @skill_check_combo.selection_model.select(idx)
        end
        @skill_check_th.text = snapshot[:skill_check_th] if @skill_check_th && snapshot[:skill_check_th]
        @skill_check_sit.text = snapshot[:skill_check_sit] if @skill_check_sit && snapshot[:skill_check_sit]
        @adv_bp.text = snapshot[:adv_bp] if @adv_bp && snapshot[:adv_bp]
        @adv_cohesiveness.text = snapshot[:adv_cohesiveness] if @adv_cohesiveness && snapshot[:adv_cohesiveness]
        @adv_task.text = snapshot[:adv_task] if @adv_task && snapshot[:adv_task]
        @adv_occ.text = snapshot[:adv_occ] if @adv_occ && snapshot[:adv_occ]
        refresh_skills(@host.active_character)
        restore_result_card(@skill_result_card, snapshot[:skill_result])

        @dash_ability_th.text = snapshot[:dash_ability_th] if @dash_ability_th && snapshot[:dash_ability_th]
        @dash_ability_mod.text = snapshot[:dash_ability_mod] if @dash_ability_mod && snapshot[:dash_ability_mod]
        restore_result_card(@dash_ability_card, snapshot[:dash_ability_result])

        @char_id_field.text = snapshot[:char_id] if @char_id_field && snapshot[:char_id]

        restore_combo_index(@gen_mode, snapshot[:gen_mode_index])
        restore_combo_index(@gen_race, snapshot[:gen_race_index])
        restore_combo_index(@gen_gender, snapshot[:gen_gender_index])
        @gen_age.text = snapshot[:gen_age] if @gen_age && snapshot[:gen_age]
        sync_generator_occupations
        if @gen_occupation && snapshot[:gen_occ_id] && (oidx = @gen_occupation_keys.index(snapshot[:gen_occ_id]))
          @gen_occupation.selection_model.select(oidx)
        end
        @gen_seed.text = snapshot[:gen_seed] if @gen_seed && snapshot[:gen_seed]
        @gen_count.text = snapshot[:gen_count] if @gen_count && snapshot[:gen_count]
        @generated_batch = Array(snapshot[:generated_batch])
        render_gen_batch_grid unless @generated_batch.empty?
        restore_result_card(@gen_result_card, snapshot[:gen_result])

        restore_combo_index(@alchemy_combo, snapshot[:health_alchemy_index])
        restore_result_card(@health_result_card, snapshot[:health_result])

        @econ_selected_inv_index = snapshot[:econ_selected_inv_index]
        @econ_selected_char_key = snapshot[:econ_selected_char_key]
        @econ_sp.text = snapshot[:econ_sp] if @econ_sp && snapshot[:econ_sp]
        restore_combo_index(@econ_catalog_combo, snapshot[:econ_catalog_index])
        refresh_equipment(@host.active_character)
        restore_result_card(@econ_result_card, snapshot[:econ_result])

        sync_magic_spell_combo(@host.active_character)
        if @spell_combo && snapshot[:magic_spell_name] && (sidx = @spell_names.index(snapshot[:magic_spell_name]))
          @spell_combo.selection_model.select(sidx)
        end
        restore_combo_index(@chaos_level, snapshot[:magic_chaos_index])
        restore_combo_index(@magic_timing, snapshot[:magic_timing_index])
        restore_result_card(@magic_result_card, snapshot[:magic_result])

        restore_combo_index(@combat_atk_select, snapshot[:combat_atk_index])
        restore_combo_index(@combat_def_select, snapshot[:combat_def_index])
        restore_combo_index(@combat_atk_zone, snapshot[:combat_zone_index])
        restore_combo_index(@combat_atk_type, snapshot[:combat_type_index])
        @combat_atk_dmg.text = snapshot[:combat_dmg] if @combat_atk_dmg && snapshot[:combat_dmg]
        @combat_atk_mod.text = snapshot[:combat_mod] if @combat_atk_mod && snapshot[:combat_mod]
        @falling_ft.text = snapshot[:falling_ft] if @falling_ft && snapshot[:falling_ft]
        @atk_lp.text = snapshot[:atk_lp] if @atk_lp && snapshot[:atk_lp]
        @def_lp.text = snapshot[:def_lp] if @def_lp && snapshot[:def_lp]
        @warfare_home_adv.selected = !!snapshot[:warfare_home_adv] if @warfare_home_adv
        restore_combo_index(@warfare_fort, snapshot[:warfare_fort_index])
        restore_result_card(@combat_result_card, snapshot[:combat_result])
      end

      def build(store:, state:)
        @store = store
        @state = state
        {
          dashboard: dashboard_tab,
          skills: skills_tab,
          combat: combat_tab,
          health: health_tab,
          equipment: equipment_tab,
          magic: magic_tab,
          generator: generator_tab,
          characters: characters_tab
        }
      end

      def refresh(character)
        refresh_dashboard(character)
        refresh_characters
        refresh_health(character)
        refresh_skills(character)
        refresh_equipment(character)
        refresh_magic(character)
        refresh_combat_tracker
      end

      private

      # Tab 0: Interactive 2-Column Character Sheet (2x2 Equal Readiness Grid + 56%/44% Body)
      def dashboard_tab
        @dash_lp_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.vitality_kpi'), t('ui.workspace.dashboard.lp_short', current: '-', max: '-'), '', value_id: 'dashboard-summary')
        @dashboard_lp_label = @dash_lp_kpi[:sub]
        @dashboard_lp_bar = ProgressBar.new(0.0)
        @dashboard_lp_bar.id = 'dashboard-lp-bar'
        @dashboard_lp_bar.max_width = Float::INFINITY
        lp_actions = BookTheme.action_flow(
          BookTheme.compact_button('-5', id: 'dash-lp-minus5', tooltip: t('ui.workspace.dashboard.minus_5_tip')) { quick_lp_adjust(-5) },
          BookTheme.compact_button('-1', id: 'dash-lp-minus1', tooltip: t('ui.workspace.dashboard.minus_1_tip')) { quick_lp_adjust(-1) },
          BookTheme.compact_button(t('ui.workspace.dashboard.undo_short'), id: 'dash-lp-undo', tooltip: t('ui.workspace.dashboard.undo_wound_tip')) { quick_lp_adjust(1) },
          BookTheme.compact_button(t('ui.workspace.health.heal_day'), id: 'dash-lp-heal') { quick_heal_day },
          BookTheme.compact_button(t('ui.wounds.title')) { @host.open_wounds }
        )
        @dash_lp_kpi[:card].children.add_all(@dashboard_lp_bar, lp_actions)

        @dash_def_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.defense_kpi'), t('ui.workspace.dashboard.ca_value', value: '-'), '')
        def_actions = BookTheme.action_flow(
          BookTheme.compact_button(t('ui.workspace.dashboard.roll_init'), id: 'dash-roll-init', primary: true) { quick_init_roll },
          BookTheme.compact_button(t('ui.attack_check.title')) { @host.open_attack_check },
          BookTheme.compact_button(t('ui.initiative.title')) { @host.open_initiative }
        )
        @dash_def_kpi[:card].children.add(def_actions)

        @dash_load_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.load_kpi'), t('ui.workspace.dashboard.load_value', current: '-', max: '-'), '')
        @dashboard_load_label = @dash_load_kpi[:sub]
        @dashboard_load_bar = ProgressBar.new(0.0)
        @dashboard_load_bar.id = 'dashboard-load-bar'
        @dashboard_load_bar.max_width = Float::INFINITY
        load_actions = BookTheme.action_flow(
          BookTheme.compact_button(t('ui.inventory.title')) { @host.open_inventory },
          BookTheme.compact_button(t('ui.actions.carried_weight')) { @host.open_carried_weight }
        )
        @dash_load_kpi[:card].children.add_all(@dashboard_load_bar, load_actions)

        @dash_prog_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.progression_kpi'), '-', '')
        prog_actions = BookTheme.action_flow(
          BookTheme.compact_button(t('ui.creation.title'), id: 'dash-creation-btn') { @host.open_creation_tasks },
          BookTheme.compact_button(t('ui.body_constructor.title'), id: 'dash-body-btn') { @host.open_body_constructor },
          BookTheme.compact_button(t('ui.ability_constructor.title'), id: 'dash-abilities-btn') { @host.open_ability_constructor },
          BookTheme.compact_button(t('ui.character_details.title'), id: 'dash-details-btn') { @host.open_character_details }
        )
        @dash_prog_kpi[:card].children.add(prog_actions)
        kpi_grid = BookTheme.equal_grid([@dash_lp_kpi[:card], @dash_def_kpi[:card], @dash_load_kpi[:card], @dash_prog_kpi[:card]], columns: 2)

        # Left Column (56%): Abilities Matrix + Quick Skills
        @dash_ability_th = field_input(prompt: t('ui.workspace.dashboard.th_prompt'), id: 'dash-ability-th', text: '15')
        @dash_ability_th.pref_column_count = 4
        @dash_ability_mod = field_input(prompt: t('ui.workspace.dashboard.sit_prompt'), id: 'dash-ability-mod', text: '0')
        @dash_ability_mod.pref_column_count = 4
        @dash_ability_card = BookTheme.result_card(t('ui.workspace.dashboard.ability_check_title'), summary_id: 'dash-ability-output', empty_text: t('ui.workspace.dashboard.no_character'))
        @dashboard_abilities_grid = GridPane.new
        @dashboard_abilities_grid.id = 'dashboard-abilities-grid'
        @dash_skills_grid = GridPane.new
        @dash_skills_grid.id = 'dash-skills-grid'
        @dash_skills_trunc_lbl = BookTheme.classed(Label.new(''), 'kpi-sub')
        @dash_skills_trunc_lbl.id = 'dash-skills-truncated'
        @dash_skills_trunc_lbl.wrap_text = true
        @dash_skills_trunc_lbl.visible = false
        @dash_skills_trunc_lbl.managed = false

        ability_controls = BookTheme.action_flow(
          BookTheme.classed(Label.new(t('ui.workspace.dashboard.th_prompt')), 'field-label'), @dash_ability_th,
          BookTheme.classed(Label.new(t('ui.workspace.dashboard.sit_prompt')), 'field-label'), @dash_ability_mod
        )
        ability_controls.alignment = Pos::CENTER_LEFT
        left_col = VBox.new(16.0)
        left_col.children.add_all(
          BookTheme.section_box(t('ui.workspace.dashboard.abilities_table'), ability_controls, @dash_ability_card[:card], @dashboard_abilities_grid),
          BookTheme.section_box(t('ui.workspace.dashboard.quick_skills'), @dash_skills_grid, @dash_skills_trunc_lbl)
        )

        # Right Column (44%): Pending Decisions, Profile/Traits, Loadout, BPP
        @dash_pending_box = VBox.new(6.0)
        @dash_pending_box.id = 'dash-pending-list'
        @dash_pending_section = BookTheme.section_box(t('ui.workspace.dashboard.pending'), @dash_pending_box)
        @dash_pending_section.visible = false
        @dash_pending_section.managed = false

        @dash_traits_box = VBox.new(4.0)
        @dash_traits_box.id = 'dash-traits-box'
        refresh_btn = @host.ui_button('ui.workspace.dashboard.refresh', id: 'dashboard-refresh') { refresh_dashboard(@host.active_character) }

        @dash_loadout_grid = GridPane.new
        @dash_loadout_grid.id = 'dash-loadout-grid'
        @dash_loadout_trunc_lbl = BookTheme.classed(Label.new(''), 'kpi-sub')
        @dash_loadout_trunc_lbl.id = 'dash-loadout-truncated'
        @dash_loadout_trunc_lbl.wrap_text = true
        @dash_loadout_trunc_lbl.visible = false
        @dash_loadout_trunc_lbl.managed = false
        quick_combat_row = BookTheme.action_flow(
          BookTheme.compact_button(t('ui.workspace.dice.hit_location')) { quick_hit_zone_roll },
          BookTheme.compact_button(t('ui.workspace.combat.fumble_roll')) { roll_fumble_ui },
          BookTheme.compact_button(t('ui.workspace.combat.morale')) { roll_morale_ui }
        )

        @dashboard_bpp_grid = GridPane.new
        @dashboard_bpp_grid.id = 'dashboard-bpp-grid'

        right_col = VBox.new(16.0)
        right_col.children.add_all(
          @dash_pending_section,
          BookTheme.section_box(t('ui.workspace.dashboard.profile_traits'), @dash_traits_box, BookTheme.action_flow(refresh_btn)),
          BookTheme.section_box(t('ui.workspace.dashboard.combat_loadout'), quick_combat_row, @dash_loadout_grid, @dash_loadout_trunc_lbl),
          BookTheme.section_box(t('ui.workspace.dashboard.bpp_table'), @dashboard_bpp_grid)
        )

        columns = BookTheme.weighted_columns([left_col, right_col], weights: [60.0, 40.0])
        @dash_empty_state = BookTheme.empty_state_card(
          id: 'dashboard-empty-state',
          title: t('ui.workspace.dashboard.empty_title'),
          description: t('ui.workspace.dashboard.empty_body'),
          actions: [
            @host.ui_button('ui.actions.roll', id: 'empty-roll-char', primary: true) { @host.generate_character },
            @host.ui_button('ui.actions.open', id: 'empty-open-char') { @host.open_character },
            @host.ui_button('ui.workspace.tabs.generator', id: 'empty-open-gen') { @host.select_tab(7) }
          ]
        )
        @dash_active_content = VBox.new(16.0)
        @dash_active_content.children.add_all(kpi_grid, columns)
        @dash_active_content.visible = false
        @dash_active_content.managed = false

        content = vbox(@dash_empty_state, @dash_active_content)
        tab('ui.workspace.tabs.dashboard', 'tab-dashboard', BookTheme.scrollable(content))
      end

      def refresh_dashboard(character)
        if character.nil?
          if @dash_empty_state && @dash_active_content
            @dash_empty_state.visible = true
            @dash_empty_state.managed = true
            @dash_active_content.visible = false
            @dash_active_content.managed = false
          end
          @dash_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: '-', max: '-')
          @dashboard_lp_label.text = t('ui.workspace.dashboard.no_character')
          @dashboard_lp_bar.progress = 0.0
          @dash_def_kpi[:value].text = t('ui.workspace.dashboard.ca_value', value: '-')
          @dash_def_kpi[:sub].text = '-'
          @dash_load_kpi[:value].text = t('ui.workspace.dashboard.load_value', current: '-', max: '-')
          @dashboard_load_label.text = '-'
          @dashboard_load_bar.progress = 0.0
          @dash_prog_kpi[:value].text = '-'
          @dash_prog_kpi[:sub].text = ''
          @dash_pending_section.visible = false
          @dash_pending_section.managed = false
          BookTheme.update_result_card(@dash_ability_card, summary: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@dashboard_abilities_grid, ability_table_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@dash_skills_grid, quick_skills_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@dash_loadout_grid, loadout_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          set_notice_label(@dash_skills_trunc_lbl, nil)
          set_notice_label(@dash_loadout_trunc_lbl, nil)
          BookTheme.populate_table(@dashboard_bpp_grid, bpp_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          @dash_traits_box.children.set_all(BookTheme.classed(Label.new(t('ui.workspace.dashboard.no_character')), 'empty-note'))
          return
        end

        if @dash_empty_state && @dash_active_content
          @dash_empty_state.visible = false
          @dash_empty_state.managed = false
          @dash_active_content.visible = true
          @dash_active_content.managed = true
        end
        if @dash_ability_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@dash_ability_card, summary: t('ui.tray.empty'))
        end

        if @skill_result_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@skill_result_card, summary: '-')
        end

        adv = character.fetch('advancement', {})
        mp_info = character['version'].to_i >= 8 ? (MagicPoints.result(character) || {}) : {}
        mp_cur = current_mp_for(character, mp_info)
        @dash_prog_kpi[:value].text = "#{t('ui.workspace.dashboard.level')} #{adv.fetch('level', 1)}"
        @dash_prog_kpi[:sub].text = t('ui.workspace.dashboard.prog_sub', ap: adv.fetch('ap', 0), sp: adv.fetch('unspent_sp', 0), mp: mp_cur || '?')

        unarmored = CombatProfile.unarmored(character)
        rx_mod = CombatProfile.reaction_modifier(character)
        @dash_def_kpi[:value].text = t('ui.workspace.dashboard.ca_value', value: unarmored || '?')
        @dash_def_kpi[:sub].text = t('ui.workspace.dashboard.init_mod_note', value: format_mod(rx_mod))

        update_vitality_and_load_bars(character)
        update_pending_decisions_panel(character)
        update_abilities_table(character)
        update_dashboard_skills_and_loadout(character)
        update_dashboard_traits(character)
        update_bpp_table(@dashboard_bpp_grid, character)
      end

      def update_pending_decisions_panel(character)
        decisions = Builder::PendingDecisions.collect(character)
        @dash_pending_box.children.clear
        if decisions.empty?
          @dash_pending_section.visible = false
          @dash_pending_section.managed = false
          return
        end

        reroll_ids = %i[occupation_ability_unmet occupation_bench_unmet occupation_race_unmet occupation_gender_unmet occupation_disposition_unmet occupation_age_unmet].freeze
        decisions.first(6).each do |dec|
          _, handler = Builder::DecisionGuide.route(dec)
          lbl = BookTheme.classed(Label.new(Builder::DecisionGuide.label(dec, locale: @host.locale)), 'kv-val')
          lbl.wrap_text = true
          HBox.set_hgrow(lbl, Priority::ALWAYS)
          row = BookTheme.classed(HBox.new(8.0), 'kv-row')
          row.alignment = Pos::CENTER_LEFT
          row.children.add(lbl)
          if reroll_ids.include?(dec.id) && @host.respond_to?(:reroll_eligible_occupation)
            row.children.add(BookTheme.compact_button(t('ui.workspace.dashboard.reroll_occupation')) { @host.reroll_eligible_occupation })
          end
          if handler && @host.respond_to?(handler)
            row.children.add(BookTheme.compact_button(t('ui.workspace.dashboard.resolve_one')) { @host.send(handler) })
          end
          @dash_pending_box.children.add(row)
        end
        if decisions.size > 6
          more = BookTheme.classed(Label.new(t('ui.workspace.dashboard.more_decisions', count: decisions.size - 6)), 'kpi-sub')
          @dash_pending_box.children.add(more)
        end
        @dash_pending_section.visible = true
        @dash_pending_section.managed = true
      end

      def update_dashboard_skills_and_loadout(character)
        entries = character['version'].to_i >= 6 ? Rules.domain_for(character, validate: false).skills.build_invested_entries(locale: @host.locale) : []
        s_rows = entries.first(DASH_SKILLS_LIMIT).map do |entry|
          vals = Sheet.skill_entry_values(entry, character, locale: @host.locale)
          mod_str = vals[:modifier].to_s
          btn = skill_action_node(entry.id, entry.specialization, mod_str)
          [vals[:name], vals[:points], mod_str, btn]
        end
        BookTheme.populate_table(@dash_skills_grid, quick_skills_headers, s_rows, empty_text: t('ui.workspace.skills.no_skills'))
        skills_note = entries.size > DASH_SKILLS_LIMIT ? t('ui.workspace.dashboard.skills_truncated', shown: DASH_SKILLS_LIMIT, total: entries.size) : nil
        set_notice_label(@dash_skills_trunc_lbl, skills_note)

        inv = character.fetch('inventory', [])
        l_rows = inv.first(DASH_LOADOUT_LIMIT).each_with_index.map do |it, idx|
          eq_btn = BookTheme.compact_button(it['equipped'] ? t('ui.workspace.actions.unequip') : t('ui.workspace.actions.equip')) { toggle_item_equip_ui(idx) }
          [Inventory.display_name(it, locale: @host.locale), it.fetch('quantity', 1), eq_btn, t('ui.workspace.equipment.weight_unit', value: Rational(it.fetch('weight', 0).to_s).to_f.round(1))]
        end
        BookTheme.populate_table(@dash_loadout_grid, loadout_headers, l_rows, empty_text: t('ui.workspace.equipment.empty_inventory'))
        loadout_note = inv.size > DASH_LOADOUT_LIMIT ? t('ui.workspace.dashboard.loadout_truncated', shown: DASH_LOADOUT_LIMIT, total: inv.size) : nil
        set_notice_label(@dash_loadout_trunc_lbl, loadout_note)
      end

      def update_dashboard_traits(character)
        domain = Rules.domain_for(character, validate: false)
        occ_id = domain.occupation.id
        occ_status = character['version'].to_i >= 8 && character['occupation'] ? Occupation.result(character)['status'] : nil
        occ_text = localize_occupation(occ_id, status: occ_status)
        body = domain.anatomy.young_adult_body
        details = character.fetch('character_details', {})
        notes = details['notes'].to_s.strip
        soc_class = domain.life_path.social_class
        soc_text = soc_class ? localize_optional("sheet.social_classes.#{soc_class}", soc_class) : '?'
        age_cat = domain.anatomy.age_category
        age_cat_text = age_cat ? localize_optional("sheet.age_categories.#{age_cat}", age_cat) : '?'

        pairs = [
          [t('ui.actions.occupation'), occ_text],
          [t('ui.workspace.dashboard.social_class'), soc_text],
          [t('ui.workspace.dashboard.age_stage'), "#{domain.anatomy.age_years || '?'} (#{age_cat_text})"],
          [t('ui.workspace.dashboard.body_stats'), body ? t('ui.workspace.dashboard.body_stats_value', height: body['height_inches'], weight: body['weight_pounds']) : '?'],
          [t('ui.actions.native_language'), character['native_language'] || '?']
        ]
        pairs << [t('ui.character_details.homeland'), details['homeland']] unless details['homeland'].to_s.strip.empty?
        pairs << [t('ui.character_details.notes'), notes] unless notes.empty?
        @dash_traits_box.children.set_all(BookTheme.kv_list(pairs))
      end

      def quick_lp_adjust(delta)
        char = @host.require_character
        updated = if delta < 0
                    Wounds.apply(char, part: 'upper_torso', damage: delta.abs)
                  elsif char.fetch('wounds', []).any?
                    Wounds.undo_last(char)
                  else
                    char
                  end
        note = delta < 0 ? t('ui.workspace.health.wound_applied_event', amount: delta.abs) : t('ui.workspace.health.wound_undone_event')
        @host.apply_character(updated, note: note)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def quick_heal_day
        char = @host.require_character
        updated = Wounds.heal(char, days: 1)
        @host.apply_character(updated, note: t('ui.workspace.health.healed_day_event'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def quick_init_roll
        char = @host.require_character
        rx_mod = CombatProfile.reaction_modifier(char) || 0
        res = Core::DiceEngine.new.roll('1d100')
        die = res.rolls.first.value
        total = die + rx_mod
        mod_str = format_mod(rx_mod)
        @host.publish_roll(
          title: t('ui.workspace.dashboard.roll_init'),
          dice: [die],
          total: total,
          badge: t('ui.tray.mod_badge', value: mod_str),
          variant: :solid,
          expr: "1d100#{rx_mod >= 0 ? "+#{rx_mod}" : rx_mod}"
        )
        @host.record_event(t('ui.workspace.dashboard.init_roll_event', die: die, mod: mod_str, total: total), category: :combat)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def quick_hit_zone_roll
        race = (@host.active_character || {})['race'] || 'Human'
        roll = Core::DiceEngine.new.roll('1d100').total
        hit = Vitality.hit_location(race: race, roll: roll)
        zone = hit ? hit.fetch('zone') : 'upper_torso'
        z_name = localize_zone(zone)
        @host.publish_roll(
          title: t('ui.workspace.dice.hit_location'),
          dice: [roll],
          total: z_name,
          badge: '1d100',
          variant: :solid
        )
        @host.record_event(t('ui.workspace.dice.hit_location_result', sides: 100, roll: roll, zone: z_name), category: :combat)
      end

      def update_vitality_and_load_bars(character)
        if @health_result_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@health_result_card, summary: '-')
        end

        if character['version'].to_i >= 3
          max_lp = Vitality.life(character)
          w_state = Wounds.state(character)
          cur_lp = w_state ? w_state['life'] : max_lp
          ratio = max_lp && max_lp.positive? && cur_lp ? [[cur_lp.to_f / max_lp.to_f, 0.0].max, 1.0].min : 0.0
          @dash_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: cur_lp || '?', max: max_lp || '?')
          @dashboard_lp_label.text = t('ui.workspace.dashboard.unconscious_note', value: max_lp ? (max_lp * 20 / 100) : '?')
          @dashboard_lp_bar.progress = ratio

          dl = character['body'] ? Combat::Economy.dead_lift_for(character) : nil
          load_wt = character['carried_weight'] || Inventory.total(character.fetch('inventory', []))
          tier = dl && load_wt ? Combat::Economy.encumbrance_tier(load: load_wt, dead_lift: dl, rule_settings: @host.rule_settings) : nil
          l_ratio = dl && dl.positive? ? [[load_wt.to_f / dl.to_f, 0.0].max, 1.0].min : 0.0
          @dash_load_kpi[:value].text = t('ui.workspace.dashboard.load_value', current: load_wt.to_f.round(1), max: dl || '?')
          @dashboard_load_label.text = t('ui.workspace.dashboard.tier_note', tier: localize_encumbrance_tier(tier))
          @dashboard_load_bar.progress = l_ratio
        else
          @dash_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: '?', max: '?')
          @dashboard_lp_label.text = '-'
          @dashboard_lp_bar.progress = 0.0
          @dash_load_kpi[:value].text = t('ui.workspace.dashboard.load_value', current: '?', max: '?')
          @dashboard_load_label.text = '-'
          @dashboard_load_bar.progress = 0.0
        end
      end

      def update_abilities_table(character)
        adjusted = Rules.adjusted_abilities(character)
        base = character.fetch('abilities')
        avgs = Rules.averages(character, adjusted: true)

        @dashboard_abilities_grid.children.clear
        @dashboard_abilities_grid.column_constraints.clear
        @dashboard_abilities_grid.hgap = 0
        @dashboard_abilities_grid.vgap = 0
        @dashboard_abilities_grid.style_class.add('data-grid') unless @dashboard_abilities_grid.style_class.contains('data-grid')

        ability_table_headers.size.times do |col|
          cc = ColumnConstraints.new
          cc.fill_width = true
          cc.hgrow = col.zero? ? Priority::ALWAYS : Priority::NEVER
          @dashboard_abilities_grid.column_constraints.add(cc)
        end

        ability_table_headers.each_with_index do |title, col|
          lbl = BookTheme.classed(Label.new(title), 'grid-head')
          lbl.max_width = Float::INFINITY
          lbl.max_height = Float::INFINITY
          lbl.min_width = Region::USE_PREF_SIZE if col.positive?
          GridPane.set_fill_height(lbl, true)
          @dashboard_abilities_grid.add(lbl, col, 0)
        end

        row_idx = 1
        last_group_idx = Rules::ABILITIES.size - 1
        Rules::ABILITIES.each_with_index do |(group, subs), g_i|
          g_avg = avgs[group]
          g_mod = g_avg.is_a?(Integer) ? SkillModifier.for(g_avg) : nil
          g_lbl = BookTheme.classed(Label.new("#{@host.display(group).upcase} (#{g_avg || '?'} | #{format_mod(g_mod)})"), 'ability-group-cell')
          g_lbl.max_width = Float::INFINITY
          g_lbl.max_height = Float::INFINITY
          GridPane.set_fill_height(g_lbl, true)
          @dashboard_abilities_grid.add(g_lbl, 0, row_idx, 5, 1)
          row_idx += 1

          subs.each_with_index do |sub, s_i|
            b_val = base.dig(group, sub)
            a_val = adjusted.dig(group, sub)
            mod = a_val.is_a?(Integer) ? SkillModifier.for(a_val, strength: sub == 'Strength') : nil
            mod_str = format_mod(mod)
            is_last_row = g_i == last_group_idx && s_i == subs.size - 1

            cells = [
              @host.display(sub),
              b_val || '?',
              a_val || '?',
              mod_str,
              mod ? BookTheme.mod_button("#{mod_str} · 3d10") { roll_ability_check_ui(group, sub, a_val, mod, effects: @state[:effects]) } : '?'
            ]
            cells.each_with_index do |val, col|
              node = if val.is_a?(Node)
                       box = BookTheme.classed(HBox.new(4.0), 'grid-cell-node')
                       box.alignment = Pos::CENTER_LEFT
                       box.min_width = Region::USE_PREF_SIZE if col.positive?
                       box.children.add(val)
                       box
                     else
                       lbl = BookTheme.classed(Label.new(val.to_s), 'grid-cell')
                       if col.zero?
                         lbl.wrap_text = true
                         lbl.min_width = 110.0
                       else
                         lbl.min_width = Region::USE_PREF_SIZE
                       end
                       lbl
                     end
              node.style_class.add('alt') if s_i.odd?
              node.style_class.add('last-row') if is_last_row
              node.max_width = Float::INFINITY
              node.max_height = Float::INFINITY
              GridPane.set_fill_height(node, true)
              @dashboard_abilities_grid.add(node, col, row_idx)
            end
            row_idx += 1
          end
        end
      end

      def roll_ability_check_ui(group, sub, score, mod, effects: @state[:effects])
        th_txt = @dash_ability_th.text.to_s.strip
        sit_txt = @dash_ability_mod.text.to_s.strip
        sit = sit_txt.empty? ? 0 : Integer(sit_txt, 10)
        active_effects = effects || []
        grp_trace = Effects::EffectEngine.apply_to(target: "ability.#{group}", base_value: mod + sit, effects: active_effects)
        eff_trace = Effects::EffectEngine.apply_to(target: "sub_ability.#{sub}", base_value: grp_trace.total, effects: active_effects)
        total_mod = eff_trace.total
        engine = Core::DiceEngine.new
        sub_label = @host.display(sub)
        group_label = @host.display(group)

        if th_txt.empty?
          res = engine.roll('3d10')
          total = res.total + total_mod
          dice = res.rolls.map(&:value)
          summary = t('ui.workspace.dashboard.ability_roll_summary', group: group_label, sub: sub_label, score: score, natural: res.total, mod: format_mod(mod), sit: format_mod(sit), total: total)
          BookTheme.update_result_card(@dash_ability_card, title: "#{sub_label} (#{score})", badge: total.to_s, badge_variant: :solid, dice: dice, summary: summary)
          @host.publish_roll(title: sub_label, dice: dice, total: total, badge: t('ui.tray.mod_badge', value: format_mod(total_mod)), variant: :solid)
          @host.record_event(summary, category: :roll)
        else
          th = Integer(th_txt, 10)
          chk = engine.check(expression: '3d10', modifier: total_mod, target: th, comparison: :>=)
          dice = chk.roll_result.rolls.map(&:value)
          nat = chk.roll_result.total
          passed = nat > 6 && chk.success?
          status_key = nat <= 6 ? 'ui.workspace.common.fumble' : (passed ? 'ui.workspace.common.success' : 'ui.workspace.common.fail')
          status = t(status_key)
          summary = t('ui.workspace.dashboard.ability_check_summary', group: group_label, sub: sub_label, score: score, natural: nat, mod: format_mod(mod), sit: format_mod(sit), total: chk.total, th: th, status: status)
          BookTheme.update_result_card(@dash_ability_card, title: "#{sub_label} (#{t('ui.workspace.common.th_short', value: th)})", badge: status, badge_variant: passed ? :ok : :fail, dice: dice, summary: summary)
          @host.publish_roll(title: "#{sub_label} (#{t('ui.workspace.common.th_short', value: th)})", dice: dice, total: chk.total, badge: status, variant: passed ? :ok : :fail)
          @host.record_event(summary, category: :roll)
        end
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_integer'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def update_bpp_table(grid, character)
        if character['version'].to_i < 3
          BookTheme.populate_table(grid, bpp_headers, [], empty_text: t('ui.workspace.dashboard.legacy_no_body'))
          return
        end

        max_parts = Vitality.body_parts(character)
        w_state = Wounds.state(character)
        cur_parts = w_state ? w_state['parts'] : max_parts
        rows = (max_parts || {}).map do |part, m_val|
          c_val = cur_parts ? cur_parts[part] : m_val
          status = if c_val.nil? || m_val.nil?
                     '?'
                   elsif c_val <= 0
                     BookTheme.badge(t('ui.workspace.dashboard.bpp_zero'), variant: :fail)
                   elsif c_val < m_val
                     BookTheme.badge("-#{m_val - c_val}", variant: :warn)
                   else
                     BookTheme.badge(t('ui.workspace.common.ok'), variant: :ok)
                   end
          [localize_zone(part), c_val || '?', m_val || '?', status]
        end
        BookTheme.populate_table(grid, bpp_headers, rows, empty_text: t('ui.workspace.dashboard.bpp_unresolved'))
      end

      # Characters: Workspace Save + Interactive Roster Table
      def characters_tab
        @char_id_field = field_input(prompt: t('ui.workspace.characters.id_prompt'), id: 'workspace-char-id', text: 'hero_1')
        @workspace_output = BookTheme.classed(Label.new('-'), 'result-body')
        @workspace_output.id = 'workspace-output'
        @workspace_chars_grid = GridPane.new
        @workspace_chars_grid.id = 'workspace-chars-grid'

        save_btn = @host.ui_button('ui.workspace.characters.save', id: 'workspace-save-char', primary: true) { save_workspace_character }
        load_btn = @host.ui_button('ui.workspace.characters.load', id: 'workspace-load-char') { load_workspace_character }
        refresh_btn = @host.ui_button('ui.workspace.dashboard.refresh', id: 'workspace-refresh-chars') { refresh_characters }

        content = vbox(
          BookTheme.action_flow(@char_id_field, save_btn, load_btn, refresh_btn),
          @workspace_output,
          BookTheme.section_box(t('ui.workspace.characters.roster_table'), @workspace_chars_grid)
        )
        tab('ui.workspace.tabs.characters', 'tab-characters', BookTheme.scrollable(content))
      end

      def save_workspace_character(cid_override = nil)
        cid = (cid_override || @char_id_field.text).to_s.strip
        char = @host.require_character
        @store.save_character(cid, char)
        @roster_cache.delete(cid)
        promote_mp_key_to_workspace(char, cid)
        @host.bind_workspace_character_id(cid)
        refresh_characters
        @host.record_event(t('ui.workspace.characters.saved_event', id: cid))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def load_workspace_character(cid_override = nil)
        cid = (cid_override || @char_id_field.text).to_s.strip
        snapshot = @store.load_character(cid)
        @char_id_field.text = cid
        bind_workspace_mp_key(snapshot.raw_data, cid)
        @econ_selected_inv_index = nil
        @econ_selected_char_key = "ws:#{cid}"
        @host.bind_workspace_character_id(cid)
        @host.apply_character(snapshot.raw_data, note: t('ui.workspace.characters.loaded_event', id: cid))
        refresh_characters
      rescue StandardError => e
        @host.ui_error(e)
      end

      def delete_workspace_character(cid)
        @store.delete_character(cid)
        @roster_cache.delete(cid)
        @host.bind_workspace_character_id(nil) if @host.active_workspace_char_id == cid
        refresh_characters
        @host.record_event(t('ui.workspace.characters.deleted_event', id: cid))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def refresh_characters
        list = @store.list_characters
        @roster_cache.delete_if { |k, _| !list.include?(k) }
        @workspace_output.text = "#{t('ui.workspace.characters.list_header')}: #{list.size}"
        rows = list.map do |cid|
          summary = roster_summary_for(cid)
          if summary[:corrupt]
            badge = BookTheme.badge(t('ui.workspace.characters.corrupt'), variant: :fail)
            btns = BookTheme.action_flow(
              BookTheme.compact_button(t('ui.workspace.characters.load'), primary: true) { load_workspace_character(cid) },
              BookTheme.compact_button(t('ui.workspace.characters.overwrite')) { save_workspace_character(cid) },
              BookTheme.compact_button(t('ui.workspace.actions.delete')) { delete_workspace_character(cid) }
            )
            [cid, badge, '-', '-', btns]
          else
            name = summary[:name].to_s.strip.empty? ? t('ui.workspace.dashboard.unnamed') : summary[:name]
            race = @host.display(summary[:race])
            btns = BookTheme.action_flow(
              BookTheme.compact_button(t('ui.workspace.characters.load'), primary: true) { load_workspace_character(cid) },
              BookTheme.compact_button(t('ui.workspace.characters.overwrite')) { save_workspace_character(cid) },
              BookTheme.compact_button(t('ui.workspace.actions.delete')) { delete_workspace_character(cid) }
            )
            [cid, name, race, summary[:lvl], btns]
          end
        end
        BookTheme.populate_table(@workspace_chars_grid, characters_headers, rows, empty_text: t('ui.workspace.characters.empty'), grow_col: 1)
      end

      def roster_summary_for(cid)
        path = File.join(@store.root_dir, 'characters', "#{cid}.json")
        stat = begin
                 File.stat(path)
               rescue SystemCallError
                 nil
               end
        cached = @roster_cache[cid]
        if stat && cached && cached[:mtime] == stat.mtime && cached[:size] == stat.size
          return cached
        end

        snap = begin
                 @store.load_character(cid)
               rescue StandardError
                 nil
               end
        entry = if snap&.raw_data
                  raw = snap.raw_data
                  { mtime: stat&.mtime, size: stat&.size, corrupt: false, name: raw['name'], race: raw['race'], lvl: raw.dig('advancement', 'level') || 1 }
                else
                  { mtime: stat&.mtime, size: stat&.size, corrupt: true }
                end
        @roster_cache[cid] = entry if stat
        entry
      end

      # Generator: 6-Mode Character Generator + Preview Card + Batch Roster
      def generator_tab
        @gen_mode = ComboBox.new
        @gen_mode.id = 'gen-mode-select'
        @gen_modes = Builder::CharacterFactory::MODES.map(&:to_s)
        @gen_modes.each { |m| @gen_mode.items.add(t("ui.workspace.generator.modes.#{m}")) }
        @gen_mode.selection_model.select(0)

        @gen_race = ComboBox.new
        @gen_race.id = 'gen-race'
        @gen_race_keys = ['Random'] + Fatal::Rules::RACES.map(&:first)
        @gen_race_keys.each { |r| @gen_race.items.add(@host.display(r)) }
        @gen_race.selection_model.select(@gen_race_keys.index('Human') || 0)

        @gen_gender = ComboBox.new
        @gen_gender.id = 'gen-gender'
        @gen_gender_keys = %w[Male Female Random]
        @gen_gender_keys.each { |g| @gen_gender.items.add(@host.display(g)) }
        @gen_gender.selection_model.select(0)

        @gen_occupation = ComboBox.new
        @gen_occupation.id = 'gen-occupation'
        @gen_occupation_keys = []
        @gen_adult_occ_note = BookTheme.classed(Label.new(t('ui.workspace.generator.adult_occ_blocked')), 'kpi-sub')
        @gen_adult_occ_note.id = 'gen-adult-occ-note'
        @gen_adult_occ_note.wrap_text = true

        @gen_age = field_input(prompt: t('ui.workspace.generator.use_age_prompt'), id: 'gen-age', text: '')
        @gen_age.pref_column_count = 5
        @gen_age.text_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl { |_m, _o, _old, _new| sync_generator_occupations })
        sync_generator_occupations
        @gen_seed = field_input(prompt: t('ui.workspace.dice.seed_prompt'), id: 'gen-seed', text: '42')
        @gen_seed.pref_column_count = 6
        @gen_count = field_input(prompt: t('ui.workspace.generator.count_prompt'), id: 'gen-batch-count', text: '3')
        @gen_count.pref_column_count = 4

        @gen_result_card = BookTheme.result_card(t('ui.workspace.generator.result_title'), summary_id: 'gen-output', empty_text: '-')
        @gen_batch_grid = GridPane.new
        @gen_batch_grid.id = 'gen-batch-grid'
        @generated_batch = []

        run_btn = @host.ui_button('ui.workspace.generator.run', id: 'gen-run-button', primary: true) { run_factory_generation }

        content = vbox(
          BookTheme.action_flow(@gen_mode, @gen_race, @gen_gender, @gen_occupation, @gen_age, @gen_seed, @gen_count, run_btn),
          @gen_adult_occ_note,
          @gen_result_card[:card],
          BookTheme.section_box(t('ui.workspace.generator.batch_table'), @gen_batch_grid)
        )
        BookTheme.populate_table(@gen_batch_grid, batch_headers, [], empty_text: t('ui.workspace.generator.empty'), grow_col: 1)
        tab('ui.workspace.tabs.generator', 'tab-generator', BookTheme.scrollable(content))
      end

      def sync_generator_occupations
        return unless @gen_occupation && @gen_age

        age_txt = @gen_age.text.to_s.strip
        age_years = begin
                      age_txt.empty? ? nil : Integer(age_txt, 10)
                    rescue ArgumentError
                      nil
                    end
        prev_id = @gen_occupation.selection_model.selected_index >= 0 ? @gen_occupation_keys[@gen_occupation.selection_model.selected_index] : nil
        allowed_ids = self.class.eligible_occupation_ids(age_years: age_years)
        @gen_occupation_keys = [nil] + allowed_ids.sort_by { |id| t("occupations.#{id}").downcase }
        @gen_occupation.items.clear
        @gen_occupation.items.add(t('ui.workspace.generator.occupation_auto'))
        @gen_occupation_keys[1..].each { |id| @gen_occupation.items.add(t("occupations.#{id}")) }
        restore_idx = prev_id ? @gen_occupation_keys.index(prev_id) : 0
        @gen_occupation.selection_model.select(restore_idx || 0)
        allow_adult = age_years.is_a?(Integer) && age_years >= 18
        set_notice_label(@gen_adult_occ_note, allow_adult ? nil : t('ui.workspace.generator.adult_occ_blocked'))
      end

      def run_factory_generation
        mode = @gen_modes[@gen_mode.selection_model.selected_index] || 'random'
        mode_label = t("ui.workspace.generator.modes.#{mode}")
        race = @gen_race_keys[@gen_race.selection_model.selected_index] || 'Human'
        gender = @gen_gender_keys[@gen_gender.selection_model.selected_index] || 'Male'
        occ_idx = @gen_occupation ? @gen_occupation.selection_model.selected_index : 0
        occupation_id = occ_idx >= 0 ? @gen_occupation_keys[occ_idx] : nil
        age_txt = @gen_age.text.to_s.strip
        age_years = age_txt.empty? ? nil : Integer(age_txt, 10)
        if occupation_id && OccupationProfiles.adult?(occupation_id) && !(age_years.is_a?(Integer) && age_years >= 18)
          raise Error.new('errors.invalid_occupation')
        end
        seed_txt = @gen_seed.text.to_s.strip
        seed = seed_txt.empty? ? Random.new_seed : Integer(seed_txt, 10)
        count = Integer(@gen_count.text.to_s.strip, 10)

        if mode == 'batch'
          batch = Builder::CharacterFactory.generate_batch(count: count, seed: seed, mode: :random, race: race, gender: gender, age_years: age_years, occupation_id: occupation_id)
          @generated_batch = batch.map(&:to_h)
          raw = @generated_batch.first
          @host.bind_workspace_character_id(nil)
          @econ_selected_inv_index = nil
          @econ_selected_char_key = bind_fresh_mp_key(raw)
          summary = t('ui.workspace.generator.batch_summary', count: batch.size, seed: seed, name: raw['name'], race: @host.display(raw['race']), gender: @host.display(raw['gender']))
          @host.apply_character(raw, note: summary)
          BookTheme.update_result_card(@gen_result_card, badge: "#{mode_label} (#{batch.size})", badge_variant: :solid, summary: summary)
        else
          res = Builder::CharacterFactory.create(mode: mode.to_sym, seed: seed, name: t('ui.workspace.generator.default_name'), race: race, gender: gender, age_years: age_years, occupation_id: occupation_id)
          raw = res.respond_to?(:character) ? res.character.to_h : res.to_h
          @generated_batch = [raw]
          @host.bind_workspace_character_id(nil)
          @econ_selected_inv_index = nil
          @econ_selected_char_key = bind_fresh_mp_key(raw)
          summary = t('ui.workspace.generator.single_summary', mode: mode_label, seed: seed, name: raw['name'], race: @host.display(raw['race']), gender: @host.display(raw['gender']))
          @host.apply_character(raw, note: summary)
          BookTheme.update_result_card(@gen_result_card, badge: mode_label, badge_variant: :solid, summary: summary)
        end

        render_gen_batch_grid
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_creation_mode'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def render_gen_batch_grid
        return unless @gen_batch_grid

        rows = @generated_batch.each_with_index.map do |item, idx|
          btn = BookTheme.compact_button(t('ui.workspace.generator.load_char'), primary: true) do
            @host.bind_workspace_character_id(nil)
            @econ_selected_inv_index = nil
            @econ_selected_char_key = bind_fresh_mp_key(item)
            @host.apply_character(item, note: t('ui.workspace.generator.selected_event', name: item['name']))
          end
          [idx + 1, item['name'], @host.display(item['race']), @host.display(item['gender']), item.dig('age', 'years') || '?', btn]
        end
        BookTheme.populate_table(@gen_batch_grid, batch_headers, rows, empty_text: t('ui.workspace.generator.empty'), grow_col: 1)
      end

      # Health: Vitality KPIs, Natural Healing, Disease/Alcohol Rolls, Alchemy, Effects & BPP
      def health_tab
        @health_lp_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.vitality_kpi'), t('ui.workspace.dashboard.lp_short', current: '-', max: '-'), '')
        @health_status_kpi = BookTheme.kpi_card(t('ui.workspace.health.vitality_title'), '-', '')
        @alchemy_combo = ComboBox.new
        @alchemy_combo.id = 'alchemy-substance'
        @alchemy_keys = Alchemy::NaturalSubstances::CORROSIVES.keys + Alchemy::NaturalSubstances::HERBS.keys + Alchemy::NaturalSubstances::POISONS.keys
        @alchemy_keys.each { |k| @alchemy_combo.items.add(format_alchemy_label(k)) }
        @alchemy_combo.selection_model.select(0)

        @health_result_card = BookTheme.result_card(t('ui.workspace.health.result_title'), summary_id: 'alchemy-output', empty_text: t('ui.workspace.dashboard.no_character'))
        @health_bpp_grid = GridPane.new
        @health_bpp_grid.id = 'health-bpp-grid'
        @health_effects_grid = GridPane.new
        @health_effects_grid.id = 'health-effects-grid'

        wounds_btn = @host.ui_button('ui.wounds.title') { @host.open_wounds }
        body_btn = @host.ui_button('ui.body_constructor.title') { @host.open_body_constructor }
        heal_btn = @host.ui_button('ui.workspace.health.heal_day', id: 'health-heal-day') { quick_heal_day }
        disease_btn = @host.ui_button('ui.workspace.health.roll_disease', id: 'health-roll-disease') { roll_disease_ui }
        alcohol_btn = @host.ui_button('ui.workspace.health.roll_alcohol', id: 'health-roll-alcohol') { roll_alcohol_ui }
        apply_btn = @host.ui_button('ui.workspace.health.apply_substance', id: 'alchemy-apply', primary: true) { apply_alchemy }

        content = vbox(
          BookTheme.equal_grid([@health_lp_kpi[:card], @health_status_kpi[:card]], columns: 2),
          BookTheme.action_flow(wounds_btn, body_btn, heal_btn, disease_btn, alcohol_btn),
          BookTheme.action_flow(@alchemy_combo, apply_btn),
          @health_result_card[:card],
          BookTheme.section_box(t('ui.workspace.health.active_effects'), @health_effects_grid),
          BookTheme.section_box(t('ui.workspace.dashboard.bpp_table'), @health_bpp_grid)
        )
        tab('ui.workspace.tabs.health', 'tab-health', BookTheme.scrollable(content))
      end

      def format_alchemy_label(key)
        kind_key = if Alchemy::NaturalSubstances::CORROSIVES.key?(key)
                     'ui.workspace.health.substance_corrosive'
                   elsif Alchemy::NaturalSubstances::HERBS.key?(key)
                     'ui.workspace.health.substance_herb'
                   else
                     'ui.workspace.health.substance_poison'
                   end
        "[#{t(kind_key)}] #{localize_substance(key)}"
      end

      def refresh_health(character)
        if character.nil?
          @health_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: '-', max: '-')
          @health_lp_kpi[:sub].text = ''
          @health_status_kpi[:value].text = '-'
          @health_status_kpi[:sub].text = ''
          BookTheme.update_result_card(@health_result_card, summary: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@health_effects_grid, effects_headers, [], empty_text: t('ui.workspace.health.no_effects'))
          BookTheme.populate_table(@health_bpp_grid, bpp_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          return
        end

        if @health_result_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@health_result_card, summary: '-')
        end

        if character['version'].to_i >= 3
          lp = Vitality.life(character)
          w_state = Wounds.state(character)
          cur_lp = w_state ? w_state['life'] : lp
          bpp = Vitality.body_parts(character)
          status_code = w_state && w_state['status'] ? w_state['status'].to_s : 'above_threshold'
          @health_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: cur_lp || '?', max: lp || '?')
          @health_lp_kpi[:sub].text = t('ui.workspace.dashboard.unconscious_note', value: lp ? (lp * 20 / 100) : '?')
          @health_status_kpi[:value].text = localize_optional("sheet.wounds.status.#{status_code}", status_code)
          @health_status_kpi[:sub].text = t('ui.workspace.health.bpp_zones_note', count: bpp ? bpp.size : 0)
        else
          @health_lp_kpi[:value].text = t('ui.workspace.dashboard.lp_short', current: '?', max: '?')
          @health_lp_kpi[:sub].text = ''
          @health_status_kpi[:value].text = t('ui.workspace.common.legacy')
          @health_status_kpi[:sub].text = ''
        end

        temp_effs = @state[:effects]
        wound_effects = character['version'].to_i >= 3 ? Wounds.effects_for(character) : []
        perm_label = t('ui.workspace.health.permanent')
        eff_rows = temp_effs.each_with_index.map do |e, idx|
          dismiss_btn = BookTheme.compact_button(t('ui.workspace.actions.dismiss')) do
            @state[:effects].delete_at(idx)
            refresh_health(@host.active_character)
          end
          [format_effect_name(e), format_effect_source(e.source_type), format_effect_target(e.target), e.value, e.remaining_rounds || perm_label, dismiss_btn]
        end
        wound_effects.each do |e|
          eff_rows << [format_effect_name(e), format_effect_source(e.source_type), format_effect_target(e.target), e.value, e.remaining_rounds || perm_label, '-']
        end
        BookTheme.populate_table(@health_effects_grid, effects_headers, eff_rows, empty_text: t('ui.workspace.health.no_effects'))
        update_bpp_table(@health_bpp_grid, character)
      end

      def apply_alchemy
        sub = @alchemy_keys[@alchemy_combo.selection_model.selected_index] || 'willow'
        sub_name = localize_substance(sub)
        if Alchemy::NaturalSubstances::CORROSIVES.key?(sub)
          eff = Alchemy::NaturalSubstances.splash_corrosive(sub)
          @state[:effects] = @state[:effects] + [eff]
          summary = t('ui.workspace.health.corrosive_result', name: sub_name, value: eff.value, rounds: eff.duration_rounds)
          BookTheme.update_result_card(@health_result_card, badge: t('ui.workspace.health.substance_corrosive'), badge_variant: :warn, summary: summary)
          @host.record_event(summary)
          refresh_health(@host.active_character)
        elsif Alchemy::NaturalSubstances::HERBS.key?(sub)
          res = Alchemy::NaturalSubstances.apply_herb(sub)
          details = format_herb_details(res)
          summary = t('ui.workspace.health.herb_result', name: sub_name, details: details)
          BookTheme.update_result_card(@health_result_card, badge: t('ui.workspace.health.substance_herb'), badge_variant: :ok, summary: summary)
          @host.record_event(summary)
        else
          spec = Alchemy::NaturalSubstances::POISONS[sub]
          antidotes = Alchemy::NaturalSubstances.antidotes_for(sub)
          anti_text = antidotes.empty? ? t('ui.workspace.common.none') : antidotes.map { |a| localize_substance(a) }.join(', ')
          kind_text = localize_optional("alchemy.poison_types.#{spec['type']}", spec['type'].to_s)
          summary = t('ui.workspace.health.poison_result', name: sub_name, page: spec['page'], kind: kind_text, antidotes: anti_text)
          BookTheme.update_result_card(@health_result_card, badge: t('ui.workspace.health.substance_poison'), badge_variant: :fail, summary: summary)
          @host.record_event(summary)
        end
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_disease_ui
        res = Diseases.roll
        extra = ''
        if (char = @host.active_character)
          health = Rules.adjusted_abilities(char).dig('Physique', 'Health')
          imm = health.is_a?(Integer) ? Diseases.immunity_check(health_score: health) : nil
          if imm
            res_txt = t(imm['resisted'] ? 'ui.workspace.health.disease_resisted' : 'ui.workspace.health.disease_infected')
            extra = " | #{t('ui.workspace.health.immunity_note', roll: imm['roll'], chance: imm['immunity_percent'], status: res_txt)}"
          end
        end
        disease_name = localize_optional("diseases.#{res['id']}", res['name'] || humanize_code(res['id']))
        summary = t('ui.workspace.health.disease_result', name: disease_name, page: res['source_page'] || '?', extra: extra)
        BookTheme.update_result_card(@health_result_card, badge: "d100: #{res['roll']}", badge_variant: :warn, dice: [res['roll']], summary: summary)
        @host.publish_roll(title: t('ui.workspace.health.roll_disease'), dice: [res['roll']], total: disease_name, badge: 'd100', variant: :warn)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_alcohol_ui
        char = @host.require_character
        health = Rules.adjusted_abilities(char).dig('Physique', 'Health')
        res = Intoxication.roll_alcohol_check(race: char['race'], gender: char['gender'], health_score: health)
        raise Error.new('errors.invalid_ability') unless res

        status = t(res['passed'] ? 'ui.workspace.health.sober' : 'ui.workspace.health.intoxicated')
        summary = t('ui.workspace.health.alcohol_result', page: res['source_page'], total: res['total'], threshold: res['threshold'], status: status)
        BookTheme.update_result_card(@health_result_card, badge: status, badge_variant: res['passed'] ? :ok : :fail, dice: res['dice'], summary: summary)
        @host.publish_roll(title: t('ui.workspace.health.roll_alcohol'), dice: res['dice'], total: res['total'], badge: status, variant: res['passed'] ? :ok : :fail)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      # Skills: Progression KPIs, Skill Check Card, Filterable Click-to-Roll Ledger (Invested or All)
      def skills_tab
        @skills_occ_kpi = BookTheme.kpi_card(t('ui.actions.occupation'), '-', '')
        @skills_lvl_kpi = BookTheme.kpi_card(t('ui.workspace.dashboard.level'), '-', '')

        @skill_check_combo = ComboBox.new
        @skill_check_combo.id = 'skill-check-select'
        @skill_check_ids = (SkillDefinition.catalog.keys - SkillCheck::SEVERITY_SKILLS).sort_by { |sid| t("skills.#{sid}").downcase }
        @skill_check_ids.each { |sid| @skill_check_combo.items.add(t("skills.#{sid}")) }
        @skill_check_combo.selection_model.select(0)

        @skill_check_th = field_input(prompt: t('ui.workspace.dashboard.th_prompt'), id: 'skill-check-th', text: '14')
        @skill_check_th.pref_column_count = 4
        @skill_check_sit = field_input(prompt: t('ui.workspace.skills.sit_prompt'), id: 'skill-check-sit', text: '0')
        @skill_check_sit.pref_column_count = 4
        check_btn = @host.ui_button('ui.workspace.skills.roll_check', id: 'skill-check-roll', primary: true) { roll_skill_check_ui }

        @adv_bp = field_input(prompt: t('ui.workspace.skills.bp_prompt'), id: 'adv-base-bp', text: '1000')
        @adv_bp.pref_column_count = 6
        @adv_cohesiveness = field_input(prompt: t('ui.workspace.skills.cohesiveness_prompt'), id: 'adv-cohesiveness', text: '25')
        @adv_cohesiveness.pref_column_count = 4
        @adv_task = field_input(prompt: t('ui.workspace.skills.task_prompt'), id: 'adv-task', text: '25')
        @adv_task.pref_column_count = 4
        @adv_defaults_note = BookTheme.classed(Label.new(t('ui.workspace.skills.level_up_defaults_note', cohesiveness: 25, task: 25)), 'kpi-sub')
        @adv_defaults_note.id = 'adv-defaults-note'
        @adv_defaults_note.wrap_text = true
        @adv_occ = field_input(prompt: t('ui.workspace.skills.occ_prompt'), id: 'adv-occ-id', text: 'baker')
        @adv_occ.pref_column_count = 10

        @skills_filter = field_input(prompt: t('ui.workspace.skills.filter_prompt'), id: 'skills-filter', text: '')
        @skills_filter.text_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl { |_m, _o, _old, _new| refresh_skills(@host.active_character) })
        @skills_scope_btn = BookTheme.toolbar_button(t('ui.workspace.skills.scope_all'), id: 'skills-scope-toggle') do
          @skills_show_all = !@skills_show_all
          @skills_scope_btn.text = t(@skills_show_all ? 'ui.workspace.skills.scope_invested' : 'ui.workspace.skills.scope_all')
          refresh_skills(@host.active_character)
        end

        @skill_result_card = BookTheme.result_card(t('ui.workspace.skills.check_title'), summary_id: 'adv-output', empty_text: t('ui.workspace.dashboard.no_character'))
        @skills_grid = GridPane.new
        @skills_grid.id = 'skills-grid'

        skills_btn = @host.ui_button('ui.actions.skills') { @host.open_skills }
        occ_btn = @host.ui_button('ui.actions.occupation') { @host.open_occupation }
        lvl_btn = @host.ui_button('ui.workspace.skills.level_up', id: 'adv-level-up') { trigger_level_up }
        add_occ_btn = @host.ui_button('ui.workspace.skills.add_occupation', id: 'adv-add-occupation') { trigger_add_occupation }

        filter_bar = hbox(@skills_filter, @skills_scope_btn)
        filter_bar.alignment = Pos::CENTER_LEFT
        HBox.set_hgrow(@skills_filter, Priority::ALWAYS)

        content = vbox(
          BookTheme.equal_grid([@skills_occ_kpi[:card], @skills_lvl_kpi[:card]], columns: 2),
          BookTheme.action_flow(skills_btn, occ_btn, @adv_bp, @adv_cohesiveness, @adv_task, lvl_btn, @adv_occ, add_occ_btn),
          @adv_defaults_note,
          BookTheme.action_flow(@skill_check_combo, @skill_check_th, @skill_check_sit, check_btn),
          @skill_result_card[:card],
          BookTheme.section_box(t('ui.workspace.skills.invested_table'), filter_bar, @skills_grid)
        )
        tab('ui.workspace.tabs.skills', 'tab-skills', BookTheme.scrollable(content))
      end

      def refresh_skills(character)
        if character.nil?
          @skills_occ_kpi[:value].text = '-'
          @skills_lvl_kpi[:value].text = '-'
          BookTheme.update_result_card(@skill_result_card, summary: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@skills_grid, skills_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          return
        end

        if @skill_result_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@skill_result_card, summary: '-')
        end

        adv = character.fetch('advancement', {})
        occ = character['version'].to_i >= 8 && character['occupation'] ? Occupation.result(character) : {}
        occ_id = occ['id']
        @skills_occ_kpi[:value].text = localize_occupation(occ_id, status: occ['status'])
        @skills_occ_kpi[:sub].text = t('ui.workspace.skills.ap_note', value: adv.fetch('ap', 0))
        @skills_lvl_kpi[:value].text = "#{t('ui.workspace.dashboard.level')} #{adv.fetch('level', 1)}"
        @skills_lvl_kpi[:sub].text = t('ui.workspace.skills.sp_note', value: adv.fetch('unspent_sp', 0))

        entries = character['version'].to_i >= 6 ? Rules.domain_for(character, validate: false).skills.build_invested_entries(locale: @host.locale) : []
        invested_by_id = entries.each_with_object({}) { |e, acc| acc[e.id] ||= e }
        filter_q = @skills_filter ? @skills_filter.text.to_s.strip.downcase : ''
        rows = []

        if @skills_show_all
          SkillDefinition.catalog.keys.sort_by { |sid| t("skills.#{sid}").downcase }.each do |sid|
            s_name = t("skills.#{sid}")
            next if !filter_q.empty? && !s_name.downcase.include?(filter_q)

            if (entry = invested_by_id[sid])
              vals = Sheet.skill_entry_values(entry, character, locale: @host.locale)
              rows << [vals[:name], vals[:points], vals[:racial], vals[:occupational], vals[:modifier], skill_action_node(sid, entry.specialization, vals[:modifier])]
            else
              defn = SkillDefinition.catalog.fetch(sid)
              mod = Skill.new(definition: defn, initial_points: 0).total_modifier(character)
              mod_str = format_mod(mod)
              rows << [s_name, 0, '-', '-', mod_str, skill_action_node(sid, nil, mod_str)]
            end
          end
        else
          entries.each do |entry|
            vals = Sheet.skill_entry_values(entry, character, locale: @host.locale)
            next if !filter_q.empty? && !vals[:name].to_s.downcase.include?(filter_q)

            rows << [vals[:name], vals[:points], vals[:racial], vals[:occupational], vals[:modifier], skill_action_node(entry.id, entry.specialization, vals[:modifier])]
          end
        end

        BookTheme.populate_table(@skills_grid, skills_headers, rows, empty_text: t('ui.workspace.skills.no_skills'))
      end

      def skill_action_node(skill_id, specialty, mod_str)
        if SkillCheck::SEVERITY_SKILLS.include?(skill_id)
          BookTheme.badge(t('ui.workspace.skills.severity_badge'), variant: :neutral)
        else
          BookTheme.mod_button("#{mod_str} · 3d10") { roll_skill_check_ui(skill_id_override: skill_id, specialty: specialty) }
        end
      end

      def roll_skill_check_ui(skill_id_override: nil, specialty: nil)
        char = @host.require_character
        skill_id = skill_id_override || @skill_check_ids[@skill_check_combo.selection_model.selected_index] || 'swim'
        if skill_id_override && (idx = @skill_check_ids.index(skill_id_override))
          @skill_check_combo.selection_model.select(idx)
        end
        th = Integer(@skill_check_th.text.to_s.strip, 10)
        sit_txt = @skill_check_sit ? @skill_check_sit.text.to_s.strip : ''
        sit = sit_txt.empty? ? 0 : Integer(sit_txt, 10)
        res = SkillCheck.perform(character: char, skill_id: skill_id, specialty: specialty, threshold: th, situational: sit, effects: @state[:effects])

        badge_key = if res.fumble
                      'ui.workspace.common.fumble'
                    elsif res.critical_30
                      'ui.workspace.common.critical_30'
                    else
                      res.passed ? 'ui.workspace.common.success' : 'ui.workspace.common.fail'
                    end
        badge_text = t(badge_key)
        variant = res.fumble ? :fail : (res.passed ? :ok : :fail)
        skill_name = t("skills.#{skill_id}")
        summary = t('ui.workspace.skills.check_summary', skill: skill_name, th: th, dice: res.dice.join(', '), mod: format_mod(res.base_total_modifier), sit: format_mod(sit), total: res.total, status: badge_text)
        BookTheme.update_result_card(@skill_result_card, title: skill_name, badge: badge_text, badge_variant: variant, dice: res.dice, summary: summary)
        @host.publish_roll(title: "#{skill_name} (#{t('ui.workspace.common.th_short', value: th)})", dice: res.dice, total: res.total, badge: badge_text, variant: variant)
        @host.record_event(summary, category: :roll)
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_integer'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def trigger_level_up
        char = @host.require_character
        bp = Integer(@adv_bp.text.to_s.strip, 10)
        coh_txt = @adv_cohesiveness ? @adv_cohesiveness.text.to_s.strip : ''
        task_txt = @adv_task ? @adv_task.text.to_s.strip : ''
        coh = coh_txt.empty? ? 25 : Integer(coh_txt, 10)
        task = task_txt.empty? ? 25 : Integer(task_txt, 10)
        reward = Advancement.session_bonus(base_bp: bp, cohesiveness_pct: coh, task_pct: task)
        updated = Advancement.advance_level(char, ap_gained: reward.total_ap)
        @host.apply_character(updated, note: t('ui.workspace.skills.level_up_event', level: updated['advancement']['level'], ap: reward.total_ap))
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_advancement'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def trigger_add_occupation
        char = @host.require_character
        occ_id = @adv_occ.text.to_s.strip
        updated = Advancement.add_occupation(char, new_occupation_id: occ_id)
        occ_label = localize_occupation(occ_id)
        @host.apply_character(updated, note: t('ui.workspace.skills.added_occ_event', occupation: occ_label))
      rescue StandardError => e
        @host.ui_error(e)
      end

      # Equipment: Coin Tiles, Purse KPIs, Encumbrance Bar, Loot Rollers & Interactive Inventory Table
      def equipment_tab
        @econ_purse_kpi = BookTheme.kpi_card(t('ui.workspace.equipment.purse_kpi'), t('ui.workspace.equipment.sp_unit', value: 0), '')
        @econ_load_kpi = BookTheme.kpi_card(t('ui.workspace.equipment.load_kpi'), t('ui.workspace.dashboard.load_value', current: 0, max: '?'), '')
        @econ_load_bar = ProgressBar.new(0.0)
        @econ_load_bar.id = 'econ-load-bar'
        @econ_load_bar.max_width = Float::INFINITY
        @econ_load_kpi[:card].children.add(@econ_load_bar)

        @econ_coins_container = VBox.new(0.0)
        @econ_coins_container.id = 'econ-coins-row'

        @econ_catalog_combo = ComboBox.new
        @econ_catalog_combo.id = 'econ-catalog-item'
        @econ_catalog_entries = []
        sync_equipment_picker(@host.active_character)

        @econ_sp = field_input(prompt: t('ui.workspace.equipment.sp_prompt'), id: 'econ-sp-amount', text: '25')
        @econ_sp.pref_column_count = 5

        @econ_result_card = BookTheme.result_card(t('ui.workspace.equipment.result_title'), summary_id: 'econ-output', empty_text: t('ui.workspace.dashboard.no_character'))
        @econ_inventory_grid = GridPane.new
        @econ_inventory_grid.id = 'econ-inventory-grid'

        inv_btn = @host.ui_button('ui.inventory.title') { @host.open_inventory }
        weight_btn = @host.ui_button('ui.actions.carried_weight') { @host.open_carried_weight }
        add_btn = @host.ui_button('ui.workspace.equipment.add_item', id: 'econ-add-item', primary: true) { add_catalog_item_ui }
        equip_btn = @host.ui_button('ui.workspace.equipment.toggle_equip', id: 'econ-toggle-equip') { toggle_selected_item_equip_ui }
        credit_btn = @host.ui_button('ui.workspace.equipment.credit_sp', id: 'econ-credit-purse') { credit_sp }
        spend_btn = @host.ui_button('ui.workspace.equipment.spend_sp', id: 'econ-spend-purse') { spend_sp }
        treasure_btn = @host.ui_button('ui.workspace.equipment.roll_treasure', id: 'econ-roll-treasure') { roll_treasure_ui }
        gem_btn = @host.ui_button('ui.workspace.equipment.roll_gem', id: 'econ-roll-gem') { roll_gem_ui }
        jewelry_btn = @host.ui_button('ui.workspace.equipment.roll_jewelry', id: 'econ-roll-jewelry') { roll_jewelry_ui }
        hoard_btn = @host.ui_button('ui.workspace.equipment.roll_hoard', id: 'econ-roll-hoard') { roll_hoard_ui }
        @host.register_aedile_node(treasure_btn, gem_btn, jewelry_btn, hoard_btn)

        content = vbox(
          BookTheme.equal_grid([@econ_purse_kpi[:card], @econ_load_kpi[:card]], columns: 2),
          @econ_coins_container,
          BookTheme.action_flow(inv_btn, weight_btn, @econ_catalog_combo, add_btn, equip_btn),
          BookTheme.action_flow(@econ_sp, credit_btn, spend_btn, treasure_btn, gem_btn, jewelry_btn, hoard_btn),
          @econ_result_card[:card],
          BookTheme.section_box(t('ui.workspace.equipment.inventory_table'), @econ_inventory_grid)
        )
        tab('ui.workspace.tabs.equipment', 'tab-equipment', BookTheme.scrollable(content))
      end

      def sync_equipment_picker(character)
        return unless @econ_catalog_combo

        race = character && character['race'] ? character['race'] : 'Human'
        return if @econ_catalog_race == race && !@econ_catalog_entries.empty?

        prev_idx = @econ_catalog_combo.selection_model.selected_index
        @econ_catalog_race = race
        @econ_catalog_entries = build_equipment_picker_entries(race: race)
        @econ_catalog_combo.items.clear
        @econ_catalog_entries.each do |e|
          price_txt = e[:price_sp].nil? ? '?' : t('ui.workspace.equipment.sp_unit', value: e[:price_sp])
          @econ_catalog_combo.items.add("#{e[:name]} (#{t('ui.workspace.equipment.weight_unit', value: e[:weight].round(2))}, #{price_txt})")
        end
        target_idx = prev_idx >= 0 && prev_idx < @econ_catalog_entries.size ? prev_idx : 0
        @econ_catalog_combo.selection_model.select(target_idx) unless @econ_catalog_entries.empty?
      end

      def build_equipment_picker_entries(race: 'Human')
        entries = []
        seen = {}
        Armor.catalog.each do |id, spec|
          weight_r = self.class.compute_equipment_weight_rational(catalog_id: id, spec: spec, race: race)
          next unless weight_r

          probe = { 'catalog_id' => id, 'name' => id, 'quantity' => 1, 'weight' => weight_r.to_f, 'equipped' => true }
          next unless Armor.valid_equipment?(probe)

          label = Inventory.display_name({ 'catalog_id' => id, 'name' => id }, locale: @host.locale)
          raw_name = I18n.t(:en, "equipment.#{id}")
          entries << { catalog_id: id, name: label, raw_name: raw_name, weight_rational: weight_r, weight: weight_r.to_f, price_sp: spec['price_sp'] }
          seen[id] = true
        end
        Inventory.catalog.each do |id, spec|
          next if seen[id]
          weight_r = self.class.compute_equipment_weight_rational(catalog_id: id, spec: spec, race: race)
          next unless weight_r

          label = Inventory.display_name({ 'catalog_id' => id, 'name' => id }, locale: @host.locale)
          raw_name = I18n.t(:en, "equipment.#{id}")
          entries << { catalog_id: id, name: label, raw_name: raw_name, weight_rational: weight_r, weight: weight_r.to_f, price_sp: spec['price_sp'] }
          seen[id] = true
        end
        entries
      end

      def add_catalog_item_ui
        char = @host.require_character
        entry = @econ_catalog_entries[@econ_catalog_combo.selection_model.selected_index] || @econ_catalog_entries.first
        weight_r = if entry[:catalog_id] && Armor.catalog.key?(entry[:catalog_id])
                     Armor.weight_for(entry[:catalog_id], race: char['race'])
                   else
                     entry[:weight_rational]
                   end
        raise Error.new('errors.invalid_inventory') if weight_r.nil?

        items = char.fetch('inventory', []).map(&:dup)
        item = {
          'name' => entry[:raw_name] || entry[:name],
          'quantity' => 1,
          'weight' => weight_r.to_f,
          'equipped' => false,
          'purchased' => false
        }
        item['price_sp'] = entry[:price_sp] unless entry[:price_sp].nil?
        item['catalog_id'] = entry[:catalog_id] if entry[:catalog_id] && Inventory.catalog.key?(entry[:catalog_id])
        items << item
        updated = Inventory.replace(char, items)
        @econ_selected_inv_index = items.size - 1
        @host.apply_character(updated, note: t('ui.workspace.equipment.added_event', name: entry[:name]))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def toggle_selected_item_equip_ui
        char = @host.require_character
        inv = char.fetch('inventory', [])
        if @econ_selected_inv_index.nil? || @econ_selected_inv_index >= inv.size
          BookTheme.update_result_card(@econ_result_card, badge: t('ui.workspace.common.none'), badge_variant: :warn, summary: t('ui.workspace.equipment.no_item_selected'))
          return
        end

        toggle_item_equip_ui(@econ_selected_inv_index)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def toggle_item_equip_ui(index)
        char = @host.require_character
        items = char.fetch('inventory', [])
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item

        updated = if item['equipped']
                    Combat::Economy.unequip(char, index: index)
                  elsif item['catalog_id'] && Armor.catalog.key?(item['catalog_id'])
                    Combat::Economy.equip(char, index: index)
                  else
                    dups = items.map(&:dup)
                    dups[index]['equipped'] = true
                    Inventory.replace(char, dups)
                  end
        @host.apply_character(updated, note: t('ui.workspace.equipment.toggled_event', name: Inventory.display_name(item, locale: @host.locale)))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def adjust_item_quantity_ui(index, delta)
        char = @host.require_character
        items = char.fetch('inventory', []).map(&:dup)
        item = items[index]
        raise Error.new('errors.invalid_inventory') unless item

        if delta < 0
          updated = Combat::Economy.consume(char, index: index, quantity: 1)
          if updated.fetch('inventory', []).size < items.size
            if @econ_selected_inv_index == index
              @econ_selected_inv_index = nil
            elsif @econ_selected_inv_index && @econ_selected_inv_index > index
              @econ_selected_inv_index -= 1
            end
          end
        else
          item['quantity'] = item.fetch('quantity', 1) + 1
          updated = Inventory.replace(char, items)
        end
        @host.apply_character(updated, note: t('ui.workspace.equipment.qty_event', name: Inventory.display_name(item, locale: @host.locale)))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def remove_item_ui(index)
        char = @host.require_character
        items = char.fetch('inventory', []).map(&:dup)
        removed = items.delete_at(index)
        raise Error.new('errors.invalid_inventory') unless removed

        if @econ_selected_inv_index == index
          @econ_selected_inv_index = nil
        elsif @econ_selected_inv_index && @econ_selected_inv_index > index
          @econ_selected_inv_index -= 1
        end
        updated = Inventory.replace(char, items)
        @host.apply_character(updated, note: t('ui.workspace.equipment.removed_event', name: Inventory.display_name(removed, locale: @host.locale)))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def refresh_equipment(character)
        sync_equipment_picker(character)
        if character.nil?
          @econ_selected_inv_index = nil
          @econ_selected_char_key = nil
          @econ_purse_kpi[:value].text = t('ui.workspace.equipment.sp_unit', value: 0)
          @econ_purse_kpi[:sub].text = ''
          @econ_load_kpi[:value].text = t('ui.workspace.dashboard.load_value', current: 0, max: '?')
          @econ_load_kpi[:sub].text = ''
          @econ_load_bar.progress = 0.0
          tiles = Currency::COINS.map { |c| BookTheme.coin_tile(t("ui.workspace.equipment.coins.#{c}"), 0) }
          @econ_coins_container.children.set_all(BookTheme.equal_grid(tiles, columns: 5, hgap: 8.0))
          BookTheme.update_result_card(@econ_result_card, summary: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@econ_inventory_grid, inventory_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          return
        end

        if @econ_result_card[:summary].text == t('ui.workspace.dashboard.no_character')
          BookTheme.update_result_card(@econ_result_card, summary: '-')
        end

        char_key = mp_key_for(character)
        if char_key != @econ_selected_char_key
          @econ_selected_inv_index = nil
          @econ_selected_char_key = char_key
        end

        purse = character.fetch('purse', {})
        coins_text = Currency::COINS.map { |c| "#{purse.fetch(c, 0)} #{t("ui.workspace.equipment.coins.#{c}")}" }.join(', ')
        total_sp = Currency.valid_purse?(purse) ? Currency.to_sp(purse).to_f.round(2) : '?'
        @econ_purse_kpi[:value].text = t('ui.workspace.equipment.sp_unit', value: total_sp)
        @econ_purse_kpi[:sub].text = coins_text
        tiles = Currency::COINS.map { |c| BookTheme.coin_tile(t("ui.workspace.equipment.coins.#{c}"), purse.fetch(c, 0)) }
        @econ_coins_container.children.set_all(BookTheme.equal_grid(tiles, columns: 5, hgap: 8.0))

        dl = character['version'].to_i >= 3 && character['body'] ? Combat::Economy.dead_lift_for(character) : nil
        load_wt = character['carried_weight'] || Inventory.total(character.fetch('inventory', []))
        tier = dl && load_wt ? Combat::Economy.encumbrance_tier(load: load_wt, dead_lift: dl, rule_settings: @host.rule_settings) : nil
        @econ_load_bar.progress = dl && dl.positive? ? [[load_wt.to_f / dl.to_f, 0.0].max, 1.0].min : 0.0
        @econ_load_kpi[:value].text = t('ui.workspace.dashboard.load_value', current: load_wt.to_f.round(2), max: dl || '?')
        @econ_load_kpi[:sub].text = t('ui.workspace.dashboard.tier_note', tier: localize_encumbrance_tier(tier))

        inv = character.fetch('inventory', [])
        @econ_selected_inv_index = nil if @econ_selected_inv_index && (@econ_selected_inv_index < 0 || @econ_selected_inv_index >= inv.size)
        rows = inv.each_with_index.map do |it, idx|
          qty = it.fetch('quantity', 1)
          wt_r = Rational(it.fetch('weight', 0).to_s)
          eq_label = it['equipped'] ? t('ui.workspace.actions.unequip') : t('ui.workspace.actions.equip')
          selected = idx == @econ_selected_inv_index
          name_text = Inventory.display_name(it, locale: @host.locale)
          name_btn = BookTheme.compact_button(selected ? ">> #{name_text}" : name_text, style_class: selected ? 'active-filter' : 'compact-btn') do
            @econ_selected_inv_index = idx
            refresh_equipment(@host.active_character)
          end
          actions_box = BookTheme.action_flow(
            BookTheme.compact_button(eq_label) { toggle_item_equip_ui(idx) },
            BookTheme.compact_button('+1', tooltip: t('ui.workspace.equipment.qty_plus_tip')) { adjust_item_quantity_ui(idx, 1) },
            BookTheme.compact_button('-1', tooltip: t('ui.workspace.equipment.qty_minus_tip')) { adjust_item_quantity_ui(idx, -1) },
            BookTheme.compact_button(t('ui.workspace.actions.remove')) { remove_item_ui(idx) }
          )
          [name_btn, qty, wt_r.to_f.round(2), (wt_r * qty).to_f.round(2), it['price_sp'] || '?', t(it['equipped'] ? 'ui.workspace.common.yes' : 'ui.workspace.common.no'), actions_box]
        end
        BookTheme.populate_table(@econ_inventory_grid, inventory_headers, rows, empty_text: t('ui.workspace.equipment.empty_inventory'))
      end

      def credit_sp
        char = @host.require_character
        sp = Integer(@econ_sp.text.to_s.strip, 10)
        updated = Combat::Treasure.credit_purse(char, { 'silver' => sp })
        @host.apply_character(updated, note: t('ui.workspace.equipment.credited_event', amount: sp))
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_currency'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def spend_sp
        char = @host.require_character
        sp = Integer(@econ_sp.text.to_s.strip, 10)
        purse = char.fetch('purse', { 'gp' => 0, 'ep' => 0, 'sp' => 0, 'cp' => 0, 'bp' => 0 })
        updated = char.merge('purse' => Currency.subtract(purse, cost_sp: sp))
        @host.apply_character(updated, note: t('ui.workspace.equipment.spent_event', amount: sp))
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_currency'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_treasure_ui
        ind = Combat::Treasure.generate_individual
        gem = Combat::Treasure.roll_gem(rule_settings: @host.rule_settings)
        loot_str = (ind || {}).map { |k, v| "#{localize_optional("ui.workspace.equipment.loot_kinds.#{k}", humanize_code(k))}: #{v}" }.join(', ')
        gem_name = localize_optional("gems.#{gem['id']}", humanize_code(gem['id']))
        summary = t('ui.workspace.equipment.treasure_result', loot: loot_str, gem: gem_name, carats: gem['carats'], sp: gem['total_sp'].to_f.round(2))
        BookTheme.update_result_card(@econ_result_card, badge: t('ui.workspace.equipment.treasure_badge'), badge_variant: :solid, summary: summary)
        @host.publish_roll(title: t('ui.workspace.equipment.roll_treasure'), total: t('ui.workspace.equipment.sp_unit', value: gem['total_sp'].to_f.round(1)), badge: gem_name)
        @host.record_event(t('ui.workspace.equipment.treasure_event'), category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_gem_ui
        gem = Combat::Treasure.roll_gem(rule_settings: @host.rule_settings)
        gem_name = localize_optional("gems.#{gem['id']}", humanize_code(gem['id']))
        total_txt = t('ui.workspace.equipment.sp_unit', value: gem['total_sp'].to_f.round(2))
        summary = t('ui.workspace.equipment.gem_result', page: gem['source_page'], name: gem_name, carats: gem['carats'], rate: gem['value_per_carat_sp'], total: total_txt)
        BookTheme.update_result_card(@econ_result_card, badge: total_txt, badge_variant: :ok, summary: summary)
        @host.publish_roll(title: gem_name, total: total_txt, badge: t('ui.workspace.equipment.carats_badge', value: gem['carats']), variant: :ok)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_jewelry_ui
        j = Combat::Treasure.roll_jewelry
        j_name = localize_optional("jewelry.#{j['id']}", humanize_code(j['id']))
        val_txt = t('ui.workspace.equipment.sp_unit', value: j['value_sp'])
        summary = t('ui.workspace.equipment.jewelry_result', page: j['source_page'], name: j_name, total: val_txt)
        BookTheme.update_result_card(@econ_result_card, badge: val_txt, badge_variant: :ok, summary: summary)
        @host.publish_roll(title: j_name, total: val_txt, badge: t('ui.workspace.equipment.roll_jewelry'), variant: :ok)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_hoard_ui
        hoard = Combat::Treasure.generate_hoard
        contents = (hoard['contents'] || {}).select { |_k, v| v.to_i.positive? }
        items_str = contents.empty? ? t('ui.workspace.common.none') : contents.map { |k, v| "#{localize_optional("ui.workspace.equipment.loot_kinds.#{k}", humanize_code(k))}: #{v}" }.join(', ')
        summary = t('ui.workspace.equipment.hoard_result', size: hoard['size'], items: items_str)
        BookTheme.update_result_card(@econ_result_card, badge: hoard['size'].to_s, badge_variant: :solid, summary: summary)
        @host.publish_roll(title: t('ui.workspace.equipment.roll_hoard'), total: hoard['size'].to_s, badge: contents.size.to_s, variant: :solid)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      # Magic: MP KPIs, Timing Selector, Known Spells Interactive Table, Spell Casting & Chaos Generators
      def magic_tab
        @magic_mp_kpi = BookTheme.kpi_card(t('ui.workspace.magic.mp_kpi'), '-', '')
        @magic_defigere_kpi = BookTheme.kpi_card(t('ui.workspace.magic.defigere_kpi'), '0%', '')

        @spell_combo = ComboBox.new
        @spell_combo.id = 'magic-spell-select'
        @spell_names = []
        @magic_adult_note = BookTheme.classed(Label.new(t('ui.workspace.magic.adult_hidden_note')), 'kpi-sub')
        @magic_adult_note.id = 'magic-adult-note'
        @magic_adult_note.wrap_text = true
        sync_magic_spell_combo(@host.active_character)

        @chaos_level = ComboBox.new
        @chaos_level.id = 'magic-chaos-level'
        (1..10).each { |lvl| @chaos_level.items.add("#{t('ui.workspace.dashboard.level')} #{lvl}") }
        @chaos_level.selection_model.select(0)

        @magic_timing = ComboBox.new
        @magic_timing.id = 'magic-timing-select'
        @magic_timing_keys = [nil] + SpellCaster::MANA_TIMING_BONUS.keys
        @magic_timing.items.add(t('ui.workspace.magic.timing_none'))
        SpellCaster::MANA_TIMING_BONUS.each_key { |k| @magic_timing.items.add(t("ui.workspace.magic.timings.#{k}")) }
        @magic_timing.selection_model.select(0)

        @magic_result_card = BookTheme.result_card(t('ui.workspace.magic.result_title'), summary_id: 'magic-output', empty_text: t('ui.workspace.dashboard.no_character'))
        @magic_known_grid = GridPane.new
        @magic_known_grid.id = 'magic-known-grid'

        mp_btn = @host.ui_button('ui.magic_points.title') { @host.open_magic_points }
        book_btn = @host.ui_button('ui.spell_book.title') { @host.open_spell_book }
        cast_btn = @host.ui_button('ui.workspace.magic.cast', id: 'magic-cast-button', primary: true) { cast_selected_spell }
        chaos_btn = @host.ui_button('ui.workspace.magic.roll_chaos', id: 'magic-roll-chaos') { roll_chaos_ui }
        rme_btn = @host.ui_button('ui.workspace.magic.roll_rme', id: 'magic-roll-rme') { roll_rme_ui }
        item_btn = @host.ui_button('ui.workspace.magic.roll_item', id: 'magic-roll-item') { roll_item_ui }
        @host.register_aedile_node(rme_btn, item_btn)

        content = vbox(
          BookTheme.equal_grid([@magic_mp_kpi[:card], @magic_defigere_kpi[:card]], columns: 2),
          BookTheme.action_flow(mp_btn, book_btn, @spell_combo, @magic_timing, cast_btn),
          @magic_adult_note,
          BookTheme.action_flow(@chaos_level, chaos_btn, rme_btn, item_btn),
          @magic_result_card[:card],
          BookTheme.section_box(t('ui.workspace.magic.known_table'), @magic_known_grid)
        )
        tab('ui.workspace.tabs.magic', 'tab-magic', BookTheme.scrollable(content))
      end

      def sync_magic_spell_combo(character)
        return unless @spell_combo

        adult = self.class.adult_character?(character)
        return if @spell_adult_flag == adult && !@spell_names.empty?

        prev_name = @spell_combo.selection_model.selected_index >= 0 ? @spell_names[@spell_combo.selection_model.selected_index] : nil
        @spell_adult_flag = adult
        @spell_names = self.class.eligible_spell_names(adult: adult)
        @spell_combo.items.clear
        @spell_names.each { |n| @spell_combo.items.add(SpellBook.display_name(n, locale: @host.locale)) }
        idx = prev_name ? @spell_names.index(prev_name) : 0
        @spell_combo.selection_model.select(idx || 0) unless @spell_names.empty?
        set_notice_label(@magic_adult_note, adult ? nil : t('ui.workspace.magic.adult_hidden_note'))
      end

      def mp_key_for(character)
        return @char_mp_keys[character] if @char_mp_keys.key?(character)

        sig = self.class.character_mp_signature(character)
        ws_id = @host.active_workspace_char_id.to_s.strip
        key = if !ws_id.empty? && @last_mp_char_key == "ws:#{ws_id}"
                @last_mp_char_key
              elsif @last_mp_char_key && sig && @last_mp_char_sig == sig
                @last_mp_char_key
              else
                "mem:#{SecureRandom.uuid}"
              end
        @char_mp_keys[character] = key
        @last_mp_char_key = key
        @last_mp_char_sig = sig
        key
      end

      def bind_fresh_mp_key(character)
        key = "mem:#{SecureRandom.uuid}"
        @char_mp_keys[character] = key
        @last_mp_char_key = key
        @last_mp_char_sig = self.class.character_mp_signature(character)
        key
      end

      def bind_workspace_mp_key(character, cid)
        key = "ws:#{cid}"
        @char_mp_keys[character] = key
        @last_mp_char_key = key
        @last_mp_char_sig = self.class.character_mp_signature(character)
        key
      end

      def promote_mp_key_to_workspace(character, cid)
        @state[:mp_by_char] ||= {}
        old_key = mp_key_for(character)
        new_key = "ws:#{cid}"
        @state[:mp_by_char][new_key] = @state[:mp_by_char].delete(old_key) if old_key != new_key && @state[:mp_by_char].key?(old_key)
        @econ_selected_char_key = new_key if @econ_selected_char_key == old_key
        bind_workspace_mp_key(character, cid)
      end

      def current_mp_for(character, mp_info)
        @state[:mp_by_char] ||= {}
        key = mp_key_for(character)
        max_mp = mp_info['maximum']
        return nil if max_mp.nil?

        @state[:mp_by_char][key] = max_mp if !@state[:mp_by_char].key?(key) || @state[:mp_by_char][key] > max_mp
        @state[:mp_by_char][key]
      end

      def refresh_magic(character)
        sync_magic_spell_combo(character)
        if character.nil?
          @magic_mp_kpi[:value].text = '-'
          @magic_mp_kpi[:sub].text = ''
          @magic_defigere_kpi[:value].text = '-'
          @magic_defigere_kpi[:sub].text = ''
          BookTheme.update_result_card(@magic_result_card, summary: t('ui.workspace.dashboard.no_character'))
          BookTheme.populate_table(@magic_known_grid, spells_headers, [], empty_text: t('ui.workspace.dashboard.no_character'))
          return
        end

        adult = self.class.adult_character?(character)
        mp_info = character['version'].to_i >= 8 ? (MagicPoints.result(character) || {}) : {}
        mp_cur = current_mp_for(character, mp_info)
        @magic_mp_kpi[:value].text = "#{mp_cur || '?'} / #{mp_info['maximum'] || '?'}"
        @magic_mp_kpi[:sub].text = mp_info['awake'] ? t('ui.workspace.magic.recovery_note', awake: mp_info['awake'], asleep: mp_info['asleep']) : ''

        defigere_raw = SpellCaster.character_defigere(character, rule_settings: @host.rule_settings)
        defigere = defigere_raw.nil? ? nil : defigere_raw.to_f.round(2)
        fail_pct = defigere.nil? ? nil : SpellCaster.defigere_failure_percent(defigere)
        defigere_text = defigere.nil? ? '?' : defigere
        fail_text = fail_pct.nil? ? '?' : fail_pct
        @magic_defigere_kpi[:value].text = fail_pct.nil? ? '?' : "#{fail_pct}%"
        @magic_defigere_kpi[:sub].text = t('ui.workspace.magic.defigere_note', value: defigere_text)
        BookTheme.update_result_card(@magic_result_card, summary: t('ui.workspace.magic.status_summary', mp: mp_cur || '?', defigere: defigere_text, fail_pct: fail_text))

        entries = SpellBook.entries(character)
        catalog_names = SpellBook.catalog.to_h { |s| [s['name'].downcase, s] }
        rows = entries.filter_map do |sp|
          cat_hit = catalog_names[sp['name'].to_s.downcase]
          next if !adult && cat_hit && cat_hit['adult']

          btn = if cat_hit && !cat_hit['out_of_scope']
                  BookTheme.compact_button(t('ui.workspace.actions.cast'), primary: true) { cast_selected_spell(sp['name']) }
                else
                  '-'
                end
          disc = sp['discipline'] ? localize_optional("magic.disciplines.#{sp['discipline']}", sp['discipline']) : '-'
          [SpellBook.display_name(sp['name'], locale: @host.locale), disc, sp['level'] || '-', btn]
        end
        BookTheme.populate_table(@magic_known_grid, spells_headers, rows, empty_text: t('ui.workspace.magic.no_spells'))
      end

      def cast_selected_spell(spell_override = nil)
        char = @host.require_character
        spell_name = spell_override || @spell_names[@spell_combo.selection_model.selected_index] || @spell_names.first
        cat_hit = SpellBook.catalog.find { |s| s['name'].casecmp?(spell_name.to_s) }
        raise Error.new('errors.sexuality_adult_required') if cat_hit && cat_hit['adult'] && !self.class.adult_character?(char)

        timing = @magic_timing ? @magic_timing_keys[@magic_timing.selection_model.selected_index] : nil
        mp_info = char['version'].to_i >= 8 ? (MagicPoints.result(char) || {}) : {}
        current_mp = current_mp_for(char, mp_info)
        res = SpellCaster.cast(character: char, spell_name: spell_name, current_mp: current_mp, timing: timing, rule_settings: @host.rule_settings)
        key = mp_key_for(char)
        @state[:mp_by_char] ||= {}
        spent_text = res.mp_spent.nil? ? '?' : res.mp_spent
        remaining_text = res.remaining_mp.nil? ? '?' : res.remaining_mp
        @state[:mp_by_char][key] = res.remaining_mp if mp_info['maximum'] && !res.remaining_mp.nil?
        @magic_mp_kpi[:value].text = "#{remaining_text} / #{mp_info['maximum']}" if mp_info['maximum']
        status_label = localize_optional("ui.workspace.magic.statuses.#{res.status}", res.status)
        extra = ''
        extra += " | #{t('ui.workspace.magic.damage_note', value: res.damage_total)}" if res.damage_total
        extra += " | #{t('ui.workspace.magic.heal_note', value: res.heal_total)}" if res.heal_total
        display_spell = SpellBook.display_name(spell_name, locale: @host.locale)
        summary = t('ui.workspace.magic.cast_result', name: display_spell, status: status_label, spent: spent_text, remaining: remaining_text, extra: extra)
        BookTheme.update_result_card(
          @magic_result_card,
          badge: status_label,
          badge_variant: %w[blocked defigere_fizzle].include?(res.status) ? :fail : :ok,
          summary: summary
        )
        badge_mp = res.mp_spent.nil? ? '? MP' : "-#{res.mp_spent} MP"
        @host.publish_roll(title: display_spell, total: res.damage_total || res.heal_total || status_label, badge: badge_mp, variant: res.status == 'blocked' ? :fail : :ok)
        @host.record_event(summary)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_chaos_ui
        lvl = @chaos_level ? (@chaos_level.selection_model.selected_index + 1) : 1
        lvl = 1 if lvl < 1
        req = SpellCaster.generate_chaos_requirements(spell_level: lvl)
        chant_txt = req['chant'] || t('ui.workspace.common.none')
        ritual_txt = t(req['ritual_required'] ? 'ui.workspace.common.yes' : 'ui.workspace.common.no')
        summary = t('ui.workspace.magic.chaos_result', chant: chant_txt, count: req['ingredients_count'], ritual: ritual_txt)
        BookTheme.update_result_card(@magic_result_card, badge: t('ui.workspace.magic.chaos_badge'), badge_variant: :warn, summary: summary)
        @host.record_event(summary)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_rme_ui
        res = RandomMagicalEffects.trigger(character: @host.active_character)
        summary = if res.blocked
                    t('ui.workspace.magic.rme_blocked', id: res.id)
                  else
                    t('ui.workspace.magic.rme_result', id: res.id, page: res.page, text: res.text)
                  end
        BookTheme.update_result_card(@magic_result_card, badge: "##{res.id}", badge_variant: res.blocked ? :fail : :solid, dice: [res.id], summary: summary)
        @host.publish_roll(title: t('ui.workspace.magic.roll_rme'), dice: [res.id], total: res.id, badge: t('ui.workspace.common.page_ref', page: res.page), variant: res.blocked ? :fail : :solid)
        @host.record_event(summary, category: :roll)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_item_ui
        item = MagicalItems.generate(character: @host.active_character)
        effs = item.effects.map { |e| e['name'] || e['text'] }.join('; ')
        extra_txt = t(item.extraordinary ? 'ui.workspace.common.yes' : 'ui.workspace.common.no')
        cat_slug = item.category.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
        cat_label = localize_optional("magic.item_categories.#{cat_slug}", item.category.to_s)
        rarity_label = localize_optional("magic.rarities.#{item.rarity}", humanize_code(item.rarity))
        summary = t('ui.workspace.magic.item_result', category: cat_label, rarity: rarity_label, extraordinary: extra_txt, effects: effs)
        BookTheme.update_result_card(@magic_result_card, badge: rarity_label, badge_variant: :solid, summary: summary)
        @host.record_event(summary)
      rescue StandardError => e
        @host.ui_error(e)
      end

      # Combat: Encounter Tracker, Inline Attack Resolver, Quick Combat & Warfare Rollers
      def combat_tab
        @combat_turn_badge = BookTheme.badge(t('ui.workspace.combat.turn_banner', round: 1, active: '-'), variant: :solid)
        @combat_turn_badge.id = 'combat-turn-badge'

        @combat_atk_select = ComboBox.new
        @combat_atk_select.id = 'combat-atk-select'
        @combat_def_select = ComboBox.new
        @combat_def_select.id = 'combat-def-select'
        @combat_atk_zone = ComboBox.new
        @combat_atk_zone.id = 'combat-atk-zone'
        @combat_zone_keys = [:random] + AttackCheck::ZONES
        @combat_zone_keys.each { |z| @combat_atk_zone.items.add(z == :random ? t('ui.workspace.combat.zone_random') : localize_zone(z)) }
        @combat_atk_zone.selection_model.select(0)

        @combat_atk_type = ComboBox.new
        @combat_atk_type.id = 'combat-atk-type'
        AttackCheck::TYPES.each { |tp| @combat_atk_type.items.add(t("ui.attack_check.type.#{tp}")) }
        @combat_atk_type.selection_model.select(0)

        @combat_atk_dmg = field_input(prompt: t('ui.workspace.combat.damage_prompt'), id: 'combat-atk-dmg', text: '5')
        @combat_atk_dmg.pref_column_count = 4
        @combat_atk_mod = field_input(prompt: t('ui.workspace.combat.mod_prompt'), id: 'combat-atk-mod', text: '0')
        @combat_atk_mod.pref_column_count = 4
        resolve_atk_btn = @host.ui_button('ui.workspace.combat.resolve_attack', id: 'combat-resolve-attack', primary: true) { resolve_tracker_attack_ui }

        @falling_ft = field_input(prompt: t('ui.workspace.combat.falling_prompt'), id: 'combat-falling-ft', text: '2')
        @falling_ft.pref_column_count = 4
        @atk_lp = field_input(prompt: t('ui.workspace.combat.atk_lp_prompt'), id: 'warfare-atk-lp', text: '2000')
        @atk_lp.pref_column_count = 6
        @def_lp = field_input(prompt: t('ui.workspace.combat.def_lp_prompt'), id: 'warfare-def-lp', text: '1000')
        @def_lp.pref_column_count = 6
        @warfare_home_adv = CheckBox.new(t('ui.workspace.combat.warfare_home_advantage'))
        @warfare_home_adv.id = 'warfare-home-adv'
        @warfare_home_adv.selected = false
        @warfare_fort_keys = Warfare::FORTIFICATION_BONUSES.keys
        @warfare_fort = ComboBox.new
        @warfare_fort.id = 'warfare-fort'
        @warfare_fort_keys.each { |k| @warfare_fort.items.add(t("ui.workspace.combat.warfare_fort_options.#{k}")) }
        @warfare_fort.selection_model.select(0)
        @warfare_fort_label = BookTheme.classed(Label.new(t('ui.workspace.combat.warfare_fortification')), 'field-label')
        @warfare_fort_label.label_for = @warfare_fort

        @combat_result_card = BookTheme.result_card(t('ui.workspace.combat.result_title'), summary_id: 'combat-output', empty_text: '-')
        @combat_tracker_grid = GridPane.new
        @combat_tracker_grid.id = 'combat-tracker-grid'

        add_pc_btn = @host.ui_button('ui.workspace.combat.add_pc', id: 'combat-add-pc', primary: true) { add_pc_to_tracker }
        add_foe_btn = @host.ui_button('ui.workspace.combat.add_foe', id: 'combat-add-foe') { add_foe_to_tracker }
        @host.register_aedile_node(add_foe_btn)
        init_btn = @host.ui_button('ui.workspace.combat.roll_init', id: 'combat-roll-init') { roll_tracker_init }
        turn_btn = @host.ui_button('ui.workspace.combat.next_turn', id: 'combat-next-turn') { next_tracker_turn }
        clear_btn = @host.ui_button('ui.workspace.combat.clear', id: 'combat-clear') { clear_tracker_ui }

        init_modal_btn = @host.ui_button('ui.initiative.title') { @host.open_initiative }
        atk_modal_btn = @host.ui_button('ui.attack_check.title') { @host.open_attack_check }
        agility_modal_btn = @host.ui_button('ui.agility_order.title') { @host.open_agility_order }
        wounds_modal_btn = @host.ui_button('ui.wounds.title') { @host.open_wounds }

        fall_btn = @host.ui_button('ui.workspace.combat.falling', id: 'combat-falling-roll') { roll_falling_ui }
        morale_btn = @host.ui_button('ui.workspace.combat.morale', id: 'combat-morale-roll') { roll_morale_ui }
        fumble_btn = @host.ui_button('ui.workspace.combat.fumble_roll', id: 'combat-fumble-roll') { roll_fumble_ui }
        war_btn = @host.ui_button('ui.workspace.combat.warfare', id: 'warfare-resolve') { resolve_warfare_ui }
        @host.register_aedile_node(@atk_lp, @def_lp, @warfare_home_adv, @warfare_fort_label, @warfare_fort, war_btn)

        content = vbox(
          BookTheme.action_flow(add_pc_btn, add_foe_btn, init_btn, turn_btn, clear_btn, @combat_turn_badge),
          BookTheme.action_flow(init_modal_btn, atk_modal_btn, agility_modal_btn, wounds_modal_btn),
          BookTheme.section_box(t('ui.workspace.combat.attack_resolver_title'), BookTheme.action_flow(@combat_atk_select, @combat_def_select, @combat_atk_zone, @combat_atk_type, @combat_atk_mod, @combat_atk_dmg, resolve_atk_btn)),
          BookTheme.action_flow(@falling_ft, fall_btn, morale_btn, fumble_btn, @atk_lp, @def_lp, @warfare_home_adv, @warfare_fort_label, @warfare_fort, war_btn),
          @combat_result_card[:card],
          BookTheme.section_box(t('ui.workspace.combat.tracker_table'), @combat_tracker_grid)
        )
        tab('ui.workspace.tabs.combat', 'tab-combat', BookTheme.scrollable(content))
      end

      def add_pc_to_tracker
        char = @host.require_character
        cid = self.class.next_combatant_id_for(@state[:tracker].combatants, 'pc')
        @state[:tracker] = @state[:tracker].add_combatant(id: cid, character: char, role: :pc)
        refresh_combat_tracker
        @host.record_event(t('ui.workspace.combat.added_pc_event', name: char['name']), category: :combat)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def add_foe_to_tracker
        cid = self.class.next_combatant_id_for(@state[:tracker].combatants, 'foe')
        idx = cid.delete_prefix('foe_').to_i
        foe_name = t('ui.workspace.combat.foe_default_name', num: idx)
        foe = Rules::Generator.new(random: Random.new(100 + idx)).generate(name: foe_name, race: 'Human', gender: 'Male', age_years: 22)
        @state[:tracker] = @state[:tracker].add_combatant(id: cid, character: foe, role: :enemy)
        refresh_combat_tracker
        @host.record_event(t('ui.workspace.combat.added_foe_event', name: foe_name), category: :combat)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def clear_tracker_ui
        @state[:tracker] = Combat::CombatTracker.new
        refresh_combat_tracker
        BookTheme.update_result_card(@combat_result_card, summary: '-')
        @host.record_event(t('ui.workspace.combat.cleared_event'), category: :combat)
      end

      def roll_tracker_init
        @state[:tracker] = @state[:tracker].roll_initiatives(dice_engine: Core::DiceEngine.new)
        refresh_combat_tracker
        summary = t('ui.workspace.combat.init_rolled_summary', count: @state[:tracker].combatants.size, round: @state[:tracker].round)
        BookTheme.update_result_card(@combat_result_card, badge: t('ui.workspace.combat.round_badge', round: @state[:tracker].round), badge_variant: :solid, summary: summary)
        @host.record_event(summary, category: :combat)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def next_tracker_turn
        @state[:tracker] = @state[:tracker].next_turn
        refresh_combat_tracker
        cur = @state[:tracker].current_combatant
        summary = t('ui.workspace.combat.turn_banner', round: @state[:tracker].round, active: cur ? cur.name : '-')
        BookTheme.update_result_card(@combat_result_card, badge: t('ui.workspace.combat.round_badge', round: @state[:tracker].round), badge_variant: :solid, summary: summary)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def adjust_combatant_lp(combatant_id, delta)
        tracker = @state[:tracker]
        updated_list = tracker.combatants.map do |c|
          next c unless c.id == combatant_id

          raw = c.character.to_h
          next_raw = if delta < 0
                       Wounds.apply(raw, part: 'upper_torso', damage: delta.abs)
                     elsif raw.fetch('wounds', []).any?
                       Wounds.undo_last(raw)
                     else
                       raw
                     end
          c.with(character: Domain::Character.from(next_raw))
        end
        @state[:tracker] = Combat::CombatTracker.new(
          round: tracker.round, turn_index: tracker.turn_index,
          clock: tracker.clock, combatants: updated_list, events: tracker.events
        )
        refresh_combat_tracker
      rescue StandardError => e
        @host.ui_error(e)
      end

      def self.next_turn_index_after_removal(tracker, combatant_id)
        prev_order = tracker.turn_order
        prev_current_id = tracker.current_combatant&.id
        remaining = tracker.combatants.reject { |c| c.id == combatant_id }
        return [remaining, 0] if remaining.empty?

        next_idx = if prev_current_id && prev_current_id != combatant_id
                     new_order = Combat::CombatTracker.new(combatants: remaining).turn_order
                     new_order.index { |c| c.id == prev_current_id } || [tracker.turn_index, remaining.size - 1].min
                   else
                     [tracker.turn_index, prev_order.size - 2].min.clamp(0, remaining.size - 1)
                   end
        [remaining, next_idx]
      end

      def remove_combatant_ui(combatant_id)
        tracker = @state[:tracker]
        remaining, next_idx = self.class.next_turn_index_after_removal(tracker, combatant_id)
        @state[:tracker] = Combat::CombatTracker.new(
          round: tracker.round, turn_index: next_idx,
          clock: tracker.clock, combatants: remaining, events: tracker.events
        )
        refresh_combat_tracker
      end

      def refresh_combat_tracker
        tracker = @state[:tracker]
        cur = tracker.current_combatant
        BookTheme.set_badge(@combat_turn_badge, t('ui.workspace.combat.turn_banner', round: tracker.round, active: cur ? cur.name : '-'), variant: :solid)

        @combatant_ids = tracker.combatants.map(&:id)
        if @combat_atk_select && @combat_def_select
          prev_atk = @combat_atk_select.selection_model.selected_index
          prev_def = @combat_def_select.selection_model.selected_index
          @combat_atk_select.items.clear
          @combat_def_select.items.clear
          tracker.combatants.each do |c|
            label = "#{c.name} (#{t("ui.workspace.combat.roles.#{c.role}")})"
            @combat_atk_select.items.add(label)
            @combat_def_select.items.add(label)
          end
          unless @combatant_ids.empty?
            @combat_atk_select.selection_model.select(prev_atk >= 0 && prev_atk < @combatant_ids.size ? prev_atk : 0)
            def_default = @combatant_ids.size > 1 ? 1 : 0
            @combat_def_select.selection_model.select(prev_def >= 0 && prev_def < @combatant_ids.size ? prev_def : def_default)
          end
        end

        rows = tracker.turn_order.each_with_index.map do |c, idx|
          cur_mark = cur&.id == c.id ? '>> ' : ''
          w = Wounds.state(c.character.to_h)
          actions_box = BookTheme.action_flow(
            BookTheme.compact_button(t('ui.workspace.combat.minus_5_lp'), tooltip: t('ui.workspace.dashboard.minus_5_tip')) { adjust_combatant_lp(c.id, -5) },
            BookTheme.compact_button(t('ui.workspace.dashboard.undo_short'), tooltip: t('ui.workspace.dashboard.undo_wound_tip')) { adjust_combatant_lp(c.id, 5) },
            BookTheme.compact_button(t('ui.workspace.actions.remove')) { remove_combatant_ui(c.id) }
          )
          ["#{cur_mark}#{idx + 1}", c.character.name, t("ui.workspace.combat.roles.#{c.role}"), c.initiative || '?', w ? w['life'] : '?', c.effects.size, actions_box]
        end
        BookTheme.populate_table(@combat_tracker_grid, combat_tracker_headers, rows, empty_text: t('ui.workspace.combat.no_combatants'), grow_col: 1)
      end

      def resolve_tracker_attack_ui
        raise Error.new('errors.invalid_encounter') if @combatant_ids.nil? || @combatant_ids.empty?

        atk_id = @combatant_ids[@combat_atk_select.selection_model.selected_index] || @combatant_ids.first
        def_id = @combatant_ids[@combat_def_select.selection_model.selected_index] || @combatant_ids.last
        def_combatant = @state[:tracker].find_combatant(def_id)
        z_choice = @combat_zone_keys[@combat_atk_zone.selection_model.selected_index] || :random
        zone = if z_choice == :random
                 def_race = def_combatant&.character&.race || 'Human'
                 hit = Vitality.hit_location(race: def_race, roll: Core::DiceEngine.new.roll('1d100').total)
                 hit ? hit.fetch('zone') : 'upper_torso'
               else
                 z_choice
               end
        type = AttackCheck::TYPES[@combat_atk_type.selection_model.selected_index] || 'brawling'
        mod_txt = @combat_atk_mod ? @combat_atk_mod.text.to_s.strip : ''
        atk_mod = mod_txt.empty? ? 0 : Integer(mod_txt, 10)
        dmg = Integer(@combat_atk_dmg.text.to_s.strip, 10)

        atk_name = @state[:tracker].find_combatant(atk_id)&.name || atk_id
        def_name = def_combatant&.name || def_id
        next_tracker, res = @state[:tracker].resolve_attack(
          attacker_id: atk_id, defender_id: def_id,
          zone: zone, type: type, dice_engine: Core::DiceEngine.new,
          attack_modifier: atk_mod, damage: dmg, apply_armor_damage: true
        )
        @state[:tracker] = next_tracker
        refresh_combat_tracker

        outcome_txt = localize_optional("ui.workspace.combat.outcomes.#{res.outcome}", res.outcome)
        zone_txt = localize_zone(zone)
        type_txt = t("ui.attack_check.type.#{type}")
        dmg_extra = if res.wound_applied
                      st_txt = localize_optional("sheet.wounds.status.#{res.defender_status}", res.defender_status.to_s)
                      " | #{t('ui.workspace.combat.attack_dmg_note', final: res.final_damage, raw: res.raw_damage, status: st_txt)}"
                    else
                      ''
                    end
        summary = t('ui.workspace.combat.attack_result', attacker: atk_name, defender: def_name, zone: zone_txt, type: type_txt, natural: res.natural, total: res.total, ca: res.current_armor || '?', outcome: outcome_txt, extra: dmg_extra)
        variant = res.outcome == 'hit' ? :ok : (res.outcome == 'miss' ? :fail : :warn)
        BookTheme.update_result_card(@combat_result_card, badge: outcome_txt, badge_variant: variant, dice: [res.natural], summary: summary)
        @host.publish_roll(title: "#{atk_name} -> #{def_name} (#{zone_txt})", dice: [res.natural], total: res.total, badge: outcome_txt, variant: variant)
        @host.record_event(summary, category: :combat)
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_integer'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_falling_ui
        seconds = Integer(@falling_ft.text.to_s.strip, 10)
        race = (@host.active_character || {})['race'] || 'Human'
        res = Combat::CombatRules.falling_damage(race: race, seconds: seconds, rule_settings: @host.rule_settings)
        raise Error.new('errors.invalid_integer') unless res

        summary = t('ui.workspace.combat.falling_result', seconds: seconds, race: @host.display(race), page: res['source_page'], expr: res['expression'], total: res['total'])
        BookTheme.update_result_card(@combat_result_card, badge: t('ui.workspace.combat.dmg_badge', value: res['total']), badge_variant: :warn, dice: res['rolls'], summary: summary)
        @host.publish_roll(title: t('ui.workspace.combat.falling'), dice: res['rolls'], total: res['total'], badge: res['expression'], variant: :warn)
        @host.record_event(summary, category: :combat)
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_integer'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_morale_ui
        char = @host.require_character
        res = Combat::CombatRules.morale_check(character: char, circumstances: [])
        status = t(res['stays'] ? 'ui.workspace.combat.morale_stays' : 'ui.workspace.combat.morale_flees')
        summary = t('ui.workspace.combat.morale_result', page: res['source_page'], roll: res['roll'], target: res['target'], status: status)
        BookTheme.update_result_card(@combat_result_card, badge: status, badge_variant: res['stays'] ? :ok : :fail, dice: [res['roll']], summary: summary)
        @host.publish_roll(title: t('ui.workspace.combat.morale'), dice: [res['roll']], total: res['roll'], badge: status, variant: res['stays'] ? :ok : :fail)
        @host.record_event(summary, category: :combat)
      rescue StandardError => e
        @host.ui_error(e)
      end

      def roll_fumble_ui
        r = Core::DiceEngine.new.roll('1d100').total
        res = Combat::CombatRules.resolve_fumble(r)
        cause = t("ui.workspace.combat.fumble_causes.#{res['cause']}")
        summary = t('ui.workspace.combat.fumble_result', page: res['source_page'], roll: r, cause: cause)
        BookTheme.update_result_card(@combat_result_card, badge: "d100: #{r}", badge_variant: :fail, dice: [r], summary: summary)
        @host.publish_roll(title: t('ui.workspace.combat.fumble_roll'), dice: [r], total: cause, badge: "d100: #{r}", variant: :fail)
        @host.record_event(summary, category: :combat)
      end

      def resolve_warfare_ui
        atk = Integer(@atk_lp.text.to_s.strip, 10)
        dfn = Integer(@def_lp.text.to_s.strip, 10)
        home_adv = @warfare_home_adv ? @warfare_home_adv.selected? : false
        fort = @warfare_fort ? (@warfare_fort_keys[@warfare_fort.selection_model.selected_index] || 'none') : 'none'
        res = Warfare.resolve_battle(
          attacker: { own_lp: atk, foe_lp: dfn, home_advantage: home_adv },
          defender: { own_lp: dfn, foe_lp: atk, fortification: fort }
        )
        winner = localize_optional("ui.workspace.combat.warfare_sides.#{res['winner']}", res['winner'].to_s)
        summary = t('ui.workspace.combat.warfare_result', winner: winner, atk: res['attacker_total'], dfn: res['defender_total'])
        BookTheme.update_result_card(@combat_result_card, badge: winner, badge_variant: :solid, summary: summary)
        @host.publish_roll(title: t('ui.workspace.combat.warfare'), total: winner, badge: "#{res['attacker_total']} : #{res['defender_total']}", variant: :solid)
        @host.record_event(summary, category: :combat)
      rescue Fatal::Error => e
        @host.ui_error(e)
      rescue ArgumentError
        @host.ui_error(Error.new('errors.invalid_integer'))
      rescue StandardError => e
        @host.ui_error(e)
      end

      def format_mod(val)
        return '?' unless val.is_a?(Integer)

        val >= 0 ? "+#{val}" : val.to_s
      end

      def localize_zone(zone)
        key = %w[head face].include?(zone.to_s) ? "sheet.armor_zone.#{zone}" : "body_parts.#{zone}"
        t(key)
      end

      def localize_encumbrance_tier(tier)
        return t('ui.workspace.common.unresolved') if tier.nil?

        localize_optional("ui.workspace.equipment.tiers.#{tier}", tier.to_s)
      end

      def localize_substance(key)
        localize_optional("alchemy.substances.#{key}", humanize_code(key))
      end

      def format_herb_details(res)
        return res.to_s unless res.is_a?(Hash)

        res.map do |k, v|
          key_str = k.to_s
          label = localize_optional("alchemy.herb_fields.#{key_str}", humanize_code(key_str))
          val = if key_str == 'use'
                  localize_optional("alchemy.herb_uses.#{v}", humanize_code(v))
                elsif key_str == 'antidote_for' && v.is_a?(Array)
                  v.map { |a| localize_substance(a) }.join(', ')
                elsif v == true
                  t('ui.workspace.common.yes')
                elsif v == false
                  t('ui.workspace.common.no')
                else
                  v.to_s
                end
          "#{label}: #{val}"
        end.join(', ')
      end

      def format_effect_name(effect)
        if effect.source_type == :poison && effect.source_id
          localize_optional("alchemy.substances.#{effect.source_id}", effect.name)
        elsif effect.source_type == :disease && effect.source_id
          localize_optional("diseases.#{effect.source_id}", effect.name)
        else
          effect.name
        end
      end

      def format_effect_source(source_type)
        localize_optional("ui.workspace.effects.sources.#{source_type}", humanize_code(source_type))
      end

      def format_effect_target(target)
        raw = target.to_s
        if raw.start_with?('ability.')
          name = raw.delete_prefix('ability.')
          return t('ui.workspace.effects.target_ability', name: @host.display(name))
        elsif raw.start_with?('sub_ability.')
          name = raw.delete_prefix('sub_ability.')
          return t('ui.workspace.effects.target_sub_ability', name: @host.display(name))
        elsif raw.start_with?('skill.')
          sid = raw.delete_prefix('skill.')
          return t('ui.workspace.effects.target_skill', name: localize_optional("skills.#{sid}", humanize_code(sid)))
        elsif raw.start_with?('phobia.')
          return t('ui.workspace.effects.target_phobia', name: humanize_code(raw.delete_prefix('phobia.')))
        end
        localize_optional("ui.workspace.effects.targets.#{raw.tr('.', '_')}", humanize_code(raw))
      end

      def humanize_code(value)
        value.to_s.tr('._', ' ').strip.capitalize
      end

      def localize_occupation(occ_id, status: nil)
        return localize_optional("occupations.#{occ_id}", occ_id) if occ_id && !occ_id.to_s.empty?
        return localize_optional("sheet.occupation_status.#{status}", t('ui.workspace.common.unresolved')) if status && !status.to_s.empty?

        '?'
      end

      def localize_optional(key, fallback)
        val = t(key)
        val == key.to_s ? fallback.to_s : val
      end

      def set_notice_label(label, text)
        return unless label

        show = !text.nil? && !text.to_s.empty?
        label.text = show ? text.to_s : ''
        label.visible = show
        label.managed = show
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

      def ability_table_headers
        [t('ui.workspace.table.sub_ability'), t('ui.workspace.table.base'), t('ui.workspace.table.adjusted'), t('ui.workspace.table.modifier'), t('ui.workspace.table.roll')]
      end

      def quick_skills_headers
        [t('ui.workspace.table.skill'), t('ui.workspace.table.points'), t('ui.workspace.table.modifier'), t('ui.workspace.table.roll')]
      end

      def loadout_headers
        [t('ui.workspace.table.item'), t('ui.workspace.table.qty'), t('ui.workspace.table.equipped'), t('ui.workspace.table.weight')]
      end

      def bpp_headers
        [t('ui.workspace.table.zone'), t('ui.workspace.table.current'), t('ui.workspace.table.max'), t('ui.workspace.table.status')]
      end

      def characters_headers
        [t('ui.workspace.table.code'), t('ui.workspace.table.name'), t('ui.workspace.table.race'), t('ui.workspace.table.level'), t('ui.workspace.table.actions')]
      end

      def batch_headers
        ['#', t('ui.workspace.table.name'), t('ui.workspace.table.race'), t('ui.workspace.table.gender'), t('ui.workspace.table.age'), t('ui.workspace.table.actions')]
      end

      def effects_headers
        [t('ui.workspace.table.effect'), t('ui.workspace.table.source'), t('ui.workspace.table.target'), t('ui.workspace.table.value'), t('ui.workspace.table.rounds'), t('ui.workspace.table.actions')]
      end

      def skills_headers
        [t('ui.workspace.table.skill'), t('ui.workspace.table.points'), t('ui.workspace.table.racial'), t('ui.workspace.table.occupation'), t('ui.workspace.table.modifier'), t('ui.workspace.table.roll')]
      end

      def inventory_headers
        [t('ui.workspace.table.item'), t('ui.workspace.table.qty'), t('ui.workspace.table.unit_weight'), t('ui.workspace.table.total_weight'), t('ui.workspace.table.price_sp'), t('ui.workspace.table.equipped'), t('ui.workspace.table.actions')]
      end

      def spells_headers
        [t('ui.workspace.table.spell'), t('ui.workspace.table.discipline'), t('ui.workspace.table.level'), t('ui.workspace.table.actions')]
      end

      def combat_tracker_headers
        ['#', t('ui.workspace.table.name'), t('ui.workspace.table.role'), t('ui.workspace.table.initiative'), t('ui.workspace.table.lp'), t('ui.workspace.table.effects'), t('ui.workspace.table.actions')]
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

      def t(key, **values)
        @host.send(:t, key, **values)
      end
    end
  end
end
