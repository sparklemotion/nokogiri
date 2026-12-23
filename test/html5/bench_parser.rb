# frozen_string_literal: true

require "helper"

if Nokogiri.uses_gumbo?
  class TestBenchHTML5Parser < Nokogiri::TestBenchmark
    describe "HTML5 text foster-parented out of a table" do
      bench_range { bench_linear(8_000, 48_000, 8_000) }

      bench("document") do
        assert_subquadratic { |n| Nokogiri::HTML5.parse("<table>" + "aaaaaaaaaaaaaaaa</td>" * n) }
      end

      bench("fragment") do
        assert_subquadratic { |n| Nokogiri::HTML5.fragment("<table>" + "aaaaaaaaaaaaaaaa</td>" * n) }
      end
    end
  end
end
