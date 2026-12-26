#include <nokogiri.h>

VALUE cNokogiriXmlReader;

typedef struct {
  xmlTextReaderPtr reader;
  VALUE rb_source;
} nokogiriXmlReaderTuple;

static void
_noko_xml_reader_mark(void *data)
{
  nokogiriXmlReaderTuple *tuple = data;
  /* Pin the source because libxml2 retains its IO handle or string buffer. */
  rb_gc_mark(tuple->rb_source);
}

static void
xml_reader_deallocate(void *data)
{
  nokogiriXmlReaderTuple *tuple = data;
  // free the document separately because we _may_ have triggered preservation by calling
  // xmlTextReaderCurrentDoc during a read_more.
  xmlDocPtr doc = xmlTextReaderCurrentDoc(tuple->reader);
  xmlFreeTextReader(tuple->reader);
  if (doc) {
    xmlFreeDoc(doc);
  }
  ruby_xfree(tuple);
}

static const rb_data_type_t xml_text_reader_type = {
  .wrap_struct_name = "xmlTextReader",
  .function = {
    .dmark = _noko_xml_reader_mark,
    .dfree = xml_reader_deallocate,
  },
  .flags = RUBY_TYPED_FREE_IMMEDIATELY | RUBY_TYPED_WB_PROTECTED,
};

static xmlTextReaderPtr
_noko_xml_reader_unwrap(VALUE rb_reader)
{
  nokogiriXmlReaderTuple *tuple;
  TypedData_Get_Struct(rb_reader, nokogiriXmlReaderTuple, &xml_text_reader_type, tuple);
  return tuple->reader;
}

static VALUE
_noko_xml_reader_wrap(VALUE klass, xmlTextReaderPtr c_reader, VALUE rb_source, int c_parse_options)
{
  nokogiriXmlReaderTuple *tuple;
  VALUE rb_reader = TypedData_Make_Struct(klass, nokogiriXmlReaderTuple, &xml_text_reader_type, tuple);

  tuple->reader = c_reader;
  RB_OBJ_WRITE(rb_reader, &tuple->rb_source, rb_source);

  /* libxml2 < 2.15.4 does not pass NONET to the loader for parse="text" XIncludes. */
#ifdef HAVE_XMLSCHEMASETRESOURCELOADER
  if (c_parse_options & XML_PARSE_NONET) {
    xmlTextReaderSetResourceLoader(c_reader, noko_xml_schema__nonet_resource_loader, NULL);
  }
#endif

  return rb_reader;
}

static int
has_attributes(xmlTextReaderPtr c_reader)
{
  /*
   *  this implementation of xmlTextReaderHasAttributes explicitly includes
   *  namespaces and properties, because some earlier versions ignore
   *  namespaces.
   */
  xmlNodePtr node ;
  node = xmlTextReaderCurrentNode(c_reader);
  if (node == NULL) {
    return (0);
  }

  if ((node->type == XML_ELEMENT_NODE) &&
      ((node->properties != NULL) || (node->nsDef != NULL))) {
    return (1);
  }
  return (0);
}

// TODO: merge this function into the `namespaces` method implementation
static void
Nokogiri_xml_node_namespaces(xmlNodePtr node, VALUE attr_hash)
{
  xmlNsPtr ns;
  VALUE key;

  if (node->type != XML_ELEMENT_NODE) { return ; }

  ns = node->nsDef;
  while (ns != NULL) {

    key = rb_enc_str_new_cstr(XMLNS_PREFIX, rb_utf8_encoding());
    if (ns->prefix) {
      rb_str_cat_cstr(key, ":");
      rb_str_cat_cstr(key, (const char *)ns->prefix);
    }

    key = rb_str_conv_enc(key, rb_utf8_encoding(), rb_default_internal_encoding());
    rb_hash_aset(attr_hash,
                 key,
                 (ns->href ? NOKOGIRI_STR_NEW2(ns->href) : Qnil)
                );
    ns = ns->next ;
  }
}


/*
 * call-seq:
 *   default?
 *
 * Was an attribute generated from the default value in the DTD or schema?
 */
