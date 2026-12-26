# frozen_string_literal: true

require "helper"

module Nokogiri
  module XML
    class TestEntityReference < Nokogiri::TestCase
      def setup
        super
        @xml = Nokogiri::XML(File.open(XML_FILE), XML_FILE)
      end

      def test_new
        assert(ref = EntityReference.new(@xml, "ent4"))
        assert_instance_of(EntityReference, ref)
      end

      def test_newline_node
        # issue 719
        xml = <<~EOF
          <?xml version="1.0" ?>
          <item></item>
        EOF
        doc = Nokogiri::XML(xml)
        lf_node = Nokogiri::XML::EntityReference.new(doc, "#xa")
        doc.xpath("/item").first.add_child(lf_node)

        assert_match(/&#xa;/, doc.to_xml)
      end

      def test_predefined_entity_reference_content_assignment_does_not_crash
        # https://github.com/sparklemotion/nokogiri/issues/3816
        #
        # libxml2 points a predefined entity reference at its static entity
        # declaration, which has no document. content= must not unlink or pin it.
        doc = Nokogiri::XML("<root/>")

        ["amp", "lt", "gt", "quot", "apos"].each do |name|
          entity = Nokogiri::XML::EntityReference.new(doc, name)
          entity.content = ""
          entity.native_content = "ignored"

          assert_equal("&#{name};", entity.to_xml)
        end

        # the static declarations are still intact
        assert_equal("&", Nokogiri::XML::EntityReference.new(doc, "amp").content)
        assert_equal("&amp;", Nokogiri::XML::EntityReference.new(doc, "amp").to_xml)
      end

      def test_predefined_entity_reference_child_does_not_crash
        # https://github.com/sparklemotion/nokogiri/issues/3816
        doc = Nokogiri::XML("<root/>")
        entity = Nokogiri::XML::EntityReference.new(doc, "amp")

        assert_nil(entity.child)
      end

      def test_predefined_entity_reference_add_child_does_not_mutate_static_declaration
        # https://github.com/sparklemotion/nokogiri/issues/3816
        #
        # The static declaration is shared, so adding a child must not link the
        # node onto it. Otherwise the node shows up as a child of other
        # references to the same entity, including references in other documents.
        doc = Nokogiri::XML("<root/>")
        entity = Nokogiri::XML::EntityReference.new(doc, "amp")
        div = Nokogiri::XML::Node.new("div", doc)

        entity.add_child(div)
        entity.prepend_child(Nokogiri::XML::Node.new("span", doc))

        assert_nil(entity.child)
        assert_nil(div.parent)
        assert_equal("&amp;", entity.to_xml)
        assert_equal("&", entity.content)

        other = Nokogiri::XML::EntityReference.new(Nokogiri::XML("<other/>"), "amp")
        assert_nil(other.child)
      end

      def test_children_should_always_be_empty
        # https://github.com/sparklemotion/nokogiri/issues/1238
        #
        # libxml2 will create a malformed child node for predefined
        # entities. because any use of that child is likely to cause a
        # segfault, we shall pretend that it doesn't exist.
        entity = Nokogiri::XML::EntityReference.new(@xml, "amp")

        assert_equal(0, entity.children.length)

        entity.inspect # should not segfault
      end

      def test_serialization_of_local_entities_without_noent
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <!DOCTYPE test [ <!ENTITY quux "expansion"> ]>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml)
        assert_equal("<test>&quux;</test>", doc.root.to_xml)
      end

      def test_serialization_of_local_entities_with_noent
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <!DOCTYPE test [ <!ENTITY quux "expansion"> ]>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml) { |cfg| cfg.noent }
        assert_equal("<test>expansion</test>", doc.root.to_xml)
      end

      def test_serialization_of_undeclared_entities_without_noent
        if Nokogiri.uses_libxml?("< 2.13.0") # gnome/libxml2@45fe9924
          skip("libxml2 version under test is inconsistent in handling undeclared entities")
        end

        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml)
        assert_equal("<test>&quux;</test>", doc.root.to_xml)
      end

      def test_serialization_of_undeclared_entities_with_noent
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml) { |cfg| cfg.noent }
        assert_equal("<test/>", doc.root.to_xml)
      end

      def test_serialization_of_unresolved_entities_without_noent
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <!DOCTYPE test [
            <!ENTITY quux SYSTEM "http://0.0.0.0:8080/not-resolved.dtd">
          ]>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml)
        assert_equal("<test>&quux;</test>", doc.root.to_xml)
      end

      def test_serialization_of_unresolved_entities_with_noent
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <!DOCTYPE test [
            <!ENTITY quux SYSTEM "http://0.0.0.0:8080/not-resolved.dtd">
          ]>
          <test>&quux;</test>
        XML

        doc = Nokogiri::XML(xml) { |cfg| cfg.noent }
        assert_equal("<test/>", doc.root.to_xml)
      end
    end

    module Common
      PATH = "test/files/test_document_url/"

      attr_accessor :path, :parser

      def xml_document
        File.join(path, "document.xml")
      end

      class << self
        def included(base)
          def base.test_relative_and_absolute_path(method_name, &block)
            test_relative_path(method_name, &block)
            test_absolute_path(method_name, &block)
          end

          def base.test_absolute_path(method_name, &block)
            define_method("#{method_name}_with_absolute_path") do
              self.path = "#{File.expand_path(PATH)}/"
              instance_eval(&block)
            end
          end

          def base.test_relative_path(method_name, &block)
            define_method(method_name) do
              self.path = PATH
              instance_eval(&block)
            end
          end
        end
      end
    end

    class TestDOMEntityReference < Nokogiri::TestCase
      include Common

      def setup
        super
        @parser = Nokogiri::XML::Document
      end

      test_relative_and_absolute_path :test_dom_entity_reference_with_dtdload do
        # Make sure that we can parse entity references and include them in the document
        xml = File.read(xml_document)
        doc = @parser.parse(xml, path) do |cfg|
          cfg.default_xml
          cfg.dtdload
          cfg.noent
        end

        assert_empty doc.errors
        assert_equal "foobar", doc.xpath("//blah").text
      end

      test_relative_and_absolute_path :test_dom_entity_reference_with_dtdvalid do
        # Make sure that we can parse entity references and include them in the document
        xml = File.read(xml_document)
        doc = @parser.parse(xml, path) do |cfg|
          cfg.default_xml
          cfg.dtdvalid
          cfg.noent
        end

        assert_empty doc.errors
        assert_equal "foobar", doc.xpath("//blah").text
      end

      test_absolute_path :test_dom_dtd_loading_with_absolute_path do
        # Make sure that we can parse entity references and include them in the document
        xml = <<~XML
          <?xml version="1.0" encoding="UTF-8" ?>
          <!DOCTYPE document SYSTEM "#{path}/document.dtd">
          <document>
            <body>&bar;</body>
          </document>
        XML
        doc = @parser.parse(xml, xml_document) do |cfg|
          cfg.default_xml
          cfg.dtdvalid
          cfg.noent
        end

        assert_empty doc.errors
        assert_equal "foobar", doc.xpath("//blah").text
      end

      test_relative_and_absolute_path :test_dom_entity_reference_with_io do
        # Make sure that we can parse entity references and include them in the document
        xml = File.open(xml_document)
        doc = @parser.parse(xml, nil) do |cfg|
          cfg.default_xml
          cfg.dtdload
          cfg.noent
        end

        assert_empty doc.errors
        assert_equal "foobar", doc.xpath("//blah").text
      end

      test_relative_and_absolute_path :test_dom_entity_reference_without_noent do
        # Make sure that we don't include entity references unless NOENT is set to true
        xml = File.read(xml_document)
        doc = @parser.parse(xml, path) do |cfg|
          cfg.default_xml
          cfg.dtdload
        end

        assert_empty doc.errors
        assert_kind_of Nokogiri::XML::EntityReference, doc.xpath("//body").first.children.first
      end

      test_relative_and_absolute_path :test_dom_entity_reference_without_dtdload do
        # Make sure that we don't include entity references unless NOENT is set to true
        xml = File.read(xml_document)
        doc = @parser.parse(xml, path, &:default_xml)

        assert_kind_of Nokogiri::XML::EntityReference, doc.xpath("//body").first.children.first
        if Nokogiri.uses_libxml?(">= 2.13.0") # gnome/libxml2@b717abdd
          assert_equal ["5:14: WARNING: Entity 'bar' not defined"], doc.errors.map(&:to_s)
        elsif Nokogiri.uses_libxml?
          assert_equal ["5:14: ERROR: Entity 'bar' not defined"], doc.errors.map(&:to_s)
        end
      end

      test_relative_and_absolute_path :test_document_dtd_loading_with_nonet do
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?

        # Make sure that we don't load remote DTDs unless NONET is turned off
        refute_network_connection do |url|
          xml = <<~XML
            <?xml version="1.0" encoding="UTF-8" ?>
            <!DOCTYPE document SYSTEM "#{url}">
            <document>
              <body>&bar;</body>
            </document>
          XML
          doc = @parser.parse(xml, path) do |cfg|
            cfg.default_xml
            cfg.dtdload
          end

          assert_kind_of Nokogiri::XML::EntityReference, doc.xpath("//body").first.children.first
        end
      end
      # TODO: can we retrieve a resource pointing to localhost when NONET is set to true ?

      # short-form IPv4 hosts like "127.1" are a regression test for GHSA-v995-44v6-5fqm
      ["127.0.0.1", "127.1", "127.0.1"].each do |host|
        define_method("test_external_dtd_with_nonet_via_#{host}") do
          skip("MockServer not supported") unless Nokogiri::MockServer.supported?

          refute_network_connection(host:) do |url|
            xml = <<~XML
              <!DOCTYPE document SYSTEM "#{url}">
              <document>&bar;</document>
            XML
            Nokogiri::XML::Document.parse(xml) { |cfg| cfg.default_xml.dtdload }
          end
        end

        define_method("test_external_entity_with_nonet_via_#{host}") do
          skip("MockServer not supported") unless Nokogiri::MockServer.supported?

          refute_network_connection(host:) do |url|
            xml = <<~XML
              <!DOCTYPE document [<!ENTITY bar SYSTEM "#{url}">]>
              <document>&bar;</document>
            XML
            Nokogiri::XML::Document.parse(xml) { |cfg| cfg.default_xml.noent }
          end
        end
      end

      def test_absolute_path_dtd_under_network_base_with_nonet
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?

        refute_network_connection do |url|
          xml = <<~XML
            <!DOCTYPE document SYSTEM "/dtd">
            <document>&bar;</document>
          XML
          Nokogiri::XML::Document.parse(xml, url) { |cfg| cfg.default_xml.dtdload }
        end
      end
    end

    class TestSaxEntityReference < Nokogiri::SAX::TestCase
      include Common

      def setup
        super
        @parser = XML::SAX::Parser.new(Doc.new) do |ctx|
          ctx.replace_entities = true
        end
      end

      test_relative_and_absolute_path :test_sax_entity_reference do
        # Make sure that we can parse entity references and include them in the document
        xml = File.read(xml_document)
        @parser.parse(xml)

        actual = if Nokogiri.uses_libxml?(">= 2.13.0") # gnome/libxml2@b717abdd
          @parser.document.warnings
        else
          @parser.document.errors
        end

        actual = actual.map { |e| e.to_s.strip }
        expected = if !truffleruby_system_libraries?
          ["Entity 'bar' not defined"]
        elsif Nokogiri.uses_libxml?(">= 2.13.0")
          ["warning_func: %s"]
        else
          ["error_func: %s"]
        end

        assert_equal(expected, actual)
      end

      test_relative_and_absolute_path :test_more_sax_entity_reference do
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?

        # Make sure that we don't include entity references unless NOENT is set to true
        refute_network_connection do |url|
          xml = <<~XML
            <?xml version="1.0" encoding="UTF-8" ?>
            <!DOCTYPE document SYSTEM "#{url}">
            <document>
              <body>&bar;</body>
            </document>
          XML
          @parser.parse(xml)

          actual = if Nokogiri.uses_libxml?(">= 2.13.0") # gnome/libxml2@b717abdd
            @parser.document.warnings
          else
            @parser.document.errors
          end

          refute_nil(actual)
          refute_empty(actual)

          actual = actual.map { |e| e.to_s.strip }
          expected = if !truffleruby_system_libraries?
            ["Entity 'bar' not defined"]
          elsif Nokogiri.uses_libxml?(">= 2.13.0")
            ["warning_func: %s"]
          else
            ["error_func: %s"]
          end

          assert_equal(expected, actual)
        end
      end
    end

    class TestReaderEntityReference < Nokogiri::TestCase
      include Common

      def setup
        super
      end

      test_relative_and_absolute_path :test_reader_entity_reference do
        # Make sure that we can parse entity references and include them in the document
        xml = File.read(xml_document)
        reader = Nokogiri::XML::Reader(xml, path) do |cfg|
          cfg.default_xml
          cfg.dtdload
          cfg.noent
        end
        nodes = reader.map(&:value)

        assert_equal ["foobar"], nodes.compact.map(&:strip).reject(&:empty?)
      end

      test_relative_and_absolute_path :test_reader_entity_reference_without_noent do
        # Make sure that we can parse entity references and include them in the document
        xml = File.read(xml_document)
        reader = Nokogiri::XML::Reader(xml, path) do |cfg|
          cfg.default_xml
          cfg.dtdload
        end
        nodes = reader.map(&:value)

        assert_empty nodes.compact.map(&:strip).reject(&:empty?)
      end

      test_relative_and_absolute_path :test_reader_entity_reference_without_dtdload do
        xml = File.read(xml_document)
        reader = Nokogiri::XML::Reader(xml, path, &:default_xml)

        if Nokogiri.uses_libxml?
          assert_equal(8, reader.count)
        else
          assert_raises(Nokogiri::XML::SyntaxError) do
            reader.count
          end
        end
        assert_operator(reader.errors.size, :>, 0)
      end

      ["127.0.0.1", "127.1", "127.0.1"].each do |host|
        define_method("test_reader_external_entity_with_nonet_via_#{host}") do
          skip("MockServer not supported") unless Nokogiri::MockServer.supported?

          refute_network_connection(host:) do |url|
            xml = <<~XML
              <!DOCTYPE document [<!ENTITY bar SYSTEM "#{url}">]>
              <document>&bar;</document>
            XML
            Nokogiri::XML::Reader(xml) { |cfg| cfg.default_xml.noent }.each {}
          end
        end
      end
    end
  end
end
