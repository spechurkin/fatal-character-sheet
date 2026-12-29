# frozen_string_literal: true
# pattern: Mixed (unavoidable)
# Reason: Loads locale JSON catalogs from disk and resolves translations cleanly.

require 'json'

module Fatal
  module I18n
    FALLBACK = 'en'
    LOCALES_DIR = File.expand_path('../../../locales', __dir__)

    class Catalog
      def initialize(directory = LOCALES_DIR)
        @catalogs = {}
        Dir.glob(File.join(directory, '*.json')).sort.each do |file|
          code = File.basename(file, '.json').downcase.tr('_', '-')
          next unless valid_locale?(code)

          begin
            data = JSON.parse(File.read(file, encoding: 'UTF-8'))
            next unless data.is_a?(Hash) && data.values.all? { |value| value.is_a?(String) }

            @catalogs[code] = data.freeze
          rescue JSON::ParserError, SystemCallError, EncodingError
            next
          end
        end
      end

      def locales
        @catalogs.keys.sort
      end

      def resolve(locale)
        candidates(locale).find { |code| @catalogs.key?(code) } || FALLBACK
      end

      def t(locale, key, **values)
        text = candidates(locale).filter_map { |code| @catalogs.dig(code, key.to_s) }.first || key.to_s
        text.gsub(/%\{([a-zA-Z_][a-zA-Z0-9_]*)}/) do |placeholder|
          values.fetch(Regexp.last_match(1).to_sym, placeholder).to_s
        end
      end

      private

      def candidates(locale)
        code = locale.to_s.downcase.tr('_', '-').split(/[.@]/, 2).first || ''
        code = '' unless valid_locale?(code)
        parts = code.split('-')
        result = []
        until parts.empty?
          result << parts.join('-')
          parts.pop
        end
        (result + [FALLBACK]).uniq
      end

      def valid_locale?(code)
        code.match?(/\A[a-z]{2,8}(?:-[a-z0-9]{2,8})*\z/)
      end
    end

    def self.catalog
      @catalog ||= Catalog.new
    end

    def self.locales
      catalog.locales
    end

    def self.resolve(locale)
      catalog.resolve(locale)
    end

    def self.t(locale, key, **values)
      catalog.t(locale, key, **values)
    end

    def self.name(locale, value)
      id = value.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
      t(locale, "entities.#{id}")
    end
  end
end