static VALUE
default_eh(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  int eh;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  eh = xmlTextReaderIsDefault(c_reader);
  if (eh == 0) { return Qfalse; }
  if (eh == 1) { return Qtrue; }

  return Qnil;
}

/*
 * call-seq:
 *   value?
 *
 * Does this node have a text value?
 */
static VALUE
value_eh(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  int eh;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  eh = xmlTextReaderHasValue(c_reader);
  if (eh == 0) { return Qfalse; }
  if (eh == 1) { return Qtrue; }

  return Qnil;
}

/*
 * call-seq:
 *   attributes?
 *
 * Does this node have attributes?
 */
static VALUE
attributes_eh(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  int eh;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  eh = has_attributes(c_reader);
  if (eh == 0) { return Qfalse; }
  if (eh == 1) { return Qtrue; }

  return Qnil;
}

/*
 * call-seq:
 *   namespaces
 *
 * Get a hash of namespaces for this Node
 */
static VALUE
rb_xml_reader_namespaces(VALUE rb_reader)
{
  VALUE rb_namespaces = rb_hash_new() ;
  xmlTextReaderPtr c_reader;
  xmlNodePtr c_node;
  VALUE rb_errors;
  libxmlStructuredErrorHandlerState handler_state;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  if (! has_attributes(c_reader)) {
    return rb_namespaces ;
  }

  rb_errors = rb_funcall(rb_reader, rb_intern("errors"), 0);
  noko__structured_error_func_save_and_set(&handler_state, (void *)rb_errors, noko__error_array_pusher);

  noko_io_read_reset_exception();
  c_node = xmlTextReaderExpand(c_reader);
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  noko__structured_error_func_restore(&handler_state);

  if (!NIL_P(rb_io_read_exception)) { noko_io_read_raise_exception(rb_io_read_exception); }

  if (c_node == NULL) {
    if (RARRAY_LEN(rb_errors) > 0) {
      VALUE rb_error = rb_ary_entry(rb_errors, 0);
      VALUE exception_message = rb_funcall(rb_error, rb_intern("to_s"), 0);
      rb_exc_raise(rb_class_new_instance(1, &exception_message, cNokogiriXmlSyntaxError));
    }
    return Qnil;
  }

  Nokogiri_xml_node_namespaces(c_node, rb_namespaces);

  return rb_namespaces ;
}

/*
  :call-seq: attribute_hash() → Hash<String ⇒ String>

  Get the attributes of the current node as a Hash of names and values.

  See related: #attributes and #namespaces
 */
static VALUE
rb_xml_reader_attribute_hash(VALUE rb_reader)
{
  VALUE rb_attributes = rb_hash_new();
  xmlTextReaderPtr c_reader;
  xmlNodePtr c_node;
  xmlAttrPtr c_property;
  VALUE rb_errors;
  libxmlStructuredErrorHandlerState handler_state;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  if (!has_attributes(c_reader)) {
    return rb_attributes;
  }

  rb_errors = rb_funcall(rb_reader, rb_intern("errors"), 0);
  noko__structured_error_func_save_and_set(&handler_state, (void *)rb_errors, noko__error_array_pusher);

  noko_io_read_reset_exception();
  c_node = xmlTextReaderExpand(c_reader);
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  noko__structured_error_func_restore(&handler_state);

  if (!NIL_P(rb_io_read_exception)) { noko_io_read_raise_exception(rb_io_read_exception); }

  if (c_node == NULL) {
    if (RARRAY_LEN(rb_errors) > 0) {
      VALUE rb_error = rb_ary_entry(rb_errors, 0);
      VALUE exception_message = rb_funcall(rb_error, rb_intern("to_s"), 0);
      rb_exc_raise(rb_class_new_instance(1, &exception_message, cNokogiriXmlSyntaxError));
    }
    return Qnil;
  }

  c_property = c_node->properties;
  while (c_property != NULL) {
    VALUE rb_name = NOKOGIRI_STR_NEW2(c_property->name);
    VALUE rb_value = Qnil;
    xmlChar *c_value = xmlNodeGetContent((xmlNode *)c_property);

    if (c_value) {
      rb_value = NOKOGIRI_STR_NEW2(c_value);
      xmlFree(c_value);
    }

    rb_hash_aset(rb_attributes, rb_name, rb_value);

    c_property = c_property->next;
  }

  return rb_attributes;
}

