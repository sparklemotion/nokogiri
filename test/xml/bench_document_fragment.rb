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
end
