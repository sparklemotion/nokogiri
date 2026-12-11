# -*- encoding: utf-8 -*-
# frozen_string_literal: true

require "helper"

module Nokogiri
  module XSLT
    class TestCustomFunctions < Nokogiri::TestCase
      def setup
        super
        @xml = Nokogiri.XML(<<~EOXML)
          <?xml version="1.0" encoding="UTF-8"?>
          <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1 plus MathML 2.0//EN"
           "http://www.w3.org/TR/MathML2/dtd/xhtml-math11-f.dtd">
          <html xmlns="http://www.w3.org/1999/xhtml" lang="en">
            <head>
              <meta http-equiv="Content-type" content="application/xhtml+xml"/>
              <title>Foo</title>
            </head>
            <body>
              <h1>Foo</h1>
              <p>Lorem ipsum.</p>
            </body>
          </html>
        EOXML
      end

      def test_global_function_jruby_not_impl
        skip_unless_jruby("only testing not-impl on java")
        assert_raises(NotImplementedError) do
          XSLT.register("http://e.org/functions", Class.new)
        end
      end

      def test_global_function
        skip_unless_libxml2("java version doesn't support this feature")
        foo = Class.new do
          def capitalize(nodes)
            nodes.first.content.upcase
          end
        end

        XSLT.register("http://e.org/functions", foo)

        xsl = Nokogiri.XSLT(<<~EOXSL)
          <?xml version="1.0"?>
          <xsl:stylesheet version="1.0"
            xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
            xmlns:f="http://e.org/functions"
            extension-element-prefixes="f">
            <xsl:template match="@*|node()">
              <xsl:copy>
                <xsl:apply-templates select="@*|node()"/>
                <xsl:apply-imports/>
              </xsl:copy>
            </xsl:template>
            <xsl:template match="text()">
              <xsl:copy-of select="f:capitalize(.)"/>
            </xsl:template>
          </xsl:stylesheet>
        EOXSL

        result = xsl.transform(@xml)
        assert_match(/FOO/, result.css("title").first.text)
      end

      def test_function_arguments
        skip_unless_libxml2("java version doesn't support this feature")

        foo = Class.new do
          def multiarg(*args)
            args.join("-")
          end

          def numericarg(arg)
            arg * 2
          end
        end

        xsl = Nokogiri.XSLT(<<~EOXSL, "http://e.org/functions" => foo)
          <?xml version="1.0"?>
          <xsl:stylesheet version="1.0"
            xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
            xmlns:f="http://e.org/functions"
            extension-element-prefixes="f">
            <xsl:template match="text()">
              <xsl:copy-of select="f:multiarg('abc', 'xyz')"/>
              <xsl:copy-of select="f:numericarg(42)"/>
            </xsl:template>
          </xsl:stylesheet>
        EOXSL

        result = xsl.transform(@xml)
        assert_match(
          /^(abc-xyz84)+$/,
          result.children.first.content,
        )
      end

      def test_function_XSLT
        skip_unless_libxml2("java version doesn't support this feature")
        foo = Class.new do
          def america(nodes)
            nodes.first.content.upcase
          end
        end

        xsl = Nokogiri.XSLT(<<~EOXSL, "http://e.org/functions" => foo)
          <?xml version="1.0"?>
          <xsl:stylesheet version="1.0"
            xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
            xmlns:f="http://e.org/functions"
            extension-element-prefixes="f">
            <xsl:template match="@*|node()">
              <xsl:copy>
                <xsl:apply-templates select="@*|node()"/>
                <xsl:apply-imports/>
              </xsl:copy>
            </xsl:template>
            <xsl:template match="text()">
              <xsl:copy-of select="f:america(.)"/>
            </xsl:template>
          </xsl:stylesheet>
        EOXSL
        result = xsl.transform(@xml)
        assert_match(/FOO/, result.css("title").first.text)
      end

      describe "node-sets and the XPath context document" do
        before { skip_unless_libxml2("java version doesn't support this feature") }

        let(:other_document) { Nokogiri.XML("<x><y/><y/></x>") }

        let(:functions) do
          other_document = self.other_document

          Class.new do
            def count(nodes)
              nodes.length
            end

            def describe(*args)
              args.map(&:inspect).join(",")
            end

            def array(_string)
              []
            end

            define_method(:other_nodes) do |_string|
              other_document.xpath("//y")
            end
          end
        end

        def stylesheet(body, top: "")
          Nokogiri.XSLT(<<~EOXSL, "http://e.org/functions" => functions)
            <xsl:stylesheet version="1.0"
              xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
              xmlns:f="http://e.org/functions"
              xmlns:exsl="http://exslt.org/common"
              extension-element-prefixes="f exsl">
              #{top}
              <xsl:key name="k" match="i" use="."/>
              <xsl:variable name="fragment"><i>a</i><i>b</i></xsl:variable>
              <xsl:template match="/"><o>#{body}</o></xsl:template>
            </xsl:stylesheet>
          EOXSL
        end

        def transform_for_each(select, expression, document: Nokogiri.XML("<root/>"))
          stylesheet(<<~EOXSL).transform(document)
            <xsl:for-each select="#{select}">
              <c><xsl:value-of select="#{expression}"/></c>
            </xsl:for-each>
          EOXSL
        end

        def transform_in_fragment(expression)
          transform_for_each("exsl:node-set($fragment)/i", expression)
        end

        describe "in the input document" do
          it "accepts a returned Array" do
            result = transform_for_each("/root", "count(f:array('x'))")

            assert_equal(["0"], result.css("c").map(&:text))
          end
        end

        describe "in another document that Ruby owns" do
          it "passes a node-set argument" do
            result = transform_for_each("f:other_nodes('x')", "f:count(../y)")

            assert_equal(["2", "2"], result.css("c").map(&:text))
          end

          it "accepts a returned Array" do
            result = transform_for_each("f:other_nodes('x')", "count(f:array('x'))")

            assert_equal(["0", "0"], result.css("c").map(&:text))
          end
        end

        describe "in a result tree fragment" do
          it "passes string, number and boolean arguments" do
            result = transform_in_fragment("f:describe(string(.), 1, true())")

            assert_equal(['"a",1.0,true', '"b",1.0,true'], result.css("c").map(&:text))
          end

          it "accepts a returned NodeSet" do
            result = transform_in_fragment("count(f:other_nodes('x'))")

            assert_equal(["2", "2"], result.css("c").map(&:text))
          end

          it "raises when passed a node-set argument" do
            e = assert_raises(RuntimeError) { transform_in_fragment("f:describe('x', ../i)") }
            assert_match(/pass a node-set to the Ruby function 'describe'.*no Ruby object/, e.message)
          end

          it "raises when passed a node-set argument after key() has used the fragment" do
            e = assert_raises(RuntimeError) { transform_in_fragment("f:count(key('k', 'a'))") }
            assert_match(/pass a node-set to the Ruby function 'count'/, e.message)
          end

          it "raises when the function returns an Array" do
            e = assert_raises(RuntimeError) { transform_in_fragment("count(f:array('x'))") }
            assert_match(/return an Array from the Ruby function 'array'.*no Ruby object/, e.message)
          end
        end

        describe "in a document loaded by document()" do
          it "raises when passed a node-set argument" do
            e = assert_raises(RuntimeError) do
              Dir.chdir(ASSETS_DIR) do
                transform_for_each("document('address_book.xml')/*/*", "f:count(../*)")
              end
            end
            assert_match(/pass a node-set to the Ruby function 'count'/, e.message)
          end
        end

        describe "in the copy of the input document that the transform makes for xsl:strip-space" do
          it "raises when passed a node-set argument" do
            doc = Nokogiri.XML("<root>\n  <i>a</i>\n</root>")
            doc.root.children.to_a # wrap the blank text nodes, so the transform copies the document

            e = assert_raises(RuntimeError) do
              stylesheet("<xsl:value-of select='f:count(//i)'/>", top: '<xsl:strip-space elements="*"/>').transform(doc)
            end
            assert_match(/pass a node-set to the Ruby function 'count'/, e.message)
          end
        end
      end

      describe "when a function raises" do
        before { skip_unless_libxml2("the C extension's handling of a raise") }

        let(:raising_functions) do
          Class.new do
            class << self
              attr_accessor :calls
            end

            def boom(_nodes)
              self.class.calls += 1
              raise(ArgumentError, "boom")
            end
          end.tap { |functions| functions.calls = 0 }
        end

        let(:stylesheet) do
          Nokogiri.XSLT(<<~EOXSL, "http://e.org/functions" => raising_functions)
            <?xml version="1.0"?>
            <xsl:stylesheet version="1.0"
              xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
              xmlns:f="http://e.org/functions"
              extension-element-prefixes="f">
              <xsl:template match="text()">
                <xsl:copy-of select="f:boom(.)"/>
              </xsl:template>
            </xsl:stylesheet>
          EOXSL
        end

        it "raises the function's exception" do
          e = assert_raises(ArgumentError) { stylesheet.transform(@xml) }
          assert_equal("boom", e.message)
        end

        it "stops the transform" do
          assert_raises(ArgumentError) { stylesheet.transform(@xml) }
          assert_equal(1, raising_functions.calls)
        end

        it "does not leave a stale error handler" do
          assert_raises(ArgumentError) { stylesheet.transform(@xml) }

          GC.start
          canaries = Array.new(10_000) { +"" }
          # the invalid select expression is reported to libxml2's global generic error handler
          capture_subprocess_io do
            assert_raises(RuntimeError) do
              Nokogiri.XSLT(<<~EOXSL)
                <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
                  <xsl:template match="/"><xsl:value-of select="1 +"/></xsl:template>
                </xsl:stylesheet>
              EOXSL
            end
          end
          assert(canaries.all?(&:empty?), "error was appended to the failed transform's collected error string")
        end

        it "still reports libxslt errors from later transforms" do
          assert_raises(ArgumentError) { stylesheet.transform(@xml) }

          # libxslt reports this error only to its global generic error handler
          format_error = Nokogiri.XSLT(<<~EOXSL)
            <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
              <xsl:template match="/"><xsl:value-of select="format-number(1.5, '0.0.0')"/></xsl:template>
            </xsl:stylesheet>
          EOXSL
          e = assert_raises(RuntimeError) { format_error.transform(Nokogiri::XML("<root/>")) }
          if truffleruby_system_libraries?
            assert_includes(e.message, "xslt_generic_error_handler: %s")
          else
            assert_includes(e.message, "error in format string")
          end
        end
      end
    end
  end
end