/*
 * call-seq:
 *   attribute_at(index)
 *
 * Get the value of attribute at +index+
 */
static VALUE
attribute_at(VALUE rb_reader, VALUE index)
{
  xmlTextReaderPtr c_reader;
  xmlChar *value;
  VALUE rb_value;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  if (NIL_P(index)) { return Qnil; }
  index = rb_Integer(index);

  value = xmlTextReaderGetAttributeNo(
            c_reader,
            (int)NUM2INT(index)
          );
  if (value == NULL) { return Qnil; }

  rb_value = NOKOGIRI_STR_NEW2(value);
  xmlFree(value);
  return rb_value;
}

/*
 * call-seq:
 *   attribute(name)
 *
 * Get the value of attribute named +name+
 */
static VALUE
reader_attribute(VALUE rb_reader, VALUE name)
{
  xmlTextReaderPtr c_reader;
  xmlChar *value ;
  VALUE rb_value;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  if (NIL_P(name)) { return Qnil; }
  name = StringValue(name) ;

  value = xmlTextReaderGetAttribute(c_reader, (xmlChar *)StringValueCStr(name));
  if (value == NULL) { return Qnil; }

  rb_value = NOKOGIRI_STR_NEW2(value);
  xmlFree(value);
  return rb_value;
}

/*
 * call-seq:
 *   attribute_count
 *
 * Get the number of attributes for the current node
 */
static VALUE
attribute_count(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  int count;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  count = xmlTextReaderAttributeCount(c_reader);
  if (count == -1) { return Qnil; }

  return INT2NUM(count);
}

/*
 * call-seq:
 *   depth
 *
 * Get the depth of the node
 */
static VALUE
depth(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  int depth;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  depth = xmlTextReaderDepth(c_reader);
  if (depth == -1) { return Qnil; }

  return INT2NUM(depth);
}

/*
 * call-seq:
 *   xml_version
 *
 * Get the XML version of the document being read
 */
