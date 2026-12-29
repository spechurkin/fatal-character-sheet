# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class WorkspaceStoreTest < Minitest::Test
  def sample_character(name: 'Hero')
    Fatal::Rules::Generator.new(random: Random.new(17)).generate(name: name, race: 'Human', gender: 'Male', age_years: 25)
  end

  def test_atomic_write_reuses_sheet_write_binary_and_preserves_existing_on_rename_failure
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      first = sample_character(name: 'First')
      second = sample_character(name: 'Second')
      path = store.save_character('hero_1', first)
      original = File.binread(path)

      original_rename = File.method(:rename)
      File.define_singleton_method(:rename) { |*| raise Errno::EACCES }
      begin
        assert_raises(Errno::EACCES) { store.save_character('hero_1', second) }
      ensure
        File.define_singleton_method(:rename, original_rename)
      end

      assert_equal original, File.binread(path)
      assert_empty Dir.glob(File.join(dir, 'characters', '.fatal-save-*'))
    end
  end

  def test_corrupt_settings_json_raises_fatal_error_instead_of_defaulting
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      File.write(File.join(dir, 'settings.json'), '{not valid json', encoding: 'UTF-8')

      err = assert_raises(Fatal::Error) { store.load_rule_settings }
      assert_equal 'errors.file_io', err.key
      assert_includes err.details[:detail], 'settings.json'

      File.write(File.join(dir, 'settings.json'), '{"falling_human_terminal": 123}', encoding: 'UTF-8')
      err2 = assert_raises(Fatal::Error) { store.load_rule_settings }
      assert_includes %w[errors.invalid_rule_setting errors.file_io], err2.key
    end
  end

  def test_rapid_backups_keep_distinct_files_and_enforce_retention_limit
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      char = sample_character(name: 'Backup')
      25.times do |i|
        store.save_character('hero_1', char.merge('name' => "Backup #{i}"))
      end

      backups = Dir.glob(File.join(dir, 'backups', 'hero_1_*.json.bak')).sort
      assert_equal Fatal::Persistence::WorkspaceStore::MAX_BACKUPS_PER_CHARACTER, backups.size
      assert_equal backups.size, backups.uniq.size

      # Prefix collision regression: pruning 'hero' must never touch 'hero_1' or 'hero-2' backups.
      store.save_character('hero-2', char.merge('name' => 'Dash'))
      store.save_character('hero-2', char.merge('name' => 'Dash 2'))
      25.times { |i| store.save_character('hero', char.merge('name' => "Short #{i}")) }
      hero_pattern = /\Ahero_\d{14}_\d{6}(?:_\d+)?\.json\.bak\z/
      hero_backups = Dir.glob(File.join(dir, 'backups', 'hero_*.json.bak')).select { |p| File.basename(p).match?(hero_pattern) }
      hero_1_backups = Dir.glob(File.join(dir, 'backups', 'hero_1_*.json.bak'))
      hero_2_backups = Dir.glob(File.join(dir, 'backups', 'hero-2_*.json.bak'))
      assert_equal Fatal::Persistence::WorkspaceStore::MAX_BACKUPS_PER_CHARACTER, hero_backups.size
      assert_equal Fatal::Persistence::WorkspaceStore::MAX_BACKUPS_PER_CHARACTER, hero_1_backups.size
      assert_equal 1, hero_2_backups.size
    end
  end

  def test_sanitize_id_rejects_traversal_and_malformed_identifiers
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      char = sample_character
      ['../escape', '..\\escape', '%2e%2e', 'C:\\evil', 'a/b', 'con.json', '', 'a' * 65, 'bad name'].each do |bad_id|
        err = assert_raises(Fatal::Error) { store.save_character(bad_id, char) }
        assert_equal 'errors.file_io', err.key
      end
    end
  end

  def test_corrupt_campaign_and_character_json_and_missing_files_raise_fatal_error
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      FileUtils.mkdir_p(File.join(dir, 'campaigns'))
      FileUtils.mkdir_p(File.join(dir, 'characters'))

      File.write(File.join(dir, 'campaigns', 'camp_bad.json'), '{broken', encoding: 'UTF-8')
      err_camp = assert_raises(Fatal::Error) { store.load_campaign('camp_bad') }
      assert_equal 'errors.file_io', err_camp.key
      assert_includes err_camp.details[:detail], 'camp_bad.json'

      File.write(File.join(dir, 'campaigns', 'camp_empty.json'), '{}', encoding: 'UTF-8')
      assert_equal 'errors.invalid_campaign', assert_raises(Fatal::Error) { store.load_campaign('camp_empty') }.key

      File.write(File.join(dir, 'characters', 'char_bad.json'), '{truncated', encoding: 'UTF-8')
      err_char = assert_raises(Fatal::Error) { store.load_character('char_bad') }
      assert_equal 'errors.file_io', err_char.key
      assert_includes err_char.details[:detail], 'char_bad.json'

      assert_equal 'errors.file_io', assert_raises(Fatal::Error) { store.load_character('missing') }.key
      assert_equal 'errors.file_io', assert_raises(Fatal::Error) { store.load_campaign('missing') }.key

      store.save_character('only_auto', sample_character, autosave: true)
      refute_includes store.list_characters, 'only_auto'
    end
  end

  def test_delete_character_removes_main_and_autosave_files
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      char = sample_character
      main_path = store.save_character('hero_1', char, autosave: false)
      auto_path = store.save_character('hero_1', char, autosave: true)
      assert File.exist?(main_path)
      assert File.exist?(auto_path)

      store.delete_character('hero_1')
      refute File.exist?(main_path)
      refute File.exist?(auto_path)
    end
  end

  def test_sanitize_id_rejects_windows_reserved_names
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      char = sample_character
      %w[CON prn AUX nul COM1 com9 LPT1 LPT9].each do |reserved|
        err = assert_raises(Fatal::Error) { store.save_character(reserved, char) }
        assert_equal 'errors.file_io', err.key
        assert_includes err.details[:detail], 'Reserved'
      end
    end
  end

  def test_save_validates_rule_settings_and_campaign_types
    Dir.mktmpdir('fatal-ws-test-', Dir.pwd) do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      bad_settings = assert_raises(Fatal::Error) { store.save_rule_settings({}) }
      assert_equal 'errors.invalid_rule_setting', bad_settings.key

      bad_campaign = assert_raises(Fatal::Error) { store.save_campaign({}) }
      assert_equal 'errors.invalid_campaign', bad_campaign.key
    end
  end

  def test_default_workspace_dir_isolates_packaged_installs_and_supports_portable_and_env_override
    Dir.mktmpdir('fatal-ws-dir-', Dir.pwd) do |dir|
      writable_payload = File.join(dir, 'install', 'app', 'payload', 'workspace')
      local_app_data = File.join(dir, 'localappdata')
      env = { 'LOCALAPPDATA' => local_app_data }

      # Packaged installs (e.g. per-user Windows MSI or user-owned macOS .app) must not save inside app/payload.
      resolved_win = Fatal::Persistence::WorkspaceStore.default_workspace_dir(
        repo_dir: writable_payload,
        env: env,
        host_os: 'windows',
        home: dir,
        packaged: true,
        app_path: File.join(dir, 'install', 'FATAL Character Sheet.exe')
      )
      assert_equal File.join(local_app_data, 'fatal-character-sheet', 'workspace'), resolved_win

      resolved_mac = Fatal::Persistence::WorkspaceStore.default_workspace_dir(
        repo_dir: writable_payload,
        env: {},
        host_os: 'darwin',
        home: dir,
        packaged: true,
        app_path: File.join(dir, 'FATAL Character Sheet.app', 'Contents', 'MacOS', 'FATAL Character Sheet')
      )
      assert_equal File.join(dir, 'Library', 'Application Support', 'fatal-character-sheet', 'workspace'), resolved_mac

      # Explicit portable workspace folder beside the launcher executable opts into portable storage.
      portable_dir = File.join(dir, 'portable', 'workspace')
      FileUtils.mkdir_p(portable_dir)
      resolved_portable = Fatal::Persistence::WorkspaceStore.default_workspace_dir(
        repo_dir: writable_payload,
        env: env,
        host_os: 'windows',
        home: dir,
        packaged: true,
        app_path: File.join(dir, 'portable', 'FATAL Character Sheet.exe')
      )
      assert_equal File.expand_path(portable_dir), resolved_portable

      # Explicit FATAL_WORKSPACE_DIR always takes precedence.
      custom_dir = File.join(dir, 'custom-ws')
      resolved_env = Fatal::Persistence::WorkspaceStore.default_workspace_dir(
        repo_dir: writable_payload,
        env: env.merge('FATAL_WORKSPACE_DIR' => custom_dir),
        host_os: 'windows',
        home: dir,
        packaged: true
      )
      assert_equal File.expand_path(custom_dir), resolved_env

      # Source checkout (non-packaged) uses writable repo workspace directory.
      resolved_dev = Fatal::Persistence::WorkspaceStore.default_workspace_dir(
        repo_dir: writable_payload,
        env: env,
        host_os: 'windows',
        home: dir,
        packaged: false
      )
      assert_equal writable_payload, resolved_dev
    end
  end
end
