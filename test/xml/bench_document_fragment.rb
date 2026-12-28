# frozen_string_literal: true

require "helper"

class TestBenchXMLDocumentFragment < Nokogiri::TestBenchmark
  describe "XML::DocumentFragment.parse without a context node" do
    bench_range { bench_linear(4_000, 24_000, 4_000) }

    bench("many comments") do
      assert_subquadratic { |n| Nokogiri::XML::DocumentFragment.parse("<!---->" * n) }
    end

    bench("many processing instructions") do
      assert_subquadratic { |n| Nokogiri::XML::DocumentFragment.parse("<?x?>" * n) }
    end
  end

  describe "XML::DocumentFragment#css" do
    bench_range { bench_linear(4_000, 24_000, 4_000) }

    ["b", "[id]"].each do |selector|
      bench("many top-level nodes, #{selector}") do
        fragments = self.class.bench_range.to_h do |n|
          [n, Nokogiri::XML::DocumentFragment.parse("text<p><b id='x'/></p>" * n)]
        end

        assert_subquadratic { |n| fragments[n].css(selector) }
      end
    end
  end
end
