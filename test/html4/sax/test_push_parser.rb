# -*- coding: utf-8 -*-
# frozen_string_literal: true

require "helper"

describe Nokogiri::HTML4::SAX::PushParser do
  let(:parser) { Nokogiri::HTML4::SAX::PushParser.new(Nokogiri::SAX::TestCase::Doc.new) }

  it :test_end_document_called do
    parser << <<~HTML
      <p id="asdfasdf">
        <!-- This is a comment -->
        Paragraph 1
      </p>
    HTML
    refute(parser.document.end_document_called)
    parser.finish
    assert(parser.document.end_document_called)
  end

  it :test_start_element do
    parser << <<~HTML
      <!DOCTYPE html PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN" "http://www.w3.org/TR/REC-html40/loose.dtd">
      <html><head><body><p id="asdfasdf">
    HTML

    assert_equal(
      [["html", []], ["head", []], ["body", []], ["p", [["id", "asdfasdf"]]]],
      parser.document.start_elements,
    )

    parser << <<~HTML
      <!-- This is a comment -->
      Paragraph 1
      </p></body></html>
    HTML
    assert_equal([" This is a comment "], parser.document.comments)
    parser.finish
  end

  it :test_chevron_partial_html do
    parser << <<~HTML
      <p id="asdfasdf">
    HTML

    parser << <<~HTML
        <!-- This is a comment -->
        Paragraph 1
      </p>
    HTML
    assert_equal([" This is a comment "], parser.document.comments)
    parser.finish
  end

  it :test_chevron do
    parser << <<~HTML
      <p id="asdfasdf">
        <!-- This is a comment -->
        Paragraph 1
      </p>
    HTML
    parser.finish
    assert_equal([" This is a comment "], parser.document.comments)
  end

  it :test_default_options do
    assert_equal(0, parser.options)
  end

  it "raises instead of crashing when used uninitialized" do
    skip_unless_libxml2("JRuby raises a NullPointerException instead of crashing")

    uninitialized = Nokogiri::HTML4::SAX::PushParser.allocate

    refute_valgrind_errors do
      error = assert_raises(RuntimeError) { uninitialized << "<p>" }
      assert_match(/Uninitialized .* struct/, error.message)
    end
  end

  it "propagates an exception from a handler method and calls no more handler methods" do
    skip_unless_libxml2("JRuby calls handler methods on another thread and does not raise their exceptions from write")

    error_class = Class.new(StandardError)
    handler = Class.new(Nokogiri::SAX::TestCase::Doc) do
      define_method(:comment) { |_| raise error_class }
    end.new
    parser = Nokogiri::HTML4::SAX::PushParser.new(handler)

    assert_raises(error_class) do
      parser.write("<html><body><!-- stop --><p>hello</p></body></html>", true)
    end

    refute_includes(handler.start_elements.map(&:first), "p")
    refute(handler.end_document_called)
  end

  [0, Nokogiri::XML::ParseOptions::RECOVER].each do |options|
    it "refuses a later write after a handler method raises (options=#{options})" do
      skip_unless_libxml2("JRuby calls handler methods on another thread and does not raise their exceptions from write")

      error_class = Class.new(StandardError)
      handler = Class.new(Nokogiri::SAX::TestCase::Doc) do
        define_method(:comment) { |_| raise error_class }
      end.new
      parser = Nokogiri::HTML4::SAX::PushParser.new(handler)
      parser.options = options

      assert_raises(error_class) { parser << "<html><body><!-- stop --><p>hello</p>" }

      e = assert_raises(RuntimeError) { parser.finish }
      assert_match(/handler raised/, e.message)
      refute(handler.end_document_called)
    end
  end

  it "refuses a later write after a handler method raises in a frozen parser" do
    skip_unless_libxml2("JRuby calls handler methods on another thread and does not raise their exceptions from write")

    error_class = Class.new(StandardError)
    handler = Class.new(Nokogiri::SAX::TestCase::Doc) do
      define_method(:comment) { |_| raise error_class }
    end.new
    parser = Nokogiri::HTML4::SAX::PushParser.new(handler).freeze

    assert_raises(error_class) { parser << "<html><body><!-- stop --><p>hello</p>" }

    e = assert_raises(RuntimeError) { parser.finish }
    assert_match(/handler raised/, e.message)
    refute(handler.end_document_called)
  end
end
