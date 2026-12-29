# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class PersistenceTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Тест', race: 'Human', gender: 'Male')
  end

  def test_save_replaces_existing_file_and_preserves_return_value
    Dir.mktmpdir('fatal-save-test-', Dir.pwd) do |dir|
      path = File.join(dir, 'character.json')
      File.write(path, 'old')
      bytes = Fatal::Sheet.write(path, @character)
      assert_equal File.size(path), bytes
      assert_equal @character, Fatal::Sheet.read(path)
      assert_empty Dir.glob(File.join(dir, '.fatal-save-*'))
    end
  end

  def test_failed_replacement_preserves_existing_file_and_cleans_temporary_file
    Dir.mktmpdir('fatal-save-test-', Dir.pwd) do |dir|
      path = File.join(dir, 'character.json')
      Fatal::Sheet.write(path, @character)
      original = File.binread(path)
      changed = @character.merge('name' => 'Другое имя')
      original_rename = File.method(:rename)
      File.define_singleton_method(:rename) { |*| raise Errno::EACCES }
      begin
        assert_raises(Errno::EACCES) { Fatal::Sheet.write(path, changed) }
      ensure
        File.define_singleton_method(:rename, original_rename)
      end
      assert_equal original, File.binread(path)
      assert_equal @character, Fatal::Sheet.read(path)
      assert_empty Dir.glob(File.join(dir, '.fatal-save-*'))
    end
  end

  def test_binary_export_preserves_bytes_and_replaces_atomically
    Dir.mktmpdir('fatal-save-test-', Dir.pwd) do |dir|
      path = File.join(dir, 'sheet.pdf')
      File.binwrite(path, 'old')
      bytes = "%PDF-\xFF\x00\x80".b
      assert_equal bytes.bytesize, Fatal::Sheet.write_binary(path, bytes)
      assert_equal bytes, File.binread(path)
      assert_empty Dir.glob(File.join(dir, '.fatal-save-*'))
    end
  end

  def test_invalid_character_never_overwrites_existing_file
    Dir.mktmpdir('fatal-save-test-', Dir.pwd) do |dir|
      path = File.join(dir, 'character.json')
      Fatal::Sheet.write(path, @character)
      original = File.binread(path)
      invalid = @character.merge('name' => nil)
      assert_raises(Fatal::Error) { Fatal::Sheet.write(path, invalid) }
      assert_equal original, File.binread(path)
      assert_empty Dir.glob(File.join(dir, '.fatal-save-*'))
    end
  end
end
