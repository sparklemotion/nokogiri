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

    {
      "name" => ->(i) { "z#{i}" },
      "value" => ->(i) { "z=#{i}" },
    }.each do |difference, last_attribute|
      describe "HTML5 nested formatting elements that differ only in the #{difference} of the last attribute" do
        bench_range { bench_linear(60, 360, 60) }

        define_method(:nested_formatting_elements) do |count|
          shared_attributes = Array.new(199) { |i| "a#{i}" }.join(" ")
          Array.new(count) { |i| "<b #{shared_attributes} #{last_attribute.call(i)}>" }.join
        end

        bench("document") do
          assert_subquadratic { |n| Nokogiri::HTML5.parse(nested_formatting_elements(n)) }
        end

        bench("fragment") do
          assert_subquadratic { |n| Nokogiri::HTML5.fragment(nested_formatting_elements(n)) }
        end
      end
    end
  end
end
