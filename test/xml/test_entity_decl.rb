# frozen_string_literal: true

require "helper"

module Nokogiri
  module XML
    class TestEntityDecl < Nokogiri::TestCase
      def setup
        super
        @xml = Nokogiri::XML(<<~eoxml)
          <?xml version="1.0"?><?TEST-STYLE PIDATA?>
          <!DOCTYPE staff SYSTEM "staff.dtd" [
             <!ENTITY ent1 "es">
             <!ENTITY nocontent "">
          ]>
          <root />
        eoxml

        @entities = @xml.internal_subset.children
        @entity_decl = @entities.first
      end

      def test_constants
        assert_equal(1, EntityDecl::INTERNAL_GENERAL)
        assert_equal(2, EntityDecl::EXTERNAL_GENERAL_PARSED)
        assert_equal(3, EntityDecl::EXTERNAL_GENERAL_UNPARSED)
        assert_equal(4, EntityDecl::INTERNAL_PARAMETER)
        assert_equal(5, EntityDecl::EXTERNAL_PARAMETER)
        assert_equal(6, EntityDecl::INTERNAL_PREDEFINED)
      end

      def test_create_typed_entity
        entity = @xml.create_entity(
          "foo", EntityDecl::INTERNAL_GENERAL, nil, nil, nil
        )
        assert_equal(EntityDecl::INTERNAL_GENERAL, entity.entity_type)
        assert_equal("foo", entity.name)
      end

      def test_new
        entity = Nokogiri::XML::EntityDecl.new(
          "foo", @xml, EntityDecl::INTERNAL_GENERAL, nil, nil, nil
        )
        assert_equal(EntityDecl::INTERNAL_GENERAL, entity.entity_type)
        assert_equal("foo", entity.name)
      end

      def test_create_default_args
        entity = @xml.create_entity("foo")
        assert_equal(EntityDecl::INTERNAL_GENERAL, entity.entity_type)
        assert_equal("foo", entity.name)
      end

      def test_external_id
        assert_nil(@entity_decl.external_id)
      end

      def test_system_id
        assert_nil(@entity_decl.system_id)
      end

      def test_entity_type
        assert_equal(1, @entity_decl.entity_type)
      end

      def test_original_content
        assert_equal("es", @entity_decl.original_content)
        if Nokogiri.jruby?
          assert_nil(@entities[1].original_content)
        else
          assert_equal("", @entities[1].original_content)
        end
      end

      def test_content
        assert_equal("es", @entity_decl.content)
        if Nokogiri.jruby?
          assert_nil(@entities[1].content)
        else
          assert_equal("", @entities[1].content)
        end
      end

      def test_type
        assert_equal(17, @entities.first.type)
      end

      def test_class
        assert_instance_of(Nokogiri::XML::EntityDecl, @entities.first)
      end

      def test_attributes
        assert_raises(NoMethodError) do
          @entity_decl.attributes
        end
      end

      def test_namespace
        assert_raises(NoMethodError) do
          @entity_decl.namespace
        end
      end

      def test_namespace_definitions
        assert_raises(NoMethodError) do
          @entity_decl.namespace_definitions
        end
      end

      def test_line
        assert_raises(NoMethodError) do
          @entity_decl.line
        end
      end

      def test_line=
        assert_raises(NoMethodError) do
          @entity_decl.line = 1
        end
      end

      def test_inspect
        assert_equal(
          "#<#{@entity_decl.class.name}:#{format("0x%x", @entity_decl.object_id)} #{@entity_decl.to_s.inspect}>",
          @entity_decl.inspect,
        )
      end

      def test_unlink_parameter_entity_keeps_general_entity_of_same_name
        skip_unless_libxml2

        doc = Nokogiri::XML(<<~XML)
          <!DOCTYPE root [
            <!ENTITY foo "general">
            <!ENTITY % foo "parameter">
          ]>
          <root/>
        XML
        parameter_entity = doc.internal_subset.children.find do |node|
          node.entity_type == EntityDecl::INTERNAL_PARAMETER
        end

        parameter_entity.unlink

        assert_equal(["foo"], doc.internal_subset.entities.keys)
      end

      def test_unlink_entity_decl_from_unlinked_dtd
        skip_unless_libxml2

        doc = Nokogiri::XML(<<~XML)
          <!DOCTYPE root [<!ENTITY foo "general">]>
          <root/>
        XML
        dtd = doc.internal_subset
        entity_decl = dtd.children.first
        dtd.unlink

        entity_decl.unlink

        assert_empty(dtd.entities)
      end

      def test_unlink_external_entity_decl
        skip_unless_libxml2

        doc = Nokogiri::XML(<<~XML)
          <!DOCTYPE root [
            <!ENTITY pub PUBLIC "-//X//G" "http://example.com/g.ent">
          ]>
          <root/>
        XML
        entity_decl = doc.internal_subset.children.first

        entity_decl.unlink

        assert_nil(entity_decl.parent)
        assert_equal("http://example.com/g.ent", entity_decl.system_id)
      end

      def test_add_child_to_content_of_unlinked_entity_decl
        skip_unless_libxml2

        doc = Nokogiri::XML(<<~XML)
          <!DOCTYPE root [
            <!ENTITY foo "<a>text<b/></a>">
          ]>
          <root>&foo;</root>
        XML
        entity_decl = doc.internal_subset.children.first
        entity_decl.unlink

        entity_decl.children.first.add_child(doc.create_element("late"))

        assert_equal("late", entity_decl.children.first.children.last.name)
      end

      def test_add_child_to_content_of_entity_decl_in_unlinked_dtd
        skip_unless_libxml2

        doc = Nokogiri::XML(<<~XML)
          <!DOCTYPE root [
            <!ENTITY foo "<a>text</a>">
          ]>
          <root>&foo;</root>
        XML
        dtd = doc.internal_subset
        dtd.unlink

        dtd.children.first.children.first.add_child(doc.create_element("late"))

        assert_equal("late", dtd.children.first.children.first.children.last.name)
      end
    end
  end
end
