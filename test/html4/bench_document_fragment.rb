# frozen_string_literal: true

require "helper"

class TestBenchHTML4DocumentFragment < Nokogiri::TestBenchmark
  describe "HTML4::DocumentFragment.parse without a context node" do
    bench_range { bench_linear(4_000, 24_000, 4_000) }

    bench("many comments") do
      assert_subquadratic { |n| Nokogiri::HTML4::DocumentFragment.parse("<!---->" * n) }
    end

    bench("many newlines before a body tag") do
      assert_subquadratic { |n| Nokogiri::HTML4::DocumentFragment.parse(("\n" * n) + "x<body") }
    end
  end
end
