# frozen_string_literal: true

module Nokogiri
  module CSS
    module SelectorCache # :nodoc:
      # Bound the cache so dynamic selectors (e.g. "#comment-#{id}") cannot grow memory without limit.
      MAX_SIZE = 1024

      @cache = {}
      @mutex = Mutex.new

      class << self
        # Retrieve the cached XPath expressions for the key
        def [](key)
          @mutex.synchronize { @cache[key] }
        end

        # Insert the XPath expressions `value` at the cache key
        def []=(key, value)
          @mutex.synchronize do
            key = snapshot_key(key)
            if @cache.size >= MAX_SIZE && !@cache.key?(key)
              @cache.shift
              @cache.clear if @cache.size >= MAX_SIZE
            end
            @cache[key] = value
          end
        end

        # Clear the cache
        def clear_cache(create_new_object = false)
          @mutex.synchronize do
            if create_new_object # used in tests to avoid 'method redefined' warnings when injecting spies
              @cache = {}
            else
              @cache.clear
            end
          end
        end

        # Construct a unique key cache key
        def key(selector:, visitor:)
          [selector, visitor.config]
        end

        private

        def snapshot_key(obj)
          case obj
          when String
            obj.frozen? ? obj : obj.dup.freeze
          when Array
            obj.map { |item| snapshot_key(item) }.freeze
          when Hash
            if obj.compare_by_identity?
              copy = {}.compare_by_identity
              obj.each { |k, v| copy[k] = snapshot_key(v) }
              copy.freeze
            else
              obj.each_with_object({}) { |(k, v), copy| copy[snapshot_key(k)] = snapshot_key(v) }.freeze
            end
          else
            obj
          end
        end
      end
    end
  end
end
