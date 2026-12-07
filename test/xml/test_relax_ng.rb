# frozen_string_literal: true

require "helper"

module Nokogiri
  module XML
    class TestRelaxNG < Nokogiri::TestCase
      def setup
        super
        assert(@schema = Nokogiri::XML::RelaxNG(File.read(ADDRESS_SCHEMA_FILE)))
      end

      def test_parse_with_memory
        schema = Nokogiri::XML::RelaxNG.read_memory(File.read(ADDRESS_SCHEMA_FILE))
        assert_instance_of(Nokogiri::XML::RelaxNG, schema)
        assert_equal(0, schema.errors.length)
      end

      def test_new_with_string
        schema = Nokogiri::XML::RelaxNG.new(File.read(ADDRESS_SCHEMA_FILE))
        assert_instance_of(Nokogiri::XML::RelaxNG, schema)
        assert_equal(0, schema.errors.length)

        doc = Nokogiri::XML(File.read(ADDRESS_XML_FILE))
        assert(schema.valid?(doc))
      end

      def test_new_with_io
        schema = nil
        File.open(ADDRESS_SCHEMA_FILE, "rb") do |f|
          schema = Nokogiri::XML::RelaxNG.new(f)
        end
        assert_instance_of(Nokogiri::XML::RelaxNG, schema)
        assert_equal(0, schema.errors.length)

        doc = Nokogiri::XML(File.read(ADDRESS_XML_FILE))
        assert(schema.valid?(doc))
      end

      def test_constructor_method_with_parse_options
        schema = Nokogiri::XML::RelaxNG(File.read(ADDRESS_SCHEMA_FILE))
        assert_equal(Nokogiri::XML::ParseOptions::DEFAULT_SCHEMA, schema.parse_options)

        schema = Nokogiri::XML::RelaxNG(File.read(ADDRESS_SCHEMA_FILE), Nokogiri::XML::ParseOptions.new.recover)
        assert_equal(Nokogiri::XML::ParseOptions.new.recover, schema.parse_options)
      end

      def test_new_with_parse_options
        schema = Nokogiri::XML::RelaxNG.new(File.read(ADDRESS_SCHEMA_FILE))
        assert_equal(Nokogiri::XML::ParseOptions::DEFAULT_SCHEMA, schema.parse_options)

        schema = Nokogiri::XML::RelaxNG.new(File.read(ADDRESS_SCHEMA_FILE), Nokogiri::XML::ParseOptions.new.recover)
        assert_equal(Nokogiri::XML::ParseOptions.new.recover, schema.parse_options)
      end

      def test_from_document_with_parse_options
        schema = Nokogiri::XML::RelaxNG.from_document(Nokogiri::XML::Document.parse(File.read(ADDRESS_SCHEMA_FILE)))
        assert_equal(Nokogiri::XML::ParseOptions::DEFAULT_SCHEMA, schema.parse_options)

        schema = Nokogiri::XML::RelaxNG.from_document(
          Nokogiri::XML::Document.parse(File.read(ADDRESS_SCHEMA_FILE)),
          Nokogiri::XML::ParseOptions.new.recover,
        )
        assert_equal(Nokogiri::XML::ParseOptions.new.recover, schema.parse_options)
      end

      def test_read_memory_with_parse_options
        # https://github.com/sparklemotion/nokogiri/issues/2115
        skip_unless_libxml2

        schema = Nokogiri::XML::RelaxNG.read_memory(File.read(ADDRESS_SCHEMA_FILE))
        assert_equal(Nokogiri::XML::ParseOptions::DEFAULT_SCHEMA, schema.parse_options)

        schema = Nokogiri::XML::RelaxNG.read_memory(
          File.read(ADDRESS_SCHEMA_FILE),
          Nokogiri::XML::ParseOptions.new.recover,
        )
        assert_equal(Nokogiri::XML::ParseOptions.new.recover, schema.parse_options)
      end

      def test_parse_with_errors
        xml = File.read(ADDRESS_SCHEMA_FILE).sub('name="', "name=")
        assert_raises(Nokogiri::XML::SyntaxError) do
          Nokogiri::XML::RelaxNG(xml)
        end
      end

      def test_validate_document
        doc = Nokogiri::XML(File.read(ADDRESS_XML_FILE))
        assert(errors = @schema.validate(doc))
        assert_equal(0, errors.length)
      end

      def test_validate_invalid_document
        # Empty address book is not allowed
        read_doc = "<addressBook></addressBook>"

        assert(errors = @schema.validate(Nokogiri::XML(read_doc)))
        assert_equal(1, errors.length)
      end

      def test_valid?
        valid_doc = Nokogiri::XML(File.read(ADDRESS_XML_FILE))

        invalid_doc = Nokogiri::XML("<addressBook></addressBook>")

        assert(@schema.valid?(valid_doc))
        refute(@schema.valid?(invalid_doc))
      end

      def test_new_does_not_hit_the_network
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?

        refute_network_connection(path: "/external.rng") do |url|
          ignoring_schema_errors do
            Nokogiri::XML::RelaxNG.new(schema_referencing(url))
          end
        end
      end

      def test_from_document_does_not_hit_the_network
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?

        refute_network_connection(path: "/external.rng") do |url|
          ignoring_schema_errors do
            Nokogiri::XML::RelaxNG.from_document(Nokogiri::XML::Document.parse(schema_referencing(url)))
          end
        end
      end

      def test_new_hits_the_network_with_nonet_turned_off
        skip("MockServer not supported") unless Nokogiri::MockServer.supported?
        skip("libxml2 was built without http support") if Nokogiri.uses_libxml? && !Nokogiri::LIBXML_HTTP_ENABLED

        assert_network_connection(path: "/external.rng") do |url|
          ignoring_schema_errors do
            Nokogiri::XML::RelaxNG.new(schema_referencing(url), Nokogiri::XML::ParseOptions.new.nononet)
          end
        end
      end

      private

      def schema_referencing(url)
        <<~EOSCHEMA
          <element name="addressBook" xmlns="http://relaxng.org/ns/structure/1.0">
            <externalRef href="#{url}"/>
          </element>
        EOSCHEMA
      end

      # a blocked external reference makes the schema fail to compile: CRuby raises SyntaxError,
      # JRuby's RELAX NG implementation raises RuntimeError
      def ignoring_schema_errors
        yield
      rescue Nokogiri::XML::SyntaxError, RuntimeError
        # these tests assert on the network connection, not on the error
      end
    end
  end
end
