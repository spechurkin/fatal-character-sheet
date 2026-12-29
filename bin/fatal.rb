# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Handles JavaFX controls, environment configuration, and user actions.

require 'rbconfig'
require_relative '../lib/fatal/core/i18n'

env_file = File.expand_path('../.env', __dir__)
if File.file?(env_file) && ENV['FATAL_ENV_APPLIED'] != '1'
  File.foreach(env_file, encoding: 'UTF-8') do |line|
    next if line.match?(/\A\s*(?:#|\z)/)
    next unless line =~ /\A\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*\z/

    key = Regexp.last_match(1)
    next if ENV.key?(key)

    raw = Regexp.last_match(2)
    ENV[key] = case raw
               when /\A"([^"]*)"(?:\s+#.*)?\z/, /\A'([^']*)'(?:\s+#.*)?\z/
                 Regexp.last_match(1)
               else
                 raw.sub(/\s+#.*\z/, '').strip
               end
  end
end

if ENV['JAVAFX_HOME'] && !ENV['JAVAFX_HOME'].empty? && !ENV.key?('PATH_TO_FX')
  ENV['PATH_TO_FX'] = File.join(ENV['JAVAFX_HOME'].tr('\\', '/'), 'lib')
end

if ENV['FATAL_ENV_APPLIED'] != '1'
  normalize = ->(path) { path.to_s.empty? ? '' : File.expand_path(path).tr('\\', '/').downcase }
  java_available = RUBY_ENGINE == 'jruby'
  current_java = if java_available
                   require 'java'
                   normalize.call(Java::JavaLang::System.getProperty('java.home'))
                 else
                   ''
                 end
  target_java = normalize.call(ENV['JAVA_HOME'])
  current_jruby = normalize.call(RbConfig::CONFIG['prefix'])
  target_jruby = normalize.call(ENV['JRUBY_HOME'])

  needs_java = java_available && !target_java.empty? && current_java != target_java
  needs_jruby = !target_jruby.empty? && current_jruby != target_jruby

  if !java_available && target_jruby.empty?
    locale = ENV.fetch('LC_ALL', ENV.fetch('LANG', 'en'))
    warn Fatal::I18n.t(locale, 'errors.missing_jrubyfx', detail: 'Java/JRuby runtime not available')
    exit 1
  end

  if needs_java || needs_jruby
    jruby_bin = if !target_jruby.empty?
                  names = Gem.win_platform? ? ['jruby.exe', 'jruby.bat'] : ['jruby']
                  candidate = names.map { |name| File.join(ENV['JRUBY_HOME'], 'bin', name) }.find { |path| File.file?(path) }
                  candidate || RbConfig.ruby
                else
                  RbConfig.ruby
                end
    if jruby_bin != RbConfig.ruby || java_available
      target_script = $PROGRAM_NAME == '-e' ? __FILE__ : $PROGRAM_NAME
      exec_args = [jruby_bin]
      exec_args << '-J--enable-native-access=org.jruby.dist' if File.basename(jruby_bin).downcase.start_with?('jruby')
      exec_args.push(target_script, *ARGV)
      system({ 'FATAL_ENV_APPLIED' => '1' }, *exec_args)
      exit($? ? ($?.exitstatus || 1) : 1)
    end
  end
end

begin
  require 'jrubyfx'
rescue LoadError => e
  locale = ENV.fetch('LC_ALL', ENV.fetch('LANG', 'en'))
  warn Fatal::I18n.t(locale, 'errors.missing_jrubyfx', detail: e.message)
  exit 1
end
require_relative '../lib/fatal/sheet'
require_relative '../lib/fatal/export/printable_html'
require_relative '../lib/fatal/export/pdf_template_overlay'
require_relative '../lib/fatal/ui/workspace_tabs'

java_import javafx.scene.Scene
java_import javafx.scene.control.Alert
java_import javafx.scene.control.ScrollPane
java_import javafx.scene.control.TextField
java_import javafx.scene.layout.BorderPane
java_import javafx.scene.layout.FlowPane
java_import javafx.scene.layout.HBox
java_import javafx.scene.layout.VBox
java_import javafx.stage.FileChooser

class FatalApplication < JRubyFX::Application
  def start(stage)
    @stage = stage
    @generator = Fatal::Rules::Generator.new
    @character = nil
    @workspace_state = nil
    @workspace_store = nil
    @compendium_index = nil
    @workspace_mode = Fatal::Core::WorkspaceMode::DEFAULT_ROLE
    @active_tab_index = 0
    @locale = Fatal::I18n.resolve(Java::JavaUtil::Locale.getDefault.toLanguageTag)
    Fatal::UI::BookTheme.install
    Fatal::UI::BookTheme.attach_icons(stage)
    stage.min_width = 1040
    stage.min_height = 660
    build_ui
    stage.show
  end

  private

  def t(key, **values)
    Fatal::I18n.t(@locale, key, **values)
  end

  def display(value)
    Fatal::I18n.name(@locale, value)
  end

  def build_ui(name: '', race: 'Human', gender: 'Male', age_choice: '')
    stage = @stage
    stage.title = t('ui.window.title', title: t('ui.title'))

    root = Fatal::UI::BookTheme.classed(BorderPane.new, 'app-root')

    @nav_collapsed = false unless defined?(@nav_collapsed)
    @nav_collapse_btn = Fatal::UI::BookTheme.toolbar_button(
      '',
      id: 'nav-collapse-toggle',
      icon: :sidebar,
      tooltip: t('ui.shell.toggle_sidebar_tip'),
      style_class: 'ghost-btn'
    ) do
      toggle_nav_rail
    end
    @nav_collapse_btn.accessible_text = t('ui.shell.toggle_sidebar_tip')

    @hero_name_label = Fatal::UI::BookTheme.classed(Label.new(t('ui.brand')), 'hero-name')
    @hero_name_label.id = 'hero-char-name'
    @hero_meta_label = Fatal::UI::BookTheme.classed(Label.new(t('ui.subtitle')), 'hero-meta')
    @hero_meta_label.id = 'hero-char-meta'
    brand_box = VBox.new(1.0)
    brand_box.children.add_all(@hero_name_label, @hero_meta_label)
    brand_icon = Fatal::UI::BookTheme.brand_icon_view(size: 32)
    brand_header = HBox.new(10.0)
    brand_header.alignment = javafx.geometry.Pos::CENTER_LEFT
    brand_header.children.add(@nav_collapse_btn)
    if brand_icon
      icon_frame = Fatal::UI::BookTheme.classed(Java::JavafxSceneLayout::StackPane.new(brand_icon), 'brand-icon-frame')
      brand_header.children.add(icon_frame)
    end
    brand_header.children.add(brand_box)

    @header_char_badge = Fatal::UI::BookTheme.badge(t('ui.workspace.dashboard.no_character'), variant: :neutral)
    @header_char_badge.id = 'header-char-badge'
    @header_char_badge.visible = false
    @header_char_badge.managed = false
    @pending_badge_btn = Fatal::UI::BookTheme.toolbar_button(t('ui.workspace.dashboard.pending_count', count: 0), id: 'pending-badge-button', primary: true) { open_creation_tasks }
    @pending_badge_btn.visible = false
    @pending_badge_btn.managed = false

    @language = ComboBox.new
    @language.min_width = javafx.scene.layout.Region::USE_PREF_SIZE
    @locale_keys = Fatal::I18n.locales
    @locale_keys.each { |code| @language.items.add(Fatal::I18n.t(code, 'meta.display_name')) }
    @language.selection_model.select(@locale_keys.index(@locale))
    @language.set_on_action { switch_language }

    cmd_palette_btn = Fatal::UI::BookTheme.toolbar_button(
      t('ui.palette.trigger'),
      id: 'command-palette-button',
      icon: :search,
      tooltip: t('ui.palette.trigger_tip'),
      style_class: 'cmd-trigger-btn'
    ) { open_command_palette }

    @quick_create_visible = true unless defined?(@quick_create_visible)
    @quick_create_toggle = Fatal::UI::BookTheme.toolbar_button(
      t('ui.shell.quick_bar'),
      id: 'quick-create-toggle',
      icon: :plus,
      tooltip: t('ui.shell.quick_bar_tip'),
      style_class: 'ghost-btn'
    ) { toggle_quick_create_bar }

    @editors_expanded = false unless defined?(@editors_expanded)
    @drawer_toggle = Fatal::UI::BookTheme.toolbar_button(
      t('ui.shell.editors_btn'),
      id: 'editors-drawer-toggle',
      icon: :sliders,
      tooltip: t('ui.editor_groups.toggle_show'),
      style_class: 'ghost-btn'
    )

    @tray_visible = true unless defined?(@tray_visible)
    @tray_toggle = Fatal::UI::BookTheme.toolbar_button(
      t('ui.tray.toggle'),
      id: 'dice-tray-toggle',
      icon: :dice,
      tooltip: t('ui.shell.toggle_tray_tip'),
      style_class: 'ghost-btn'
    ) { toggle_dice_tray }

    @theme_toggle_btn = Fatal::UI::BookTheme.toolbar_button(
      '',
      id: 'theme-toggle-button',
      icon: Fatal::UI::BookTheme.dark_mode? ? :sun : :moon,
      tooltip: t('ui.shell.toggle_theme_tip'),
      style_class: 'ghost-btn'
    ) { toggle_theme_ui }
    @theme_toggle_btn.accessible_text = t('ui.shell.toggle_theme_tip')

    @workspace_mode = Fatal::Core::WorkspaceMode::DEFAULT_ROLE unless defined?(@workspace_mode)
    @role_player_btn = Fatal::UI::BookTheme.compact_button(
      t('ui.role.player'),
      id: 'role-player-btn',
      style_class: 'role-btn',
      tooltip: t('ui.role.player_tip')
    ) { set_workspace_mode(:player) }
    @role_aedile_btn = Fatal::UI::BookTheme.compact_button(
      t('ui.role.aedile'),
      id: 'role-aedile-btn',
      style_class: 'role-btn',
      tooltip: t('ui.role.aedile_tip')
    ) { set_workspace_mode(:aedile) }
    @role_player_btn.accessible_text = t('ui.role.player_tip')
    @role_aedile_btn.accessible_text = t('ui.role.aedile_tip')
    role_switcher = Fatal::UI::BookTheme.classed(HBox.new(2.0), 'role-switch')
    role_switcher.id = 'role-switcher'
    role_switcher.min_width = javafx.scene.layout.Region::USE_PREF_SIZE
    role_switcher.max_width = javafx.scene.layout.Region::USE_PREF_SIZE
    role_switcher.max_height = javafx.scene.layout.Region::USE_PREF_SIZE
    role_switcher.children.add_all(@role_player_btn, @role_aedile_btn)

    spacer = javafx.scene.layout.Region.new
    HBox.set_hgrow(spacer, Priority::ALWAYS)
    top_toolbar = HBox.new(6.0)
    top_toolbar.alignment = javafx.geometry.Pos::CENTER_RIGHT
    top_toolbar.children.add_all(
      @pending_badge_btn, role_switcher, cmd_palette_btn, @quick_create_toggle,
      @drawer_toggle, @tray_toggle, @theme_toggle_btn, @language
    )

    heading = Fatal::UI::BookTheme.classed(HBox.new(12.0), 'hero-bar')
    heading.alignment = javafx.geometry.Pos::CENTER_LEFT
    heading.children.add_all(brand_header, @header_char_badge, spacer, top_toolbar)

    @name = TextField.new
    @name.prompt_text = t('ui.prompts.name')
    @name.pref_column_count = 14
    @name.text = name
    @race = ComboBox.new
    @race_keys = ['Random'] + Fatal::Rules::RACES.map(&:first)
    @race_keys.each { |item| @race.items.add(display(item)) }
    @race.selection_model.select(@race_keys.index(race))
    @gender = ComboBox.new
    @gender_keys = %w[Male Female Random]
    @gender_keys.each { |item| @gender.items.add(display(item)) }
    @gender.selection_model.select(@gender_keys.index(gender))
    @creation_age = TextField.new
    @creation_age.id = 'creation-age'
    @creation_age.pref_column_count = 4
    @creation_age.prompt_text = t('ui.creation_age.prompt')
    @creation_age.text = age_choice
    generate = button(t('ui.actions.roll'), primary: true) { generate_character }
    generate.id = 'quick-roll-character'

    @name_roll_button = Fatal::UI::BookTheme.toolbar_button(t('ui.names.roll'), id: 'name-roll-button') { roll_character_name }
    @name_roll_button.visible = false
    @name_roll_button.managed = false
    @name_resolve_button = Fatal::UI::BookTheme.toolbar_button(t('ui.names.resolve'), id: 'name-resolve-button', primary: true) { open_name_resolution }
    @name_resolve_button.visible = false
    @name_resolve_button.managed = false

    open_button = Fatal::UI::BookTheme.toolbar_button(t('ui.actions.open'), id: 'open-json-button') { open_character }
    save_button = Fatal::UI::BookTheme.toolbar_button(t('ui.actions.save'), id: 'save-json-button') { save_character }
    export_button = Fatal::UI::BookTheme.toolbar_button(t('ui.actions.export'), id: 'export-txt-button') { export_character }
    export_html_button = Fatal::UI::BookTheme.toolbar_button(t('ui.actions.export_html'), id: 'export-html-button') { export_html }
    export_pdf_button = Fatal::UI::BookTheme.toolbar_button(t('ui.actions.export_pdf'), id: 'export-pdf-button') { export_pdf }

    create_fields = Fatal::UI::BookTheme.action_flow(
      Fatal::UI::BookTheme.classed(Label.new("#{t('ui.labels.name')}:"), 'field-label'), @name,
      Fatal::UI::BookTheme.classed(Label.new("#{t('ui.labels.race')}:"), 'field-label'), @race,
      Fatal::UI::BookTheme.classed(Label.new("#{t('ui.labels.gender')}:"), 'field-label'), @gender,
      Fatal::UI::BookTheme.classed(Label.new("#{t('ui.creation_age.label')}:"), 'field-label'), @creation_age,
      generate, @name_roll_button, @name_resolve_button,
      open_button, save_button, export_button, export_html_button, export_pdf_button,
      hgap: 8.0, vgap: 8.0
    )
    create_fields.alignment = javafx.geometry.Pos::CENTER_LEFT
    create_fields.pref_wrap_length = 1300.0
    @quick_create_strip = Fatal::UI::BookTheme.classed(VBox.new(0.0), 'create-strip')
    @quick_create_strip.id = 'quick-create-strip'
    @quick_create_strip.children.add(create_fields)
    @quick_create_strip.width_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl do |_m, _o, _old, new_w|
      create_fields.pref_wrap_length = [new_w.to_f - 36.0, 260.0].max
    end)
    sync_quick_create_bar

    creation_button = button(t('ui.creation.title')) { open_creation_tasks }
    creation_button.id = 'creation-tasks-button'
    body_constructor_button = button(t('ui.body_constructor.title')) { open_body_constructor }
    body_constructor_button.id = 'body-constructor-button'
    constructor_button = button(t('ui.ability_constructor.title')) { open_ability_constructor }
    constructor_button.id = 'ability-constructor-button'
    details_button = button(t('ui.character_details.title')) { open_character_details }
    details_button.id = 'character-details-button'
    skills_button = button(t('ui.actions.skills')) { open_skills }
    occupation_button = button(t('ui.actions.occupation')) { open_occupation }
    marital_button = button(t('ui.marital_status.title')) { open_marital_status }
    marital_button.id = 'marital-status-button'
    magic_points_button = button(t('ui.magic_points.title')) { open_magic_points }
    spell_book_button = button(t('ui.spell_book.title')) { open_spell_book }
    racial_weapon_button = button(t('ui.actions.racial_weapon')) { open_racial_weapon }
    occupation_weapon_button = button(t('ui.actions.occupation_weapon')) { open_occupation_weapon }
    occupation_specialties_button = button(t('ui.actions.occupation_specialties')) { open_occupation_specialties }
    allergy_species_button = button(t('ui.actions.allergy_species')) { open_allergy_species }
    head_face_button = button(t('ui.actions.head_face')) { open_head_face }
    native_language_button = button(t('ui.actions.native_language')) { open_native_language }
    weapon_attack_type_button = button(t('ui.actions.weapon_attack_type')) { open_weapon_attack_type }
    occupation_source_button = button(t('ui.actions.occupation_source')) { open_occupation_source }
    load_button = button(t('ui.actions.carried_weight')) { open_carried_weight }
    inventory_button = button(t('ui.inventory.title')) { open_inventory }
    wounds_button = button(t('ui.wounds.title')) { open_wounds }
    wounds_button.id = 'wounds-button'
    attack_button = button(t('ui.attack_check.title')) { open_attack_check }
    attack_button.id = 'attack-check-button'
    initiative_button = button(t('ui.initiative.title')) { open_initiative }
    initiative_button.id = 'initiative-button'
    agility_order_button = button(t('ui.agility_order.title')) { open_agility_order }
    agility_order_button.id = 'agility-order-button'
    game_time_button = button(t('ui.game_time.title')) { open_game_time }
    game_time_button.id = 'game-time-button'
    @sexuality_button = button(t('ui.sexuality.title')) { open_sexuality }
    @sexuality_button.id = 'sexuality-button'
    @sexuality_button.visible = false
    @sexuality_button.managed = false
    @alternative_ability_button = button(t('ui.alternative_ability.title')) { open_alternative_ability }
    @alternative_ability_button.id = 'alternative-ability-button'
    @alternative_ability_button.visible = false
    @alternative_ability_button.managed = false
    @gladiator_culture_button = button(t('ui.gladiator_culture.title')) { open_gladiator_culture }
    @gladiator_culture_button.id = 'gladiator-culture-button'
    @gladiator_culture_button.visible = false
    @gladiator_culture_button.managed = false
    @chancellor_priesthood_button = button(t('ui.chancellor_priesthood.title')) { open_chancellor_priesthood }
    @chancellor_priesthood_button.id = 'chancellor-priesthood-button'
    @chancellor_priesthood_button.visible = false
    @chancellor_priesthood_button.managed = false
    @artist_skill_button = button(t('ui.artist_skill.title')) { open_artist_skill }
    @artist_skill_button.id = 'artist-skill-button'
    @artist_skill_button.visible = false
    @artist_skill_button.managed = false

    @drawer_flows = []
    @drawer_body = Fatal::UI::BookTheme.classed(VBox.new(8.0), 'drawer-body', 'launcher-row')
    @drawer_body.id = 'editors-drawer-body'
    @drawer_body.visible = false
    @drawer_body.managed = false
    @drawer_body.children.add_all(
      editor_group_row('ui.editor_groups.identity', creation_button, details_button, native_language_button, head_face_button, allergy_species_button, marital_button, @sexuality_button),
      editor_group_row('ui.editor_groups.body', body_constructor_button, constructor_button, @alternative_ability_button),
      editor_group_row('ui.editor_groups.career', skills_button, occupation_button, occupation_source_button, occupation_specialties_button, occupation_weapon_button, racial_weapon_button, @gladiator_culture_button, @chancellor_priesthood_button, @artist_skill_button),
      editor_group_row('ui.editor_groups.combat', initiative_button, attack_button, wounds_button, agility_order_button, weapon_attack_type_button, game_time_button),
      editor_group_row('ui.editor_groups.magic', magic_points_button, spell_book_button, inventory_button, load_button)
    )
    @drawer_body.width_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl do |_m, _o, _old, new_w|
      wrap = [new_w.to_f - 196.0, 260.0].max
      @drawer_flows.each { |fp| fp.pref_wrap_length = wrap }
    end)

    @drawer_toggle.set_on_action { toggle_editors_drawer }
    sync_editors_drawer

    top = VBox.new(0.0)
    top.children.add_all(heading, @quick_create_strip, @drawer_body)
    root.top = top

    @sheet = TextArea.new
    @sheet.editable = false
    @sheet.wrap_text = false
    @sheet.prompt_text = t('ui.prompts.empty')
    @sheet.style_class.add('mono')
    @workspace_tabs = Fatal::UI::WorkspaceTabs.new(self, @sheet, store: @workspace_store, index: @compendium_index, state: @workspace_state, role: @workspace_mode)
    @workspace_store = @workspace_tabs.store
    @compendium_index = @workspace_tabs.index
    @workspace_state = @workspace_tabs.state
    @workspace_tabs.select_tab(@active_tab_index)
    @workspace_tabs.set_nav_collapsed(@nav_collapsed)
    @workspace_tabs.set_dice_tray_visible(@tray_visible)
    sync_role_buttons
    sync_toggle_styles
    root.center = @workspace_tabs.root_node

    @status = Fatal::UI::BookTheme.classed(Label.new(t('sheet.notice')), 'status-bar')
    @status.wrap_text = true
    HBox.set_hgrow(@status, Priority::ALWAYS)
    shortcut_hints = [
      t('ui.shell.hint_palette'),
      t('ui.shell.hint_sidebar'),
      t('ui.shell.hint_tray')
    ].map do |label_text|
      lbl = Fatal::UI::BookTheme.classed(Label.new(label_text), 'shortcut-hint')
      lbl.min_width = javafx.scene.layout.Region::USE_PREF_SIZE
      lbl
    end
    shortcut_bar = HBox.new(6.0)
    shortcut_bar.min_width = javafx.scene.layout.Region::USE_PREF_SIZE
    shortcut_bar.alignment = javafx.geometry.Pos::CENTER_RIGHT
    shortcut_bar.children.add_all(*shortcut_hints)
    status_shell = Fatal::UI::BookTheme.classed(HBox.new(12.0), 'status-bar-shell')
    status_shell.alignment = javafx.geometry.Pos::CENTER_LEFT
    status_shell.children.add_all(@status, shortcut_bar)
    root.bottom = status_shell

    width = stage.scene ? stage.scene.width : 1360
    height = stage.scene ? stage.scene.height : 880
    scene = Scene.new(root, width, height)
    install_shortcuts(scene)
    stage.scene = scene
    show_character if @character
  end

  def toggle_nav_rail
    @nav_collapsed = !@nav_collapsed
    @workspace_tabs.set_nav_collapsed(@nav_collapsed) if @workspace_tabs
    sync_toggle_styles
  end

  def toggle_dice_tray
    @tray_visible = !@tray_visible
    @workspace_tabs.set_dice_tray_visible(@tray_visible) if @workspace_tabs
    sync_toggle_styles
  end

  def toggle_quick_create_bar
    @quick_create_visible = !@quick_create_visible
    sync_quick_create_bar
    @name.request_focus if @quick_create_visible && @name
  end

  def sync_quick_create_bar
    return unless @quick_create_strip

    @quick_create_strip.visible = @quick_create_visible
    @quick_create_strip.managed = @quick_create_visible
    sync_toggle_styles
  end

  def toggle_editors_drawer
    @editors_expanded = !@editors_expanded
    sync_editors_drawer
  end

  def sync_editors_drawer
    return unless @drawer_body && @drawer_toggle

    @drawer_body.visible = @editors_expanded
    @drawer_body.managed = @editors_expanded
    @drawer_toggle.tooltip = javafx.scene.control.Tooltip.new(t(@editors_expanded ? 'ui.editor_groups.toggle_hide' : 'ui.editor_groups.toggle_show'))
    sync_toggle_styles
  end

  def toggle_theme_ui
    dark = Fatal::UI::BookTheme.toggle_theme!
    if @theme_toggle_btn
      @theme_toggle_btn.graphic = Fatal::UI::BookTheme.svg_icon(dark ? :sun : :moon, size: 14)
    end
  end

  def set_workspace_mode(role)
    normalized = Fatal::Core::WorkspaceMode.normalize(role)
    @workspace_mode = normalized
    @workspace_tabs.set_role(normalized) if @workspace_tabs
    sync_role_buttons
  end

  def toggle_workspace_mode
    set_workspace_mode(@workspace_mode == :aedile ? :player : :aedile)
  end

  def sync_role_buttons
    return unless @role_player_btn && @role_aedile_btn

    sync_active_class(@role_player_btn, @workspace_mode == :player)
    sync_active_class(@role_aedile_btn, @workspace_mode == :aedile)
  end

  def sync_active_class(btn, active)
    if active
      btn.style_class.add('active') unless btn.style_class.contains('active')
    else
      btn.style_class.remove('active')
    end
  end

  def sync_toggle_styles
    sync_toggled_class(@quick_create_toggle, @quick_create_visible)
    sync_toggled_class(@drawer_toggle, @editors_expanded)
    sync_toggled_class(@tray_toggle, @tray_visible)
    sync_toggled_class(@nav_collapse_btn, @nav_collapsed)
  end

  def sync_toggled_class(btn, active)
    return unless btn

    if active
      btn.style_class.add('toggled') unless btn.style_class.contains('toggled')
    else
      btn.style_class.remove('toggled')
    end
  end

  def install_shortcuts(scene)
    key_code = Java::JavafxSceneInput::KeyCode
    key_event = Java::JavafxSceneInput::KeyEvent
    quick_tabs = [0, 2, 3, 4, 6, 5, 7, 10, 13]

    scene.add_event_filter(key_event::KEY_PRESSED) do |event|
      if event.shortcut_down?
        case event.code
        when key_code::K
          event.consume
          open_command_palette
        when key_code::O
          event.consume
          open_character
        when key_code::S
          event.consume
          save_character
        when key_code::B
          event.consume
          toggle_nav_rail
        when key_code::D
          event.consume
          toggle_dice_tray
        when key_code::E
          event.consume
          toggle_editors_drawer
        when key_code::N
          event.consume
          toggle_quick_create_bar
        when key_code::T
          if event.shift_down?
            event.consume
            toggle_theme_ui
          end
        when key_code::M
          if event.shift_down?
            event.consume
            toggle_workspace_mode
          end
        end
      elsif event.alt_down? && !event.control_down?
        digit_idx = [
          key_code::DIGIT1, key_code::DIGIT2, key_code::DIGIT3,
          key_code::DIGIT4, key_code::DIGIT5, key_code::DIGIT6,
          key_code::DIGIT7, key_code::DIGIT8, key_code::DIGIT9
        ].index(event.code)
        if digit_idx && quick_tabs[digit_idx] && @workspace_tabs
          event.consume
          @workspace_tabs.select_tab(quick_tabs[digit_idx])
        end
      end
    end
  end

  def open_command_palette
    commands = build_palette_commands
    palette = Fatal::UI::CommandPalette.new(
      owner_stage: @stage,
      commands: commands,
      t: method(:t),
      on_roll_dice: ->(expr) { @workspace_tabs.roll_quick_expression(expr) if @workspace_tabs }
    )
    @command_palette_window = palette.show
  end

  def build_palette_commands
    items = []
    if @workspace_tabs
      @workspace_tabs.nav_destinations.each do |dest|
        items << {
          title: dest[:label],
          category: "#{t('ui.palette.cat_section')} / #{dest[:group]}",
          keywords: dest[:id].to_s,
          action: -> { @workspace_tabs.select_tab(dest[:index]) }
        }
      end
    end

    action_cat = t('ui.palette.cat_action')
    items.concat([
                   { title: t('ui.actions.roll'), category: action_cat, keywords: 'new roll create', action: -> { generate_character } },
                   { title: t('ui.actions.open'), category: action_cat, shortcut: 'Ctrl+O', keywords: 'open load json', action: -> { open_character } },
                   { title: t('ui.actions.save'), category: action_cat, shortcut: 'Ctrl+S', keywords: 'save json', action: -> { save_character } },
                   { title: t('ui.actions.export'), category: action_cat, keywords: 'export txt text', action: -> { export_character } },
                   { title: t('ui.actions.export_html'), category: action_cat, keywords: 'export html print', action: -> { export_html } },
                   { title: t('ui.actions.export_pdf'), category: action_cat, keywords: 'export pdf sheet', action: -> { export_pdf } },
                   { title: t('ui.shell.toggle_theme_tip'), category: action_cat, shortcut: 'Ctrl+Shift+T', keywords: 'theme dark light mode', action: -> { toggle_theme_ui } },
                   { title: t(@workspace_mode == :aedile ? 'ui.role.palette_to_player' : 'ui.role.palette_to_aedile'), category: action_cat, shortcut: 'Ctrl+Shift+M', keywords: 'player gm aedile referee role mode', action: -> { toggle_workspace_mode } },
                   { title: t('ui.shell.toggle_sidebar_tip'), category: action_cat, shortcut: 'Ctrl+B', keywords: 'sidebar nav rail collapse', action: -> { toggle_nav_rail } },
                   { title: t('ui.shell.toggle_tray_tip'), category: action_cat, shortcut: 'Ctrl+D', keywords: 'dice tray toggle', action: -> { toggle_dice_tray } },
                   { title: t('ui.shell.quick_bar_tip'), category: action_cat, shortcut: 'Ctrl+N', keywords: 'create bar quick', action: -> { toggle_quick_create_bar } },
                   { title: t('ui.editor_groups.toggle_show'), category: action_cat, shortcut: 'Ctrl+E', keywords: 'editors drawer', action: -> { toggle_editors_drawer } }
                 ])

    editor_cat = t('ui.palette.cat_editor')
    editors = [
      ['ui.creation.title', :open_creation_tasks],
      ['ui.character_details.title', :open_character_details],
      ['ui.body_constructor.title', :open_body_constructor],
      ['ui.ability_constructor.title', :open_ability_constructor],
      ['ui.actions.skills', :open_skills],
      ['ui.actions.occupation', :open_occupation],
      ['ui.actions.occupation_source', :open_occupation_source],
      ['ui.actions.occupation_specialties', :open_occupation_specialties],
      ['ui.actions.occupation_weapon', :open_occupation_weapon],
      ['ui.actions.racial_weapon', :open_racial_weapon],
      ['ui.actions.native_language', :open_native_language],
      ['ui.actions.head_face', :open_head_face],
      ['ui.actions.allergy_species', :open_allergy_species],
      ['ui.marital_status.title', :open_marital_status],
      ['ui.initiative.title', :open_initiative],
      ['ui.attack_check.title', :open_attack_check],
      ['ui.wounds.title', :open_wounds],
      ['ui.agility_order.title', :open_agility_order],
      ['ui.actions.weapon_attack_type', :open_weapon_attack_type],
      ['ui.game_time.title', :open_game_time],
      ['ui.magic_points.title', :open_magic_points],
      ['ui.spell_book.title', :open_spell_book],
      ['ui.inventory.title', :open_inventory],
      ['ui.actions.carried_weight', :open_carried_weight]
    ]
    if @character && @character['version'].to_i >= 8
      occ_id = Fatal::Occupation.result(@character)['id']
      editors << ['ui.gladiator_culture.title', :open_gladiator_culture] if occ_id == 'gladiator'
      editors << ['ui.chancellor_priesthood.title', :open_chancellor_priesthood] if occ_id == 'chancellor'
      editors << ['ui.artist_skill.title', :open_artist_skill] if occ_id == 'artist'
    end
    if @character && Fatal::Sexuality.adult?(@character)
      editors << ['ui.sexuality.title', :open_sexuality]
      editors << ['ui.alternative_ability.title', :open_alternative_ability]
    end
    editors.each do |label_key, handler|
      items << {
        title: t(label_key),
        category: editor_cat,
        keywords: handler.to_s.tr('_', ' '),
        action: -> { send(handler) }
      }
    end
    items
  end

  def selected_key(control, keys)
    index = control.selection_model.selected_index
    index >= 0 ? keys[index] : nil
  end

  def armor_zone_name(zone, locale:)
    key = %w[head face].include?(zone) ? "sheet.armor_zone.#{zone}" : "body_parts.#{zone}"
    Fatal::I18n.t(locale, key)
  end

  def switch_language
    new_locale = selected_key(@language, @locale_keys)
    return unless new_locale
    return if new_locale == @locale

    ui_snapshot = @workspace_tabs.respond_to?(:snapshot_state) ? @workspace_tabs.snapshot_state : nil
    name = @name.text
    race = selected_key(@race, @race_keys) || 'Human'
    gender = selected_key(@gender, @gender_keys) || 'Male'
    age_choice = @creation_age.text.to_s
    @character = @character.merge('name' => name.to_s.strip) if @character && @character['name'] != name.to_s.strip
    @active_tab_index = @workspace_tabs ? @workspace_tabs.selected_index : 0
    close_modal_windows
    @locale = new_locale
    build_ui(name: name, race: race, gender: gender, age_choice: age_choice)
    @workspace_tabs.restore_state(ui_snapshot) if ui_snapshot && @workspace_tabs.respond_to?(:restore_state)
  end

  def close_modal_windows
    return unless @stage && defined?(Java::JavafxStage::Window)

    owned = Java::JavafxStage::Window.windows.select do |window|
      next false unless window.is_a?(Stage) && window != @stage && window.showing?

      ancestor = window.owner
      found = false
      while ancestor
        if ancestor == @stage
          found = true
          break
        end
        ancestor = ancestor.respond_to?(:owner) ? ancestor.owner : nil
      end
      found
    end
    # Close nested child modals before their parent stages.
    owned.reverse_each(&:close)
  end

  def editor_group_row(title_key, *buttons)
    lbl = Fatal::UI::BookTheme.classed(Label.new(t(title_key)), 'group-title')
    lbl.min_width = 150.0
    lbl.pref_width = 150.0
    lbl.max_width = 150.0
    lbl.wrap_text = true
    flow = FlowPane.new(6.0, 6.0)
    flow.pref_wrap_length = 1100.0
    flow.min_height = javafx.scene.layout.Region::USE_PREF_SIZE
    flow.children.add_all(*buttons)
    @drawer_flows << flow
    row = javafx.scene.layout.GridPane.new
    row.hgap = 10.0
    c0 = javafx.scene.layout.ColumnConstraints.new(150.0)
    c0.hgrow = Priority::NEVER
    c1 = javafx.scene.layout.ColumnConstraints.new
    c1.hgrow = Priority::ALWAYS
    c1.fill_width = true
    row.column_constraints.add_all(c0, c1)
    javafx.scene.layout.GridPane.set_valignment(lbl, javafx.geometry.VPos::CENTER)
    row.add(lbl, 0, 0)
    row.add(flow, 1, 0)
    row
  end

  def field(title, control)
    label = Label.new(title)
    label.label_for = control
    label.wrap_text = true
    label.min_height = javafx.scene.layout.Region::USE_PREF_SIZE
    label.style_class.add('field-label')
    control.max_width = Float::INFINITY
    box = VBox.new(4.0)
    box.children.add_all(label, control)
    box
  end

  def button(text, primary: false, &action)
    result = Button.new(text)
    result.min_width = javafx.scene.layout.Region::USE_PREF_SIZE
    result.style_class.add('primary') if primary
    result.set_on_action { action.call }
    result
  end

  def generate_character
    modal_action('errors.invalid_age') do |_char|
      age_text = @creation_age.text.to_s.strip
      age_years = age_text.empty? ? nil : Integer(age_text, 10)
      @character = @generator.generate(name: @name.text, race: selected_key(@race, @race_keys), gender: selected_key(@gender, @gender_keys), age_years: age_years)
      show_character
    end
  end

  def roll_character_name
    @character = Fatal::Names.roll(current_character)
    @name.text = @character['name']
    show_character
    last = @character.fetch('name_roll_history').last
    unless last['result']
      key = if last['candidates']
              last['candidates'].empty? ? 'ui.names.elf_gap' : 'ui.names.elf_conflict'
            else
              last['surname_candidates'] ? 'ui.names.conflict' : 'ui.names.reroll'
            end
      @status.text = t(key)
    end
  rescue StandardError => e
    error(e)
  end

  def open_name_resolution
    entry = current_character.fetch('name_roll_history', []).last
    raise Fatal::Error.new('errors.invalid_name_roll') unless Fatal::Names.pending_resolution?(entry)

    @name_resolution_window = Stage.new
    @name_resolution_window.init_owner(@stage)
    @name_resolution_window.init_modality(Modality::WINDOW_MODAL)
    @name_resolution_window.title = t('ui.names.resolve')
    candidates = entry['surname_candidates'] || entry['candidates']
    if entry.key?('candidates') && candidates.empty?
      @name_surname_choice = TextField.new
      @name_surname_choice.id = 'name-manual-choice'
      help = Label.new(t('ui.names.elf_gap_help', roll: entry['roll']))
    else
      @name_surname_choice = ComboBox.new
      @name_surname_choice.id = 'name-surname-choice'
      candidates.each { |name| @name_surname_choice.items.add(name) }
      key = entry.key?('candidates') ? 'ui.names.elf_conflict_help' : 'ui.names.resolve_help'
      help = Label.new(t(key, roll: entry['roll'] || entry['rolls'][1]))
    end
    help.wrap_text = true
    save = button(t('ui.names.apply')) { apply_name_resolution }
    save.id = 'name-surname-apply'
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, @name_surname_choice, save)
    @name_resolution_window.scene = Scene.new(root, 620, 220)
    @name_resolution_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_name_resolution
    entry = current_character.fetch('name_roll_history').last
    candidates = entry['surname_candidates'] || entry['candidates']
    choice = candidates.empty? ? @name_surname_choice.text : selected_key(@name_surname_choice, candidates)
    @character = if entry.key?('candidates')
                   Fatal::Names.choose_elf_name(current_character, choice: choice)
                 else
                   Fatal::Names.choose_surname(current_character, choice: choice)
                 end
    @name.text = @character['name']
    show_character
    @name_resolution_window.close
  rescue StandardError => e
    error(e)
  end

  def show_character
    @sheet.text = Fatal::Sheet.render(@character, locale: @locale)
    @name_roll_button.visible = (%w[Human Anakim Bugbear Kobold].include?(@character['race']) || @character['race'] == 'Troll, Subterranean') || @character['race'].start_with?('Dwarf, ', 'Elf, ') || Fatal::Names.nickname_available?(race: @character['race'], gender: @character['gender'])
    @name_roll_button.managed = @name_roll_button.visible
    last_name = @character.fetch('name_roll_history', []).last
    conflict = Fatal::Names.pending_resolution?(last_name)
    @name_roll_button.disable = !!conflict
    @name_resolve_button.visible = !!conflict
    @name_resolve_button.managed = @name_resolve_button.visible
    @status.text = t('sheet.notice')
    allowed = Fatal::Sexuality.adult?(@character)
    @sexuality_button.visible = allowed
    @sexuality_button.managed = allowed
    @alternative_ability_button.visible = allowed
    @alternative_ability_button.managed = allowed
    gladiator = @character['version'] >= 8 && Fatal::Occupation.result(@character)['id'] == 'gladiator'
    @gladiator_culture_button.visible = gladiator
    @gladiator_culture_button.managed = gladiator
    chancellor = @character['version'] >= 8 && Fatal::Occupation.result(@character)['id'] == 'chancellor'
    @chancellor_priesthood_button.visible = chancellor
    @chancellor_priesthood_button.managed = chancellor
    artist = @character['version'] >= 8 && Fatal::Occupation.result(@character)['id'] == 'artist'
    @artist_skill_button.visible = artist
    @artist_skill_button.managed = artist
    update_header_badges
    @workspace_tabs.refresh(@character) if @workspace_tabs
  end

  def update_header_badges
    return unless @header_char_badge && @character

    race_label = display(@character['race'])
    age_y = @character.dig('age', 'years') || '?'
    lvl = @character.dig('advancement', 'level') || 1
    lp = if @character['version'].to_i >= 3
           max_lp = Fatal::Vitality.life(@character)
           w_state = Fatal::Wounds.state(@character)
           cur_lp = w_state ? w_state['life'] : max_lp
           t('ui.workspace.dashboard.lp_short', current: cur_lp || '?', max: max_lp || '?')
         else
           t('ui.workspace.dashboard.lp_short', current: '?', max: '?')
         end
    char_name = @character['name'].to_s.strip.empty? ? t('ui.workspace.dashboard.unnamed') : @character['name']
    occ_res = @character['version'].to_i >= 8 && @character['occupation'] ? Fatal::Occupation.result(@character) : nil
    occ_label = localize_occupation_result(occ_res)
    @hero_name_label.text = char_name if @hero_name_label
    @hero_meta_label.text = "#{race_label} | #{display(@character['gender'])} | #{age_y} | #{occ_label} | #{t('ui.workspace.dashboard.level')} #{lvl} | #{lp}" if @hero_meta_label
    Fatal::UI::BookTheme.set_badge(@header_char_badge, "#{char_name} | #{race_label} | #{age_y} | #{t('ui.workspace.dashboard.level')} #{lvl} | #{lp}", variant: :ok)

    pending_count = Fatal::Builder::PendingDecisions.collect(@character).size
    @pending_badge_btn.text = t('ui.workspace.dashboard.pending_count', count: pending_count)
    @pending_badge_btn.visible = pending_count.positive?
    @pending_badge_btn.managed = pending_count.positive?
  end

  def localize_occupation_result(occ_res)
    return '?' unless occ_res

    key = if occ_res['id']
            "occupations.#{occ_res['id']}"
          elsif occ_res['status']
            "sheet.occupation_status.#{occ_res['status']}"
          end
    return '?' unless key

    translated = Fatal::I18n.t(@locale, key)
    return translated unless translated == key

    occ_res['id'] ? occ_res['id'].to_s : t('ui.workspace.common.unresolved')
  end

  def open_artist_skill
    character = current_character
    @artist_skill_window = Stage.new
    @artist_skill_window.init_owner(@stage)
    @artist_skill_window.init_modality(Modality::WINDOW_MODAL)
    @artist_skill_window.title = t('ui.artist_skill.title')
    available = Fatal::SkillDefinition.catalog.keys - Fatal::OccupationSkills::ARTIST_SKILLS
    available -= Fatal::SkillLedger::ADULT_SKILLS unless Fatal::Sexuality.adult?(character)
    @artist_skill_keys = [nil] + Fatal::OccupationSkills::ARTIST_SKILLS + available.sort_by { |id| t("skills.#{id}") }
    @artist_skill_choice = ComboBox.new
    @artist_skill_choice.id = 'artist-skill-choice'
    @artist_skill_choice.items.add(t('ui.artist_skill.unknown'))
    @artist_skill_keys.compact.each { |id| @artist_skill_choice.items.add(t("skills.#{id}")) }
    @artist_skill_choice.selection_model.select(@artist_skill_keys.index(character['occupation_artist_skill']) || 0)
    @artist_specialization = TextField.new
    @artist_specialization.id = 'artist-skill-specialization'
    @artist_specialization.text = character['occupation_artist_specialization'] || ''
    @artist_skill_choice.set_on_action do
      id = selected_key(@artist_skill_choice, @artist_skill_keys)
      @artist_specialization.disable = !id || !Fatal::SkillLedger.specialized?(id)
    end
    id = selected_key(@artist_skill_choice, @artist_skill_keys)
    @artist_specialization.disable = !id || !Fatal::SkillLedger.specialized?(id)
    save = button(t('ui.artist_skill.save'), primary: true) { apply_artist_skill }
    save.id = 'artist-skill-save'
    help = Label.new(t('ui.artist_skill.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.artist_skill.label'), @artist_skill_choice), field(t('ui.artist_skill.specialization'), @artist_specialization), save)
    @artist_skill_window.scene = Scene.new(root, 550, 290)
    @artist_skill_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_artist_skill
    id = selected_key(@artist_skill_choice, @artist_skill_keys)
    specialization = id && Fatal::SkillLedger.specialized?(id) ? @artist_specialization.text : nil
    @character = Fatal::OccupationSkills.choose_artist_skill(current_character, id, specialization: specialization)
    show_character
    @artist_skill_window.close
  rescue StandardError => e
    error(e)
  end

  def open_chancellor_priesthood
    data = current_character.fetch('chancellor_priesthood', {})
    @chancellor_priesthood_window = Stage.new
    @chancellor_priesthood_window.init_owner(@stage)
    @chancellor_priesthood_window.init_modality(Modality::WINDOW_MODAL)
    @chancellor_priesthood_window.title = t('ui.chancellor_priesthood.title')
    @chancellor_priest_level = TextField.new
    @chancellor_priest_level.id = 'chancellor-priest-level'
    @chancellor_priest_level.text = data['level']&.to_s || ''
    @chancellor_priest_religion = TextField.new
    @chancellor_priest_religion.id = 'chancellor-priest-religion'
    @chancellor_priest_religion.text = data['priest_religion'] || ''
    @chancellor_led_religion = TextField.new
    @chancellor_led_religion.id = 'chancellor-led-religion'
    @chancellor_led_religion.text = data['led_religion'] || ''
    save = button(t('ui.chancellor_priesthood.save'), primary: true) { apply_chancellor_priesthood }
    save.id = 'chancellor-priesthood-save'
    help = Label.new(t('ui.chancellor_priesthood.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.chancellor_priesthood.level'), @chancellor_priest_level), field(t('ui.chancellor_priesthood.priest_religion'), @chancellor_priest_religion), field(t('ui.chancellor_priesthood.led_religion'), @chancellor_led_religion), save)
    @chancellor_priesthood_window.scene = Scene.new(root, 560, 360)
    @chancellor_priesthood_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_chancellor_priesthood
    modal_action('errors.invalid_occupation', require_character: true) do |character|
      level = @chancellor_priest_level.text.to_s.strip
      priest = @chancellor_priest_religion.text.to_s.strip
      led = @chancellor_led_religion.text.to_s.strip
      @character = Fatal::OccupationRequirements.choose_chancellor_priesthood(character, level: level.empty? ? nil : Integer(level, 10), priest_religion: priest.empty? ? nil : priest, led_religion: led.empty? ? nil : led)
      show_character
      @chancellor_priesthood_window.close
    end
  end

  def open_gladiator_culture
    character = current_character
    @gladiator_culture_window = Stage.new
    @gladiator_culture_window.init_owner(@stage)
    @gladiator_culture_window.init_modality(Modality::WINDOW_MODAL)
    @gladiator_culture_window.title = t('ui.gladiator_culture.title')
    @gladiator_culture_keys = [nil] + Fatal::OccupationRequirements::GLADIATOR_CULTURES
    @gladiator_culture_choice = ComboBox.new
    @gladiator_culture_choice.id = 'gladiator-culture-choice'
    @gladiator_culture_keys.each { |key| @gladiator_culture_choice.items.add(t("ui.gladiator_culture.#{key || 'unknown'}")) }
    @gladiator_culture_choice.selection_model.select(@gladiator_culture_keys.index(character['gladiator_culture']) || 0)
    save = button(t('ui.gladiator_culture.save'), primary: true) { apply_gladiator_culture }
    save.id = 'gladiator-culture-save'
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(field(t('ui.gladiator_culture.label'), @gladiator_culture_choice), save)
    @gladiator_culture_window.scene = Scene.new(root, 500, 180)
    @gladiator_culture_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_gladiator_culture
    culture = selected_key(@gladiator_culture_choice, @gladiator_culture_keys)
    @character = Fatal::OccupationRequirements.choose_gladiator_culture(current_character, culture)
    show_character
    @gladiator_culture_window.close
  rescue StandardError => e
    error(e)
  end

  def open_alternative_ability
    character = current_character
    raise Fatal::Error.new('errors.mental_illness_adult_required') unless Fatal::Sexuality.adult?(character)

    @alternative_window = Stage.new
    @alternative_window.init_owner(@stage)
    @alternative_window.init_modality(Modality::WINDOW_MODAL)
    @alternative_window.title = t('ui.alternative_ability.title')
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    help = Label.new(t('ui.alternative_ability.help'))
    help.wrap_text = true
    root.children.add(help)
    attempts = character.fetch('alternative_ability_attempts', [])
    pending = attempts.last && Fatal::AlternativeAbilities.analyze(attempts.last)['pending'].positive?
    if pending
      action = button(t('ui.alternative_ability.continue')) { continue_alternative_ability }
      action.id = 'alternative-ability-continue'
      root.children.add(action)
    elsif attempts.length < Fatal::AlternativeAbilities::LIMIT
      @alternative_pairs = Fatal::Rules::ABILITIES.flat_map { |group, names| names.map { |name| [group, name] } }
      @alternative_choice = ComboBox.new
      @alternative_choice.id = 'alternative-ability-choice'
      @alternative_pairs.each { |group, name| @alternative_choice.items.add("#{display(group)}: #{display(name)}") }
      @alternative_choice.selection_model.select(0)
      root.children.add(field(t('ui.alternative_ability.select'), @alternative_choice))
      action = button(t('ui.alternative_ability.roll'), primary: true) { roll_alternative_ability }
      action.id = 'alternative-ability-roll'
      root.children.add(action)
    end
    root.children.add(button(t('ui.alternative_ability.close')) { @alternative_window.close })
    @alternative_window.scene = Scene.new(root, 570, 260)
    @alternative_window.show
  rescue StandardError => e
    error(e)
  end

  def roll_alternative_ability
    group, subability = selected_key(@alternative_choice, @alternative_pairs)
    @character = Fatal::AlternativeAbilities.start(current_character, group: group, subability: subability)
    show_character
    @alternative_window.close
    open_alternative_ability
  rescue StandardError => e
    error(e)
  end

  def continue_alternative_ability
    @character = Fatal::AlternativeAbilities.continue(current_character)
    show_character
    @alternative_window.close
    open_alternative_ability
  rescue StandardError => e
    error(e)
  end

  def open_sexuality
    character = current_character
    raise Fatal::Error.new('errors.sexuality_adult_required') unless Fatal::Sexuality.adult?(character)

    @sexuality_window = Stage.new
    @sexuality_window.init_owner(@stage)
    @sexuality_window.init_modality(Modality::WINDOW_MODAL)
    @sexuality_window.title = t('ui.sexuality.title')
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    help = Label.new(t('ui.sexuality.help'))
    help.wrap_text = true
    root.children.add(help)
    if !character.key?('sexuality')
      roll = button(t('ui.sexuality.roll'), primary: true) { roll_missing_sexuality }
      roll.id = 'sexuality-roll'
      root.children.add(roll)
    elsif character['gender'] == 'Female'
      @sexuality_cup_keys = Fatal::Sexuality::CUP_MODIFIERS.keys
      @sexuality_cup_choice = ComboBox.new
      @sexuality_cup_choice.id = 'sexuality-cup-choice'
      @sexuality_cup_keys.each { |id| @sexuality_cup_choice.items.add(t("ui.sexuality.cup.#{id}")) }
      current = @sexuality_cup_keys.index(character['sexuality']['cup_size'])
      @sexuality_cup_choice.selection_model.select(current) if current
      root.children.add(field(t('ui.sexuality.cup_label'), @sexuality_cup_choice))
      apply = button(t('ui.sexuality.apply'), primary: true) { apply_sexuality_cup }
      apply.id = 'sexuality-apply'
      root.children.add(apply)
    end
    if character['gender'] == 'Female'
      if character.key?('cup_size_data')
        @cup_build_keys = Fatal::CupSize::BUILDS.keys
        @cup_build_choice = ComboBox.new
        @cup_build_choice.id = 'cup-build-choice'
        @cup_build_keys.each { |id| @cup_build_choice.items.add(t("ui.cup_size.build.#{id}")) }
        current_build = @cup_build_keys.index(character['cup_size_data']['build'])
        @cup_build_choice.selection_model.select(current_build) if current_build
        @cup_pregnancy_choice = ComboBox.new
        @cup_pregnancy_choice.id = 'cup-pregnancy-choice'
        %w[no yes].each { |id| @cup_pregnancy_choice.items.add(t("ui.cup_size.pregnant.#{id}")) }
        pregnancy = character['cup_size_data']['pregnant']
        @cup_pregnancy_choice.selection_model.select(pregnancy ? 1 : 0) unless pregnancy.nil?
        root.children.add(field(t('ui.cup_size.build_label'), @cup_build_choice))
        root.children.add(field(t('ui.cup_size.pregnancy_label'), @cup_pregnancy_choice))
        apply = button(t('ui.cup_size.apply'), primary: true) { apply_cup_factors }
        apply.id = 'cup-factors-apply'
        root.children.add(apply)
      else
        roll = button(t('ui.cup_size.roll'), primary: true) { roll_missing_cup_size }
        roll.id = 'cup-size-roll'
        root.children.add(roll)
      end
      if character.key?('vaginal_circumference')
        vaginal = character.fetch('vaginal_circumference')
        @vaginal_mother = ComboBox.new
        @vaginal_mother.id = 'vaginal-mother-choice'
        @vaginal_condition = ComboBox.new
        @vaginal_condition.id = 'vaginal-condition-choice'
        [@vaginal_mother, @vaginal_condition].each do |choice|
          %w[no yes].each { |id| choice.items.add(t("ui.cup_size.pregnant.#{id}")) }
        end
        @vaginal_mother.selection_model.select(vaginal['mother'] ? 1 : 0) unless vaginal['mother'].nil?
        @vaginal_condition.selection_model.select(vaginal['condition'] ? 1 : 0) unless vaginal['condition'].nil?
        @vaginal_bonus = TextField.new
        @vaginal_bonus.id = 'vaginal-bonus'
        @vaginal_bonus.text = vaginal['additional_bonus'].to_s
        root.children.add(field(t('ui.vaginal_circumference.mother'), @vaginal_mother))
        root.children.add(field(t('ui.vaginal_circumference.condition'), @vaginal_condition))
        root.children.add(field(t('ui.vaginal_circumference.bonus'), @vaginal_bonus))
        use_roll = button(t('ui.vaginal_circumference.use_roll')) { @vaginal_bonus.text = vaginal['optional_roll'].to_s }
        use_roll.id = 'vaginal-use-roll'
        apply = button(t('ui.vaginal_circumference.apply'), primary: true) { apply_vaginal_factors }
        apply.id = 'vaginal-factors-apply'
        controls = HBox.new(8.0)
        controls.children.add_all(use_roll, apply)
        root.children.add(controls)
      else
        roll = button(t('ui.vaginal_circumference.roll'), primary: true) { roll_missing_vaginal_circumference }
        roll.id = 'vaginal-circumference-roll'
        root.children.add(roll)
      end
      unless character.key?('hymen_resistance_rolls')
        roll = button(t('ui.hymen_resistance.roll'), primary: true) { roll_missing_hymen_resistance }
        roll.id = 'hymen-resistance-roll'
        root.children.add(roll)
      end
    end
    unless character.key?('chest_measurements')
      roll = button(t('ui.chest_measurements.roll'), primary: true) { roll_missing_chest_measurements }
      roll.id = 'chest-measurements-roll'
      root.children.add(roll)
    end
    add_illness = button(t('ui.mental_illness.add')) { add_mental_illness }
    add_illness.id = 'mental-illness-add'
    root.children.add(add_illness)
    temperament_rolls = button(t('ui.mental_illness.temperament')) { roll_mental_temperament }
    temperament_rolls.id = 'mental-temperament-roll'
    root.children.add(temperament_rolls)
    if Fatal::MentalIllnesses.anorexia?(character)
      anorexia_roll = button(t('ui.mental_illness.anorexia')) { roll_anorexia_mortality }
      anorexia_roll.id = 'anorexia-mortality-roll'
      root.children.add(anorexia_roll)
    end
    (Fatal::MentalIllnesses.result(character) || []).each_with_index do |episode, index|
      next unless episode['pending'].positive?

      continuation = button(t('ui.mental_illness.continue', number: index + 1)) { continue_mental_illness(index) }
      continuation.id = "mental-illness-continue-#{index}"
      root.children.add(continuation)
    end
    if character.key?('anal_measurements')
      anal = character.fetch('anal_measurements')
      @anal_condition = ComboBox.new
      @anal_condition.id = 'anal-condition-choice'
      %w[no yes].each { |id| @anal_condition.items.add(t("ui.cup_size.pregnant.#{id}")) }
      @anal_condition.selection_model.select(anal['condition'] ? 1 : 0) unless anal['condition'].nil?
      @anal_bonus = TextField.new
      @anal_bonus.id = 'anal-bonus'
      @anal_bonus.text = anal['additional_bonus'].to_s
      root.children.add(field(t('ui.anal_measurements.condition'), @anal_condition))
      root.children.add(field(t('ui.anal_measurements.bonus'), @anal_bonus))
      use_roll = button(t('ui.anal_measurements.use_roll')) { @anal_bonus.text = anal['optional_roll'].to_s }
      use_roll.id = 'anal-use-roll'
      apply = button(t('ui.anal_measurements.apply'), primary: true) { apply_anal_factors }
      apply.id = 'anal-factors-apply'
      controls = HBox.new(8.0)
      controls.children.add_all(use_roll, apply)
      root.children.add(controls)
    else
      roll = button(t('ui.anal_measurements.roll'), primary: true) { roll_missing_anal_measurements }
      roll.id = 'anal-measurements-roll'
      root.children.add(roll)
    end
    if character.key?('debauchery')
      @debauchery_states = Fatal::Debauchery::STATES.keys
      @debauchery_state = ComboBox.new
      @debauchery_state.id = 'debauchery-state'
      @debauchery_states.each { |id| @debauchery_state.items.add(t("debauchery.state.#{id}")) }
      @debauchery_state.selection_model.select(@debauchery_states.index(character['debauchery']['state']))
      root.children.add(field(t('ui.debauchery.state'), @debauchery_state))
      apply = button(t('ui.debauchery.apply'), primary: true) { apply_debauchery_state }
      apply.id = 'debauchery-apply'
      root.children.add(apply)
    else
      roll = button(t('ui.debauchery.roll'), primary: true) { roll_missing_debauchery }
      roll.id = 'debauchery-roll'
      root.children.add(roll)
    end
    if Fatal::SexualMeasurements.missing?(character)
      roll = button(t('ui.sexual_measurements.roll'), primary: true) { roll_missing_sexual_measurements }
      roll.id = 'sexual-measurements-roll'
      root.children.add(roll)
    elsif character['gender'] == 'Male' && Fatal::SexualMeasurements.result(character)['crotch_percent']
      @crotch_scope_keys = Fatal::SexualMeasurements::SCOPES
      @crotch_scope_choice = ComboBox.new
      @crotch_scope_choice.id = 'crotch-scope-choice'
      @crotch_scope_keys.each { |id| @crotch_scope_choice.items.add(t("ui.sexual_measurements.scope.#{id}")) }
      current_scope = @crotch_scope_keys.index(character['sexual_measurements']['crotch_scope'])
      @crotch_scope_choice.selection_model.select(current_scope) if current_scope
      root.children.add(field(t('ui.sexual_measurements.scope_label'), @crotch_scope_choice))
      apply = button(t('ui.sexual_measurements.apply'), primary: true) { apply_crotch_scope }
      apply.id = 'crotch-scope-apply'
      root.children.add(apply)
    end
    if character['gender'] == 'Male' && !Fatal::SexualMeasurements.missing?(character)
      measurements = Fatal::SexualMeasurements.result(character)
      if [measurements['length_roll'], measurements['circumference_roll']].include?(115)
        @size_modifier_keys = Fatal::SexualMeasurements::CONFLICT_RULINGS
        @size_modifier_choice = ComboBox.new
        @size_modifier_choice.id = 'size-modifier-choice'
        @size_modifier_keys.each { |id| @size_modifier_choice.items.add(t("ui.sexual_measurements.conflict.#{id}")) }
        current_ruling = @size_modifier_keys.index(character['sexual_measurements']['size_modifier_115'])
        @size_modifier_choice.selection_model.select(current_ruling) if current_ruling
        root.children.add(field(t('ui.sexual_measurements.conflict_label'), @size_modifier_choice))
        apply = button(t('ui.sexual_measurements.apply'), primary: true) { apply_size_modifier }
        apply.id = 'size-modifier-apply'
        root.children.add(apply)
      end
    end
    close = button(t('ui.sexuality.close')) { @sexuality_window.close }
    root.children.add(close)
    scroll = ScrollPane.new(root)
    scroll.fit_to_width = true
    @sexuality_window.scene = Scene.new(scroll, 590, 610)
    @sexuality_window.show
  rescue StandardError => e
    error(e)
  end

  def open_marital_status
    character = current_character
    result = Fatal::MaritalStatus.result(character)
    @marital_window = Stage.new
    @marital_window.init_owner(@stage)
    @marital_window.init_modality(Modality::WINDOW_MODAL)
    @marital_window.title = t('ui.marital_status.title')
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    help = Label.new(t('ui.marital_status.help'))
    help.wrap_text = true
    root.children.add(help)
    if result['status'] == 'missing_roll'
      roll = button(t('ui.marital_status.roll'), primary: true) { roll_missing_marital_status }
      roll.id = 'marital-status-roll'
      root.children.add(roll)
    elsif result['status'] == 'reroll_required'
      roll = button(t('ui.marital_status.reroll'), primary: true) { reroll_marital_status }
      roll.id = 'marital-status-reroll'
      root.children.add(roll)
    end
    close = button(t('ui.marital_status.close')) { @marital_window.close }
    root.children.add(close)
    @marital_window.scene = Scene.new(root, 590, 200)
    @marital_window.show
  rescue StandardError => e
    error(e)
  end

  def roll_missing_marital_status
    @character = Fatal::MaritalStatus.roll_missing(current_character)
    show_character
    @marital_window.close
  rescue StandardError => e
    error(e)
  end

  def reroll_marital_status
    @character = Fatal::MaritalStatus.reroll(current_character)
    show_character
    @marital_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_sexuality
    @character = Fatal::Sexuality.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality if @character['gender'] == 'Female'
  rescue StandardError => e
    error(e)
  end

  def apply_sexuality_cup
    cup_size = selected_key(@sexuality_cup_choice, @sexuality_cup_keys)
    @character = Fatal::Sexuality.choose_cup_size(current_character, cup_size)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_cup_size
    @character = Fatal::CupSize.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def apply_cup_factors
    build = selected_key(@cup_build_choice, @cup_build_keys)
    selection = @cup_pregnancy_choice.selection_model.selected_index
    raise Fatal::Error.new('errors.invalid_cup_size') if selection < 0

    @character = Fatal::CupSize.choose_factors(current_character, build: build, pregnant: selection == 1)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_debauchery
    @character = Fatal::Debauchery.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def apply_debauchery_state
    state = selected_key(@debauchery_state, @debauchery_states)
    @character = Fatal::Debauchery.set_state(current_character, state)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_sexual_measurements
    @character = Fatal::SexualMeasurements.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def apply_crotch_scope
    scope = selected_key(@crotch_scope_choice, @crotch_scope_keys)
    @character = Fatal::SexualMeasurements.choose_crotch_scope(current_character, scope)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def apply_size_modifier
    ruling = selected_key(@size_modifier_choice, @size_modifier_keys)
    @character = Fatal::SexualMeasurements.choose_size_modifier(current_character, ruling)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_vaginal_circumference
    @character = Fatal::VaginalCircumference.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def apply_vaginal_factors
    mother = @vaginal_mother.selection_model.selected_index
    condition = @vaginal_condition.selection_model.selected_index
    text = @vaginal_bonus.text.to_s.strip
    raise Fatal::Error.new('errors.invalid_vaginal_circumference') unless mother >= 0 && condition >= 0 && text.match?(/\A\d+\z/)

    @character = Fatal::VaginalCircumference.choose_factors(current_character, mother: mother == 1, condition: condition == 1, additional_bonus: text.to_i)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anal_measurements
    @character = Fatal::AnalMeasurements.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def apply_anal_factors
    condition = @anal_condition.selection_model.selected_index
    text = @anal_bonus.text.to_s.strip
    raise Fatal::Error.new('errors.invalid_anal_measurements') unless condition >= 0 && text.match?(/\A\d+\z/)

    @character = Fatal::AnalMeasurements.choose_factors(current_character, condition: condition == 1, additional_bonus: text.to_i)
    show_character
    @sexuality_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_hymen_resistance
    @character = Fatal::HymenResistance.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def roll_missing_chest_measurements
    @character = Fatal::ChestMeasurements.roll_missing(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def add_mental_illness
    @character = Fatal::MentalIllnesses.add(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def continue_mental_illness(index)
    @character = Fatal::MentalIllnesses.continue_roll(current_character, index: index)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def roll_mental_temperament
    @character = Fatal::MentalIllnesses.roll_temperament(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def roll_anorexia_mortality
    @character = Fatal::MentalIllnesses.roll_anorexia_mortality(current_character)
    show_character
    @sexuality_window.close
    open_sexuality
  rescue StandardError => e
    error(e)
  end

  def open_occupation
    character = current_character
    raise Fatal::Error.new('errors.occupation_not_selectable') if character['version'] < 8

    strict_ids = Fatal::Occupation.options(character)
    @occupation_override_mode = strict_ids.empty? || Fatal::Occupation.overridden?(character)
    source_ids = @occupation_override_mode ? Fatal::Occupation.all_options(character) : strict_ids
    @occupation_ids = source_ids.sort_by { |id| t("occupations.#{id}") }
    raise Fatal::Error.new('errors.occupation_not_selectable') if @occupation_ids.empty?

    @occupation_window = Stage.new
    @occupation_window.init_owner(@stage)
    @occupation_window.init_modality(Modality::WINDOW_MODAL)
    @occupation_window.title = t('ui.occupation.title')
    @occupation_choice = ComboBox.new
    @occupation_choice.id = 'occupation-choice'
    @occupation_ids.each { |id| @occupation_choice.items.add(t("occupations.#{id}")) }
    active_id = Fatal::Occupation.result(character)['id']
    current = @occupation_ids.index(active_id) || @occupation_ids.index(character['occupation']['choice']) || 0
    @occupation_requirements = Label.new
    @occupation_requirements.wrap_text = true
    @occupation_choice.set_on_action { refresh_occupation_requirements }
    @occupation_choice.selection_model.select(current)
    @occupation_apply = button(t('ui.occupation.apply'), primary: true) { apply_occupation }
    @occupation_apply.id = 'occupation-apply'
    occ_mode = Fatal::Occupation.mode(character)
    @occupation_reroll = nil
    close = button(t('ui.occupation.close')) { @occupation_window.close }
    controls = HBox.new(8.0)
    controls.children.add(@occupation_apply)
    if %w[random choice].include?(occ_mode)
      eligible_count = occ_mode == 'random' ? Fatal::Occupation.eligible_rolls(character).size : Fatal::Occupation.eligible_ids(character, strict_ids).size
      @occupation_reroll = button(t('ui.occupation.reroll_eligible')) { reroll_eligible_occupation }
      @occupation_reroll.id = 'occupation-reroll'
      @occupation_reroll.disable = eligible_count.zero?
      controls.children.add(@occupation_reroll)
    end
    if Fatal::Occupation.overridden?(character)
      @occupation_reset = button(t('ui.occupation.reset')) { reset_occupation_override }
      @occupation_reset.id = 'occupation-reset'
      controls.children.add(@occupation_reset)
    else
      @occupation_reset = nil
    end
    controls.children.add(close)
    help_text = if @occupation_override_mode
                  book_label = localize_occupation_result(Fatal::Occupation.rule_result(character))
                  t('ui.occupation.override_help', book: book_label)
                else
                  t('ui.occupation.help')
                end
    help = Label.new(help_text)
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.occupation.label'), @occupation_choice), @occupation_requirements, controls)
    @occupation_window.scene = Scene.new(root, 690, 440)
    @occupation_window.min_width = 500
    @occupation_window.min_height = 240
    @occupation_window.show
  rescue StandardError => e
    error(e)
  end

  def open_magic_points
    character = current_character
    result = Fatal::MagicPoints.result(character)
    raise Fatal::Error.new('errors.invalid_magic_points') unless result

    @magic_window = Stage.new
    @magic_window.init_owner(@stage)
    @magic_window.init_modality(Modality::WINDOW_MODAL)
    @magic_window.title = t('ui.magic_points.title')
    @magic_level = TextField.new
    @magic_level.text = result.fetch('level', 1).to_s
    chancellor = Fatal::Occupation.result(character)['id'] == 'chancellor'
    help = Label.new(t(chancellor ? 'ui.magic_points.chancellor_help' : 'ui.magic_points.help'))
    help.wrap_text = true
    @magic_apply = button(t('ui.magic_points.save'), primary: true) { apply_magic_points }
    close = button(t('ui.magic_points.close')) { @magic_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@magic_apply, close)
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t(chancellor ? 'ui.magic_points.hierophant_level' : 'ui.magic_points.level'), @magic_level))
    @mage_specialty = nil
    @druid_disciplines = nil
    if Fatal::Occupation.result(character)['id'] == 'mage'
      @mage_specialty = ComboBox.new
      @mage_specialty_keys = [nil] + Fatal::MageMagic::OPPOSITES.keys
      @mage_specialty.items.add(t('ui.magic_points.generalist'))
      Fatal::MageMagic::OPPOSITES.each_key { |id| @mage_specialty.items.add(t("magic.disciplines.#{id}")) }
      @mage_specialty.selection_model.select(@mage_specialty_keys.index(character.dig('mage_magic', 'specialty')) || 0)
      root.children.add(field(t('ui.magic_points.specialty'), @mage_specialty))
    elsif Fatal::Occupation.result(character)['id'] == 'druid'
      @druid_disciplines = Array.new(2) { ComboBox.new }
      selected = character.dig('druid_magic', 'disciplines') || %w[air earth]
      @druid_disciplines.each_with_index do |choice, index|
        Fatal::Sorcery::DISCIPLINES.each { |id| choice.items.add(t("magic.disciplines.#{id}")) }
        choice.selection_model.select(Fatal::Sorcery::DISCIPLINES.index(selected[index]))
        root.children.add(field(t(index.zero? ? 'ui.magic_points.druid_first' : 'ui.magic_points.druid_second'), choice))
      end
    end
    root.children.add(controls)
    @magic_window.scene = Scene.new(root, 590, @druid_disciplines ? 390 : (@mage_specialty ? 320 : 260))
    @magic_window.show
  rescue StandardError => e
    error(e)
  end

  def open_spell_book
    character = current_character
    id = Fatal::Occupation.result(character)['id'] if character['version'] >= 8
    raise Fatal::Error.new('errors.invalid_spell_book') unless Fatal::SpellBook::CASTERS.include?(id)

    @spell_book_window = Stage.new
    @spell_book_window.init_owner(@stage)
    @spell_book_window.init_modality(Modality::WINDOW_MODAL)
    @spell_book_window.title = t('ui.spell_book.title')
    @spell_book_field = TextArea.new
    @spell_book_field.text = format_spells(Fatal::SpellBook.entries(character))
    @spell_catalog = Fatal::SpellBook.catalog_for(character)
    @spell_catalog = @spell_catalog.reject { |entry| entry['adult'] } unless Fatal::Sexuality.adult?(character)
    @spell_catalog_choice = ComboBox.new
    @spell_catalog.each { |entry| @spell_catalog_choice.items.add("#{Fatal::SpellBook.display_name(entry['name'], locale: @locale)} - #{t("magic.disciplines.#{entry['discipline']}")} / #{entry['level']}") }
    @spell_catalog_choice.selection_model.select(0) unless @spell_catalog.empty?
    add = button(t('ui.spell_book.add_catalog')) { add_catalog_spell }
    catalog_controls = HBox.new(8.0)
    catalog_controls.children.add_all(@spell_catalog_choice, add)
    HBox.set_hgrow(@spell_catalog_choice, Priority::ALWAYS)
    help = Label.new(t('ui.spell_book.help'))
    help.wrap_text = true
    @spell_book_apply = button(t('ui.spell_book.save'), primary: true) { apply_spell_book }
    close = button(t('ui.spell_book.close')) { @spell_book_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@spell_book_apply, close)
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, catalog_controls)
    if id == 'mage'
      @spell_generation_path = ComboBox.new
      @spell_generation_path.items.add(t('ui.spell_book.no_bonus'))
      advancement = Fatal::WizardAdvancement.result(character)
      @spell_generation_path.items.add(t('ui.spell_book.with_bonus')) if advancement && advancement['with_bonus']
      @spell_generation_path.selection_model.select(0)
      @spell_generation_apply = button(t('ui.spell_book.generate')) { generate_mage_spells }
      generation_controls = HBox.new(8.0)
      generation_controls.children.add_all(@spell_generation_path, @spell_generation_apply)
      root.children.add(generation_controls)
      @spell_learning_path = ComboBox.new
      @spell_learning_path.items.add(t('ui.spell_book.learning_no_bonus'))
      @spell_learning_path.items.add(t('ui.spell_book.learning_with_bonus')) if advancement && advancement['with_bonus']
      @spell_learning_path.selection_model.select(0)
      @spell_learning_apply = button(t('ui.spell_book.study')) { study_selected_spell }
      learning_controls = HBox.new(8.0)
      learning_controls.children.add_all(@spell_learning_path, @spell_learning_apply)
      root.children.add(learning_controls)
    elsif id == 'druid'
      @druid_spell_generation_apply = button(t('ui.spell_book.generate')) { generate_druid_spells }
      root.children.add(@druid_spell_generation_apply)
    end
    root.children.add_all(@spell_book_field, controls)
    VBox.set_vgrow(@spell_book_field, Priority::ALWAYS)
    @spell_book_window.scene = Scene.new(root, 700, 510)
    @spell_book_window.show
  rescue StandardError => e
    error(e)
  end

  def add_catalog_spell
    index = @spell_catalog_choice.selection_model.selected_index
    return if index.negative?

    entry = @spell_catalog.fetch(index)
    prefix = @spell_book_field.text.empty? || @spell_book_field.text.end_with?("\n") ? '' : "\n"
    @spell_book_field.append_text("#{prefix}#{Fatal::SpellBook.display_name(entry['name'], locale: @locale)} | #{t("magic.disciplines.#{entry['discipline']}")} | #{entry['level']}")
  end

  def apply_spell_book
    modal_action('errors.invalid_spell_book', require_character: true) do |character|
      updated = Fatal::SpellBook.replace(character, entries: parse_spells)
      updated = Fatal::ChaosRequirements.generate(updated) if Fatal::ChaosRequirements::CASTERS.include?(Fatal::Occupation.result(updated)['id'])
      @character = updated
      show_character
      @spell_book_window.close
    end
  end

  def parse_spells
    @spell_book_field.text.lines.reject { |line| line.strip.empty? }.map do |line|
      parts = line.strip.split('|', -1).map(&:strip)
      raise ArgumentError unless parts.length == 3

      discipline = Fatal::Sorcery::DISCIPLINES.find do |id|
        id.casecmp?(parts[1]) || t("magic.disciplines.#{id}").casecmp?(parts[1])
      end
      { 'name' => Fatal::SpellBook.canonical_name(parts[0], locale: @locale), 'discipline' => discipline, 'level' => Integer(parts[2], 10) }
    end
  end

  def format_spells(entries)
    entries.map { |entry| "#{Fatal::SpellBook.display_name(entry['name'], locale: @locale)} | #{t("magic.disciplines.#{entry['discipline']}")} | #{entry['level']}" }.join("\n")
  end

  def generate_mage_spells
    modal_action('errors.invalid_spell_book', require_character: true) do |character|
      draft = Fatal::SpellBook.replace(character, entries: parse_spells)
      bonus = @spell_generation_path.selection_model.selected_index == 1
      @character = Fatal::SpellBook.generate_mage(draft, bonus: bonus)
      @spell_book_field.text = format_spells(Fatal::SpellBook.entries(@character))
      show_character
    end
  end

  def study_selected_spell
    modal_action('errors.invalid_spell_book', require_character: true) do |character|
      index = @spell_catalog_choice.selection_model.selected_index
      raise Fatal::Error.new('errors.mage_learning_unavailable') if index.negative?

      draft = Fatal::SpellBook.replace(character, entries: parse_spells)
      @character = Fatal::MageLearning.attempt(draft, name: @spell_catalog.fetch(index)['name'], learning_bonus: @spell_learning_path.selection_model.selected_index == 1, advancement_bonus: @spell_generation_path.selection_model.selected_index == 1)
      @spell_book_field.text = format_spells(Fatal::SpellBook.entries(@character))
      show_character
    end
  end

  def generate_druid_spells
    modal_action('errors.invalid_spell_book', require_character: true) do |character|
      draft = Fatal::SpellBook.replace(character, entries: parse_spells)
      draft = Fatal::SpellBook.generate_druid(draft)
      @character = Fatal::ChaosRequirements.generate(draft)
      @spell_book_field.text = format_spells(Fatal::SpellBook.entries(@character))
      show_character
    end
  end

  def apply_magic_points
    modal_action('errors.invalid_magic_points', require_character: true) do |character|
      updated = Fatal::MagicPoints.set_level(character, level: Integer(@magic_level.text, 10))
      updated = Fatal::Sorcery.generate(updated) if Fatal::Occupation.result(updated)['id'] == 'sorcerer'
      if @mage_specialty
        index = @mage_specialty.selection_model.selected_index
        updated = Fatal::MageMagic.configure(updated, specialty: @mage_specialty_keys.fetch(index))
      end
      if @druid_disciplines
        disciplines = @druid_disciplines.map { |choice| selected_key(choice, Fatal::Sorcery::DISCIPLINES) }
        updated = Fatal::DruidMagic.configure(updated, disciplines: disciplines)
      end
      updated = Fatal::PriestAdvancement.generate(updated) if Fatal::PriestAdvancement::FIELDS.key?(Fatal::Occupation.result(updated)['id'])
      updated = Fatal::WizardAdvancement.generate(updated) if Fatal::MagicPoints::CASTERS.include?(Fatal::Occupation.result(updated)['id'])
      @character = updated
      show_character
      @magic_window.close
    end
  end

  def open_occupation_source
    character = current_character
    unless character['version'] >= 8 && Fatal::RacialOccupation::RACES.include?(character['race'])
      raise Fatal::Error.new('errors.invalid_occupation_source')
    end

    @occupation_source_window = Stage.new
    @occupation_source_window.init_owner(@stage)
    @occupation_source_window.init_modality(Modality::WINDOW_MODAL)
    @occupation_source_window.title = t('ui.occupation_source.title')
    @occupation_source_keys = %w[social racial]
    @occupation_source_choice = ComboBox.new
    @occupation_source_keys.each { |id| @occupation_source_choice.items.add(t("ui.occupation_source.#{id}")) }
    @occupation_source_choice.selection_model.select(@occupation_source_keys.index(character['occupation_source'] || 'social'))
    @occupation_source_apply = button(t('ui.occupation_source.apply'), primary: true) { apply_occupation_source }
    @occupation_source_roll = button(t('ui.occupation_source.roll')) { roll_racial_occupation }
    @occupation_source_roll.disable = !character['racial_occupation_roll'].nil?
    close = button(t('ui.occupation_source.close')) { @occupation_source_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@occupation_source_apply, @occupation_source_roll, close)
    help = Label.new(t('ui.occupation_source.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.occupation_source.label'), @occupation_source_choice), controls)
    @occupation_source_window.scene = Scene.new(root, 590, 230)
    @occupation_source_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_occupation_source
    source = selected_key(@occupation_source_choice, @occupation_source_keys)
    @character = Fatal::Occupation.choose_source(current_character, source)
    show_character
    @occupation_source_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_racial_occupation
    @character = Fatal::RacialOccupation.roll_missing(current_character)
    @occupation_source_roll.disable = true
    show_character
  rescue StandardError => e
    error(e)
  end

  def open_racial_weapon
    character = current_character
    @racial_hurl_choice = character['race'] == 'Ogre, Cliff'
    raise Fatal::Error.new('errors.racial_weapon_unavailable') unless @racial_hurl_choice || Fatal::RacialSkills::WEAPON_CHOICES.include?(character['race'])

    @racial_weapon_window = Stage.new
    @racial_weapon_window.init_owner(@stage)
    @racial_weapon_window.init_modality(Modality::WINDOW_MODAL)
    @racial_weapon_window.title = t('ui.racial_weapon.title')
    @racial_weapon_field = TextField.new
    @racial_weapon_field.text = character[@racial_hurl_choice ? 'racial_hurl_weapon' : 'racial_weapon'].to_s
    @racial_weapon_field.prompt_text = t('ui.racial_weapon.prompt')
    @racial_weapon_apply = button(t('ui.racial_weapon.apply'), primary: true) { apply_racial_weapon }
    close = button(t('ui.racial_weapon.close')) { @racial_weapon_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@racial_weapon_apply, close)
    help = Label.new(t(@racial_hurl_choice ? 'ui.racial_weapon.hurl_help' : 'ui.racial_weapon.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.racial_weapon.label'), @racial_weapon_field), controls)
    @racial_weapon_window.scene = Scene.new(root, 590, 220)
    @racial_weapon_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_racial_weapon
    character = current_character
    @character = if @racial_hurl_choice
                   Fatal::RacialSkills.choose_hurl_weapon(character, @racial_weapon_field.text.to_s)
                 else
                   Fatal::RacialSkills.choose_weapon(character, @racial_weapon_field.text)
                 end
    show_character
    @racial_weapon_window.close
  rescue StandardError => e
    error(e)
  end

  def open_occupation_weapon
    character = current_character
    id = Fatal::OccupationSkills.occupation_id(character)
    raise Fatal::Error.new('errors.occupation_weapon_unavailable') unless Fatal::OccupationSkills::CHOSEN_WEAPONS.include?(id)

    @occupation_weapon_window = Stage.new
    @occupation_weapon_window.init_owner(@stage)
    @occupation_weapon_window.init_modality(Modality::WINDOW_MODAL)
    @occupation_weapon_window.title = t('ui.occupation_weapon.title')
    @occupation_weapon_field = TextField.new
    @occupation_weapon_field.text = Fatal::OccupationSkills.weapons(character).map(&:first).join(', ')
    @occupation_weapon_apply = button(t('ui.occupation_weapon.apply'), primary: true) { apply_occupation_weapon }
    close = button(t('ui.occupation_weapon.close')) { @occupation_weapon_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@occupation_weapon_apply, close)
    help_text = t('ui.occupation_weapon.help', count: Fatal::OccupationSkills::WEAPON_COUNTS.fetch(id))
    help_text += "\n#{t('ui.occupation_weapon.knight')}" if id == 'knight'
    help = Label.new(help_text)
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.occupation_weapon.label'), @occupation_weapon_field), controls)
    @occupation_weapon_window.scene = Scene.new(root, 590, 220)
    @occupation_weapon_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_occupation_weapon
    @character = Fatal::OccupationSkills.choose_weapons(current_character, @occupation_weapon_field.text.to_s.split(','))
    show_character
    @occupation_weapon_window.close
  rescue StandardError => e
    error(e)
  end

  def open_occupation_specialties
    character = current_character
    occupation = Fatal::OccupationSkills.occupation_id(character)
    available = Fatal::OccupationSkills::SPECIALTY_POINTS[occupation]
    raise Fatal::Error.new('errors.occupation_specialties_unavailable') unless available

    @occupation_specialties_window = Stage.new
    @occupation_specialties_window.init_owner(@stage)
    @occupation_specialties_window.init_modality(Modality::WINDOW_MODAL)
    @occupation_specialties_window.title = t('ui.occupation_specialties.title')
    current = Fatal::OccupationSkills.specialties(character)
    @occupation_specialty_fields = {}
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    help = Label.new(t('ui.occupation_specialties.help'))
    help.wrap_text = true
    root.children.add(help)
    available.each_key do |id|
      input = TextField.new
      input.text = current.fetch(id, '')
      @occupation_specialty_fields[id] = input
      root.children.add(field(t("skills.#{id}"), input))
    end
    @occupation_specialties_apply = button(t('ui.occupation_specialties.apply'), primary: true) { apply_occupation_specialties }
    close = button(t('ui.occupation_specialties.close')) { @occupation_specialties_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@occupation_specialties_apply, close)
    root.children.add(controls)
    @occupation_specialties_window.scene = Scene.new(root, 590, 300)
    @occupation_specialties_window.show
  rescue StandardError => e
    error(e)
  end

  def open_allergy_species
    character = current_character
    raise Fatal::Error.new('errors.allergy_choice_unavailable') if character['version'] < 20

    allergies = Fatal::Allergies.results(character)
    choices = allergies&.select { |entry| entry['specific_species'] } || []
    raise Fatal::Error.new('errors.allergy_choice_unavailable') if choices.empty?

    @allergy_species_window = Stage.new
    @allergy_species_window.init_owner(@stage)
    @allergy_species_window.init_modality(Modality::WINDOW_MODAL)
    @allergy_species_window.title = t('ui.allergy_species.title')
    @allergy_species_fields = {}
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    help = Label.new(t('ui.allergy_species.help'))
    help.wrap_text = true
    root.children.add(help)
    choices.each do |entry|
      input = TextField.new
      input.text = entry['species'].to_s
      @allergy_species_fields[entry['index'].to_s] = input
      root.children.add(field(t('ui.allergy_species.label', number: entry['index'] + 1), input))
    end
    @allergy_species_apply = button(t('ui.allergy_species.apply'), primary: true) { apply_allergy_species }
    close = button(t('ui.allergy_species.close')) { @allergy_species_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@allergy_species_apply, close)
    root.children.add(controls)
    @allergy_species_window.scene = Scene.new(root, 590, 180 + choices.length * 62)
    @allergy_species_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_allergy_species
    choices = @allergy_species_fields.transform_values { |input| input.text.to_s }
    @character = Fatal::Allergies.choose_species(current_character, choices)
    show_character
    @allergy_species_window.close
  rescue StandardError => e
    error(e)
  end

  def open_head_face
    character = current_character
    raise Fatal::Error.new('errors.body_required') if character['version'] < 3

    @head_face_window = Stage.new
    @head_face_window.init_owner(@stage)
    @head_face_window.init_modality(Modality::WINDOW_MODAL)
    @head_face_window.title = t('ui.head_face.title')
    @head_face_field = TextField.new
    @head_face_field.text = character['head_face_percent'].to_s
    @head_face_apply = button(t('ui.head_face.apply'), primary: true) { apply_head_face }
    close = button(t('ui.head_face.close')) { @head_face_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@head_face_apply, close)
    help = Label.new(t('ui.head_face.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.head_face.label'), @head_face_field), controls)
    if Fatal::AnakimTraits.missing_head_bpp?(character)
      roll_head_bpp = button(t('ui.head_face.roll_missing')) { roll_missing_head_bpp }
      roll_head_bpp.id = 'head-bpp-roll-missing'
      root.children.add(roll_head_bpp)
    end
    @head_face_window.scene = Scene.new(root, 590, 280)
    @head_face_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_head_face
    modal_action('errors.invalid_head_face_proportion', require_character: true) do |character|
      input = @head_face_field.text.to_s.strip
      value = input.empty? ? nil : Integer(input, 10)
      @character = Fatal::Vitality.choose_head_face_proportion(character, value)
      show_character
      @head_face_window.close
    end
  end

  def roll_missing_head_bpp
    @character = Fatal::AnakimTraits.roll_missing_head_bpp(current_character)
    show_character
    @head_face_window.close
  rescue StandardError => e
    error(e)
  end

  def open_native_language
    character = current_character
    @native_language_window = Stage.new
    @native_language_window.init_owner(@stage)
    @native_language_window.init_modality(Modality::WINDOW_MODAL)
    @native_language_window.title = t('ui.native_language.title')
    @native_language_field = TextField.new
    @native_language_field.text = character['native_language'].to_s
    @native_language_apply = button(t('ui.native_language.apply'), primary: true) { apply_native_language }
    close = button(t('ui.native_language.close')) { @native_language_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@native_language_apply, close)
    help = Label.new(t('ui.native_language.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.native_language.label'), @native_language_field))
    @druid_languages_field = nil
    if character['version'] >= 8 && Fatal::Occupation.result(character)['id'] == 'druid'
      @druid_languages_field = TextArea.new
      @druid_languages_field.text = Fatal::Languages.druid_written(character).join("\n")
      @druid_languages_field.pref_row_count = 4
      root.children.add(field(t('ui.native_language.druid_written'), @druid_languages_field))
    end
    root.children.add(controls)
    @native_language_window.scene = Scene.new(root, 590, @druid_languages_field ? 380 : 230)
    @native_language_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_native_language
    updated = Fatal::Languages.choose_native(current_character, @native_language_field.text.to_s)
    updated = Fatal::Languages.choose_druid_written(updated, @druid_languages_field.text.to_s.lines.map(&:chomp)) if @druid_languages_field
    @character = updated
    show_character
    @native_language_window.close
  rescue StandardError => e
    error(e)
  end

  def open_weapon_attack_type
    current_character
    @weapon_attack_type_window = Stage.new
    @weapon_attack_type_window.init_owner(@stage)
    @weapon_attack_type_window.init_modality(Modality::WINDOW_MODAL)
    @weapon_attack_type_window.title = t('ui.weapon_attack_type.title')
    @weapon_attack_name = TextField.new
    @weapon_reference_generated_name = nil
    @weapon_attack_type = ComboBox.new
    @weapon_attack_type_keys = [nil] + Fatal::WeaponTraining::ATTACK_TYPES
    @weapon_attack_type_keys.each { |key| @weapon_attack_type.items.add(key || t('ui.weapon_attack_type.clear')) }
    @weapon_attack_type.selection_model.select(0)
    @weapon_general_type = ComboBox.new
    @weapon_general_type_keys = [nil] + Fatal::WeaponTraining::GENERAL_TYPES
    @weapon_general_type_keys.each { |key| @weapon_general_type.items.add(key ? t("weapon_types.#{key}") : t('ui.weapon_attack_type.clear')) }
    @weapon_general_type.selection_model.select(0)
    @weapon_attack_name.text_property.add_listener do |_observable, _old, value|
      name = value.to_s.strip
      type = Fatal::WeaponTraining.attack_type(@character, name)
      category = Fatal::WeaponTraining.weapon_category(@character, name)
      @weapon_attack_type.selection_model.select(@weapon_attack_type_keys.index(type) || 0)
      @weapon_general_type.selection_model.select(@weapon_general_type_keys.index(category) || 0)
    end
    @weapon_reference_keys = [nil] + Fatal::WeaponTraining.melee_catalog.keys.sort_by { |id| t("weapons.#{id}") }
    @weapon_reference = ComboBox.new
    @weapon_reference_keys.each { |id| @weapon_reference.items.add(id ? t("weapons.#{id}") : t('ui.weapon_attack_type.clear')) }
    @weapon_reference.selection_model.select(0)
    @weapon_reference.set_on_action { apply_weapon_reference }
    @weapon_attack_apply = button(t('ui.weapon_attack_type.apply'), primary: true) { apply_weapon_attack_type }
    close = button(t('ui.weapon_attack_type.close')) { @weapon_attack_type_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(@weapon_attack_apply, close)
    help = Label.new(t('ui.weapon_attack_type.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.weapon_attack_type.reference'), @weapon_reference), field(t('ui.weapon_attack_type.weapon'), @weapon_attack_name), field(t('ui.weapon_attack_type.type'), @weapon_attack_type), field(t('ui.weapon_attack_type.category'), @weapon_general_type), controls)
    @weapon_attack_type_window.scene = Scene.new(root, 650, 430)
    @weapon_attack_type_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_weapon_reference
    id = selected_key(@weapon_reference, @weapon_reference_keys)
    return unless id

    entry = Fatal::WeaponTraining.melee_catalog.fetch(id)
    current_name = @weapon_attack_name.text.to_s.strip
    if current_name.empty? || current_name == @weapon_reference_generated_name
      @weapon_reference_generated_name = t("weapons.#{id}")
      @weapon_attack_name.text = @weapon_reference_generated_name
    end
    @weapon_attack_type.selection_model.select(@weapon_attack_type_keys.index(entry.fetch('attack_type')))
    @weapon_general_type.selection_model.select(@weapon_general_type_keys.index(entry.fetch('general_type')))
  end

  def apply_weapon_attack_type
    type = selected_key(@weapon_attack_type, @weapon_attack_type_keys)
    category = selected_key(@weapon_general_type, @weapon_general_type_keys)
    name = @weapon_attack_name.text.to_s
    updated = Fatal::WeaponTraining.choose_attack_type(current_character, name, type)
    @character = Fatal::WeaponTraining.choose_general_type(updated, name, category)
    show_character
    @weapon_attack_type_window.close
  rescue StandardError => e
    error(e)
  end

  def apply_occupation_specialties
    values = @occupation_specialty_fields.transform_values { |input| input.text.to_s }
    @character = Fatal::OccupationSkills.choose_specialties(current_character, values)
    show_character
    @occupation_specialties_window.close
  rescue StandardError => e
    error(e)
  end

  def refresh_occupation_requirements
    id = selected_key(@occupation_choice, @occupation_ids)
    return unless id

    @occupation_requirements.text = Fatal::Sheet.occupation_requirement_lines(current_character, id: id, locale: @locale).join("\n")
  end

  def apply_occupation
    character = current_character
    id = selected_key(@occupation_choice, @occupation_ids)
    @character = if @occupation_override_mode && !Fatal::Occupation.options(character).include?(id)
                   Fatal::Occupation.override(character, id)
                 else
                   Fatal::Occupation.choose(character, id)
                 end
    show_character
    @occupation_window.close
  rescue StandardError => e
    error(e)
  end

  def reset_occupation_override
    @character = Fatal::Occupation.override(current_character, nil)
    show_character
    @occupation_window.close
  rescue StandardError => e
    error(e)
  end

  def reroll_eligible_occupation
    @character = Fatal::Occupation.reroll_eligible(current_character)
    show_character
    @occupation_window&.close
  rescue StandardError => e
    error(e)
  end

  def open_game_time
    character = current_character
    clock = character['game_time']
    @game_time_window = Stage.new
    @game_time_window.init_owner(@stage)
    @game_time_window.init_modality(Modality::WINDOW_MODAL)
    @game_time_window.title = t('ui.game_time.title')
    @game_time_days = TextField.new
    @game_time_days.id = 'game-time-days'
    @game_time_stabilized = CheckBox.new(t('ui.healing.stabilized'))
    @game_time_stabilized.id = 'game-time-stabilized'
    @game_time_stabilized.wrap_text = true
    start = button(t('ui.game_time.start')) { start_game_time }
    start.id = 'game-time-start'
    start.disable = !clock.nil?
    advance = button(t('ui.game_time.advance')) { advance_game_time }
    advance.id = 'game-time-advance'
    advance.disable = clock.nil?
    undo = button(t('ui.game_time.undo')) { undo_game_time }
    undo.id = 'game-time-undo'
    undo.disable = clock.nil? || clock['entries'].empty?
    help = Label.new(t('ui.game_time.help'))
    help.wrap_text = true
    summary = Label.new(clock ? t('ui.game_time.current', days: clock['elapsed_days']) : t('ui.game_time.not_started'))
    content = VBox.new(10.0)
    content.padding = Insets.new(20)
    content.children.add_all(help, summary, start, field(t('ui.game_time.days'), @game_time_days), @game_time_stabilized, advance, undo)
    @game_time_window.scene = Scene.new(content, 630, 430)
    @game_time_window.show
  rescue StandardError => e
    error(e)
  end

  def start_game_time
    @character = Fatal::GameTime.start(current_character)
    show_character
    @game_time_window.close
  rescue StandardError => e
    error(e)
  end

  def advance_game_time
    modal_action('errors.invalid_game_time', require_character: true) do |character|
      @character = Fatal::GameTime.advance(character, days: Integer(@game_time_days.text.to_s, 10), stabilized: @game_time_stabilized.selected?)
      show_character
      @game_time_window.close
    end
  end

  def undo_game_time
    @character = Fatal::GameTime.undo(current_character)
    show_character
    @game_time_window.close
  rescue StandardError => e
    error(e)
  end

  def open_agility_order
    character = current_character
    @agility_order_window = Stage.new
    @agility_order_window.init_owner(@stage)
    @agility_order_window.init_modality(Modality::WINDOW_MODAL)
    @agility_orders = [nil] + Fatal::Movement::AGILITY_STAGES.permutation.to_a
    @agility_order_choice = ComboBox.new
    @agility_order_choice.id = 'agility-order-choice'
    @agility_orders.each do |order|
      @agility_order_choice.items.add(order ? order.map { |stage| t("ui.agility_order.stage.#{stage}") }.join(' → ') : t('ui.agility_order.automatic'))
    end
    @agility_order_choice.selection_model.select(@agility_orders.index(character['agility_order']) || 0)
    @agility_stacking_options = [nil] + Fatal::Wounds::AGILITY_STACKING
    @agility_stacking_choice = ComboBox.new
    @agility_stacking_choice.id = 'agility-stacking-choice'
    @agility_stacking_options.each do |choice|
      @agility_stacking_choice.items.add(t("ui.agility_order.stacking.#{choice || 'unknown'}"))
    end
    @agility_stacking_choice.selection_model.select(@agility_stacking_options.index(character['leg_agility_stacking']) || 0)
    save = button(t('ui.agility_order.save')) { apply_agility_order }
    save.id = 'agility-order-save'
    help = Label.new(t('ui.agility_order.help'))
    help.wrap_text = true
    content = VBox.new(10.0)
    content.padding = Insets.new(20)
    content.children.add_all(help, field(t('ui.agility_order.title'), @agility_order_choice), field(t('ui.agility_order.stacking.title'), @agility_stacking_choice), save)
    @agility_order_window.title = t('ui.agility_order.title')
    @agility_order_window.scene = Scene.new(content, 610, 320)
    @agility_order_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_agility_order
    updated = Fatal::Movement.choose_agility_order(current_character, selected_key(@agility_order_choice, @agility_orders))
    @character = Fatal::Wounds.choose_agility_stacking(updated, selected_key(@agility_stacking_choice, @agility_stacking_options))
    show_character
    @agility_order_window.close
  rescue StandardError => e
    error(e)
  end

  def open_initiative
    character = current_character
    @initiative_window = Stage.new
    @initiative_window.init_owner(@stage)
    @initiative_window.init_modality(Modality::WINDOW_MODAL)
    @initiative_window.title = t('ui.initiative.title')
    @initiative_mode = ComboBox.new
    Fatal::Initiative::MODES.each { |value| @initiative_mode.items.add(t("ui.initiative.mode.#{value}")) }
    @initiative_mode.selection_model.select(0)
    @initiative_kind = ComboBox.new
    @initiative_kind.id = 'initiative-kind'
    Fatal::Initiative::KINDS.each { |value| @initiative_kind.items.add(t("ui.initiative.kind.#{value}")) }
    @initiative_kind.selection_model.select(0)
    @initiative_first = ComboBox.new
    %w[no yes].each { |value| @initiative_first.items.add(t("ui.attack_check.#{value}")) }
    @initiative_first.selection_model.select(0)
    @initiative_reach_rules = [nil] + Fatal::Initiative::REACH_RULES
    @initiative_reach_rule = ComboBox.new
    @initiative_reach_rules.each { |value| @initiative_reach_rule.items.add(t("ui.initiative.rule.#{value || 'unknown'}")) }
    @initiative_reach_rule.selection_model.select(0)
    last = character.fetch('initiative_checks', []).last
    ids = character.fetch('inventory', []).filter_map { |item| item['catalog_id'] if Fatal::WeaponTraining.missile_catalog.key?(item['catalog_id']) }
    ids << last['weapon_id'] if last && last['weapon_id']
    @initiative_weapon_ids = [nil] + ids.uniq
    @initiative_weapon = ComboBox.new
    @initiative_weapon.id = 'initiative-weapon'
    @initiative_weapon_ids.each do |id|
      @initiative_weapon.items.add(id ? t("equipment.#{id}") : t('ui.initiative.weapon.none'))
    end
    @initiative_weapon.selection_model.select(0)
    @melee_catalog_ids = [nil] + character.fetch('inventory', []).filter_map do |item|
      id = item['catalog_id']
      id if id&.start_with?('weapon_') && Fatal::WeaponTraining.melee_catalog.key?(id.delete_prefix('weapon_'))
    end.uniq
    @melee_catalog_ids << "weapon_#{last['melee_weapon_id']}" if last && last['melee_weapon_id'] && !@melee_catalog_ids.include?("weapon_#{last['melee_weapon_id']}")
    @melee_catalog = ComboBox.new
    @melee_catalog.id = 'melee-catalog'
    @melee_catalog_ids.each { |id| @melee_catalog.items.add(id ? t("equipment.#{id}") : t('ui.melee.catalog.none')) }
    @melee_catalog.selection_model.select(0)
    @melee_reference = Label.new
    @melee_reference.wrap_text = true
    catalog_apply = button(t('ui.melee.catalog.apply')) { apply_melee_catalog }
    catalog_apply.id = 'melee-catalog-apply'
    @melee_motions = [nil, 'swing', 'stabbing']
    @melee_classes = %w[A SA S]
    @melee_hands_values = [1, 2]
    @melee_preferred_values = [nil, 1, 2]
    @melee_rounding_values = [nil, 'truncate', 'ceil']
    @melee_motion = initiative_combo('melee-motion', @melee_motions, 'ui.melee.motion')
    @melee_class = initiative_combo('melee-class', @melee_classes, 'ui.melee.class')
    @melee_hands = initiative_combo('melee-hands', @melee_hands_values, 'ui.melee.hands')
    @melee_preferred = initiative_combo('melee-preferred', @melee_preferred_values, 'ui.melee.hands')
    @melee_rounding = initiative_combo('melee-rounding', @melee_rounding_values, 'ui.melee.rounding')
    @melee_size = TextField.new
    @melee_size.id = 'melee-size'
    @melee_weight = TextField.new
    @melee_weight.id = 'melee-weight'
    @melee_distribution = TextField.new
    @melee_distribution.id = 'melee-distribution'
    @melee_fulcrum = TextField.new
    @melee_fulcrum.id = 'melee-fulcrum'
    @initiative_delivery = TextField.new
    @initiative_movement = TextField.new
    @initiative_reach = TextField.new
    @initiative_movement.id = 'initiative-movement'
    if last
      @initiative_mode.selection_model.select(Fatal::Initiative::MODES.index(last['mode']))
      @initiative_kind.selection_model.select(Fatal::Initiative::KINDS.index(last['attack_kind']))
      @initiative_first.selection_model.select(last['first_attack'] ? 1 : 0)
      @initiative_reach_rule.selection_model.select(@initiative_reach_rules.index(last['reach_rule']))
      @initiative_weapon.selection_model.select(@initiative_weapon_ids.index(last['weapon_id']) || 0)
      @initiative_delivery.text = last['delivery_penalty'].to_s
      @initiative_movement.text = last['sprint_percent'].to_s
      @initiative_reach.text = last['reach'].to_s
      @melee_catalog.selection_model.select(@melee_catalog_ids.index("weapon_#{last['melee_weapon_id']}") || 0) if last['melee_weapon_id']
      if (melee = last['melee_parameters'])
        @melee_motion.selection_model.select(@melee_motions.index(melee['motion']))
        @melee_class.selection_model.select(@melee_classes.index(melee['weapon_class']))
        @melee_hands.selection_model.select(@melee_hands_values.index(melee['hands']))
        @melee_preferred.selection_model.select(@melee_preferred_values.index(melee['preferred_hands']))
        @melee_rounding.selection_model.select(@melee_rounding_values.index(melee['rounding']))
        @melee_size.text = melee['size_inches'].to_s
        @melee_weight.text = melee['weight_hundredths'].to_s
        @melee_distribution.text = melee['distribution_percent'].to_s
        @melee_fulcrum.text = melee['fulcrum'].to_s
      end
    end
    roll = button(t('ui.initiative.roll')) { roll_initiative }
    roll.id = 'initiative-roll'
    revise = button(t('ui.initiative.revise')) { revise_initiative }
    revise.id = 'initiative-revise'
    revise.disable = current_character.fetch('initiative_checks', []).empty?
    undo = button(t('ui.initiative.undo')) { undo_initiative }
    undo.id = 'initiative-undo'
    undo.disable = current_character.fetch('initiative_checks', []).empty?
    help = Label.new(t('ui.initiative.help'))
    help.wrap_text = true
    root = VBox.new(8.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.initiative.mode.title'), @initiative_mode), field(t('ui.initiative.kind.title'), @initiative_kind), field(t('ui.initiative.first'), @initiative_first), field(t('ui.initiative.weapon.title'), @initiative_weapon), field(t('ui.melee.catalog.title'), @melee_catalog), catalog_apply, @melee_reference, field(t('ui.melee.motion.title'), @melee_motion), field(t('ui.melee.class.title'), @melee_class), field(t('ui.melee.hands.title'), @melee_hands), field(t('ui.melee.preferred'), @melee_preferred), field(t('ui.melee.size'), @melee_size), field(t('ui.melee.weight'), @melee_weight), field(t('ui.melee.distribution'), @melee_distribution), field(t('ui.melee.fulcrum'), @melee_fulcrum), field(t('ui.melee.rounding.title'), @melee_rounding), field(t('ui.initiative.delivery'), @initiative_delivery), field(t('ui.initiative.movement'), @initiative_movement), field(t('ui.initiative.rule.title'), @initiative_reach_rule), field(t('ui.initiative.reach'), @initiative_reach), roll, revise, undo)
    scroll = ScrollPane.new(root)
    scroll.fit_to_width = true
    @initiative_window.scene = Scene.new(scroll, 640, 590)
    @initiative_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_melee_catalog
    id = selected_key(@melee_catalog, @melee_catalog_ids)
    return unless id

    weapon = Fatal::WeaponTraining.melee_catalog.fetch(id.delete_prefix('weapon_'))
    size = weapon.fetch('size_inches_rule')
    parts = size.split('+')
    fixed_size = parts.all? { |part| part.match?(/\A\d+\z/) } ? parts.sum(&:to_i) : nil
    range = weapon.fetch('swing_fulcrum_range')
    @melee_size.text = fixed_size.to_s
    @melee_weight.text = (Rational(weapon.fetch('weight').to_s) * 100).to_i.to_s
    @melee_class.selection_model.select(@melee_classes.index(weapon.fetch('attack_type')))
    @melee_distribution.text = weapon.fetch('swing_distribution_percent').to_s
    @melee_fulcrum.text = (range && range[0] == range[1] ? range[0] : nil).to_s
    @melee_reference.text = t('ui.melee.catalog.reference', size: size, fulcrum: range ? range.join('-') : '?', page: weapon['source_page'])
  rescue StandardError => e
    error(e)
  end

  def initiative_combo(id, values, prefix)
    combo = ComboBox.new
    combo.id = id
    values.each { |value| combo.items.add(t("#{prefix}.#{value || 'unknown'}")) }
    combo.selection_model.select(0)
    combo
  end

  def initiative_melee_parameters
    motion = selected_key(@melee_motion, @melee_motions)
    return nil unless motion

    { 'motion' => motion, 'weapon_class' => selected_key(@melee_class, @melee_classes), 'hands' => selected_key(@melee_hands, @melee_hands_values), 'preferred_hands' => selected_key(@melee_preferred, @melee_preferred_values), 'rounding' => selected_key(@melee_rounding, @melee_rounding_values), 'size_inches' => initiative_number(@melee_size), 'weight_hundredths' => initiative_number(@melee_weight), 'distribution_percent' => initiative_number(@melee_distribution), 'fulcrum' => initiative_number(@melee_fulcrum) }
  end

  def initiative_number(field)
    value = field.text.to_s.strip
    value.empty? ? nil : Integer(value, 10)
  end

  def initiative_choices
    { mode: selected_key(@initiative_mode, Fatal::Initiative::MODES), attack_kind: selected_key(@initiative_kind, Fatal::Initiative::KINDS), first_attack: selected_key(@initiative_first, [false, true]), delivery_penalty: initiative_number(@initiative_delivery), sprint_percent: initiative_number(@initiative_movement), reach_rule: selected_key(@initiative_reach_rule, @initiative_reach_rules), reach: initiative_number(@initiative_reach), weapon_id: selected_key(@initiative_weapon, @initiative_weapon_ids), melee_parameters: selected_key(@initiative_kind, Fatal::Initiative::KINDS) == 'melee' ? initiative_melee_parameters : nil, melee_weapon_id: selected_key(@initiative_kind, Fatal::Initiative::KINDS) == 'melee' ? selected_key(@melee_catalog, @melee_catalog_ids)&.delete_prefix('weapon_') : nil }
  end

  def roll_initiative
    @character = Fatal::Initiative.record(current_character, **initiative_choices)
    show_character
    @initiative_window.close
  rescue ArgumentError => e
    error(e.is_a?(Fatal::Error) ? e : Fatal::Error.new('errors.invalid_initiative'))
  rescue StandardError => e
    error(e)
  end

  def revise_initiative
    index = current_character.fetch('initiative_checks', []).length - 1
    @character = Fatal::Initiative.revise(current_character, index: index, **initiative_choices)
    show_character
    @initiative_window.close
  rescue ArgumentError => e
    error(e.is_a?(Fatal::Error) ? e : Fatal::Error.new('errors.invalid_initiative'))
  rescue StandardError => e
    error(e)
  end

  def undo_initiative
    @character = Fatal::Initiative.undo(current_character)
    show_character
    @initiative_window.close
  rescue StandardError => e
    error(e)
  end

  def open_attack_check
    current_character
    @attack_window = Stage.new
    @attack_window.init_owner(@stage)
    @attack_window.init_modality(Modality::WINDOW_MODAL)
    @attack_window.title = t('ui.attack_check.title')
    @attack_zone = ComboBox.new
    Fatal::AttackCheck::ZONES.each { |zone| @attack_zone.items.add(armor_zone_name(zone, locale: @locale)) }
    @attack_zone.selection_model.select(0)
    @attack_type = ComboBox.new
    Fatal::AttackCheck::TYPES.each { |type| @attack_type.items.add(t("ui.attack_check.type.#{type}")) }
    @attack_type.selection_model.select(0)
    @attack_magic_values = [nil] + Fatal::AttackCheck::WEAPON_MAGIC
    @attack_magic = ComboBox.new
    @attack_magic.id = 'attack-check-weapon-magic'
    @attack_magic_values.each { |value| @attack_magic.items.add(t("ui.attack_check.weapon_magic.#{value || 'unknown'}")) }
    @attack_magic.selection_model.select(0)
    @attack_shield = ComboBox.new
    %w[no yes].each { |choice| @attack_shield.items.add(t("ui.attack_check.#{choice}")) }
    @attack_shield.selection_model.select(0)
    @attack_approval = ComboBox.new
    %w[pending no yes].each { |choice| @attack_approval.items.add(t("ui.attack_check.#{choice}")) }
    @attack_approval.selection_model.select(0)
    @attack_boundary = ComboBox.new
    ([nil] + Fatal::AttackCheck::OUTCOMES).each do |choice|
      @attack_boundary.items.add(t(choice ? "ui.attack_check.outcome.#{choice}" : 'ui.attack_check.pending'))
    end
    @attack_boundary.selection_model.select(0)
    @attack_attacker = nil
    @attack_initiative_indices = [nil]
    @attack_initiative = ComboBox.new
    @attack_initiative.id = 'attack-check-initiative'
    @attack_initiative.items.add(t('ui.attack_check.attacker_none'))
    @attack_initiative.selection_model.select(0)
    attacker_button = button(t('ui.attack_check.load_attacker')) { load_attack_attacker }
    attacker_button.id = 'attack-check-load-attacker'
    @attack_total = TextField.new
    @attack_natural = TextField.new
    @attack_dice = TextField.new
    @attack_total.id = 'attack-check-total'
    @attack_natural.id = 'attack-check-natural'
    @attack_dice.id = 'attack-check-dice'
    roll = button(t('ui.attack_check.roll')) { roll_attack_dice }
    roll.id = 'attack-check-roll'
    @attack_result = Label.new
    @attack_result.id = 'attack-check-result'
    evaluate = button(t('ui.attack_check.evaluate')) { evaluate_attack_check }
    evaluate.id = 'attack-check-evaluate'
    record = button(t('ui.attack_check.record')) { record_attack_check }
    record.id = 'attack-check-record'
    undo = button(t('ui.attack_check.undo')) { undo_attack_check }
    undo.id = 'attack-check-undo'
    undo.disable = current_character.fetch('attack_checks', []).empty?
    content = VBox.new(6.0)
    content.padding = Insets.new(20)
    content.children.add_all(Label.new(t('ui.attack_check.explanation')), field(t('ui.attack_check.zone'), @attack_zone), field(t('ui.attack_check.damage_type'), @attack_type), field(t('ui.attack_check.weapon_magic.title'), @attack_magic), attacker_button, field(t('ui.attack_check.attacker_initiative'), @attack_initiative), field(t('ui.attack_check.total'), @attack_total), field(t('ui.attack_check.natural'), @attack_natural), field(t('ui.attack_check.dice'), @attack_dice), roll, field(t('ui.attack_check.shield'), @attack_shield), field(t('ui.attack_check.approval'), @attack_approval), field(t('ui.attack_check.boundary'), @attack_boundary), evaluate, record, undo, @attack_result)
    scroll = ScrollPane.new(content)
    scroll.fit_to_width = true
    @attack_window.scene = Scene.new(scroll, 620, 650)
    @attack_window.show
  rescue StandardError => e
    error(e)
  end

  def load_attack_attacker
    file = choose_file(t('ui.attack_check.load_attacker'), t('ui.dialogs.json_file'), '*.json', save: false)
    return unless file

    @attack_attacker = Fatal::Sheet.read(file.path)
    @attack_initiative_indices = [nil] + @attack_attacker.fetch('initiative_checks', []).each_index.select do |index|
      entry = @attack_attacker['initiative_checks'][index]
      entry['attack_kind'] == 'melee' && entry['melee_parameters']
    end
    @attack_initiative.items.clear
    @attack_initiative.items.add(t('ui.attack_check.attacker_none'))
    @attack_initiative_indices.drop(1).each do |index|
      @attack_initiative.items.add(t('ui.attack_check.attacker_entry', name: @attack_attacker['name'], number: index + 1))
    end
    @attack_initiative.selection_model.select(0)
  rescue StandardError => e
    error(e)
  end

  def evaluate_attack_check
    modal_action('errors.invalid_attack_check', require_character: true) do |character|
      result = Fatal::AttackCheck.evaluate(character, **attack_check_inputs)
      @attack_result.text = t('ui.attack_check.result', base: result.base_armor || '?', armor: result.current_armor || '?', outcome: t("ui.attack_check.outcome.#{result.outcome}"))
    end
  end

  def attack_check_inputs
    dice_text = @attack_dice.text.to_s.strip
    dice = dice_text.empty? ? nil : dice_text.split(',', -1).map { |value| Integer(value.strip, 10) }
    { zone: selected_key(@attack_zone, Fatal::AttackCheck::ZONES), type: selected_key(@attack_type, Fatal::AttackCheck::TYPES), total: Integer(@attack_total.text.to_s, 10), natural: Integer(@attack_natural.text.to_s, 10), shield_applies: selected_key(@attack_shield, [false, true]), natural_hit: selected_key(@attack_approval, [nil, false, true]), boundary: selected_key(@attack_boundary, [nil] + Fatal::AttackCheck::OUTCOMES), dice: dice, attacker: selected_key(@attack_initiative, @attack_initiative_indices).nil? ? nil : @attack_attacker, initiative_index: selected_key(@attack_initiative, @attack_initiative_indices) }
  end

  def roll_attack_dice
    dice = Fatal::AttackCheck.roll
    @attack_dice.text = dice.join(', ')
    @attack_natural.text = dice.sum.to_s
    @attack_total.text = ''
    @attack_result.text = ''
  end

  def record_attack_check
    modal_action('errors.invalid_attack_check', require_character: true) do |character|
      @character = Fatal::AttackCheck.record(character, **attack_check_inputs, weapon_magic: selected_key(@attack_magic, @attack_magic_values))
      show_character
      @attack_window.close
    end
  end

  def undo_attack_check
    @character = Fatal::AttackCheck.undo_last(current_character)
    show_character
    @attack_window.close
  rescue StandardError => e
    error(e)
  end

  def open_wounds
    character = current_character
    @wounds_window = Stage.new
    @wounds_window.init_owner(@stage)
    @wounds_window.init_modality(Modality::WINDOW_MODAL)
    @wounds_window.title = t('ui.wounds.title')
    @wounds_parts = Fatal::Wounds::PARTS
    @wounds_part = ComboBox.new
    @wounds_parts.each { |part| @wounds_part.items.add(t("body_parts.#{part}")) }
    @wounds_part.selection_model.select(0)
    used = character.fetch('wounds', []).filter_map { |entry| entry['attack_index'] }
    attacks = character.fetch('attack_checks', [])
    @wounds_attack_ids = [nil] + attacks.each_index.select { |index| attacks[index]['outcome'] == 'hit' && !used.include?(index) }
    @wounds_attack = ComboBox.new
    @wounds_attack.id = 'wounds-attack'
    @wounds_attack.items.add(t('ui.wounds.manual'))
    @wounds_attack_ids.drop(1).each do |index|
      attack = attacks[index]
      @wounds_attack.items.add(t('ui.wounds.attack_entry', number: index + 1, zone: armor_zone_name(attack['zone'], locale: @locale)))
    end
    @wounds_attack.selection_model.select(0)
    @armor_ip_attack_ids = [nil] + attacks.each_index.select { |index| %w[armor hit].include?(attacks[index]['outcome']) }
    @armor_ip_attack = ComboBox.new
    @armor_ip_attack.id = 'armor-ip-attack'
    @armor_ip_attack.items.add(t('ui.armor_integrity.none'))
    @armor_ip_attack_ids.drop(1).each do |index|
      @armor_ip_attack.items.add(t('ui.wounds.attack_entry', number: index + 1, zone: armor_zone_name(attacks[index]['zone'], locale: @locale)))
    end
    @armor_ip_attack.selection_model.select(0)
    @armor_ip_item_ids = [nil] + character.fetch('inventory', []).each_index.select do |index|
      item = character['inventory'][index]
      item['quantity'] == 1 && Fatal::Armor.active?(item) && Fatal::Armor.catalog[item['catalog_id']]&.fetch('integrity_points').is_a?(Integer)
    end
    @armor_ip_item = ComboBox.new
    @armor_ip_item.id = 'armor-ip-item'
    @armor_ip_item.items.add(t('ui.armor_integrity.none'))
    @armor_ip_item_ids.drop(1).each do |index|
      @armor_ip_item.items.add(Fatal::Inventory.display_name(character['inventory'][index], locale: @locale))
    end
    @armor_ip_item.selection_model.select(0)
    @armor_ip_damage = TextField.new
    @armor_ip_damage.id = 'armor-ip-damage'
    apply_ip = button(t('ui.armor_integrity.apply')) { apply_armor_integrity }
    apply_ip.id = 'armor-ip-apply'
    undo_ip = button(t('ui.armor_integrity.undo')) { undo_armor_integrity }
    undo_ip.id = 'armor-ip-undo'
    @wounds_magic_values = [nil] + Fatal::AttackCheck::WEAPON_MAGIC
    @wounds_magic = ComboBox.new
    @wounds_magic.id = 'wounds-weapon-magic'
    @wounds_magic_values.each { |value| @wounds_magic.items.add(t("ui.attack_check.weapon_magic.#{value || 'unknown'}")) }
    @wounds_magic.selection_model.select(0)
    @wounds_face_values = [nil, true, false]
    @wounds_face = ComboBox.new
    @wounds_face.id = 'wounds-face-resistance'
    %w[unknown yes no].each { |value| @wounds_face.items.add(t("ui.head_resistance.face.#{value}")) }
    @wounds_face.selection_model.select(0)
    @head_rounding_values = [nil] + Fatal::ArmorDamage::ROUNDING
    @head_rounding = ComboBox.new
    @head_rounding.id = 'wounds-head-rounding'
    @head_rounding_values.each { |value| @head_rounding.items.add(t("ui.armor_damage.rounding.#{value || 'unknown'}")) }
    @head_rounding.selection_model.select(0)
    save_magic = button(t('ui.attack_check.weapon_magic.save')) { apply_attack_weapon_magic }
    save_magic.id = 'wounds-weapon-magic-save'
    @wounds_limb_state = ComboBox.new
    %w[unknown attached dismembered].each { |value| @wounds_limb_state.items.add(t("ui.wounds.limb_state.#{value}")) }
    @wounds_limb_state.selection_model.select(0)
    @wounds_limb_state.id = 'wounds-limb-state'
    @wounds_damage = TextField.new
    @wounds_damage.id = 'wounds-damage'
    @wounds_part.id = 'wounds-part'
    @weapon_damage_edge_values = [nil, 'dull']
    @weapon_damage_edge = ComboBox.new
    @weapon_damage_edge.id = 'weapon-damage-edge'
    @weapon_damage_edge_values.each { |value| @weapon_damage_edge.items.add(t("ui.weapon_damage.edge.#{value || 'sharp'}")) }
    @weapon_damage_edge.selection_model.select(0)
    @weapon_damage_rounding_values = [nil] + Fatal::ArmorDamage::ROUNDING
    @weapon_damage_rounding = ComboBox.new
    @weapon_damage_rounding.id = 'weapon-damage-rounding'
    @weapon_damage_rounding_values.each { |value| @weapon_damage_rounding.items.add(t("ui.armor_damage.rounding.#{value || 'unknown'}")) }
    @weapon_damage_rounding.selection_model.select(0)
    @wounds_attack.set_on_action do |_event|
      index = selected_key(@wounds_attack, @wounds_attack_ids)
      rounding = index && current_character.fetch('attack_checks')[index]['weapon_damage_rounding']
      @weapon_damage_rounding.selection_model.select(@weapon_damage_rounding_values.index(rounding) || 0)
      edge = index && current_character.fetch('attack_checks')[index]['weapon_damage_edge']
      @weapon_damage_edge.selection_model.select(@weapon_damage_edge_values.index(edge) || 0)
    end
    roll_weapon = button(t('ui.weapon_damage.roll')) { roll_weapon_damage }
    roll_weapon.id = 'weapon-damage-roll'
    use_weapon = button(t('ui.weapon_damage.use')) { use_weapon_damage }
    use_weapon.id = 'weapon-damage-use'
    @weapon_damage_result = Label.new
    @weapon_damage_result.id = 'weapon-damage-result'
    @weapon_damage_result.wrap_text = true
    @armor_damage_raw = TextField.new
    @armor_damage_raw.id = 'armor-damage-raw'
    @armor_damage_stacking = ComboBox.new
    @armor_damage_stacking.id = 'armor-damage-stacking'
    @armor_damage_stacking_values = [nil] + Fatal::ArmorDamage::STACKING
    @armor_damage_stacking_values.each { |value| @armor_damage_stacking.items.add(t("ui.armor_damage.stacking.#{value || 'unknown'}")) }
    @armor_damage_stacking.selection_model.select(0)
    @armor_damage_rounding = ComboBox.new
    @armor_damage_rounding.id = 'armor-damage-rounding'
    @armor_damage_rounding_values = [nil] + Fatal::ArmorDamage::ROUNDING
    @armor_damage_rounding_values.each { |value| @armor_damage_rounding.items.add(t("ui.armor_damage.rounding.#{value || 'unknown'}")) }
    @armor_damage_rounding.selection_model.select(0)
    @armor_damage_result = Label.new
    @armor_damage_result.id = 'armor-damage-result'
    @armor_damage_result.wrap_text = true
    preview_damage = button(t('ui.armor_damage.preview')) { preview_armor_damage }
    preview_damage.id = 'armor-damage-preview'
    apply_damage = button(t('ui.armor_damage.apply')) { apply_armor_damage }
    apply_damage.id = 'armor-damage-apply'
    @healing_days = TextField.new
    @healing_days.id = 'healing-days'
    @healing_stabilized = CheckBox.new(t('ui.healing.stabilized'))
    @healing_stabilized.id = 'healing-stabilized'
    @healing_stabilized.wrap_text = true
    check_stabilization = button(t('ui.stabilization.roll')) { roll_stabilization }
    check_stabilization.id = 'stabilization-roll'
    @bleeding_order_values = [nil, 'before', 'after']
    @bleeding_order = ComboBox.new
    @bleeding_order.id = 'bleeding-order'
    @bleeding_order_values.each { |value| @bleeding_order.items.add(t("ui.stabilization.order.#{value || 'unset'}")) }
    @bleeding_order.selection_model.select(0)
    retry_stabilization_button = button(t('ui.stabilization.retry')) { retry_stabilization }
    retry_stabilization_button.id = 'stabilization-retry'
    undo_retry_button = button(t('ui.stabilization.undo_retry')) { undo_stabilization_retry }
    undo_retry_button.id = 'stabilization-undo-retry'
    bleed_button = button(t('ui.stabilization.roll_bleeding')) { roll_bleeding_interval }
    bleed_button.id = 'bleeding-interval-roll'
    undo_bleed_button = button(t('ui.stabilization.undo_bleeding')) { undo_bleeding_interval }
    undo_bleed_button.id = 'bleeding-interval-undo'
    undo_loss_button = button(t('ui.stabilization.undo_loss')) { undo_bleeding_loss }
    undo_loss_button.id = 'bleeding-loss-undo'
    undo_stabilization_button = button(t('ui.stabilization.undo')) { undo_stabilization }
    undo_stabilization_button.id = 'stabilization-undo'
    coma_button = button(t('ui.coma.open')) { open_coma }
    coma_button.id = 'coma-open'
    apply_button = button(t('ui.wounds.apply')) { apply_wounds }
    apply_button.id = 'wounds-apply'
    undo_button = button(t('ui.wounds.undo')) { undo_wound }
    undo_button.disable = current_character.fetch('wounds', []).empty?
    undo_button.id = 'wounds-undo'
    heal_button = button(t('ui.healing.apply')) { apply_natural_healing }
    heal_button.id = 'healing-apply'
    undo_heal = button(t('ui.healing.undo')) { undo_natural_healing }
    undo_heal.id = 'healing-undo'
    last_healing = character.fetch('natural_healing', []).last
    undo_heal.disable = !last_healing || last_healing['after_wounds'] != character.fetch('wounds', []).length
    content = VBox.new(10.0)
    content.padding = Insets.new(20)
    help = Label.new(t('ui.wounds.explanation'))
    help.wrap_text = true
    damage_help = Label.new(t('ui.armor_damage.help'))
    damage_help.wrap_text = true
    content.children.add_all(help, field(t('ui.wounds.attack'), @wounds_attack), field(t('ui.attack_check.weapon_magic.title'), @wounds_magic), save_magic, field(t('ui.head_resistance.face.title'), @wounds_face), field(t('ui.head_resistance.rounding'), @head_rounding), field(t('ui.wounds.part'), @wounds_part), field(t('ui.wounds.limb_state.title'), @wounds_limb_state), field(t('ui.wounds.damage'), @wounds_damage), apply_button, undo_button, field(t('ui.armor_integrity.attack'), @armor_ip_attack), field(t('ui.armor_integrity.item'), @armor_ip_item), field(t('ui.armor_integrity.damage'), @armor_ip_damage), apply_ip, undo_ip, field(t('ui.weapon_damage.edge.title'), @weapon_damage_edge), field(t('ui.weapon_damage.rounding'), @weapon_damage_rounding), roll_weapon, use_weapon, @weapon_damage_result, damage_help, field(t('ui.armor_damage.raw'), @armor_damage_raw), field(t('ui.armor_damage.stacking.title'), @armor_damage_stacking), field(t('ui.armor_damage.rounding.title'), @armor_damage_rounding), preview_damage, apply_damage, @armor_damage_result, check_stabilization, field(t('ui.stabilization.order.title'), @bleeding_order), retry_stabilization_button, undo_retry_button, bleed_button, undo_bleed_button, undo_loss_button, undo_stabilization_button, coma_button, field(t('ui.healing.days'), @healing_days), @healing_stabilized, heal_button, undo_heal)
    scroll = ScrollPane.new(content)
    scroll.fit_to_width = true
    @wounds_window.scene = Scene.new(scroll, 640, 610)
    @wounds_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_armor_integrity
    modal_action('errors.invalid_damage_calculation', require_character: true) do |character|
      @character = Fatal::ArmorIntegrity.apply(character, attack_index: selected_key(@armor_ip_attack, @armor_ip_attack_ids), item_index: selected_key(@armor_ip_item, @armor_ip_item_ids), damage: Integer(@armor_ip_damage.text.to_s, 10))
      show_character
      @wounds_window.close
    end
  end

  def undo_armor_integrity
    @character = Fatal::ArmorIntegrity.undo(current_character, attack_index: selected_key(@armor_ip_attack, @armor_ip_attack_ids))
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def apply_wounds
    modal_action('errors.invalid_wounds', require_character: true) do |character|
      damage = Integer(@wounds_damage.text.to_s, 10)
      index = selected_key(@wounds_attack, @wounds_attack_ids)
      @character = if index.nil?
                     Fatal::Wounds.apply(character, part: selected_key(@wounds_part, @wounds_parts), damage: damage, limb_state: selected_key(@wounds_limb_state, [nil, 'attached', 'dismembered']))
                   else
                     raise Fatal::Error.new('errors.invalid_wounds') unless @wounds_limb_state.selection_model.selected_index.zero?

                     Fatal::Wounds.apply_attack(character, index: index, damage: damage, **head_resistance_inputs)
                   end
      show_character
      @wounds_window.close
    end
  end

  def roll_weapon_damage
    index = selected_key(@wounds_attack, @wounds_attack_ids)
    @character = Fatal::AttackCheck.roll_weapon_damage(current_character, index: index)
    show_character
    use_weapon_damage
  rescue StandardError => e
    error(e)
  end

  def use_weapon_damage
    index = selected_key(@wounds_attack, @wounds_attack_ids)
    attack = current_character.fetch('attack_checks').fetch(index)
    profile, dice = attack.values_at('weapon_damage_profile', 'weapon_damage_dice')
    edge = selected_key(@weapon_damage_edge, @weapon_damage_edge_values)
    exact = Fatal::WeaponDamage.exact(profile, dice, edge: edge)
    raise Fatal::Error.new('errors.invalid_damage_calculation') unless exact

    rounding = selected_key(@weapon_damage_rounding, @weapon_damage_rounding_values)
    value = Fatal::WeaponDamage.rounded(profile, dice, rounding: rounding, edge: edge)
    @character = Fatal::AttackCheck.choose_weapon_damage_rounding(current_character, index: index, rounding: rounding, edge: edge)
    show_character
    @weapon_damage_result.text = t('ui.weapon_damage.result', dice: dice.join(', '), exact: "#{exact.numerator}/#{exact.denominator}", value: value || '?')
    @armor_damage_raw.text = value.to_s
  rescue StandardError => e
    error(e)
  end

  def armor_damage_inputs
    index = selected_key(@wounds_attack, @wounds_attack_ids)
    raise Fatal::Error.new('errors.invalid_damage_calculation') if index.nil?

    { index: index, damage: Integer(@armor_damage_raw.text.to_s, 10), stacking: selected_key(@armor_damage_stacking, @armor_damage_stacking_values), rounding: selected_key(@armor_damage_rounding, @armor_damage_rounding_values) }
  end

  def head_resistance_inputs
    { face_choice: selected_key(@wounds_face, @wounds_face_values), head_rounding: selected_key(@head_rounding, @head_rounding_values) }
  end

  def show_head_resistance(result, attack)
    return unless result.status == 'resolved' && result.rounded.positive?

    options = head_resistance_inputs
    Fatal::Wounds.validate_head_armor_order!(current_character, attack: attack, exact: result.exact, face_choice: options[:face_choice])
    final, trace = Fatal::Wounds.head_damage(current_character, attack: attack, damage: result.rounded, face_choice: options[:face_choice], rounding: options[:head_rounding])
    @armor_damage_result.text += "\n#{t('ui.head_resistance.preview', value: final)}" if trace
  end

  def show_armor_damage(result)
    exact = result.exact.nil? ? '?' : (result.exact.denominator == 1 ? result.exact.to_i : "#{result.exact.numerator}/#{result.exact.denominator}")
    status = result.status == 'resolved' && result.rounded.zero? ? 'zero' : result.status
    @armor_damage_result.text = t('ui.armor_damage.result', exact: exact, rounded: result.rounded.nil? ? '?' : result.rounded, status: t("ui.armor_damage.status.#{status}"))
  end

  def preview_armor_damage
    modal_action('errors.invalid_damage_calculation', require_character: true) do |character|
      inputs = armor_damage_inputs
      attack = character.fetch('attack_checks').fetch(inputs[:index])
      Fatal::Wounds.validate_weapon_damage!(character, attack)
      result = Fatal::ArmorDamage.calculate(attack: attack, damage: inputs[:damage], stacking: inputs[:stacking], rounding: inputs[:rounding])
      show_armor_damage(result)
      show_head_resistance(result, attack)
    end
  end

  def apply_attack_weapon_magic
    index = selected_key(@wounds_attack, @wounds_attack_ids)
    @character = Fatal::AttackCheck.choose_weapon_magic(current_character, index: index, choice: selected_key(@wounds_magic, @wounds_magic_values))
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def apply_armor_damage
    modal_action('errors.invalid_damage_calculation', require_character: true) do |character|
      inputs = armor_damage_inputs
      raise Fatal::Error.new('errors.invalid_wounds') unless @wounds_limb_state.selection_model.selected_index.zero?

      attack = character.fetch('attack_checks').fetch(inputs[:index])
      result = Fatal::ArmorDamage.calculate(attack: attack, damage: inputs[:damage], stacking: inputs[:stacking], rounding: inputs[:rounding])
      show_armor_damage(result)
      show_head_resistance(result, attack)
      next unless result.status == 'resolved' && result.rounded.positive?

      @character = Fatal::Wounds.apply_calculated_attack(character, **inputs, **head_resistance_inputs)
      show_character
      @wounds_window.close
    end
  end

  def undo_wound
    @character = Fatal::Wounds.undo_last(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def apply_natural_healing
    modal_action('errors.invalid_healing', require_character: true) do |character|
      @character = Fatal::Wounds.heal(character, days: Integer(@healing_days.text.to_s, 10), stabilized: @healing_stabilized.selected?)
      show_character
      @wounds_window.close
    end
  end

  def roll_stabilization
    @character = Fatal::Wounds.record_stabilization(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def undo_stabilization
    @character = Fatal::Wounds.undo_stabilization(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def retry_stabilization
    @character = Fatal::Wounds.retry_stabilization(current_character, bleeding_order: selected_key(@bleeding_order, @bleeding_order_values))
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def undo_stabilization_retry
    @character = Fatal::Wounds.undo_stabilization_retry(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_bleeding_interval
    @character = Fatal::Wounds.roll_bleeding_interval(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def undo_bleeding_interval
    @character = Fatal::Wounds.undo_bleeding_interval(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def undo_bleeding_loss
    @character = Fatal::Wounds.undo_bleeding_loss(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def open_coma
    entries = current_character.fetch('wounds', [])
    @coma_indexes = entries.each_index.select do |index|
      check = entries[index]['stabilization']
      check && check['dice'].sum == 3
    end
    raise Fatal::Error.new('errors.invalid_coma') if @coma_indexes.empty?

    @coma_window = Stage.new
    @coma_window.init_owner(@wounds_window)
    @coma_window.init_modality(Modality::WINDOW_MODAL)
    @coma_window.title = t('ui.coma.title')
    @coma_choice = ComboBox.new
    @coma_choice.id = 'coma-choice'
    @coma_indexes.each { |index| @coma_choice.items.add(t('ui.coma.entry', number: index + 1)) }
    @coma_choice.selection_model.select(0)
    @coma_result = Label.new
    @coma_result.id = 'coma-result'
    @coma_result.wrap_text = true
    preview = button(t('ui.coma.show')) { show_coma }
    preview.id = 'coma-show'
    roll = button(t('ui.coma.roll')) { roll_coma }
    roll.id = 'coma-roll'
    undo_button = button(t('ui.coma.undo')) { undo_coma }
    undo_button.id = 'coma-undo'
    content = VBox.new(10.0)
    content.padding = Insets.new(20)
    content.children.add_all(Label.new(t('ui.coma.help')), @coma_choice, preview, roll, undo_button, @coma_result)
    @coma_window.scene = Scene.new(content, 580, 280)
    @coma_window.show
  rescue StandardError => e
    error(e)
  end

  def show_coma
    index = selected_key(@coma_choice, @coma_indexes)
    result = Fatal::Wounds.coma_duration(current_character.fetch('wounds').fetch(index).fetch('stabilization'))
    @coma_result.text = if result
                          t('ui.coma.result', rolls: result['rolls'].join(', '), duration: result['duration'], unit: t("ui.coma.unit.#{result['unit']}"))
                        else
                          t('ui.coma.pending')
                        end
  rescue StandardError => e
    error(e)
  end

  def roll_coma
    @character = Fatal::Wounds.record_coma(current_character, index: selected_key(@coma_choice, @coma_indexes))
    show_character
    show_coma
  rescue StandardError => e
    error(e)
  end

  def undo_coma
    @character = Fatal::Wounds.undo_coma(current_character, index: selected_key(@coma_choice, @coma_indexes))
    show_character
    show_coma
  rescue StandardError => e
    error(e)
  end

  def undo_natural_healing
    @character = Fatal::Wounds.undo_healing(current_character)
    show_character
    @wounds_window.close
  rescue StandardError => e
    error(e)
  end

  def open_body_constructor
    character = current_character
    raise Fatal::Error.new('errors.invalid_body_choice') unless character['body'].is_a?(Hash)

    @body_constructor_window = Stage.new
    @body_constructor_window.init_owner(@stage)
    @body_constructor_window.init_modality(Modality::WINDOW_MODAL)
    @body_constructor_window.title = t('ui.body_constructor.title')
    @body_height_choice = TextField.new
    @body_height_choice.id = 'body-constructor-height'
    @body_height_choice.text = character.fetch('body_choices', {})['height_inches'].to_s
    @body_weight_choice = TextField.new
    @body_weight_choice.id = 'body-constructor-weight'
    @body_weight_choice.text = character.fetch('body_choices', {})['weight_pounds'].to_s
    help = Label.new(t('ui.body_constructor.help'))
    help.wrap_text = true
    save = button(t('ui.body_constructor.save')) { apply_body_constructor }
    save.id = 'body-constructor-save'
    close = button(t('ui.body_constructor.close')) { @body_constructor_window.close }
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.body_constructor.height'), @body_height_choice), field(t('ui.body_constructor.weight'), @body_weight_choice), save)
    if !character.key?('body_rolls') && !character.key?('body_foot_roll')
      backfill = button(t('ui.body_constructor.roll_foot')) { roll_missing_body_foot }
      backfill.id = 'body-constructor-roll-foot'
      root.children.add(backfill)
    end
    if Fatal::AnakimTraits.missing_natural_weapons?(character)
      natural_roll = button(t('ui.body_constructor.roll_anakim_natural_weapons')) { roll_missing_anakim_natural_weapons }
      natural_roll.id = 'anakim-natural-weapons-roll'
      root.children.add(natural_roll)
    end
    if character['version'] >= 11
      category = Fatal::Age.category(character.fetch('age'), race: character.fetch('race'))
      natural = Fatal::Appearance.hair_type(character.fetch('hair_details'), race: character.fetch('race'), gender: character.fetch('gender'), category: category)
      root.children.add(button(t('ui.hair_resolution.title')) { open_hair_resolution }) unless natural
    end
    root.children.add(close)
    @body_constructor_window.scene = Scene.new(root, 650, 310)
    @body_constructor_window.show
  rescue StandardError => e
    error(e)
  end

  def open_hair_resolution
    character = current_character
    @hair_resolution_window = Stage.new
    owner = @body_constructor_window&.showing? ? @body_constructor_window : @stage
    @hair_resolution_window.init_owner(owner)
    @hair_resolution_window.init_modality(Modality::WINDOW_MODAL)
    @hair_resolution_window.title = t('ui.hair_resolution.title')
    @hair_resolution_ids = Fatal::Appearance::TYPES.map { |row| row[1] }
    @hair_resolution_choice = ComboBox.new
    @hair_resolution_choice.id = 'hair-resolution-choice'
    @hair_resolution_ids.each { |id| @hair_resolution_choice.items.add(t("appearance.type.#{id}")) }
    @hair_resolution_choice.selection_model.select(@hair_resolution_ids.index(character['hair_type_choice']) || 0)
    help = Label.new(t('ui.hair_resolution.help'))
    help.wrap_text = true
    save = button(t('ui.hair_resolution.apply')) { apply_hair_resolution }
    save.id = 'hair-resolution-apply'
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, @hair_resolution_choice, save)
    @hair_resolution_window.scene = Scene.new(root, 650, 220)
    @hair_resolution_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_hair_resolution
    choice = selected_key(@hair_resolution_choice, @hair_resolution_ids)
    @character = Fatal::Appearance.choose_hair_type(current_character, choice)
    show_character
    @hair_resolution_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_natural_weapons
    height_text = @body_height_choice.text.to_s
    weight_text = @body_weight_choice.text.to_s
    @character = Fatal::AnakimTraits.roll_missing_natural_weapons(current_character)
    show_character
    @body_constructor_window.close
    open_body_constructor
    @body_height_choice.text = height_text
    @body_weight_choice.text = weight_text
  rescue StandardError => e
    error(e)
  end

  def roll_missing_body_foot
    height_text = @body_height_choice.text.to_s
    weight_text = @body_weight_choice.text.to_s
    @character = Fatal::Body.roll_missing_foot(current_character)
    show_character
    @body_constructor_window.close
    open_body_constructor
    @body_height_choice.text = height_text
    @body_weight_choice.text = weight_text
  rescue StandardError => e
    error(e)
  end

  def apply_body_constructor
    modal_action('errors.invalid_body_choice', require_character: true) do |character|
      height_text = @body_height_choice.text.to_s.strip
      weight_text = @body_weight_choice.text.to_s.strip
      height = height_text.empty? ? nil : Integer(height_text, 10)
      weight = weight_text.empty? ? nil : Integer(weight_text, 10)
      @character = Fatal::Body.choose_measurements(character, height_inches: height, weight_pounds: weight)
      show_character
      @body_constructor_window.close
    end
  end

  def open_ability_constructor
    @ability_session = Fatal::Builder::CharacterSession.new(current_character, mode: :constructor)
    @ability_constructor_window = Stage.new
    @ability_constructor_window.init_owner(@stage)
    @ability_constructor_window.init_modality(Modality::WINDOW_MODAL)
    @ability_constructor_window.title = t('ui.ability_constructor.title')
    @constructor_pairs = Fatal::Rules::ABILITIES.flat_map { |group, names| names.map { |name| [group, name] } }
    @constructor_choice = ComboBox.new
    @constructor_choice.id = 'ability-constructor-choice'
    @constructor_pairs.each { |group, name| @constructor_choice.items.add("#{display(group)}: #{display(name)}") }
    @constructor_value = TextField.new
    @constructor_value.id = 'ability-constructor-value'
    @constructor_choice.set_on_action { refresh_ability_constructor }
    @constructor_choice.selection_model.select(0)
    apply = button(t('ui.ability_constructor.apply')) { apply_ability_constructor }
    apply.id = 'ability-constructor-apply'
    @constructor_undo = button(t('ui.ability_constructor.undo')) { undo_ability_constructor }
    @constructor_undo.id = 'ability-constructor-undo'
    @constructor_redo = button(t('ui.ability_constructor.redo')) { redo_ability_constructor }
    @constructor_redo.id = 'ability-constructor-redo'
    refresh_ability_constructor
    help = Label.new(t('ui.ability_constructor.help'))
    help.wrap_text = true
    close = button(t('ui.ability_constructor.close')) { @ability_constructor_window.close }
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, field(t('ui.ability_constructor.select'), @constructor_choice), field(t('ui.ability_constructor.value'), @constructor_value), apply, @constructor_undo, @constructor_redo, close)
    if Fatal::AnakimTraits.missing_appearance?(current_character)
      roll_appearance = button(t('ui.ability_constructor.roll_anakim_appearance')) { roll_missing_anakim_appearance }
      roll_appearance.id = 'anakim-appearance-roll'
      root.children.add(roll_appearance)
    end
    if Fatal::AnakimTraits.missing_wisdom?(current_character)
      roll_wisdom = button(t('ui.ability_constructor.roll_anakim_wisdom')) { roll_missing_anakim_wisdom }
      roll_wisdom.id = 'anakim-wisdom-roll'
      root.children.add(roll_wisdom)
    end
    if Fatal::AnakimTraits.missing_eyes?(current_character)
      roll_eyes = button(t('ui.ability_constructor.roll_anakim_eyes')) { roll_missing_anakim_eyes }
      roll_eyes.id = 'anakim-eyes-roll'
      root.children.add(roll_eyes)
    end
    if Fatal::AnakimTraits.missing_misc?(current_character)
      roll_misc = button(t('ui.ability_constructor.roll_anakim_misc')) { roll_missing_anakim_misc }
      roll_misc.id = 'anakim-misc-roll'
      root.children.add(roll_misc)
    end
    @ability_constructor_window.scene = Scene.new(root, 620, 370)
    @ability_constructor_window.show
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_appearance
    @character = Fatal::AnakimTraits.roll_missing_appearance(current_character)
    show_character
    @ability_constructor_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_wisdom
    @character = Fatal::AnakimTraits.roll_missing_wisdom(current_character)
    show_character
    @ability_constructor_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_eyes
    @character = Fatal::AnakimTraits.roll_missing_eyes(current_character)
    show_character
    @ability_constructor_window.close
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_misc
    @character = Fatal::AnakimTraits.roll_missing_misc(current_character)
    show_character
    @ability_constructor_window.close
  rescue StandardError => e
    error(e)
  end

  def refresh_ability_constructor
    pair = selected_key(@constructor_choice, @constructor_pairs)
    @constructor_value.text = @ability_session.character.abilities.base_scores.fetch(pair[0]).fetch(pair[1]).to_s if pair
    @constructor_undo.disable = !@ability_session.can_undo? if @constructor_undo
    @constructor_redo.disable = !@ability_session.can_redo? if @constructor_redo
  end

  def apply_ability_constructor
    modal_action('errors.invalid_abilities') do |_char|
      group, ability = selected_key(@constructor_choice, @constructor_pairs)
      @ability_session.override_subability(group, ability, Integer(@constructor_value.text.to_s, 10))
      @character = @ability_session.to_h
      show_character
      refresh_ability_constructor
    end
  end

  def undo_ability_constructor
    @ability_session.undo
    @character = @ability_session.to_h
    show_character
    refresh_ability_constructor
  rescue StandardError => e
    error(e)
  end

  def redo_ability_constructor
    @ability_session.redo
    @character = @ability_session.to_h
    show_character
    refresh_ability_constructor
  rescue StandardError => e
    error(e)
  end

  def open_creation_tasks
    @creation_decisions = Fatal::Rules.domain_for(current_character, validate: true).pending_decisions
    @creation_window = Stage.new
    @creation_window.init_owner(@stage)
    @creation_window.init_modality(Modality::WINDOW_MODAL)
    @creation_window.title = t('ui.creation.title')
    @creation_choice = ComboBox.new
    @creation_choice.id = 'creation-task-choice'
    @creation_decisions.each { |decision| @creation_choice.items.add(Fatal::Builder::DecisionGuide.label(decision, locale: @locale)) }
    @creation_choice.selection_model.select(0) unless @creation_decisions.empty?
    description = Label.new(@creation_decisions.empty? ? t('ui.creation.empty') : t('ui.creation.help'))
    description.wrap_text = true
    open = button(t('ui.creation.open')) { open_creation_task }
    open.id = 'creation-task-open'
    update_open = -> { open.disable = !(selected_key(@creation_choice, @creation_decisions) && Fatal::Builder::DecisionGuide.route(selected_key(@creation_choice, @creation_decisions))[1]) }
    @creation_choice.set_on_action { update_open.call }
    update_open.call
    close = button(t('ui.creation.close')) { @creation_window.close }
    root = VBox.new(10.0)
    root.padding = Insets.new(20)
    root.children.add_all(description, @creation_choice, open, close)
    @creation_window.scene = Scene.new(root, 700, 230)
    @creation_window.show
  rescue StandardError => e
    error(e)
  end

  def open_creation_task
    decision = selected_key(@creation_choice, @creation_decisions)
    return unless decision

    _, action = Fatal::Builder::DecisionGuide.route(decision)
    return unless action

    @creation_window.close
    send(action)
  rescue StandardError => e
    error(e)
  end

  def open_character_details
    values = current_character.fetch('character_details', {})
    @details_window = Stage.new
    @details_window.init_owner(@stage)
    @details_window.init_modality(Modality::WINDOW_MODAL)
    @details_window.title = t('ui.character_details.title')
    @details_fields = {}
    root = VBox.new(8.0)
    root.padding = Insets.new(20)
    Fatal::CharacterDetails::LIMITS.each_key do |key|
      input = key == 'notes' ? TextArea.new : TextField.new
      input.id = "character-details-#{key.tr('_', '-')}"
      input.text = values.fetch(key, '')
      @details_fields[key] = input
      root.children.add(field(t("ui.character_details.#{key}"), input))
    end
    save = button(t('ui.character_details.save')) { apply_character_details }
    save.id = 'character-details-save'
    root.children.add(save)
    @details_window.scene = Scene.new(root, 600, 500)
    @details_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_character_details
    values = @details_fields.transform_values { |input| input.text.to_s }
    @character = Fatal::CharacterDetails.update(current_character, values)
    show_character
    @details_window.close
  rescue StandardError => e
    error(e)
  end

  def open_inventory
    character = current_character
    @inventory_window = Stage.new
    @inventory_window.init_owner(@stage)
    @inventory_window.init_modality(Modality::WINDOW_MODAL)
    @inventory_window.title = t('ui.inventory.title')
    @inventory_field = TextArea.new
    @inventory_field.text = (character['inventory'] || []).map do |item|
      values = [Fatal::Inventory.display_name(item, locale: @locale), item['quantity'], item['weight']]
      values << item['price_sp'] if item.key?('price_sp') || item.key?('purchased') || item.key?('equipped')
      values << (item.key?('purchased') ? (item['purchased'] ? 1 : 0) : '') if item.key?('purchased') || item.key?('equipped')
      values << (item['equipped'] ? 1 : 0) if item.key?('equipped')
      values << t("ui.inventory.side.#{item['equipped_side']}") if item.key?('equipped_side')
      if item.key?('shield_target')
        values << armor_zone_name(item['shield_target'], locale: @locale)
        values << t("ui.inventory.shield_mode.#{item['shield_mode']}")
      end
      values << "ip_loss=#{item['integrity_damage']}" if item.key?('integrity_damage')
      values.join(' | ')
    end.join("\n")
    @equipment_ids = Fatal::Inventory.catalog.keys.sort_by { |id| t("equipment.#{id}") }
    @equipment_choice = ComboBox.new
    @equipment_ids.each { |id| @equipment_choice.items.add(t("equipment.#{id}")) }
    @equipment_choice.selection_model.select(0)
    add_item = button(t('ui.inventory.add_catalog')) { add_catalog_item }
    catalog_controls = HBox.new(8.0)
    catalog_controls.children.add_all(@equipment_choice, add_item)
    help = Label.new(t('ui.inventory.help'))
    help.wrap_text = true
    save = button(t('ui.carried_weight.save'), primary: true) { apply_inventory }
    save.id = 'inventory-save'
    close = button(t('ui.skills.close')) { @inventory_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(save, close)
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, catalog_controls, @inventory_field, controls)
    VBox.set_vgrow(@inventory_field, Priority::ALWAYS)
    @inventory_window.scene = Scene.new(root, 650, 430)
    @inventory_window.show
  rescue StandardError => e
    error(e)
  end

  def add_catalog_item
    id = selected_key(@equipment_choice, @equipment_ids)
    return unless id

    character = current_character
    item = Fatal::Inventory.catalog.fetch(id)
    weight = Fatal::Armor.catalog.key?(id) ? Fatal::Armor.weight_for(id, race: character['race']).to_f : item.fetch('weight')
    price = item.fetch('price_sp')
    prefix = @inventory_field.text.empty? || @inventory_field.text.end_with?("\n") ? '' : "\n"
    @inventory_field.append_text("#{prefix}#{t("equipment.#{id}")} | 1 | #{weight} | #{price}")
  end

  def apply_inventory
    modal_action('errors.invalid_inventory', require_character: true) do |character|
      items = @inventory_field.text.lines.reject { |line| line.strip.empty? }.map do |line|
        parts = line.strip.split('|', -1).map(&:strip)
        integrity = parts.last.start_with?('ip_loss=') ? Integer(parts.pop.delete_prefix('ip_loss='), 10) : nil
        raise ArgumentError unless (3..7).cover?(parts.length) || parts.length == 9

        item = { 'name' => parts[0], 'quantity' => Integer(parts[1], 10), 'weight' => Float(parts[2].tr(',', '.')) }
        item['integrity_damage'] = integrity unless integrity.nil?
        item['price_sp'] = Float(parts[3].tr(',', '.')) if parts.length >= 4 && !parts[3].empty?
        catalog_id = Fatal::Inventory.identify(item['name'], locale: @locale)
        item['catalog_id'] = catalog_id if catalog_id
        if parts.length >= 5 && !parts[4].empty?
          raise ArgumentError unless %w[0 1].include?(parts[4])

          item['purchased'] = parts[4] == '1'
        end
        if parts.length >= 6
          raise ArgumentError unless %w[0 1].include?(parts[5])

          item['equipped'] = parts[5] == '1'
        end
        if parts.length >= 7
          side = %w[left right both].find do |id|
            ([id] + Fatal::I18n.locales.map { |locale| Fatal::I18n.t(locale, "ui.inventory.side.#{id}") }).any? { |label| label.casecmp?(parts[6]) }
          end
          raise ArgumentError unless side

          item['equipped_side'] = side
        end
        if parts.length == 9
          zones = %w[head face] + Fatal::Vitality::PARTS
          target = zones.find do |zone|
            ([zone] + Fatal::I18n.locales.map { |locale| armor_zone_name(zone, locale: locale) }).any? { |label| label.casecmp?(parts[7]) }
          end
          mode = %w[additional replace].find do |id|
            ([id] + Fatal::I18n.locales.map { |locale| Fatal::I18n.t(locale, "ui.inventory.shield_mode.#{id}") }).any? { |label| label.casecmp?(parts[8]) }
          end
          raise ArgumentError unless target && mode

          item['shield_target'] = target
          item['shield_mode'] = mode
        end
        item
      end
      @character = Fatal::Inventory.replace(character, items)
      show_character
      @inventory_window.close
    end
  end

  def open_carried_weight
    character = current_character
    @load_window = Stage.new
    @load_window.init_owner(@stage)
    @load_window.init_modality(Modality::WINDOW_MODAL)
    @load_window.title = t('ui.actions.carried_weight')
    @load_field = TextField.new
    @load_field.text = character['carried_weight'].to_s
    save = button(t('ui.carried_weight.save'), primary: true) { apply_carried_weight }
    close = button(t('ui.skills.close')) { @load_window.close }
    controls = HBox.new(8.0)
    controls.children.add_all(save, close)
    help = Label.new(t('ui.carried_weight.help'))
    help.wrap_text = true
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    root.children.add_all(help, @load_field, controls)
    @load_window.scene = Scene.new(root, 550, 230)
    @load_window.show
  rescue StandardError => e
    error(e)
  end

  def apply_carried_weight
    modal_action('errors.invalid_carried_weight', require_character: true) do |character|
      input = @load_field.text.to_s.strip.tr(',', '.')
      weight = input.empty? ? nil : Float(input)
      updated = character.merge('carried_weight' => weight)
      Fatal::Rules.validate!(updated)
      @character = updated
      show_character
      @load_window.close
    end
  end

  def open_skills
    character = current_character
    raise Fatal::Error.new('errors.skill_history_required') if character['version'] < 5

    @skill_window = Stage.new
    @skill_window.init_owner(@stage)
    @skill_window.init_modality(Modality::WINDOW_MODAL)
    @skill_window.title = t('ui.skills.title')
    @skill_years = (1..character['age']['years']).to_a
    @skill_year = ComboBox.new
    @skill_years.each { |year| @skill_year.items.add(year.to_s) }
    @skill_ids = Fatal::SkillDefinition.catalog.keys.sort_by { |id| t("skills.#{id}") }
    category = Fatal::Age.category(character['age'], race: character['race'])
    if character['age']['years'] < 18 || %w[infant child puberty].include?(category)
      @skill_ids -= Fatal::SkillLedger::ADULT_SKILLS
    end
    @skill_choice = ComboBox.new
    @skill_ids.each { |id| @skill_choice.items.add(t("skills.#{id}")) }
    @skill_specialty = TextField.new
    @skill_specialty.prompt_text = t('ui.skills.specialization_prompt')
    @skill_points = TextField.new
    @skill_points.prompt_text = t('ui.skills.points_prompt')
    @skill_points.text = '0'
    @skill_bonus_field = TextField.new
    @skill_bonus_field.id = 'skill-occupation-bonus'
    @skill_practice_choice = ComboBox.new
    @skill_practice_choice.id = 'skill-previous-practice'
    @skill_practice_keys = [nil, true, false]
    %w[unknown yes no].each { |key| @skill_practice_choice.items.add(t("ui.skills.previous_practice.#{key}")) }
    @skill_practice_choice.selection_model.select(0)
    @quota_rounding_keys = [nil] + Fatal::SkillLedger::QUOTA_ROUNDING
    @quota_rounding_choice = ComboBox.new
    @quota_rounding_choice.id = 'skill-quota-rounding'
    @quota_rounding_keys.each { |key| @quota_rounding_choice.items.add(t("ui.skills.quota_rounding.#{key || 'unknown'}")) }
    @quota_rounding_choice.selection_model.select(@quota_rounding_keys.index(character['occupation_quota_rounding']) || 0)
    @silence_rule_keys = [nil] + Fatal::SkillDefinition::SILENCE_RULES
    @silence_rule_choice = ComboBox.new
    @silence_rule_choice.id = 'skill-silence-rule'
    @silence_rule_keys.each { |key| @silence_rule_choice.items.add(t("ui.skills.silence_rule.#{key || 'unknown'}")) }
    @silence_rule_choice.selection_model.select(@silence_rule_keys.index(character['silence_rule']) || 0)
    @skill_learning_variant = ComboBox.new
    @skill_learning_attempts = TextField.new
    @skill_learning_attempts.text = '0'
    @skill_secondary_attempts = TextField.new
    @skill_secondary_attempts.text = '0'
    @skill_learning_help = Label.new
    @skill_learning_help.wrap_text = true
    @skill_remaining = Label.new
    @skill_remaining.wrap_text = true
    @skill_entries = TextArea.new
    @skill_entries.editable = false
    @skill_entries.wrap_text = true
    @skill_entries.pref_row_count = 6
    @skill_editor_status = Label.new
    @skill_editor_status.wrap_text = true

    choices = HBox.new(10.0)
    choices.children.add_all(field(t('ui.skills.year'), @skill_year), field(t('ui.skills.skill'), @skill_choice))
    HBox.set_hgrow(choices.children[1], Priority::ALWAYS)
    allocation = HBox.new(10.0)
    allocation.children.add_all(field(t('ui.skills.specialization'), @skill_specialty), field(t('ui.skills.points'), @skill_points), field(t('ui.skills.occupation_bonus_label'), @skill_bonus_field))
    HBox.set_hgrow(allocation.children[0], Priority::ALWAYS)
    learning = HBox.new(10.0)
    learning.children.add_all(field(t('ui.skills.learning_variant'), @skill_learning_variant), field(t('ui.skills.learning_attempts'), @skill_learning_attempts), field(t('ui.skills.secondary_attempts'), @skill_secondary_attempts))
    @skill_learning_apply = button(t('ui.skills.learning_apply')) { apply_skill_learning }
    @skill_apply = button(t('ui.skills.apply'), primary: true) { apply_skill_allocation }
    @skill_practice_apply = button(t('ui.skills.previous_practice_save')) { apply_skill_practice }
    @skill_practice_apply.id = 'skill-previous-practice-save'
    @skill_bonus_apply = button(t('ui.skills.occupation_bonus_save')) { apply_skill_bonus }
    @skill_bonus_apply.id = 'skill-occupation-bonus-save'
    @quota_rounding_apply = button(t('ui.skills.quota_rounding_save')) { apply_quota_rounding }
    @quota_rounding_apply.id = 'skill-quota-rounding-save'
    @quota_rounding_apply.disable = character['version'] < 8
    @quota_roll_button = button(t('ui.skills.roll_missing_quotas')) { roll_missing_occupation_quotas }
    @quota_roll_button.disable = character['version'] < 8 || (character['occupation_percent_rolls'] || []).length >= character['age']['years']
    sense_roll_button = button(t('ui.skills.roll_missing_senses')) { roll_missing_senses }
    sense_roll_button.id = 'skill-senses-roll'
    sense_roll_button.disable = character.key?('sense_rolls')
    silence_rule_apply = button(t('ui.skills.silence_rule_save')) { apply_silence_rule }
    silence_rule_apply.id = 'skill-silence-rule-save'
    close = button(t('ui.skills.close')) { @skill_window.close }
    controls = FlowPane.new(8.0, 8.0)
    controls.children.add_all(@skill_apply, @skill_learning_apply, @skill_practice_apply, @skill_bonus_apply, @quota_rounding_apply, @quota_roll_button, sense_roll_button, silence_rule_apply, close)
    if Fatal::AnakimTraits.missing_skill_traits?(character)
      @anakim_skill_roll = button(t('ui.skills.roll_anakim_skill_traits')) { roll_missing_anakim_skill_traits }
      @anakim_skill_roll.id = 'anakim-skill-traits-roll'
      controls.children.add(@anakim_skill_roll)
    end
    if Fatal::AnakimTraits.missing_social?(character)
      @anakim_social_roll = button(t('ui.skills.roll_anakim_skill_traits')) { roll_missing_anakim_social }
      @anakim_social_roll.id = 'anakim-social-traits-roll'
      controls.children.add(@anakim_social_roll)
    end
    help = Label.new(t('ui.skills.help'))
    help.wrap_text = true
    help.min_height = javafx.scene.layout.Region::USE_PREF_SIZE
    root = VBox.new(12.0)
    root.padding = Insets.new(20)
    prior_and_rounding = HBox.new(10.0)
    prior_and_rounding.alignment = javafx.geometry.Pos::BOTTOM_LEFT
    [
      field(t('ui.skills.previous_practice_label'), @skill_practice_choice),
      field(t('ui.skills.quota_rounding_label'), @quota_rounding_choice),
      field(t('ui.skills.silence_rule_label'), @silence_rule_choice)
    ].each do |col|
      HBox.set_hgrow(col, Priority::ALWAYS)
      col.max_width = Float::INFINITY
      col.max_height = javafx.scene.layout.Region::USE_PREF_SIZE
      prior_and_rounding.children.add(col)
    end
    root.children.add_all(help, choices, allocation, prior_and_rounding, learning, @skill_learning_help, @skill_remaining, @skill_entries, controls, @skill_editor_status)
    if Fatal::OccupationSkills.occupation_id(character) == 'courtesan'
      music_help = Label.new(t('ui.skills.courtesan_music_help'))
      music_help.wrap_text = true
      music_help.min_height = javafx.scene.layout.Region::USE_PREF_SIZE
      root.children.add(1, music_help)
    end
    if Fatal::OccupationSkills.occupation_id(character) == 'schoolmaster'
      subject_help = Label.new(t('ui.skills.schoolmaster_subject_help'))
      subject_help.wrap_text = true
      subject_help.min_height = javafx.scene.layout.Region::USE_PREF_SIZE
      root.children.add(1, subject_help)
    end
    VBox.set_vgrow(@skill_entries, Priority::ALWAYS)
    @skill_window.scene = Scene.new(root, 800, 680)
    @skill_window.min_width = 600
    @skill_window.min_height = 480
    @skill_year.set_on_action { refresh_skill_editor }
    @skill_choice.set_on_action { refresh_skill_learning; refresh_skill_editor }
    @skill_specialty.text_property.add_listener { |_observable, _old, _new| refresh_skill_learning; refresh_skill_practice; refresh_skill_bonus }
    @skill_year.selection_model.select(0) unless @skill_years.empty?
    @skill_choice.selection_model.select(0) unless @skill_ids.empty?
    @skill_apply.disable = @skill_years.empty?
    refresh_skill_editor
    @skill_window.show
  rescue StandardError => e
    error(e)
  end

  def refresh_skill_editor
    year = selected_key(@skill_year, @skill_years)
    id = selected_key(@skill_choice, @skill_ids)
    specialized = id && Fatal::SkillLedger.specialized?(id)
    @skill_specialty.disable = !specialized
    @skill_specialty.clear unless specialized
    refresh_skill_practice
    refresh_skill_bonus
    unless year
      @skill_remaining.text = t('ui.skills.no_years')
      @skill_entries.text = ''
      return
    end

    entries = @character['version'] >= 6 ? @character['skill_allocations'].select { |entry| entry['year'] == year } : []
    _, divisor = Fatal::SkillPoints.rule_for(race: @character['race'], age: @character['age'], year: year)
    total = Fatal::SkillPoints.points(@character['skill_point_rolls'][year - 1], divisor)
    spent = entries.sum { |entry| entry['points'] }
    @skill_remaining.text = t('ui.skills.remaining', year: year, spent: spent, total: total)
    if @character['version'] >= 8 && (quota = Fatal::SkillLedger.occupation_quota(@character, year))
      if quota['status'] == 'missing_roll'
        @skill_remaining.text += "\n#{t('ui.skills.quota_missing')}"
      else
        required = quota['required'] || "#{quota['min_required']}-#{quota['max_required']}"
        @skill_remaining.text += "\n#{t('ui.skills.quota', percent: quota['percent'], required: required, known: quota['known'], uncertain: quota['uncertain'], status: t("ui.skills.quota_status.#{quota['status']}"))}"
      end
    end
    if @character['version'] >= 8 && Fatal::SkillLedger.early_occupation_allocations(@character).any? { |entry| entry['year'] == year }
      @skill_remaining.text += "\n#{t('ui.skills.early_occupation_warning')}"
    end
    if (overflow = Fatal::SkillLedger.unpracticed_occupation_overflow(@character, year))
      @skill_remaining.text += "\n#{t('ui.skills.practice_overflow', points: overflow['points'], required: overflow['required'], overflow: overflow['overflow'])}"
    end
    @skill_entries.text = if entries.empty?
                            t('ui.skills.empty')
                          else
                            entries.map do |entry|
                              label = t("skills.#{entry['skill_id']}")
                              label = "#{label} (#{entry['specialization']})" if entry['specialization']
                              t('ui.skills.entry', name: label, points: entry['points'])
                            end.join("\n")
                          end
  end

  def refresh_skill_practice
    year = selected_key(@skill_year, @skill_years)
    id = selected_key(@skill_choice, @skill_ids)
    available = year && year > 1 && id
    @skill_practice_choice.disable = !available
    @skill_practice_apply.disable = !available
    name = @skill_specialty.text.to_s.strip
    record = available && Fatal::SkillLedger.practice_for(@character, year: year - 1, id: id, specialization: name.empty? ? nil : name)
    @skill_practice_choice.selection_model.select(record ? @skill_practice_keys.index(record['practiced']) : 0)
  end

  def refresh_skill_bonus
    id = selected_key(@skill_choice, @skill_ids)
    name = @skill_specialty.text.to_s.strip
    name = nil if name.empty?
    occupation = Fatal::OccupationSkills.occupation_id(@character)
    applicable = Fatal::OccupationSkills.bonus_ruling_key(occupation, id, name)
    @skill_bonus_field.disable = !applicable
    @skill_bonus_apply.disable = !applicable
    value = applicable && Fatal::OccupationSkills.bonus_ruling_for(@character, id, name)
    @skill_bonus_field.text = value.nil? || value == false ? '' : value.to_s
  end

  def apply_skill_bonus
    id = selected_key(@skill_choice, @skill_ids)
    name = @skill_specialty.text.to_s.strip
    name = nil if name.empty?
    value = @skill_bonus_field.text.to_s.strip
    @character = Fatal::OccupationSkills.choose_bonus_ruling(current_character, id: id, specialization: name, bonus: value.empty? ? nil : Integer(value, 10))
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_occupation')
  end

  def apply_skill_practice
    year = selected_key(@skill_year, @skill_years)
    id = selected_key(@skill_choice, @skill_ids)
    practiced = selected_key(@skill_practice_choice, @skill_practice_keys)
    @character = Fatal::SkillLedger.set_practice(current_character, year: year - 1, id: id, specialization: @skill_specialty.text, practiced: practiced)
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_skill_allocation')
  end

  def apply_quota_rounding
    @character = Fatal::SkillLedger.choose_quota_rounding(current_character, selected_key(@quota_rounding_choice, @quota_rounding_keys))
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_skill_allocation')
  end

  def apply_silence_rule
    @character = Fatal::SkillLedger.set_silence_rule(current_character, selected_key(@silence_rule_choice, @silence_rule_keys))
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_skill_learning')
  end

  def refresh_skill_learning
    id = selected_key(@skill_choice, @skill_ids)
    return unless id

    definition = Fatal::SkillDefinition.catalog.fetch(id)
    @skill_learning_help.text = t("ui.skills.practice_units.#{definition.learning_practice_unit || 'unknown'}")
    @skill_secondary_attempts.disable = definition.curve_decrease_secondary.zero? && definition.practice_secondary_bonus.zero?
    @skill_learning_variants = definition.learning_variants
    @skill_learning_variant.items.clear
    @skill_learning_variant.items.add(t('ui.skills.learning_unspecified'))
    @skill_learning_variants.each { |variant| @skill_learning_variant.items.add(t("ui.skills.learning_variants.#{variant}")) }
    name = @skill_specialty.text.to_s.strip
    stored = Fatal::SkillLedger.learning_for(@character, id: id, specialization: name.empty? ? nil : name)
    index = stored && @skill_learning_variants.index(stored['variant'])
    @skill_learning_variant.selection_model.select(index ? index + 1 : 0)
    @skill_learning_attempts.text = (stored ? stored['attempts'] : 0).to_s
    @skill_secondary_attempts.text = (stored ? stored.fetch('secondary_attempts', 0) : 0).to_s
  end

  def apply_skill_learning
    id = selected_key(@skill_choice, @skill_ids)
    index = @skill_learning_variant.selection_model.selected_index
    variant = index.positive? ? @skill_learning_variants[index - 1] : nil
    @character = Fatal::SkillLedger.set_learning(current_character, id: id, specialization: @skill_specialty.text, variant: variant, attempts: Integer(@skill_learning_attempts.text, 10), secondary_attempts: Integer(@skill_secondary_attempts.text, 10))
    show_character
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_skill_learning')
  end

  def apply_skill_allocation
    year = selected_key(@skill_year, @skill_years)
    id = selected_key(@skill_choice, @skill_ids)
    points = Integer(@skill_points.text, 10)
    @character = Fatal::SkillLedger.replace(current_character, year: year, skill_id: id, specialization: @skill_specialty.text, points: points)
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.updated')
  rescue ArgumentError => e
    @skill_editor_status.text = t(e.is_a?(Fatal::Error) ? e.key : 'errors.invalid_skill_allocation')
  end

  def roll_missing_occupation_quotas
    @character = Fatal::SkillLedger.roll_missing_occupation_percentages(current_character)
    @quota_roll_button.disable = true
    show_character
    refresh_skill_editor
    @skill_editor_status.text = t('ui.skills.quotas_generated')
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_skill_traits
    @character = Fatal::AnakimTraits.roll_missing_skill_traits(current_character)
    show_character
    @anakim_skill_roll.disable = !Fatal::AnakimTraits.missing_skill_traits?(@character)
    @skill_editor_status.text = t('ui.skills.updated')
  rescue StandardError => e
    error(e)
  end

  def roll_missing_anakim_social
    @character = Fatal::AnakimTraits.roll_missing_social(current_character)
    show_character
    @anakim_social_roll.disable = !Fatal::AnakimTraits.missing_social?(@character)
    @skill_editor_status.text = t('ui.skills.updated')
  rescue StandardError => e
    error(e)
  end

  def roll_missing_senses
    @character = Fatal::Senses.roll_missing(current_character)
    show_character
    @skill_window.close
    open_skills
  rescue StandardError => e
    error(e)
  end

  def current_character
    raise Fatal::Error.new('errors.need_character') unless @character

    @character = @character.merge('name' => @name.text.to_s.strip)
    @character
  end

  def choose_file(title, description, pattern, save:)
    chooser = FileChooser.new
    chooser.title = title
    chooser.extension_filters.add(FileChooser::ExtensionFilter.new(description, pattern))
    save ? chooser.show_save_dialog(@stage) : chooser.show_open_dialog(@stage)
  end

  def open_character
    file = choose_file(t('ui.dialogs.open'), t('ui.dialogs.json_file'), '*.json', save: false)
    return unless file

    loaded = Fatal::Sheet.read(file.path)
    @character = loaded
    @name.text = loaded['name']
    @race.selection_model.select(@race_keys.index(loaded['race']))
    @gender.selection_model.select(@gender_keys.index(loaded['gender']))
    show_character
  rescue StandardError => e
    error(e)
  end

  def save_character
    character = current_character
    file = choose_file(t('ui.dialogs.save'), t('ui.dialogs.json_file'), '*.json', save: true)
    return unless file

    Fatal::Sheet.write(file.path, character)
    show_character
    @status.text = t('ui.status.saved', path: file.path)
  rescue StandardError => e
    error(e)
  end

  def export_html
    character = current_character
    file = choose_file(t('ui.dialogs.export'), t('ui.dialogs.html_file'), '*.html', save: true)
    return unless file

    Fatal::Sheet.write_text(file.path, Fatal::Export::PrintableHTML.render(character, locale: @locale))
    show_character
    @status.text = t('ui.status.exported', path: file.path)
  rescue StandardError => e
    error(e)
  end

  def export_character
    character = current_character
    file = choose_file(t('ui.dialogs.export'), t('ui.dialogs.text_file'), '*.txt', save: true)
    return unless file

    Fatal::Sheet.write_text(file.path, Fatal::Sheet.render(character, locale: @locale))
    show_character
    @status.text = t('ui.status.exported', path: file.path)
  rescue StandardError => e
    error(e)
  end

  # Runs a modal or UI action while preserving Fatal::Error and mapping ArgumentError to fallback_key.
  def modal_action(fallback_key, require_character: false, on_error: nil)
    character = require_character ? current_character : @character
    yield character
  rescue Fatal::Error => e
    on_error ? on_error.call(e) : error(e)
  rescue ArgumentError
    err = Fatal::Error.new(fallback_key)
    on_error ? on_error.call(err) : error(err)
  rescue StandardError => e
    on_error ? on_error.call(e) : error(e)
  end

  def resolve_pdf_font
    override = ENV['FATAL_PDF_FONT'].to_s.strip
    return override unless override.empty?

    candidates = [
      File.join(ENV.fetch('WINDIR', 'C:/Windows'), 'Fonts', 'arial.ttf'),
      File.join(ENV.fetch('WINDIR', 'C:/Windows'), 'Fonts', 'segoeui.ttf'),
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
      '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
      '/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf',
      '/usr/share/fonts/liberation-sans/LiberationSans-Regular.ttf',
      '/usr/share/fonts/liberation-sans-fonts/LiberationSans-Regular.ttf',
      '/usr/share/fonts/google-noto/NotoSans-Regular.ttf',
      '/usr/share/fonts/truetype/DejaVuSans.ttf',
      '/usr/share/fonts/TTF/DejaVuSans.ttf',
      '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
      '/System/Library/Fonts/Supplemental/Arial.ttf',
      '/Library/Fonts/Arial.ttf'
    ]
    candidates.find { |path| File.file?(path) }
  end

  def resolve_pdf_template
    override = ENV['FATAL_PDF_TEMPLATE'].to_s.strip
    return override unless override.empty?

    source_dir = File.expand_path('../source', __dir__)
    ru_template = File.join(source_dir, 'F.A.T.A.L. - Character Sheet (RU).pdf')
    en_template = File.join(source_dir, 'F.A.T.A.L. - Character Sheet.pdf')
    return ru_template if Fatal::I18n.resolve(@locale) == 'ru' && File.file?(ru_template)

    en_template
  end

  def export_pdf
    character = current_character

    begin
      %w[org.apache.pdfbox.Loader org.apache.pdfbox.io.RandomAccessReadBuffer org.apache.fontbox.ttf.TTFParser org.apache.commons.logging.LogFactory].each do |name|
        Java::JavaLang::Class.for_name(name)
      end
    rescue Java::JavaLang::ClassNotFoundException, Java::JavaLang::LinkageError
      raise Fatal::Error.new('errors.pdfbox_missing')
    end
    template = resolve_pdf_template
    font = resolve_pdf_font
    raise Fatal::Error.new('errors.pdf_template_missing') unless File.file?(template)
    raise Fatal::Error.new('errors.pdf_font_missing') unless font && File.file?(font)

    file = choose_file(t('ui.dialogs.export'), t('ui.dialogs.pdf_file'), '*.pdf', save: true)
    return unless file

    result = Fatal::Export::PdfTemplateOverlay.render(character, template: template, font: font, locale: @locale)
    Fatal::Sheet.write_binary(file.path, result.pdf)
    show_character
    @status.text = t('ui.status.exported', path: file.path)
    show_pdf_warnings(result.issues) unless result.issues.empty?
  rescue StandardError => e
    error(e)
  end

  def show_pdf_warnings(issues)
    alert = Alert.new(Alert::AlertType::WARNING)
    alert.init_owner(@stage) if @stage
    alert.title = t('ui.pdf.warnings_title')
    alert.header_text = t('ui.pdf.warnings_header', count: issues.length)
    details = TextArea.new
    details.editable = false
    details.wrap_text = true
    details.pref_row_count = 12
    details.text = issues.map { |issue| t('ui.pdf.warning_item', field: issue.fetch('field'), reason: t("ui.pdf.reason.#{issue.fetch('reason')}")) }.join("\n")
    alert.dialog_pane.content = details
    alert.show_and_wait
  end

  def error(exception)
    alert = Alert.new(Alert::AlertType::ERROR)
    alert.init_owner(@stage) if @stage
    alert.title = t('ui.errors.title')
    alert.header_text = nil
    alert.content_text = case exception
                         when Fatal::Error
                           details = exception.details.transform_values { |value| display(value) }
                           t(exception.key, **details)
                         when JSON::ParserError
                           t('errors.invalid_json')
                         else
                           t('errors.file_io', detail: exception.message)
                         end
    alert.show_and_wait
  end
end

FatalApplication.launch if $PROGRAM_NAME == __FILE__
