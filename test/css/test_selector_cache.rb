# frozen_string_literal: true

require "helper"

describe Nokogiri::CSS::SelectorCache do
  before do
    Nokogiri::CSS::SelectorCache.clear_cache
    Nokogiri::CSS::SelectorCache.class_eval do
      class << @cache
        alias_method :old_bracket, :[]

        def access_count
          @access_count ||= 0
        end

        def [](key)
          @access_count ||= 0
          @access_count += 1
          old_bracket(key)
        end
      end
    end
  end

  after do
    Nokogiri::CSS::SelectorCache.clear_cache(true)
  end

  let(:selector_list) { "a1 > b2 > c3" }

  it "uses the cache by default" do
    Nokogiri::CSS.xpath_for(selector_list)
    Nokogiri::CSS.xpath_for(selector_list)

    assert_equal(1, Nokogiri::CSS::SelectorCache.class_eval { @cache.count })
    assert_equal(2, Nokogiri::CSS::SelectorCache.class_eval { @cache.access_count })
  end

  it "uses the cache when explicitly requested" do
    Nokogiri::CSS.xpath_for(selector_list, cache: true)
    Nokogiri::CSS.xpath_for(selector_list, cache: true)

    assert_equal(1, Nokogiri::CSS::SelectorCache.class_eval { @cache.count })
    assert_equal(2, Nokogiri::CSS::SelectorCache.class_eval { @cache.access_count })
  end

  it "does not use the cache when explicitly requested" do
    Nokogiri::CSS.xpath_for(selector_list, cache: false)
    Nokogiri::CSS.xpath_for(selector_list, cache: false)

    assert_equal(0, Nokogiri::CSS::SelectorCache.class_eval { @cache.count })
    assert_equal(0, Nokogiri::CSS::SelectorCache.class_eval { @cache.access_count })
  end

  it "uses the cached expressions" do
    Nokogiri::CSS::SelectorCache.clear_cache

    cache = Nokogiri::CSS::SelectorCache.instance_variable_get(:@cache)

    assert_empty(cache)
    Nokogiri::CSS.xpath_for(selector_list)
    refute_empty(cache)
    key = cache.keys.first

    cache[key] = ["this is an injected value"]
    assert_equal(["this is an injected value"], Nokogiri::CSS.xpath_for(selector_list))
  end

  it "test_cache_key_on_ns_prefix_and_visitor_config" do
    Nokogiri::CSS::SelectorCache.clear_cache

    cache = Nokogiri::CSS::SelectorCache.instance_variable_get(:@cache)
    assert_empty(cache)

    Nokogiri::CSS.xpath_for(selector_list)
    Nokogiri::CSS.xpath_for(selector_list, prefix: ".//")
    Nokogiri::CSS.xpath_for(selector_list, prefix: ".//", ns: { "example" => "http://example.com/" })
    Nokogiri::CSS.xpath_for(
      selector_list,
      visitor: Nokogiri::CSS::XPathVisitor.new(
        builtins: Nokogiri::CSS::XPathVisitor::BuiltinsConfig::ALWAYS,
        prefix: ".//",
        namespaces: { "example" => "http://example.com/" },
      ),
    )
    Nokogiri::CSS.xpath_for(
      selector_list,
      visitor: Nokogiri::CSS::XPathVisitor.new(
        builtins: Nokogiri::CSS::XPathVisitor::BuiltinsConfig::ALWAYS,
        doctype: Nokogiri::CSS::XPathVisitor::DoctypeConfig::HTML5,
        prefix: ".//",
        namespaces: { "example" => "http://example.com/" },
      ),
    )
    assert_equal(5, cache.length)
  end

  it "evicts the oldest entry when exceeding MAX_SIZE" do
    Nokogiri::CSS::SelectorCache.clear_cache
    cache = Nokogiri::CSS::SelectorCache.instance_variable_get(:@cache)
    max_size = Nokogiri::CSS::SelectorCache::MAX_SIZE

    max_size.times { |i| Nokogiri::CSS.xpath_for("div#id-#{i}") }
    assert_equal(max_size, cache.length)

    first_key = cache.keys.first
    second_key = cache.keys[1]

    # Updating an existing key at capacity does not evict other entries
    Nokogiri::CSS::SelectorCache[first_key] = ["//div[@id='id-0']"]
    assert_equal(max_size, cache.length)
    assert(cache.key?(first_key))

    # Inserting a new key at capacity evicts the oldest entry
    Nokogiri::CSS.xpath_for("div#id-#{max_size}")
    assert_equal(max_size, cache.length)
    refute(cache.key?(first_key))
    assert(cache.key?(second_key))
  end

  it "remains bounded when callers mutate cached selector strings or namespace hashes" do
    Nokogiri::CSS::SelectorCache.clear_cache
    cache = Nokogiri::CSS::SelectorCache.instance_variable_get(:@cache)
    max_size = Nokogiri::CSS::SelectorCache::MAX_SIZE

    (max_size + 32).times do |i|
      sel = "div#mut-#{i}"
      ns = { +"ex" => "http://example.com/#{i}" }
      Nokogiri::CSS.xpath_for(sel, ns: ns)
      sel << "-changed"
      ns["ex"] << "-changed"
      ns["extra"] = "http://extra.example.com/#{i}"
    end

    assert_equal(max_size, cache.length)
  end

  it "preserves compare_by_identity semantics for namespace hashes" do
    Nokogiri::CSS::SelectorCache.clear_cache

    doc = Nokogiri::XML('<root xmlns="http://example.com/"><item/></root>')
    identity_ns = {}.compare_by_identity
    identity_ns[+"xmlns"] = "http://example.com/"

    assert_empty(doc.css("item", identity_ns))
    assert_equal(1, doc.css("item", { "xmlns" => "http://example.com/" }).length)
  end
end
