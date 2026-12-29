# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Provides a keyboard-first Ctrl+K command palette for jumping to tabs, editors, workspace actions, and quick dice rolls.

module Fatal
  module UI
    ListCell = Java::JavafxSceneControl::ListCell unless defined?(ListCell)
    ListView = Java::JavafxSceneControl::ListView unless defined?(ListView)
    Modality = Java::JavafxStage::Modality unless defined?(Modality)
    MouseButton = Java::JavafxSceneInput::MouseButton unless defined?(MouseButton)
    Scene = Java::JavafxScene::Scene unless defined?(Scene)
    Stage = Java::JavafxStage::Stage unless defined?(Stage)

    # Modal Ctrl+K command palette with instant filtering, keyboard navigation, and inline dice rolling.
    class CommandPalette
      DICE_EXPR_PATTERN = /\A\d*d\d+(?:[+\-*\/]\d+)*\z/i.freeze

      def initialize(owner_stage:, commands:, t:, on_roll_dice:)
        @owner_stage = owner_stage
        @commands = commands
        @t = t
        @on_roll_dice = on_roll_dice
        @filtered = []
      end

      def show
        @stage = Stage.new
        @stage.init_owner(@owner_stage)
        @stage.init_modality(Modality::WINDOW_MODAL)
        @stage.title = @t.call('ui.palette.title')

        @input = TextField.new
        @input.id = 'cmd-palette-input'
        @input.prompt_text = @t.call('ui.palette.prompt')
        @input.style_class.add('cmd-palette-input')

        @list = ListView.new
        @list.id = 'cmd-palette-list'
        @list.pref_height = 340
        @list.set_cell_factory do |_lv|
          CommandCell.new
        end

        hint = BookTheme.classed(Label.new(@t.call('ui.palette.hint')), 'kpi-sub')
        hint.wrap_text = true
        hint.min_height = Region::USE_PREF_SIZE

        @input.text_property.add_listener(Java::JavafxBeansValue::ChangeListener.impl { |_m, _o, _old, text| filter_commands(text) })
        @input.add_event_filter(KeyEvent::KEY_PRESSED) { |ev| handle_input_key(ev) }
        @list.add_event_filter(KeyEvent::KEY_PRESSED) { |ev| handle_list_key(ev) }
        @list.set_on_mouse_clicked do |ev|
          next unless ev.button == MouseButton::PRIMARY

          node = ev.target
          cell = nil
          while node
            if node.is_a?(ListCell)
              cell = node
              break
            end
            node = node.respond_to?(:parent) ? node.parent : nil
          end
          execute_selected if ev.click_count >= 1 && cell && !cell.empty? && cell.item
        end

        root = BookTheme.classed(VBox.new(10.0), 'cmd-palette-root')
        VBox.set_vgrow(@list, Priority::ALWAYS)
        root.children.add_all(@input, @list, hint)

        scene = Scene.new(root, 560, 440)
        @stage.scene = scene
        filter_commands('')
        @stage.show
        @input.request_focus
        @stage
      end

      private

      def filter_commands(raw_query)
        q = raw_query.to_s.strip.downcase
        matches = []

        if !q.empty? && q.match?(DICE_EXPR_PATTERN)
          expr = raw_query.to_s.strip
          matches << {
            title: @t.call('ui.palette.roll_expr', expr: expr),
            category: @t.call('ui.tray.title'),
            shortcut: 'Enter',
            action: -> { @on_roll_dice.call(expr) }
          }
        end

        @commands.each do |cmd|
          haystack = "#{cmd[:title]} #{cmd[:category]} #{cmd[:keywords]}".downcase
          next unless q.empty? || q.split(/\s+/).all? { |tok| haystack.include?(tok) }

          matches << cmd
        end

        @filtered = matches
        @list.items.set_all(*@filtered)
        @list.selection_model.select(0) unless @filtered.empty?
      end

      def handle_input_key(event)
        case event.code
        when KeyCode::DOWN
          event.consume
          move_selection(1)
        when KeyCode::UP
          event.consume
          move_selection(-1)
        when KeyCode::ENTER
          event.consume
          execute_selected
        when KeyCode::ESCAPE
          event.consume
          @stage.close
        end
      end

      def handle_list_key(event)
        case event.code
        when KeyCode::ENTER
          event.consume
          execute_selected
        when KeyCode::ESCAPE
          event.consume
          @stage.close
        end
      end

      def move_selection(delta)
        return if @filtered.empty?

        cur = @list.selection_model.selected_index
        nxt = [[cur + delta, 0].max, @filtered.size - 1].min
        @list.selection_model.select(nxt)
        @list.scroll_to(nxt)
      end

      def execute_selected
        item = @list.selection_model.selected_item
        return unless item && item[:action]

        @stage.close
        item[:action].call
      end

      # Renders title, category, and optional keyboard shortcut inside each palette row.
      class CommandCell < ListCell
        def updateItem(item, empty)
          super(item, empty)
          if empty || item.nil?
            set_text(nil)
            set_graphic(nil)
            return
          end

          title = BookTheme.classed(Label.new(item[:title].to_s), 'cmd-palette-item-title')
          cat = BookTheme.classed(Label.new(item[:category].to_s), 'cmd-palette-item-meta')
          left = VBox.new(1.0)
          left.children.add_all(title, cat)
          HBox.set_hgrow(left, Priority::ALWAYS)

          row = HBox.new(10.0)
          row.alignment = Pos::CENTER_LEFT
          row.children.add(left)
          if item[:shortcut] && !item[:shortcut].to_s.empty?
            row.children.add(BookTheme.classed(Label.new(item[:shortcut].to_s), 'shortcut-hint'))
          end
          set_text(nil)
          set_graphic(row)
        end
      end
    end
  end
end