static VALUE
xml_version(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *version;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  version = (const char *)xmlTextReaderConstXmlVersion(c_reader);
  if (version == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(version);
}

/*
 * call-seq:
 *   lang
 *
 * Get the xml:lang scope within which the node resides.
 */
static VALUE
lang(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *lang;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  lang = (const char *)xmlTextReaderConstXmlLang(c_reader);
  if (lang == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(lang);
}

/*
 * call-seq:
 *   value
 *
 * Get the text value of the node if present. Returns a utf-8 encoded string.
 */
static VALUE
value(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *value;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  value = (const char *)xmlTextReaderConstValue(c_reader);
  if (value == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(value);
}

/*
 * call-seq:
 *   prefix
 *
 * Get the shorthand reference to the namespace associated with the node.
 */
static VALUE
prefix(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *prefix;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  prefix = (const char *)xmlTextReaderConstPrefix(c_reader);
  if (prefix == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(prefix);
}

/*
 * call-seq:
 *   namespace_uri
 *
 * Get the URI defining the namespace associated with the node
 */
static VALUE
namespace_uri(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *uri;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  uri = (const char *)xmlTextReaderConstNamespaceUri(c_reader);
  if (uri == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(uri);
}

/*
 * call-seq:
 *   local_name
 *
 * Get the local name of the node
 */
static VALUE
local_name(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *name;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  name = (const char *)xmlTextReaderConstLocalName(c_reader);
  if (name == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(name);
}

/*
 * call-seq:
 *   name
 *
 * Get the name of the node. Returns a utf-8 encoded string.
 */
static VALUE
name(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *name;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  name = (const char *)xmlTextReaderConstName(c_reader);
  if (name == NULL) { return Qnil; }

  return NOKOGIRI_STR_NEW2(name);
}

/*
 * call-seq:
 * base_uri
 *
 * Get the xml:base of the node
 */
static VALUE
rb_xml_reader_base_uri(VALUE rb_reader)
{
  VALUE rb_base_uri;
  xmlTextReaderPtr c_reader;
  xmlChar *c_base_uri;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  c_base_uri = xmlTextReaderBaseUri(c_reader);
  if (c_base_uri == NULL) {
    return Qnil;
  }

  rb_base_uri = NOKOGIRI_STR_NEW2(c_base_uri);
  xmlFree(c_base_uri);

  return rb_base_uri;
}

/*
 * call-seq:
 *   state
 *
 * Get the state of the reader
 */
static VALUE
state(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  c_reader = _noko_xml_reader_unwrap(rb_reader);
  return INT2NUM(xmlTextReaderReadState(c_reader));
}

/*
 * call-seq:
 *   node_type
 *
 * Get the type of readers current node
 */
static VALUE
node_type(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  c_reader = _noko_xml_reader_unwrap(rb_reader);
  return INT2NUM(xmlTextReaderNodeType(c_reader));
}

/*
 * call-seq:
 *   read
 *
 * Move the Reader forward through the XML document.
 */
static VALUE
read_more(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  libxmlStructuredErrorHandlerState handler_state;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  VALUE rb_errors = rb_funcall(rb_reader, rb_intern("errors"), 0);
  noko__structured_error_func_save_and_set(&handler_state, (void *)rb_errors, noko__error_array_pusher);

  noko_io_read_reset_exception();
  int status = xmlTextReaderRead(c_reader);
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  noko__structured_error_func_restore(&handler_state);

  if (!NIL_P(rb_io_read_exception)) { noko_io_read_raise_exception(rb_io_read_exception); }

  xmlDocPtr c_document = xmlTextReaderCurrentDoc(c_reader);
  if (c_document && c_document->encoding == NULL) {
    VALUE constructor_encoding = rb_iv_get(rb_reader, "@encoding");
    if (RTEST(constructor_encoding)) {
      c_document->encoding = xmlStrdup(BAD_CAST StringValueCStr(constructor_encoding));
    } else {
      rb_iv_set(rb_reader, "@encoding", NOKOGIRI_STR_NEW2("UTF-8"));
      c_document->encoding = xmlStrdup(BAD_CAST "UTF-8");
    }
  }

  if (status == 1) { return rb_reader; }
  if (status == 0) { return Qnil; }

  /* if we're here, there was an error */
  VALUE exception = rb_funcall(cNokogiriXmlSyntaxError, rb_intern("aggregate"), 1, rb_errors);
  if (RB_TEST(exception)) {
    rb_exc_raise(exception);
  } else {
    rb_raise(rb_eRuntimeError, "Error pulling: %d", status);
  }
}

/*
 * call-seq:
 *   inner_xml
 *
 * Read the contents of the current node, including child nodes and markup.
 * Returns a utf-8 encoded string.
 */
static VALUE
inner_xml(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  xmlChar *value;
  VALUE str;
  libxmlStructuredErrorHandlerState handler_state;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  VALUE rb_errors = rb_funcall(rb_reader, rb_intern("errors"), 0);
  noko__structured_error_func_save_and_set(&handler_state, (void *)rb_errors, noko__error_array_pusher);

  noko_io_read_reset_exception();
  value = xmlTextReaderReadInnerXml(c_reader);
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  noko__structured_error_func_restore(&handler_state);

  if (!NIL_P(rb_io_read_exception)) {
    xmlFree(value);
    noko_io_read_raise_exception(rb_io_read_exception);
  }

  str = Qnil;
  if (value) {
    str = NOKOGIRI_STR_NEW2((char *)value);
    xmlFree(value);
  }

  return str;
}

/*
 * call-seq:
 *   outer_xml
 *
 * Read the current node and its contents, including child nodes and markup.
 * Returns a utf-8 encoded string.
 */
static VALUE
outer_xml(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  libxmlStructuredErrorHandlerState handler_state;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  VALUE rb_errors = rb_funcall(rb_reader, rb_intern("errors"), 0);
  noko__structured_error_func_save_and_set(&handler_state, (void *)rb_errors, noko__error_array_pusher);

  noko_io_read_reset_exception();
  xmlChar *value = xmlTextReaderReadOuterXml(c_reader);
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  noko__structured_error_func_restore(&handler_state);

  if (!NIL_P(rb_io_read_exception)) {
    xmlFree(value);
    noko_io_read_raise_exception(rb_io_read_exception);
  }

  if (value == NULL) {
    VALUE exception = rb_funcall(cNokogiriXmlSyntaxError, rb_intern("aggregate"), 1, rb_errors);
    if (RB_TEST(exception)) {
      rb_exc_raise(exception);
    }
    return Qnil;
  }

  VALUE str = NOKOGIRI_STR_NEW2((char *)value);
  xmlFree(value);
  return str;
}

/*
 * call-seq:
 *   from_memory(string, url = nil, encoding = nil, options = 0)
 *
 * Create a new Reader to parse a String.
 */
static VALUE
from_memory(int argc, VALUE *argv, VALUE klass)
{
  /* TODO: deprecate this method, since Reader.new can handle both memory and IO. It can then
   * become private. */
  VALUE rb_buffer, rb_url, encoding, rb_options;
  xmlTextReaderPtr c_reader;
  const char *c_url      = NULL;
  const char *c_encoding = NULL;
  int c_options           = 0;
  VALUE rb_reader, args[3];

  rb_scan_args(argc, argv, "13", &rb_buffer, &rb_url, &encoding, &rb_options);

  if (!RTEST(rb_buffer)) { rb_raise(rb_eArgError, "string cannot be nil"); }
  if (RTEST(rb_url)) { c_url = StringValueCStr(rb_url); }
  if (RTEST(encoding)) { c_encoding = StringValueCStr(encoding); }
  if (RTEST(rb_options)) { c_options = (int)NUM2INT(rb_options); }

  /* libxml2 < 2.11 reads the buffer without copying it, so hand it a copy the caller cannot change. */
  VALUE rb_frozen_buffer = rb_str_new_frozen(StringValue(rb_buffer));

  c_reader = xmlReaderForMemory(
             RSTRING_PTR(rb_frozen_buffer),
             (int)RSTRING_LEN(rb_frozen_buffer),
             c_url,
             c_encoding,
             c_options
           );

  if (c_reader == NULL) {
    xmlFreeTextReader(c_reader);
    rb_raise(rb_eRuntimeError, "couldn't create a parser");
  }

  rb_reader = _noko_xml_reader_wrap(klass, c_reader, rb_frozen_buffer, c_options);
  args[0] = rb_buffer;
  args[1] = rb_url;
  args[2] = encoding;
  rb_obj_call_init(rb_reader, 3, args);

  return rb_reader;
}

/*
 * call-seq:
 *   from_io(io, url = nil, encoding = nil, options = 0)
 *
 * Create a new Reader to parse an IO stream.
 */
static VALUE
from_io(int argc, VALUE *argv, VALUE klass)
{
  /* TODO: deprecate this method, since Reader.new can handle both memory and IO. It can then
   * become private. */
  VALUE rb_io, rb_url, encoding, rb_options;
  xmlTextReaderPtr c_reader;
  const char *c_url      = NULL;
  const char *c_encoding = NULL;
  int c_options           = 0;
  VALUE rb_reader, args[3];

  rb_scan_args(argc, argv, "13", &rb_io, &rb_url, &encoding, &rb_options);

  if (!RTEST(rb_io)) { rb_raise(rb_eArgError, "io cannot be nil"); }
  if (RTEST(rb_url)) { c_url = StringValueCStr(rb_url); }
  if (RTEST(encoding)) { c_encoding = StringValueCStr(encoding); }
  if (RTEST(rb_options)) { c_options = (int)NUM2INT(rb_options); }

  noko_io_read_reset_exception();
  c_reader = xmlReaderForIO(
             (xmlInputReadCallback)noko_io_read_protected,
             (xmlInputCloseCallback)noko_io_close,
             (void *)rb_io,
             c_url,
             c_encoding,
             c_options
           );
  VALUE rb_io_read_exception = noko_io_read_take_exception();

  if (!NIL_P(rb_io_read_exception)) {
    xmlFreeTextReader(c_reader);
    noko_io_read_raise_exception(rb_io_read_exception);
  }

  if (c_reader == NULL) {
    xmlFreeTextReader(c_reader);
    rb_raise(rb_eRuntimeError, "couldn't create a parser");
  }

  rb_reader = _noko_xml_reader_wrap(klass, c_reader, rb_io, c_options);
  args[0] = rb_io;
  args[1] = rb_url;
  args[2] = encoding;
  rb_obj_call_init(rb_reader, 3, args);

  return rb_reader;
}

/*
 * call-seq:
 *   reader.empty_element? # => true or false
 *
 * Returns true if the current node is empty, otherwise false.
 */
static VALUE
empty_element_p(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;

  c_reader = _noko_xml_reader_unwrap(rb_reader);

  if (xmlTextReaderIsEmptyElement(c_reader)) {
    return Qtrue;
  }

  return Qfalse;
}

static VALUE
rb_xml_reader_encoding(VALUE rb_reader)
{
  xmlTextReaderPtr c_reader;
  const char *parser_encoding;
  VALUE constructor_encoding;

  c_reader = _noko_xml_reader_unwrap(rb_reader);
  parser_encoding = (const char *)xmlTextReaderConstEncoding(c_reader);
  if (parser_encoding) {
    return NOKOGIRI_STR_NEW2(parser_encoding);
  }

  constructor_encoding = rb_iv_get(rb_reader, "@encoding");
  if (RTEST(constructor_encoding)) {
    return constructor_encoding;
  }

  return Qnil;
}

void
noko_init_xml_reader(void)
{
  cNokogiriXmlReader = rb_define_class_under(mNokogiriXml, "Reader", rb_cObject);

  rb_undef_alloc_func(cNokogiriXmlReader);

  rb_define_singleton_method(cNokogiriXmlReader, "from_memory", from_memory, -1);
  rb_define_singleton_method(cNokogiriXmlReader, "from_io", from_io, -1);

  rb_define_method(cNokogiriXmlReader, "attribute", reader_attribute, 1);
  rb_define_method(cNokogiriXmlReader, "attribute_at", attribute_at, 1);
  rb_define_method(cNokogiriXmlReader, "attribute_count", attribute_count, 0);
  rb_define_method(cNokogiriXmlReader, "attribute_hash", rb_xml_reader_attribute_hash, 0);
  rb_define_method(cNokogiriXmlReader, "attributes?", attributes_eh, 0);
  rb_define_method(cNokogiriXmlReader, "base_uri", rb_xml_reader_base_uri, 0);
  rb_define_method(cNokogiriXmlReader, "default?", default_eh, 0);
  rb_define_method(cNokogiriXmlReader, "depth", depth, 0);
  rb_define_method(cNokogiriXmlReader, "empty_element?", empty_element_p, 0);
  rb_define_method(cNokogiriXmlReader, "encoding", rb_xml_reader_encoding, 0);
  rb_define_method(cNokogiriXmlReader, "inner_xml", inner_xml, 0);
  rb_define_method(cNokogiriXmlReader, "lang", lang, 0);
  rb_define_method(cNokogiriXmlReader, "local_name", local_name, 0);
  rb_define_method(cNokogiriXmlReader, "name", name, 0);
  rb_define_method(cNokogiriXmlReader, "namespace_uri", namespace_uri, 0);
  rb_define_method(cNokogiriXmlReader, "namespaces", rb_xml_reader_namespaces, 0);
  rb_define_method(cNokogiriXmlReader, "node_type", node_type, 0);
  rb_define_method(cNokogiriXmlReader, "outer_xml", outer_xml, 0);
  rb_define_method(cNokogiriXmlReader, "prefix", prefix, 0);
  rb_define_method(cNokogiriXmlReader, "read", read_more, 0);
  rb_define_method(cNokogiriXmlReader, "state", state, 0);
  rb_define_method(cNokogiriXmlReader, "value", value, 0);
  rb_define_method(cNokogiriXmlReader, "value?", value_eh, 0);
  rb_define_method(cNokogiriXmlReader, "xml_version", xml_version, 0);
}
