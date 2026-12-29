# frozen_string_literal: true
# pattern: Imperative Shell
# Reason: Performs atomic file writes, rolling .bak backups, and multi-character/campaign JSON storage on disk.

require 'fileutils'
require 'json'
require 'rbconfig'
require 'securerandom'
require 'tmpdir'
require_relative 'snapshot_adapter'
require_relative '../campaign/campaign'
require_relative '../core/rule_settings'

module Fatal
  module Persistence
    # Multi-character, draft, autosave, and campaign storage with atomic temp-rename writes and .bak backups.
    class WorkspaceStore
      MAX_BACKUPS_PER_CHARACTER = 20
      WINDOWS_RESERVED_NAMES = /\A(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\z/i
      DEFAULT_REPO_WORKSPACE = File.expand_path('../../../workspace', __dir__).freeze

      def self.default_workspace_dir(
        repo_dir: DEFAULT_REPO_WORKSPACE,
        env: ENV,
        host_os: default_host_os,
        home: nil,
        packaged: packaged_app?,
        app_path: packaged_app_path
      )
        override = non_empty_env(env, 'FATAL_WORKSPACE_DIR')
        return File.expand_path(override) if override

        if packaged
          if app_path && !app_path.to_s.strip.empty?
            portable_dir = File.join(File.dirname(File.expand_path(app_path.to_s)), 'workspace')
            return portable_dir if File.directory?(portable_dir) && directory_writable?(portable_dir)
          end
          return user_data_workspace_dir(env: env, host_os: host_os, home: home)
        end

        return repo_dir if directory_writable?(repo_dir)

        user_data_workspace_dir(env: env, host_os: host_os, home: home)
      end

      def self.default_host_os
        os = RbConfig::CONFIG['host_os'].to_s
        return 'windows' if os.match?(/mswin|mingw|cygwin/i) || File::ALT_SEPARATOR == '\\'

        os
      end

      def self.packaged_app?
        return false unless defined?(Java::JavaLang::System)

        !Java::JavaLang::System.getProperty('fatal.app.dir').to_s.strip.empty? ||
          !Java::JavaLang::System.getProperty('jpackage.app-path').to_s.strip.empty?
      end

      def self.packaged_app_path
        return nil unless defined?(Java::JavaLang::System)

        val = Java::JavaLang::System.getProperty('jpackage.app-path').to_s.strip
        val.empty? ? nil : val
      end

      def self.directory_writable?(dir)
        target = File.expand_path(dir)
        target = File.dirname(target) until File.exist?(target) || target == File.dirname(target)
        return false unless File.directory?(target)

        probe = File.join(target, ".fatal_write_probe_#{Process.pid}_#{SecureRandom.hex(6)}")
        File.open(probe, File::WRONLY | File::CREAT | File::EXCL) { |f| f.write('') }
        true
      rescue SystemCallError
        false
      ensure
        File.delete(probe) if defined?(probe) && probe && File.exist?(probe)
      end

      def self.user_data_workspace_dir(env:, host_os:, home:)
        home_dir = resolve_home(env, home)
        os = host_os.to_s
        if os.match?(/mswin|mingw|cygwin|windows/i)
          base = non_empty_env(env, 'LOCALAPPDATA') || File.join(home_dir, 'AppData', 'Local')
        elsif os.match?(/darwin/i)
          base = File.join(home_dir, 'Library', 'Application Support')
        else
          base = non_empty_env(env, 'XDG_DATA_HOME') || File.join(home_dir, '.local', 'share')
        end
        File.join(base, 'fatal-character-sheet', 'workspace')
      end

      def self.non_empty_env(env, key)
        val = env[key].to_s.strip
        val.empty? ? nil : val
      end

      def self.resolve_home(env, home)
        return home.to_s unless home.nil? || home.to_s.strip.empty?

        Dir.home
      rescue ArgumentError
        non_empty_env(env, 'USERPROFILE') || non_empty_env(env, 'HOME') || Dir.tmpdir
      end

      def initialize(root_dir)
        @root_dir = File.expand_path(root_dir)
        @characters_dir = File.join(@root_dir, 'characters')
        @campaigns_dir = File.join(@root_dir, 'campaigns')
        @backups_dir = File.join(@root_dir, 'backups')
      end

      attr_reader :root_dir

      def save_character(id, character, autosave: false)
        char_id = sanitize_id!(id)
        Rules.validate!(character)
        FileUtils.mkdir_p(@characters_dir)
        FileUtils.mkdir_p(@backups_dir)

        target = character_path(char_id, autosave: autosave)
        rotate_backup(target, char_id) if File.exist?(target) && !autosave
        atomic_write_json(target, character)
        target
      end

      def load_character(id, autosave: false)
        char_id = sanitize_id!(id)
        path = character_path(char_id, autosave: autosave)
        raise Error.new('errors.file_io', detail: "Missing character: #{char_id}") unless File.exist?(path)

        raw = read_json_file(path, "#{char_id}.json")
        Rules.validate!(raw)
        SnapshotAdapter.from_hash(raw)
      end

      def delete_character(id)
        char_id = sanitize_id!(id)
        [false, true].each do |autosave|
          path = character_path(char_id, autosave: autosave)
          File.delete(path) if File.exist?(path)
        end
      end

      def save_rule_settings(settings)
        raise Error.new('errors.invalid_rule_setting') unless settings.is_a?(Core::RuleSettings)

        payload = settings.to_h
        Core::RuleSettings.from_h(payload)
        FileUtils.mkdir_p(@root_dir)
        target = File.join(@root_dir, 'settings.json')
        atomic_write_json(target, payload)
        target
      end

      def load_rule_settings
        path = File.join(@root_dir, 'settings.json')
        return Core::RuleSettings.default unless File.exist?(path)

        Core::RuleSettings.from_h(read_json_file(path, 'settings.json'))
      end

      def list_characters
        return [] unless Dir.exist?(@characters_dir)

        Dir.glob(File.join(@characters_dir, '*.json'))
           .reject { |p| p.end_with?('.autosave.json') }
           .map { |p| File.basename(p, '.json') }
           .sort
      end

      def save_campaign(campaign)
        raise Error.new('errors.invalid_campaign') unless campaign.is_a?(Campaign::CampaignState)

        cam_id = sanitize_id!(campaign.id)
        payload = campaign.to_h
        Campaign::CampaignState.from_h(payload)
        FileUtils.mkdir_p(@campaigns_dir)
        target = File.join(@campaigns_dir, "#{cam_id}.json")
        atomic_write_json(target, payload)
        target
      end

      def load_campaign(id)
        cam_id = sanitize_id!(id)
        path = File.join(@campaigns_dir, "#{cam_id}.json")
        raise Error.new('errors.file_io', detail: "Missing campaign: #{cam_id}") unless File.exist?(path)

        Campaign::CampaignState.from_h(read_json_file(path, "#{cam_id}.json"))
      end

      def list_campaigns
        return [] unless Dir.exist?(@campaigns_dir)

        Dir.glob(File.join(@campaigns_dir, '*.json')).map { |p| File.basename(p, '.json') }.sort
      end

      private

      def character_path(char_id, autosave:)
        suffix = autosave ? '.autosave.json' : '.json'
        File.join(@characters_dir, "#{char_id}#{suffix}")
      end

      def sanitize_id!(id)
        s = id.to_s.strip
        raise Error.new('errors.file_io', detail: 'Invalid identifier') unless s.match?(/\A[a-zA-Z0-9_-]{1,64}\z/)
        raise Error.new('errors.file_io', detail: "Reserved identifier: #{s}") if s.match?(WINDOWS_RESERVED_NAMES)

        s
      end

      def rotate_backup(target, char_id)
        stamp = ::Time.now.utc.strftime('%Y%m%d%H%M%S_%6N')
        counter = 0
        backup_path = loop do
          suffix = counter.zero? ? '' : "_#{counter}"
          candidate = File.join(@backups_dir, "#{char_id}_#{stamp}#{suffix}.json.bak")
          break candidate unless File.exist?(candidate)

          counter += 1
        end
        FileUtils.cp(target, backup_path)
        prune_backups(char_id)
      end

      def prune_backups(char_id)
        pattern = /\A#{Regexp.escape(char_id)}_\d{14}_\d{6}(?:_\d+)?\.json\.bak\z/
        existing = Dir.glob(File.join(@backups_dir, "#{char_id}_*.json.bak"))
                      .select { |path| File.basename(path).match?(pattern) }
                      .sort
        excess = existing.length - MAX_BACKUPS_PER_CHARACTER
        existing.first(excess).each { |old| File.delete(old) if File.exist?(old) } if excess.positive?
      end

      def atomic_write_json(target, payload)
        require_relative '../sheet' unless defined?(Fatal::Sheet)
        Fatal::Sheet.write_binary(target, "#{JSON.pretty_generate(payload)}\n".encode('UTF-8'))
      end

      def read_json_file(path, label)
        JSON.parse(File.read(path, encoding: 'UTF-8'))
      rescue JSON::ParserError => e
        raise Error.new('errors.file_io', detail: "Corrupt #{label}: #{e.message}")
      rescue StandardError => e
        raise Error.new('errors.file_io', detail: "Failed to read #{label}: #{e.message}")
      end
    end
  end
end
