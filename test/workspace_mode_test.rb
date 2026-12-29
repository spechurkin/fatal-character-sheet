# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/core/workspace_mode'

class WorkspaceModeTest < Minitest::Test
  def test_defaults_and_normalization
    assert_equal %i[player aedile], Fatal::Core::WorkspaceMode::ROLES
    assert_equal :aedile, Fatal::Core::WorkspaceMode::DEFAULT_ROLE
    assert_equal :player, Fatal::Core::WorkspaceMode.normalize(' PLAYER ')
    assert_equal :aedile, Fatal::Core::WorkspaceMode.normalize(:aedile)
    assert Fatal::Core::WorkspaceMode.player?(:player)
    refute Fatal::Core::WorkspaceMode.aedile?(:player)
    assert Fatal::Core::WorkspaceMode.aedile?(:aedile)
    refute Fatal::Core::WorkspaceMode.player?(:aedile)
  end

  def test_invalid_role_raises_fatal_error
    err = assert_raises(Fatal::Error) { Fatal::Core::WorkspaceMode.normalize(:spectator) }
    assert_equal 'errors.invalid_workspace_mode', err.key
  end

  def test_tab_visibility_and_nav_group_overrides
    assert Fatal::Core::WorkspaceMode.visible_tab_id?(:aedile, 'tab-campaigns')
    assert Fatal::Core::WorkspaceMode.visible_tab_id?(:aedile, 'tab-aedile')
    refute Fatal::Core::WorkspaceMode.visible_tab_id?(:player, 'tab-campaigns')
    refute Fatal::Core::WorkspaceMode.visible_tab_id?(:player, 'tab-aedile')
    assert Fatal::Core::WorkspaceMode.visible_tab_id?(:player, 'tab-dashboard')
    assert Fatal::Core::WorkspaceMode.visible_tab_id?(:player, 'tab-compendium')
    assert Fatal::Core::WorkspaceMode.visible_tab_id?(:player, 'tab-settings')

    assert_equal 'ui.nav.group.world_player', Fatal::Core::WorkspaceMode.nav_group_key(:player, 'ui.nav.group.world')
    assert_equal 'ui.nav.group.world', Fatal::Core::WorkspaceMode.nav_group_key(:aedile, 'ui.nav.group.world')
    assert_equal 'ui.nav.group.character', Fatal::Core::WorkspaceMode.nav_group_key(:player, 'ui.nav.group.character')
  end

  def test_fallback_tab_index_redirects_off_hidden_tabs
    tab_ids = %w[tab-dashboard tab-dice tab-campaigns tab-aedile]
    assert_equal 0, Fatal::Core::WorkspaceMode.fallback_tab_index(:player, 2, tab_ids)
    assert_equal 0, Fatal::Core::WorkspaceMode.fallback_tab_index(:player, 3, tab_ids)
    assert_equal 1, Fatal::Core::WorkspaceMode.fallback_tab_index(:player, 1, tab_ids)
    assert_equal 2, Fatal::Core::WorkspaceMode.fallback_tab_index(:aedile, 2, tab_ids)
    assert_equal 0, Fatal::Core::WorkspaceMode.fallback_tab_index(:player, 99, tab_ids)
  end
end
