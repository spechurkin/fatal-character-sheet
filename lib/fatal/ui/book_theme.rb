# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Manages the warm editorial Light/Dark JavaFX stylesheet, modal Escape dismissal, SVG icons, and layout builders.

module Fatal
  module UI
    ColumnConstraints = Java::JavafxSceneLayout::ColumnConstraints unless defined?(ColumnConstraints)
    FlowPane = Java::JavafxSceneLayout::FlowPane unless defined?(FlowPane)
    GridPane = Java::JavafxSceneLayout::GridPane unless defined?(GridPane)
    KeyCode = Java::JavafxSceneInput::KeyCode unless defined?(KeyCode)
    KeyEvent = Java::JavafxSceneInput::KeyEvent unless defined?(KeyEvent)
    Node = Java::JavafxScene::Node unless defined?(Node)
    Pos = Java::JavafxGeometry::Pos unless defined?(Pos)
    ProgressBar = Java::JavafxSceneControl::ProgressBar unless defined?(ProgressBar)
    Region = Java::JavafxSceneLayout::Region unless defined?(Region)
    SVGPath = Java::JavafxSceneShape::SVGPath unless defined?(SVGPath)
    StackPane = Java::JavafxSceneLayout::StackPane unless defined?(StackPane)
    Tooltip = Java::JavafxSceneControl::Tooltip unless defined?(Tooltip)

    # Warm editorial Light/Dark theme and shared component builders for the JavaFX workspace.
    module BookTheme
      # A data URI keeps the stylesheet loadable when the app runs from a packaged filesystem.
      STYLESHEET = "data:text/css;base64,#{[File.read(File.expand_path('book_theme.css', __dir__), encoding: 'UTF-8')].pack('m0')}".freeze
      ICON_DIR = File.expand_path('../../../assets/icons', __dir__).freeze
      ICON_SIZES = [16, 24, 32, 48, 64, 128, 256].freeze

      # 16x16 geometric vector icons for navigation and toolbar affordances (no emoji).
      ICON_PATHS = {
        dashboard: 'M2 2h5v6H2V2zm7 0h5v4H9V2zM2 10h5v4H2v-4zm7-2h5v6H9V8z',
        skills: 'M2 3h12v2H2V3zm0 4h9v2H2V7zm0 4h11v2H2v-2z',
        combat: 'M13.5 2L8 7.5 6.5 6 5 7.5l1.5 1.5L3 12.5 3.5 13 7 9.5 8.5 11 10 9.5 8.5 8 14 2.5 13.5 2z',
        health: 'M6 2h4v4h4v4h-4v4H6v-4H2V6h4V2z',
        magic: 'M8 1l2 5 5 2-5 2-2 5-2-5-5-2 5-2 2-5z',
        equipment: 'M5 4V3a3 3 0 0 1 6 0v1h3v10H2V4h3zm2 0h2V3a1 1 0 0 0-2 0v1z',
        generator: 'M8 2a6 6 0 1 0 5.65 8h-2.1A4 4 0 1 1 8 4v2l3.5-3L8 0v2z',
        characters: 'M6 7a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5zm0 1.5c-2.5 0-4.5 1.5-4.5 3.5v1.5h9V12c0-2-2-3.5-4.5-3.5zm5.5-.5a2 2 0 1 0 0-4 2 2 0 0 0 0 4zm0 1.5c1.6 0 3 1 3 2.5v1.5H12V12c0-1-.3-1.9-.9-2.5h.4z',
        campaigns: 'M2 3l4-1 4 1 4-1v11l-4 1-4-1-4 1V3zm4 0v9m4-8v9',
        compendium: 'M3 2h9a2 2 0 0 1 2 2v10H5a2 2 0 0 0-2 2V2zm2 2v8h7V4H5z',
        aedile: 'M8 2L2 5l6 3 6-3-6-3zm-4 5.5v4L8 14l4-2.5v-4L8 10 4 7.5z',
        dice: 'M3 2h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1zm2.5 3a1 1 0 1 0 0 2 1 1 0 0 0 0-2zm5 0a1 1 0 1 0 0 2 1 1 0 0 0 0-2zM8 7a1 1 0 1 0 0 2 1 1 0 0 0 0-2zm-2.5 3a1 1 0 1 0 0 2 1 1 0 0 0 0-2zm5 0a1 1 0 1 0 0 2 1 1 0 0 0 0-2z',
        history: 'M8 2a6 6 0 1 1-5.8 4.4h1.9A4.2 4.2 0 1 0 8 3.8V7h3v1.5H6.5V2H8z',
        sheet: 'M3 2h7l3 3v9H3V2zm6 1.5V6h2.5L9 3.5zM5 8h6v1.5H5V8zm0 3h6v1.5H5V11z',
        settings: 'M6.8 1.5h2.4l.4 1.8c.5.2 1 .5 1.4.8l1.7-.7 1.2 2.1-1.4 1.2c.1.5.1 1.1 0 1.6l1.4 1.2-1.2 2.1-1.7-.7c-.4.3-.9.6-1.4.8l-.4 1.8H6.8l-.4-1.8c-.5-.2-1-.5-1.4-.8l-1.7.7-1.2-2.1 1.4-1.2a5 5 0 0 1 0-1.6L2.1 5.5l1.2-2.1 1.7.7c.4-.3.9-.6 1.4-.8l.4-1.8zM8 5.8a2.2 2.2 0 1 0 0 4.4 2.2 2.2 0 0 0 0-4.4z',
        search: 'M6.8 2a4.8 4.8 0 1 0 3.04 8.51l3.32 3.33 1.06-1.06-3.33-3.32A4.8 4.8 0 0 0 6.8 2zm0 1.6a3.2 3.2 0 1 1 0 6.4 3.2 3.2 0 0 1 0-6.4z',
        sidebar: 'M2 3h12v10H2V3zm1.5 1.5v7H6v-7H3.5zm4 0v7h5v-7h-5z',
        sun: 'M8 4.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7zM7.25 1h1.5v2h-1.5V1zm0 12h1.5v2h-1.5v-2zM1 7.25h2v1.5H1v-1.5zm12 0h2v1.5h-2v-1.5zM2.6 3.7l1.1-1.1 1.4 1.4-1.1 1.1-1.4-1.4zm8.3 8.3l1.1-1.1 1.4 1.4-1.1 1.1-1.4-1.4zm1.1-9.4l1.1 1.1-1.4 1.4-1.1-1.1 1.4-1.4zM3.7 13.4l-1.1-1.1 1.4-1.4 1.1 1.1-1.4 1.4z',
        moon: 'M9.8 2.2A5.8 5.8 0 1 0 13.8 11a4.8 4.8 0 0 1-4-8.8z',
        plus: 'M7 2h2v5h5v2H9v5H7V9H2V7h5V2z',
        sliders: 'M2 4h12v1.5H2V4zm3-1.5h2v4.5H5V2.5zM2 10.5h12V12H2v-1.5zm7-1.5h2v4.5H9V9z'
      }.freeze

      @dark_mode = false

      def self.dark_mode?
        !!@dark_mode
      end

      def self.set_dark_mode(enabled)
        @dark_mode = !!enabled
        return unless @installed

        Java::JavafxStage::Window.windows.each { |window| sync_theme_class(window.scene) }
      end

      def self.toggle_theme!
        set_dark_mode(!dark_mode?)
        dark_mode?
      end

      # Window.getWindows covers the main stage, every modal Stage, and Alerts without patching each Scene.new call.
      def self.install
        return if @installed

        @installed = true
        windows = Java::JavafxStage::Window.windows
        windows.each { |window| attach(window) }
        windows.add_listener(Java::JavafxCollections::ListChangeListener.impl do |_method, change|
          while change.next
            change.added_sub_list.each { |window| attach(window) } if change.was_added
          end
        end)
      end

      def self.app_icons
        return @app_icons if defined?(@app_icons)

        @app_icons = ICON_SIZES.filter_map do |size|
          path = File.join(ICON_DIR, "fatal-icon-#{size}.png")
          next unless File.file?(path)

          Java::JavafxSceneImage::Image.new(Java::JavaIo::File.new(path).to_uri.to_s)
        end.freeze
      end

      def self.attach_icons(window)
        return unless window.is_a?(Java::JavafxStage::Stage)
        return unless window.icons.empty?

        icons = app_icons
        window.icons.add_all(*icons) unless icons.empty?
      end

      def self.brand_icon_view(size: 36)
        path = File.join(ICON_DIR, 'fatal-icon-128.png')
        return nil unless File.file?(path)

        image = Java::JavafxSceneImage::Image.new(Java::JavaIo::File.new(path).to_uri.to_s)
        view = Java::JavafxSceneImage::ImageView.new(image)
        view.id = 'hero-brand-icon'
        view.fit_width = size.to_f
        view.fit_height = size.to_f
        view.preserve_ratio = true
        view.smooth = true
        view
      end

      def self.svg_icon(name, size: 15)
        data = ICON_PATHS[name.to_sym]
        return nil unless data

        svg = SVGPath.new
        svg.content = data
        svg.style_class.add('ui-icon')
        scale = size.to_f / 16.0
        svg.scale_x = scale
        svg.scale_y = scale
        wrap = StackPane.new(svg)
        wrap.min_width = size.to_f
        wrap.pref_width = size.to_f
        wrap.max_width = size.to_f
        wrap.min_height = size.to_f
        wrap.pref_height = size.to_f
        wrap.max_height = size.to_f
        wrap.mouse_transparent = true
        wrap
      end

      def self.attach(window)
        return if window.is_a?(Java::JavafxStage::PopupWindow)

        attach_icons(window)
        apply(window.scene, window: window)
        window.scene_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl { |_method, _observable, _old, scene| apply(scene, window: window) })
      end

      def self.apply(scene, window: nil)
        return unless scene

        scene.stylesheets.add(STYLESHEET) unless scene.stylesheets.contains(STYLESHEET)
        sync_theme_class(scene)
        attach_modal_escape(scene, window) if window
      end

      def self.sync_theme_class(scene)
        return unless scene && scene.root

        classes = scene.root.style_class
        if dark_mode?
          classes.add('theme-dark') unless classes.contains('theme-dark')
        else
          classes.remove('theme-dark')
        end
      end

      def self.attach_modal_escape(scene, window)
        return unless window.is_a?(Java::JavafxStage::Stage) && window.owner

        scene.add_event_filter(KeyEvent::KEY_PRESSED) do |event|
          if event.code == KeyCode::ESCAPE
            event.consume
            window.close
          end
        end
      end

      def self.classed(node, *classes)
        node.style_class.add_all(*classes)
        node
      end

      def self.section_box(title_text, *children)
        header = classed(Label.new(title_text), 'section-header')
        header.max_width = Float::INFINITY
        header.wrap_text = true
        body = classed(VBox.new(12.0), 'section-card')
        body.children.add_all(*children)
        wrapper = classed(VBox.new(0.0), 'section-wrapper')
        wrapper.children.add_all(header, body)
        wrapper
      end

      def self.empty_state_card(title:, description:, actions: [], id: nil)
        title_lbl = classed(Label.new(title.to_s), 'empty-state-title')
        title_lbl.wrap_text = true
        body_lbl = classed(Label.new(description.to_s), 'empty-state-body')
        body_lbl.wrap_text = true
        body_lbl.max_width = 560

        actions_row = action_flow(*actions, hgap: 10.0, vgap: 10.0)
        card = classed(VBox.new(12.0), 'empty-state-card')
        card.id = id if id
        card.children.add_all(title_lbl, body_lbl, actions_row)
        card
      end

      def self.populate_table(grid, headers, rows, empty_text: nil, grow_col: 0)
        grid.children.clear
        grid.column_constraints.clear
        grid.hgap = 0
        grid.vgap = 0
        grid.style_class.add('data-grid') unless grid.style_class.contains('data-grid')

        col_count = [headers.size, 1].max
        flex_col = [[grow_col.to_i, 0].max, col_count - 1].min
        col_count.times do |col|
          cc = ColumnConstraints.new
          cc.fill_width = true
          cc.hgrow = col == flex_col ? Priority::ALWAYS : Priority::NEVER
          grid.column_constraints.add(cc)
        end

        headers.each_with_index do |title, col|
          lbl = classed(Label.new(title.to_s), 'grid-head')
          lbl.max_width = Float::INFINITY
          lbl.max_height = Float::INFINITY
          lbl.min_width = Region::USE_PREF_SIZE unless col == flex_col
          GridPane.set_fill_height(lbl, true)
          grid.add(lbl, col, 0)
        end

        if rows.empty? && empty_text
          empty = classed(Label.new(empty_text), 'empty-note', 'last-row')
          empty.wrap_text = true
          empty.min_height = Region::USE_PREF_SIZE
          empty.max_width = Float::INFINITY
          GridPane.set_hgrow(empty, Priority::ALWAYS)
          GridPane.set_fill_width(empty, true)
          grid.add(empty, 0, 1, col_count, 1)
          return
        end

        last_idx = rows.size - 1
        rows.each_with_index do |row, r_idx|
          row.each_with_index do |val, col|
            if val.is_a?(Node)
              cell = classed(HBox.new(6.0), 'grid-cell-node')
              cell.alignment = Pos::CENTER_LEFT
              cell.min_width = Region::USE_PREF_SIZE unless col == flex_col || val.is_a?(FlowPane)
              cell.children.add(val)
            else
              cell = classed(Label.new(val.to_s), 'grid-cell')
              if col == flex_col
                cell.wrap_text = true
                cell.min_width = 100.0
              else
                cell.min_width = Region::USE_PREF_SIZE
              end
            end
            cell.style_class.add('alt') if r_idx.odd?
            cell.style_class.add('last-row') if r_idx == last_idx
            cell.max_width = Float::INFINITY
            cell.max_height = Float::INFINITY
            GridPane.set_fill_height(cell, true)
            grid.add(cell, col, r_idx + 1)
          end
        end
      end

      def self.kpi_card(title_text, value_text = '-', sub_text = nil, value_id: nil)
        lbl = classed(Label.new(title_text), 'kpi-label')
        val = classed(Label.new(value_text), 'kpi-value')
        val.id = value_id if value_id
        val.wrap_text = true
        children = [lbl, val]
        sub = nil
        if sub_text
          sub = classed(Label.new(sub_text), 'kpi-sub')
          sub.wrap_text = true
          children << sub
        end
        card = classed(VBox.new(5.0), 'kpi-card')
        card.children.add_all(*children)
        HBox.set_hgrow(card, Priority::ALWAYS)
        card.max_width = Float::INFINITY
        { card: card, label: lbl, value: val, sub: sub }
      end

      def self.badge(text, variant: :neutral)
        lbl = classed(Label.new(text.to_s), 'badge')
        lbl.min_width = Region::USE_PREF_SIZE
        set_badge(lbl, text, variant: variant)
        lbl
      end

      def self.set_badge(lbl, text, variant: :neutral)
        lbl.text = text.to_s
        lbl.style_class.remove_all('badge-neutral', 'badge-solid', 'badge-ok', 'badge-warn', 'badge-fail')
        lbl.style_class.add("badge-#{variant}")
        lbl
      end

      def self.result_card(title, summary_id: nil, empty_text: '')
        title_lbl = classed(Label.new(title.to_s), 'result-title')
        badge_lbl = badge('-', variant: :neutral)
        badge_lbl.visible = false
        badge_lbl.managed = false
        spacer = Region.new
        HBox.set_hgrow(spacer, Priority::ALWAYS)
        head = HBox.new(10.0)
        head.alignment = Pos::CENTER_LEFT
        head.children.add_all(title_lbl, spacer, badge_lbl)

        dice_pane = FlowPane.new(6.0, 6.0)
        dice_pane.visible = false
        dice_pane.managed = false

        summary_lbl = classed(Label.new(empty_text.to_s), 'result-body')
        summary_lbl.id = summary_id if summary_id
        summary_lbl.wrap_text = true

        card = classed(VBox.new(10.0), 'result-card')
        card.children.add_all(head, dice_pane, summary_lbl)
        { card: card, title: title_lbl, badge: badge_lbl, dice_pane: dice_pane, summary: summary_lbl }
      end

      def self.update_result_card(handle, title: nil, badge: nil, badge_variant: :neutral, dice: [], summary: '')
        handle[:title].text = title.to_s if title
        if badge && !badge.to_s.empty?
          set_badge(handle[:badge], badge, variant: badge_variant)
          handle[:badge].visible = true
          handle[:badge].managed = true
        else
          handle[:badge].visible = false
          handle[:badge].managed = false
        end

        pane = handle[:dice_pane]
        pane.children.clear
        if dice && !dice.empty?
          dice.each { |d| pane.children.add(classed(Label.new(d.to_s), 'die-chip')) }
          pane.visible = true
          pane.managed = true
        else
          pane.visible = false
          pane.managed = false
        end
        handle[:summary].text = summary.to_s
      end

      def self.compact_button(text, id: nil, primary: false, style_class: 'compact-btn', icon: nil, tooltip: nil, &action)
        btn = Button.new(text.to_s)
        btn.id = id if id
        btn.min_width = Region::USE_PREF_SIZE
        btn.style_class.add(style_class) if style_class
        btn.style_class.add('primary') if primary
        if icon && (graphic = svg_icon(icon, size: 14))
          btn.graphic = graphic
          btn.graphic_text_gap = 6.0
        end
        btn.tooltip = Tooltip.new(tooltip.to_s) if tooltip && !tooltip.to_s.empty?
        btn.set_on_action { action.call } if action
        btn
      end

      def self.toolbar_button(text, id: nil, primary: false, icon: nil, tooltip: nil, style_class: 'toolbar-btn', &action)
        compact_button(text, id: id, primary: primary, style_class: style_class, icon: icon, tooltip: tooltip, &action)
      end

      def self.action_flow(*nodes, hgap: 8.0, vgap: 8.0)
        fp = FlowPane.new(hgap, vgap)
        fp.children.add_all(*nodes.flatten.compact)
        fp
      end

      def self.equal_grid(nodes, columns:, hgap: 14.0, vgap: 14.0)
        grid = GridPane.new
        grid.hgap = hgap
        grid.vgap = vgap
        pct = 100.0 / columns
        columns.times do
          cc = ColumnConstraints.new
          cc.percent_width = pct
          cc.fill_width = true
          grid.column_constraints.add(cc)
        end
        nodes.each_with_index do |node, idx|
          node.max_width = Float::INFINITY if node.respond_to?(:max_width=)
          node.max_height = Float::INFINITY if node.respond_to?(:max_height=)
          grid.add(node, idx % columns, idx / columns)
        end
        grid
      end

      def self.weighted_columns(nodes, weights:, hgap: 18.0)
        grid = GridPane.new
        grid.hgap = hgap
        weights.each do |w|
          cc = ColumnConstraints.new
          cc.percent_width = w.to_f
          cc.fill_width = true
          grid.column_constraints.add(cc)
        end
        nodes.each_with_index do |node, idx|
          node.max_width = Float::INFINITY if node.respond_to?(:max_width=)
          grid.add(node, idx, 0)
        end
        grid
      end

      def self.mod_button(text, id: nil, &action)
        compact_button(text, id: id, style_class: 'mod-pill-btn', &action)
      end

      def self.coin_tile(code, amount)
        lbl = classed(Label.new(code.to_s.upcase), 'kpi-label')
        val = classed(Label.new(amount.to_s), 'kpi-value')
        box = classed(VBox.new(2.0), 'coin-tile')
        box.children.add_all(lbl, val)
        HBox.set_hgrow(box, Priority::ALWAYS)
        box.max_width = Float::INFINITY
        box
      end

      def self.kv_list(pairs, empty_text: '-')
        box = VBox.new(2.0)
        if pairs.nil? || pairs.empty?
          box.children.add(classed(Label.new(empty_text), 'empty-note'))
          return box
        end
        pairs.each do |k, v|
          key_lbl = classed(Label.new(k.to_s), 'kv-key')
          val_lbl = classed(Label.new(v.to_s), 'kv-val')
          val_lbl.wrap_text = true
          HBox.set_hgrow(val_lbl, Priority::ALWAYS)
          row = classed(HBox.new(10.0), 'kv-row')
          row.alignment = Pos::TOP_LEFT
          row.children.add_all(key_lbl, val_lbl)
          box.children.add(row)
        end
        box
      end

      def self.scrollable(content)
        sp = ScrollPane.new
        sp.fit_to_width = true
        sp.content = content
        sp
      end
    end
  end
end
