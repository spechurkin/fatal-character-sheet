# frozen_string_literal: true
# pattern: Functional Core
# Reason: Defines the localization-keyed domain exception type without I/O.

module Fatal
  class Error < ArgumentError
    attr_reader :key, :details

    def initialize(key, **details)
      @key = key
      @details = details.freeze
      super(key)
    end
  end
end
