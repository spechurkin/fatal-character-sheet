# frozen_string_literal: true
# pattern: Functional Core
# Reason: Defines Player and Aedile workspace role visibility and navigation rules without JavaFX dependencies.

require_relative 'error'

module Fatal
  module Core
    # Pure role policy controlling which workspace tabs and referee controls are shown for Player vs. Aedile mode.
    module WorkspaceMode
      ROLES = %i[player aedile].freeze
      DEFAULT_ROLE = :aedile
      HIDDEN_TABS = {
        player: %w[tab-campaigns tab-aedile].freeze,
        aedile: [].freeze
      }.freeze
      NAV_GROUP_OVERRIDES = {
        player: { 'ui.nav.group.world' => 'ui.nav.group.world_player' }.freeze,
        aedile: {}.freeze
      }.freeze

      def self.normalize(role)
        sym = role.is_a?(String) ? role.strip.downcase.to_sym : role
        return sym if ROLES.include?(sym)

        raise Error.new('errors.invalid_workspace_mode', role: role.to_s)
      end

      def self.player?(role)
        normalize(role) == :player
      end

      def self.aedile?(role)
        normalize(role) == :aedile
      end

      def self.hidden_tabs(role)
        HIDDEN_TABS.fetch(normalize(role))
      end

      def self.visible_tab_id?(role, tab_id)
        !hidden_tabs(role).include?(tab_id.to_s)
      end

      def self.nav_group_key(role, group_key)
        NAV_GROUP_OVERRIDES.fetch(normalize(role)).fetch(group_key.to_s, group_key.to_s)
      end

      def self.fallback_tab_index(role, current_index, tab_ids)
        current_id = tab_ids[current_index]
        return current_index if current_id && visible_tab_id?(role, current_id)

        tab_ids.index { |id| visible_tab_id?(role, id) } || 0
      end
    end
  end
end
