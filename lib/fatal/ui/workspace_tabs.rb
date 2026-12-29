# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Coordinates the 3-zone workspace shell (collapsible Left Navigation Rail, 15-tab canvas, Persistent Dice Tray).

require 'rbconfig'
require 'securerandom'
require_relative '../core/workspace_mode'
require_relative '../persistence/workspace_store'
require_relative 'book_theme'
require_relative 'command_palette'
require_relative 'play_tabs'
require_relative 'tools_tabs'

module Fatal
  module UI
    Button = Java::JavafxSceneControl::Button unless defined?(Button)
    CheckBox = Java::JavafxSceneControl::CheckBox unless defined?(CheckBox)
    ComboBox = Java::JavafxSceneControl::ComboBox unless defined?(ComboBox)
    Label = Java::JavafxSceneControl::Label unless defined?(Label)
    ScrollPane = Java::JavafxSceneControl::ScrollPane unless defined?(ScrollPane)
    Tab = Java::JavafxSceneControl::Tab unless defined?(Tab)
    TabPane = Java::JavafxSceneControl::TabPane unless defined?(TabPane)
    TextArea = Java::JavafxSceneControl::TextArea unless defined?(TextArea)
    TextField = Java::JavafxSceneControl::TextField unless defined?(TextField)
    BorderPane = Java::JavafxSceneLayout::BorderPane unless defined?(BorderPane)
    HBox = Java::JavafxSceneLayout::HBox unless defined?(HBox)
    Priority = Java::JavafxSceneLayout::Priority unless defined?(Priority)
    VBox = Java::JavafxSceneLayout::VBox unless defined?(VBox)
    Insets = Java::JavafxGeometry::Insets unless defined?(Insets)

    # Hosts the warm editorial 3-zone workspace shell while preserving #workspace-tabs, #sheet, and modal flows.
    class WorkspaceTabs
      HOST_ACTIONS = %i[
        generate_character open_character
        open_wounds open_body_constructor open_skills open_occupation open_inventory
        export_html export_character export_pdf open_creation_tasks open_character_details
        open_ability_constructor open_initiative open_attack_check open_agility_order
        open_magic_points open_spell_book open_carried_weight open_game_time
        open_native_language open_head_face open_allergy_species open_marital_status
        open_sexuality open_alternative_ability open_occupation_source open_occupation_specialties
        open_occupation_weapon open_racial_weapon open_weapon_attack_type
        open_gladiator_culture open_chancellor_priesthood open_artist_skill
      ].freeze

      TRAY_QUICK_DICE = %w[1d4 1d6 1d8 1d10 1d12 1d20 1d100 1d1000 3d10].freeze

      TAB_ICONS = {
        'tab-dashboard' => :dashboard,
        'tab-dice' => :dice,
        'tab-skills' => :skills,
        'tab-combat' => :combat,
        'tab-health' => :health,
        'tab-equipment' => :equipment,
        'tab-magic' => :magic,
        'tab-generator' => :generator,
        'tab-characters' => :characters,
        'tab-campaigns' => :campaigns,
        'tab-compendium' => :compendium,
        'tab-aedile' => :aedile,
        'tab-history' => :history,
        'tab-sheet' => :sheet,
        'tab-settings' => :settings
      }.freeze

      NAV_GROUPS = [
        ['ui.nav.group.character', [0, 2, 3, 4, 6, 5]],
        ['ui.nav.group.roster', [7, 8]],
        ['ui.nav.group.world', [9, 10, 11, 1]],
        ['ui.nav.group.system', [12, 13, 14]]
      ].freeze

      DEFAULT_REPO_WORKSPACE = Persistence::WorkspaceStore::DEFAULT_REPO_WORKSPACE
      EVENT_CATEGORIES = %i[general roll combat].freeze

      attr_reader :root_node, :tab_pane, :state, :role, :store, :index

      def self.default_workspace_dir(**kwargs)
        Persistence::WorkspaceStore.default_workspace_dir(**kwargs)
      end

      def self.default_host_os
        Persistence::WorkspaceStore.default_host_os
      end

      def self.directory_writable?(dir)
        Persistence::WorkspaceStore.directory_writable?(dir)
      end

      def self.user_data_workspace_dir(env:, host_os:, home:)
        Persistence::WorkspaceStore.user_data_workspace_dir(env: env, host_os: host_os, home: home)
      end

      def initialize(host, sheet_control, store: nil, index: nil, state: nil, role: Core::WorkspaceMode::DEFAULT_ROLE)
        @host = host
        @sheet = sheet_control
        @store = store || Persistence::WorkspaceStore.new(self.class.default_workspace_dir)
        @index = index || Compendium::Index.new
        settings_error = nil
        loaded_settings = if state && state[:rule_settings]
                            state[:rule_settings]
                          else
                            begin
                              @store.load_rule_settings
                            rescue Fatal::Error => e
                              settings_error = e
                              Core::RuleSettings.default
                            end
                          end
        @state = state || {
          campaign: Campaign::CampaignState.new(id: 'default', name: 'Campaign'),
          effects: [],
          events: [],
          roll_feed: [],
          rule_settings: loaded_settings,
          tracker: Combat::CombatTracker.new
        }
        @state[:rule_settings] ||= loaded_settings
        @state[:tracker] ||= Combat::CombatTracker.new
        @state[:roll_feed] ||= []
        @role = Core::WorkspaceMode.normalize(role)
        @aedile_nodes = []
        @player_nodes = []
        @nav_collapsed = false
        @play_tabs = PlayTabs.new(self)
        @tools_tabs = ToolsTabs.new(self)
        build_shell
        return unless settings_error

        detail = settings_error.details[:detail] || t(settings_error.key)
        record_event(t('ui.workspace.settings.load_failed_event', detail: detail))
      end

      def set_role(new_role, silent: false)
        normalized = Core::WorkspaceMode.normalize(new_role)
        changed = normalized != @role
        @role = normalized
        apply_role_state
        record_event(t('ui.role.switched_event', role: t("ui.role.#{@role}"))) if changed && !silent
      end

      def aedile_mode?
        Core::WorkspaceMode.aedile?(@role)
      end

      def player_mode?
        Core::WorkspaceMode.player?(@role)
      end

      def register_aedile_node(*nodes)
        nodes.compact.each { |node| @aedile_nodes << node unless @aedile_nodes.include?(node) }
      end

      def register_player_node(*nodes)
        nodes.compact.each { |node| @player_nodes << node unless @player_nodes.include?(node) }
      end

      def selected_index
        @tab_pane.selection_model.selected_index
      end

      def select_tab(index)
        return unless index.is_a?(Integer) && index >= 0 && index < @tab_pane.tabs.size

        @tab_pane.selection_model.select(index)
        sync_nav_selection(index)
      end

      def set_nav_collapsed(collapsed)
        @nav_collapsed = !!collapsed
        return unless @nav_scroll && @nav_rail

        if @nav_collapsed
          @nav_scroll.pref_width = 58
          @nav_scroll.min_width = 58
          @nav_scroll.max_width = 58
          @nav_rail.style_class.add('collapsed') unless @nav_rail.style_class.contains('collapsed')
        else
          @nav_scroll.pref_width = 236
          @nav_scroll.min_width = 224
          @nav_scroll.max_width = 256
          @nav_rail.style_class.remove('collapsed')
        end

        @nav_headers.each do |hdr|
          hdr.visible = !@nav_collapsed
          hdr.managed = !@nav_collapsed
        end

        @nav_buttons.each do |idx, btn|
          tb = @tab_pane.tabs[idx]
          if @nav_collapsed
            btn.text = ''
            btn.style_class.add('icon-only') unless btn.style_class.contains('icon-only')
          else
            btn.text = tb.text
            btn.style_class.remove('icon-only')
          end
        end
      end

      def nav_collapsed?
        !!@nav_collapsed
      end

      def nav_destinations
        NAV_GROUPS.flat_map do |group_key, tab_indices|
          group_label = t(Core::WorkspaceMode.nav_group_key(@role, group_key))
          tab_indices.filter_map do |idx|
            tb = @tab_pane.tabs[idx]
            next unless Core::WorkspaceMode.visible_tab_id?(@role, tb.id)

            { index: idx, id: tb.id, label: tb.text, group: group_label }
          end
        end
      end

      def set_dice_tray_visible(visible)
        return unless @dice_tray_box

        @dice_tray_box.visible = !!visible
        @dice_tray_box.managed = !!visible
      end

      def rule_settings
        @state[:rule_settings]
      end

      def update_rule_settings(new_settings)
        @state[:rule_settings] = new_settings
        @store.save_rule_settings(new_settings)
        refresh(active_character)
        record_event(t('ui.workspace.settings.updated_event'))
      end

      def refresh(character)
        @play_tabs.refresh(character)
        @tools_tabs.refresh_campaign
        @tools_tabs.refresh_history
        @tools_tabs.sync_compendium_adult_gate
      end

      def record_event(message, category: :general)
        return if message.nil? || message.empty?

        cat = EVENT_CATEGORIES.include?(category) ? category : :general
        stamp = ::Time.now.strftime('%H:%M:%S')
        @state[:events] << { time: stamp, message: message.to_s, category: cat }
        @tools_tabs.refresh_history
      end

      def snapshot_state
        {
          play: @play_tabs.snapshot_state,
          tools: @tools_tabs.snapshot_state,
          tray_expr: @tray_expr&.text.to_s,
          nav_collapsed: nav_collapsed?,
          dice_tray_visible: @dice_tray_box ? @dice_tray_box.visible? : true
        }
      end

      def restore_state(snapshot)
        return unless snapshot.is_a?(Hash)

        @tray_expr.text = snapshot[:tray_expr] if @tray_expr && snapshot[:tray_expr]
        set_nav_collapsed(snapshot[:nav_collapsed]) if snapshot.key?(:nav_collapsed)
        set_dice_tray_visible(snapshot[:dice_tray_visible]) if snapshot.key?(:dice_tray_visible)
        @play_tabs.restore_state(snapshot[:play]) if snapshot[:play]
        @tools_tabs.restore_state(snapshot[:tools]) if snapshot[:tools]
        render_tray_feed
      end

      def active_adult?
        char = active_character
        !char.nil? && Sexuality.adult?(char)
      end

      def bind_workspace_character_id(char_id)
        @state[:active_char_id] = char_id.to_s.strip.empty? ? nil : char_id.to_s.strip
      end

      def active_workspace_char_id
        @state[:active_char_id]
      end

      def publish_roll(title:, dice: [], total:, badge: nil, variant: :solid, expr: nil)
        return unless @tray_spotlight_total

        @tray_spotlight_total.text = total.to_s
        @tray_spotlight_source.text = title.to_s
        if badge && !badge.to_s.empty?
          BookTheme.set_badge(@tray_spotlight_badge, badge, variant: variant)
          @tray_spotlight_badge.visible = true
          @tray_spotlight_badge.managed = true
        else
          @tray_spotlight_badge.visible = false
          @tray_spotlight_badge.managed = false
        end

        @tray_spotlight_dice.children.clear
        Array(dice).each { |d| @tray_spotlight_dice.children.add(BookTheme.classed(Label.new(d.to_s), 'die-chip')) }

        entry = {
          time: ::Time.now.strftime('%H:%M:%S'),
          title: title.to_s,
          dice: Array(dice),
          total: total.to_s,
          badge: badge,
          expr: expr
        }
        @state[:roll_feed].unshift(entry)
        @state[:roll_feed] = @state[:roll_feed].first(15)
        render_tray_feed
      end

      def active_character
        @host.instance_variable_get(:@character)
      end

      def locale
        @host.instance_variable_get(:@locale) || 'en'
      end

      def display(value)
        Fatal::I18n.name(locale, value)
      end

      def require_character
        @host.send(:current_character)
      end

      def apply_character(character, note: nil)
        @host.instance_variable_set(:@character, character)
        @host.send(:show_character)
        record_event(note) if note
      end

      def ui_button(locale_key, id: nil, primary: false, &action)
        btn = @host.send(:button, t(locale_key), primary: primary, &action)
        btn.id = id if id
        btn
      end

      def ui_error(exception)
        @host.send(:error, exception)
      end

      def t(key, **values)
        @host.send(:t, key, **values)
      end

      def roll_quick_expression(expression)
        roll_from_tray(expression)
      end

      def method_missing(name, *args, &block)
        return @host.send(name, *args, &block) if HOST_ACTIONS.include?(name)

        super
      end

      def respond_to_missing?(name, include_private = false)
        HOST_ACTIONS.include?(name) || super
      end

      private

      def build_shell
        build_tab_pane
        @root_node = BorderPane.new
        @root_node.id = 'workspace-shell'
        @root_node.left = build_nav_rail
        @root_node.center = @tab_pane
        @root_node.right = build_dice_tray
        apply_role_state
        sync_nav_selection(@tab_pane.selection_model.selected_index)
        render_tray_feed
      end

      def apply_role_state
        aedile = aedile_mode?
        player = player_mode?

        @nav_group_headers&.each do |group_key, hdr|
          hdr.text = t(Core::WorkspaceMode.nav_group_key(@role, group_key))
        end

        @nav_buttons&.each do |idx, btn|
          tb = @tab_pane.tabs[idx]
          show = Core::WorkspaceMode.visible_tab_id?(@role, tb.id)
          btn.visible = show
          btn.managed = show
        end

        @aedile_nodes.each do |node|
          node.visible = aedile
          node.managed = aedile
        end
        @player_nodes.each do |node|
          node.visible = player
          node.managed = player
        end

        tab_ids = @tab_pane.tabs.map(&:id)
        safe_idx = Core::WorkspaceMode.fallback_tab_index(@role, selected_index, tab_ids)
        select_tab(safe_idx) if safe_idx != selected_index
      end

      def build_tab_pane
        @tab_pane = TabPane.new
        @tab_pane.id = 'workspace-tabs'
        @tab_pane.style_class.add('hidden-tabs')
        @tab_pane.tab_closing_policy = TabPane::TabClosingPolicy::UNAVAILABLE

        play = @play_tabs.build(store: @store, state: @state)
        tools = @tools_tabs.build(store: @store, state: @state, index: @index)

        sheet_tab = build_sheet_tab
        ordered = [
          play.fetch(:dashboard),
          tools.fetch(:dice),
          play.fetch(:skills),
          play.fetch(:combat),
          play.fetch(:health),
          play.fetch(:equipment),
          play.fetch(:magic),
          play.fetch(:generator),
          play.fetch(:characters),
          tools.fetch(:campaigns),
          tools.fetch(:compendium),
          tools.fetch(:aedile),
          tools.fetch(:history),
          sheet_tab,
          tools.fetch(:settings)
        ]
        @tab_pane.tabs.add_all(*ordered)
        @tab_pane.selection_model.selected_index_property.add_listener(
          Java::JavafxBeansValue::ChangeListener.impl { |_m, _o, _old, new_val| sync_nav_selection(new_val.to_i) }
        )
      end

      def build_nav_rail
        @nav_rail = BookTheme.classed(VBox.new(3.0), 'nav-rail')
        @nav_rail.id = 'workspace-nav'
        @nav_buttons = {}
        @nav_headers = []
        @nav_group_headers = {}

        NAV_GROUPS.each do |group_key, tab_indices|
          hdr = BookTheme.classed(Label.new(t(Core::WorkspaceMode.nav_group_key(@role, group_key))), 'nav-section-label')
          hdr.id = "nav-header-#{group_key.split('.').last}"
          @nav_headers << hdr
          @nav_group_headers[group_key] = hdr
          @nav_rail.children.add(hdr)
          tab_indices.each do |idx|
            tb = @tab_pane.tabs[idx]
            btn = BookTheme.classed(Button.new(tb.text), 'nav-btn')
            btn.id = "nav-#{tb.id}"
            btn.max_width = Float::INFINITY
            btn.accessible_text = tb.text
            btn.tooltip = Tooltip.new(tb.text)
            if (icon_name = TAB_ICONS[tb.id]) && (graphic = BookTheme.svg_icon(icon_name, size: 15))
              btn.graphic = graphic
            end
            btn.set_on_action { select_tab(idx) }
            @nav_buttons[idx] = btn
            @nav_rail.children.add(btn)
          end
        end

        @nav_scroll = ScrollPane.new
        @nav_scroll.style_class.add('nav-rail-scroll')
        @nav_scroll.fit_to_width = true
        @nav_scroll.pref_width = 236
        @nav_scroll.min_width = 224
        @nav_scroll.max_width = 256
        @nav_scroll.content = @nav_rail
        @nav_scroll
      end

      def sync_nav_selection(active_idx)
        return unless @nav_buttons

        @nav_buttons.each do |idx, btn|
          if idx == active_idx
            btn.style_class.add('active') unless btn.style_class.contains('active')
          else
            btn.style_class.remove('active')
          end
        end
      end

      def build_dice_tray
        header_lbl = BookTheme.classed(Label.new(t('ui.tray.title')), 'result-title')
        clear_btn = BookTheme.compact_button(t('ui.tray.clear'), id: 'tray-clear-btn') do
          @state[:roll_feed].clear
          render_tray_feed
        end
        spacer = Region.new
        HBox.set_hgrow(spacer, Priority::ALWAYS)
        head = HBox.new(8.0)
        head.alignment = Pos::CENTER_LEFT
        head.children.add_all(header_lbl, spacer, clear_btn)

        @tray_spotlight_total = BookTheme.classed(Label.new('-'), 'tray-total')
        @tray_spotlight_total.id = 'tray-spotlight-total'
        @tray_spotlight_badge = BookTheme.badge('-', variant: :neutral)
        @tray_spotlight_badge.visible = false
        @tray_spotlight_badge.managed = false
        top_spot = HBox.new(8.0)
        top_spot.alignment = Pos::CENTER_LEFT
        s_spacer = Region.new
        HBox.set_hgrow(s_spacer, Priority::ALWAYS)
        top_spot.children.add_all(@tray_spotlight_total, s_spacer, @tray_spotlight_badge)

        @tray_spotlight_source = BookTheme.classed(Label.new(t('ui.tray.empty')), 'kpi-sub')
        @tray_spotlight_source.id = 'tray-spotlight-source'
        @tray_spotlight_source.wrap_text = true
        @tray_spotlight_source.min_height = Region::USE_PREF_SIZE
        @tray_spotlight_dice = FlowPane.new(6.0, 6.0)
        @tray_spotlight_dice.id = 'tray-spotlight-dice'

        spotlight = BookTheme.classed(VBox.new(8.0), 'tray-spotlight')
        spotlight.children.add_all(top_spot, @tray_spotlight_dice, @tray_spotlight_source)

        quick_flow = FlowPane.new(6.0, 6.0)
        TRAY_QUICK_DICE.each do |expr|
          btn = BookTheme.compact_button(expr, style_class: 'dice-preset-btn') { roll_from_tray(expr) }
          quick_flow.children.add(btn)
        end

        @tray_expr = TextField.new
        @tray_expr.id = 'tray-expr'
        @tray_expr.prompt_text = '3d10+5'
        @tray_expr.text = '3d10'
        HBox.set_hgrow(@tray_expr, Priority::ALWAYS)
        @tray_expr.set_on_action { roll_from_tray(@tray_expr.text) }
        roll_btn = BookTheme.toolbar_button(t('ui.tray.roll'), id: 'tray-roll-btn', primary: true) { roll_from_tray(@tray_expr.text) }
        expr_row = HBox.new(8.0)
        expr_row.alignment = Pos::CENTER_LEFT
        expr_row.children.add_all(@tray_expr, roll_btn)

        feed_hdr = BookTheme.classed(Label.new(t('ui.tray.feed_title')), 'kpi-label')
        @tray_feed_box = VBox.new(8.0)
        @tray_feed_box.id = 'tray-feed'
        feed_scroll = BookTheme.scrollable(@tray_feed_box)
        VBox.set_vgrow(feed_scroll, Priority::ALWAYS)

        @dice_tray_box = BookTheme.classed(VBox.new(12.0), 'dice-tray')
        @dice_tray_box.id = 'dice-tray'
        @dice_tray_box.pref_width = 258
        @dice_tray_box.min_width = 240
        @dice_tray_box.children.add_all(head, spotlight, quick_flow, expr_row, feed_hdr, feed_scroll)
        @dice_tray_box
      end

      def roll_from_tray(expression)
        expr = expression.to_s.strip
        res = Core::DiceEngine.new.roll(expr)
        dice_vals = res.rolls.map(&:value)
        mod_str = res.modifier >= 0 ? "+#{res.modifier}" : res.modifier.to_s
        publish_roll(
          title: res.expression,
          dice: dice_vals,
          total: res.total,
          badge: t('ui.tray.mod_badge', value: mod_str),
          variant: :neutral,
          expr: res.expression
        )
        record_event(t('ui.tray.event_roll', expr: res.expression, total: res.total, dice: dice_vals.join(', ')), category: :roll)
      rescue StandardError => e
        ui_error(e)
      end

      def render_tray_feed
        return unless @tray_feed_box

        @tray_feed_box.children.clear
        if @state[:roll_feed].empty?
          empty = BookTheme.classed(Label.new(t('ui.tray.no_rolls')), 'empty-note')
          empty.wrap_text = true
          empty.max_width = Float::INFINITY
          empty.min_height = Region::USE_PREF_SIZE
          @tray_feed_box.children.add(empty)
          return
        end

        @state[:roll_feed].each do |entry|
          card = BookTheme.classed(VBox.new(4.0), 'tray-feed-item')
          top_row = HBox.new(6.0)
          top_row.alignment = Pos::CENTER_LEFT
          title_lbl = BookTheme.classed(Label.new(entry[:title]), 'kpi-label')
          title_lbl.wrap_text = true
          sp = Region.new
          HBox.set_hgrow(sp, Priority::ALWAYS)
          total_lbl = BookTheme.badge(entry[:total], variant: :solid)
          top_row.children.add_all(title_lbl, sp, total_lbl)

          dice_line = entry[:dice].empty? ? entry[:time] : "#{entry[:time]} | [#{entry[:dice].join(', ')}]"
          sub_row = HBox.new(6.0)
          sub_row.alignment = Pos::CENTER_LEFT
          sub_lbl = BookTheme.classed(Label.new(dice_line), 'kpi-sub')
          sub_lbl.wrap_text = true
          HBox.set_hgrow(sub_lbl, Priority::ALWAYS)
          sub_row.children.add(sub_lbl)
          if entry[:expr]
            sub_row.children.add(BookTheme.compact_button(t('ui.workspace.dice.reroll')) { roll_from_tray(entry[:expr]) })
          end
          card.children.add_all(top_row, sub_row)
          @tray_feed_box.children.add(card)
        end
      end

      def build_sheet_tab
        bar = BookTheme.action_flow(
          ui_button('ui.actions.export', id: 'sheet-export-txt') { export_character },
          ui_button('ui.actions.export_html', id: 'sheet-export-html') { export_html },
          ui_button('ui.actions.export_pdf', id: 'sheet-export-pdf') { export_pdf }
        )
        VBox.set_vgrow(@sheet, Priority::ALWAYS)
        box = VBox.new(14.0)
        box.padding = Insets.new(18, 22, 18, 22)
        box.children.add_all(bar, @sheet)

        sheet_tab = Tab.new(t('ui.workspace.tabs.sheet'))
        sheet_tab.id = 'tab-sheet'
        sheet_tab.content = box
        sheet_tab
      end
    end
  end
end
