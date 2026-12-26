# frozen_string_literal: true

module Nokogiri
  module XML
    class << self
      # :call-seq:
      #   RelaxNG(input) → Nokogiri::XML::RelaxNG
      #   RelaxNG(input, options:) → Nokogiri::XML::RelaxNG
      #
      # Convenience method for Nokogiri::XML::RelaxNG.new
      def RelaxNG(...)
        RelaxNG.new(...)
      end
    end

    # Nokogiri::XML::RelaxNG is used for validating \XML against a RELAX NG schema definition.
    #
    # ⚠️️ Since v1.20.0, RelaxNG treats inputs as *untrusted* by default, and so external
    # references are not resolved from the network (+http://+ or +ftp://+). When parsing a trusted
    # schema, the caller may turn off the +NONET+ option via the ParseOptions to (re-)enable
    # external reference resolution over a network connection.
    #
    # 🛡️️ Before v1.20.0, RELAX NG input was always treated as "trusted", which was counter to
    # Nokogiri's "untrusted by default" security policy.
    #
    # *Example:* Determine whether an \XML document is valid.
    #
    #   schema = Nokogiri::XML::RelaxNG.new(File.read(RELAX_NG_FILE))
    #   doc = Nokogiri::XML::Document.parse(File.read(XML_FILE))
    #   schema.valid?(doc) # Boolean
    #
    # *Example:* Validate an \XML document against a \RelaxNG schema, and capture any errors that are found.
    #
    #   schema = Nokogiri::XML::RelaxNG.new(File.open(RELAX_NG_FILE))
    #   doc = Nokogiri::XML::Document.parse(File.open(XML_FILE))
    #   errors = schema.validate(doc) # Array<SyntaxError>
    #
    # *Example:* Validate an \XML document using a Document containing a RELAX NG schema definition.
    #
    #   schema_doc = Nokogiri::XML::Document.parse(File.read(RELAX_NG_FILE))
    #   schema = Nokogiri::XML::RelaxNG.from_document(schema_doc)
    #   doc = Nokogiri::XML::Document.parse(File.open(XML_FILE))
    #   schema.valid?(doc) # Boolean
    #
    class RelaxNG < Nokogiri::XML::Schema
      # :call-seq:
      #   new(input) → Nokogiri::XML::RelaxNG
      #   new(input, options:) → Nokogiri::XML::RelaxNG
      #
      # Parse a RELAX NG schema definition from a String or IO to create a new Nokogiri::XML::RelaxNG.
      #
      # [Parameters]
      # - +input+ (String | IO) RELAX NG schema definition
      # - +options:+ (Nokogiri::XML::ParseOptions)
      #   Defaults to Nokogiri::XML::ParseOptions::DEFAULT_SCHEMA
      #
      # [Returns] Nokogiri::XML::RelaxNG
      #
      # Also see convenience method Nokogiri::XML::RelaxNG()
      def self.new(input, parse_options_ = ParseOptions::DEFAULT_SCHEMA, options: parse_options_)
        from_document(Nokogiri::XML::Document.parse(input), options)
      end

      # :call-seq:
      #   read_memory(input) → Nokogiri::XML::RelaxNG
      #   read_memory(input, options:) → Nokogiri::XML::RelaxNG
      #
      # Convenience method for Nokogiri::XML::RelaxNG.new.
      def self.read_memory(...)
        # TODO deprecate this method
        new(...)
      end
    end
  end
end
