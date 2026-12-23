#include <nokogiri.h>

VALUE cNokogiriXmlSaxParser ;

static ID id_start_document;
static ID id_end_document;
static ID id_start_element;
static ID id_end_element;
static ID id_start_element_namespace;
static ID id_end_element_namespace;
static ID id_comment;
static ID id_characters;
static ID id_xmldecl;
static ID id_error;
static ID id_warning;
static ID id_cdata_block;
static ID id_processing_instruction;
static ID id_reference;

static size_t
xml_sax_parser_memsize(const void *data)
{
  return sizeof(xmlSAXHandler);
}

/* Used by Nokogiri::XML::SAX::Parser and Nokogiri::HTML::SAX::Parser */
static const rb_data_type_t xml_sax_parser_type = {
  .wrap_struct_name = "xmlSAXHandler",
  .function = {
    .dfree = RUBY_TYPED_DEFAULT_FREE,
    .dsize = xml_sax_parser_memsize
  },
  .flags = RUBY_TYPED_FREE_IMMEDIATELY | RUBY_TYPED_WB_PROTECTED
};

typedef struct {
  VALUE rb_document;
  ID method;
  int argc;
  const VALUE *argv;
} nokogiriSaxHandlerCall;

static VALUE
xml_sax_parser_invoke_handler(VALUE data)
{
  nokogiriSaxHandlerCall *call = (nokogiriSaxHandlerCall *)data;
  return rb_funcallv(call->rb_document, call->method, call->argc, call->argv);
}

/*
 * The marker that noko_xml_sax_parse_end leaves in ctxt->_private when a handler method stopped
 * the parse, so that a push parser can refuse later writes.
 */
static char xml_sax_parse_stopped_by_handler;

/*
 * An exception raised by a handler method must not unwind through libxml2's stack frames, because
 * that skips libxml2's cleanup and leaks the parser's buffers. So the handler method is called under
 * rb_protect, and on an exception the parser is stopped, later handler calls are skipped, and $! is
 * cleared until noko_xml_sax_parse_end re-raises it after libxml2 returns.
 *
 * The state lives in a nokogiriSaxParse on the C stack of the method that calls libxml2, and
 * ctxt->_private points to it. Before libxml2 v2.13, entity content is parsed with a child parser
 * context that copies _private and calls back with itself as ctxt, so the root context is stopped
 * too. Otherwise it keeps reading input, and an IO#read would run with a pending throw in $!.
 *
 * In libxml2 v2.13 and v2.14, a fatal error un-stops the parser after the error handler returns,
 * unless the parser is recovering. So after a handler exits, the root context recovers until
 * noko_xml_sax_parse_end.
 */
void
noko_xml_sax_parser_call_handler(xmlParserCtxtPtr ctxt, ID method, int argc, const VALUE *argv)
{
  nokogiriSaxParse *parse = ctxt->_private;
  int state = 0;

  if (parse->exception_state) {
    return;
  }

  nokogiriSaxHandlerCall call = { rb_iv_get(parse->rb_sax_parser, "@document"), method, argc, argv };
  rb_protect(xml_sax_parser_invoke_handler, (VALUE)&call, &state);

  if (state) {
    VALUE rb_exception = rb_errinfo();
    if (RB_TYPE_P(rb_exception, T_OBJECT) && rb_obj_is_kind_of(rb_exception, rb_eException)) {
      rb_set_errinfo(Qnil);
    } else {
      rb_exception = Qnil;
    }
    parse->exception_state = state;
    parse->rb_exception = rb_exception;
    xmlStopParser(ctxt);
    if (parse->ctxt != ctxt) {
      xmlStopParser(parse->ctxt);
    }
    parse->recovery = parse->ctxt->recovery;
    parse->ctxt->recovery = 1;
  }
}

/*
 * A context has one parse at a time, because ctxt->_private points to that parse's state. Call
 * before noko_xml_sax_parse_begin, while raising is still safe.
 */
void
noko_xml_sax_parse_check_not_parsing(xmlParserCtxtPtr ctxt)
{
  if (ctxt->_private && ctxt->_private != &xml_sax_parse_stopped_by_handler) {
    rb_raise(rb_eRuntimeError, "parser context is already parsing");
  }
}

/*
 * Call before libxml2 parses with ctxt.
 */
void
noko_xml_sax_parse_begin(nokogiriSaxParse *parse, VALUE rb_sax_parser, xmlParserCtxtPtr ctxt)
{
  parse->rb_sax_parser = rb_sax_parser;
  parse->ctxt = ctxt;
  parse->recovery = 0;
  parse->exception_state = 0;
  parse->rb_exception = Qnil;
  ctxt->_private = parse;
}

/*
 * Call after libxml2 returns. Re-raises an exception raised by a handler method.
 */
void
noko_xml_sax_parse_end(nokogiriSaxParse *parse)
{
  int state = parse->exception_state;
  volatile VALUE rb_exception = parse->rb_exception;

  if (state) {
    parse->ctxt->recovery = parse->recovery;
  }
  parse->ctxt->_private = state ? &xml_sax_parse_stopped_by_handler : NULL;

  if (state) {
    if (!NIL_P(rb_exception)) {
      rb_set_errinfo(rb_exception);
    }
    rb_jump_tag(state);
  }
}

int
noko_xml_sax_parse_stopped_by_handler(xmlParserCtxtPtr ctxt)
{
  return ctxt->_private == &xml_sax_parse_stopped_by_handler;
}

static void
noko_xml_sax_parser_start_document_callback(void *ctx)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  xmlSAX2StartDocument(ctx);

  if (ctxt->standalone != -1) { /* -1 means there was no declaration */
    VALUE encoding = Qnil ;
    VALUE standalone = Qnil;
    VALUE version;

    if (ctxt->encoding) {
      encoding = NOKOGIRI_STR_NEW2(ctxt->encoding) ;
    } else if (ctxt->input && ctxt->input->encoding) { // unnecessary after v2.12.0 / gnome/libxml2@ec7be506
      encoding = NOKOGIRI_STR_NEW2(ctxt->input->encoding) ;
    }

    version = ctxt->version ? NOKOGIRI_STR_NEW2(ctxt->version) : Qnil;

    /* TODO try using xmlSAX2IsStandalone */
    switch (ctxt->standalone) {
      case 0:
        standalone = NOKOGIRI_STR_NEW2("no");
        break;
      case 1:
        standalone = NOKOGIRI_STR_NEW2("yes");
        break;
    }

    VALUE argv[] = { version, encoding, standalone };
    noko_xml_sax_parser_call_handler(ctxt, id_xmldecl, 3, argv);
  }

  noko_xml_sax_parser_call_handler(ctxt, id_start_document, 0, NULL);
}

static void
noko_xml_sax_parser_end_document_callback(void *ctx)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  noko_xml_sax_parser_call_handler(ctxt, id_end_document, 0, NULL);
}

static void
noko_xml_sax_parser_start_element_callback(void *ctx, const xmlChar *name, const xmlChar **atts)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE attributes = rb_ary_new();
  const xmlChar *attr;
  int i = 0;
  if (atts) {
    while ((attr = atts[i]) != NULL) {
      const xmlChar *val = atts[i + 1];
      VALUE value = val != NULL ? NOKOGIRI_STR_NEW2(val) : Qnil;
      rb_ary_push(attributes, rb_ary_new3(2, NOKOGIRI_STR_NEW2(attr), value));
      i += 2;
    }
  }

  VALUE argv[] = { NOKOGIRI_STR_NEW2(name), attributes };
  noko_xml_sax_parser_call_handler(ctxt, id_start_element, 2, argv);
}

static void
noko_xml_sax_parser_end_element_callback(void *ctx, const xmlChar *name)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE argv[] = { NOKOGIRI_STR_NEW2(name) };
  noko_xml_sax_parser_call_handler(ctxt, id_end_element, 1, argv);
}

static VALUE
xml_sax_parser_marshal_attributes(int attributes_len, const xmlChar **c_attributes)
{
  VALUE rb_array = rb_ary_new2((rb_len_t)attributes_len);
  VALUE cNokogiriXmlSaxParserAttribute;

  cNokogiriXmlSaxParserAttribute = rb_const_get_at(cNokogiriXmlSaxParser, rb_intern("Attribute"));
  if (c_attributes) {
    /* Each attribute is an array of [localname, prefix, URI, value, end] */
    int i;
    for (i = 0; i < attributes_len * 5; i += 5) {
      VALUE rb_constructor_args[4], rb_attribute;

      rb_constructor_args[0] = RBSTR_OR_QNIL(c_attributes[i + 0]); /* localname */
      rb_constructor_args[1] = RBSTR_OR_QNIL(c_attributes[i + 1]); /* prefix */
      rb_constructor_args[2] = RBSTR_OR_QNIL(c_attributes[i + 2]); /* URI */

      /* value */
      rb_constructor_args[3] = NOKOGIRI_STR_NEW((const char *)c_attributes[i + 3],
                               (c_attributes[i + 4] - c_attributes[i + 3]));

      rb_attribute = rb_class_new_instance(4, rb_constructor_args, cNokogiriXmlSaxParserAttribute);
      rb_ary_push(rb_array, rb_attribute);
    }
  }

  return rb_array;
}

static void
noko_xml_sax_parser_start_element_ns_callback(
  void *ctx,
  const xmlChar *localname,
  const xmlChar *prefix,
  const xmlChar *uri,
  int nb_namespaces,
  const xmlChar **namespaces,
  int nb_attributes,
  int nb_defaulted,
  const xmlChar **attributes)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE attribute_ary = xml_sax_parser_marshal_attributes(nb_attributes, attributes);

  VALUE ns_list = rb_ary_new2((rb_len_t)nb_namespaces);

  if (namespaces) {
    int i;
    for (i = 0; i < nb_namespaces * 2; i += 2) {
      rb_ary_push(ns_list,
                  rb_ary_new3((rb_len_t)2,
                              RBSTR_OR_QNIL(namespaces[i + 0]),
                              RBSTR_OR_QNIL(namespaces[i + 1])
                             )
                 );
    }
  }

  VALUE argv[] = { NOKOGIRI_STR_NEW2(localname), attribute_ary, RBSTR_OR_QNIL(prefix), RBSTR_OR_QNIL(uri), ns_list };
  noko_xml_sax_parser_call_handler(ctxt, id_start_element_namespace, 5, argv);
}

/**
 * end_element_ns was borrowed heavily from libxml-ruby.
 */
static void
noko_xml_sax_parser_end_element_ns_callback(
  void *ctx,
  const xmlChar *localname,
  const xmlChar *prefix,
  const xmlChar *uri)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE argv[] = { NOKOGIRI_STR_NEW2(localname), RBSTR_OR_QNIL(prefix), RBSTR_OR_QNIL(uri) };
  noko_xml_sax_parser_call_handler(ctxt, id_end_element_namespace, 3, argv);
}

static void
noko_xml_sax_parser_characters_callback(void *ctx, const xmlChar *ch, int len)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE argv[] = { NOKOGIRI_STR_NEW(ch, len) };
  noko_xml_sax_parser_call_handler(ctxt, id_characters, 1, argv);
}

static void
noko_xml_sax_parser_comment_callback(void *ctx, const xmlChar *value)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE argv[] = { NOKOGIRI_STR_NEW2(value) };
  noko_xml_sax_parser_call_handler(ctxt, id_comment, 1, argv);
}

PRINTFLIKE_DECL(2, 3)
static void
noko_xml_sax_parser_warning_callback(void *ctx, const char *msg, ...)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE rb_message;

#ifdef TRUFFLERUBY_NOKOGIRI_SYSTEM_LIBRARIES
  /* It is not currently possible to pass var args from native
     functions to sulong, so we work around the issue here. */
  rb_message = rb_sprintf("warning_func: %s", msg);
#else
  va_list args;
  va_start(args, msg);
  rb_message = rb_vsprintf(msg, args);
  va_end(args);
#endif

  noko_xml_sax_parser_call_handler(ctxt, id_warning, 1, &rb_message);
}

PRINTFLIKE_DECL(2, 3)
static void
noko_xml_sax_parser_error_callback(void *ctx, const char *msg, ...)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE rb_message;

#ifdef TRUFFLERUBY_NOKOGIRI_SYSTEM_LIBRARIES
  /* It is not currently possible to pass var args from native
     functions to sulong, so we work around the issue here. */
  rb_message = rb_sprintf("error_func: %s", msg);
#else
  va_list args;
  va_start(args, msg);
  rb_message = rb_vsprintf(msg, args);
  va_end(args);
#endif

  noko_xml_sax_parser_call_handler(ctxt, id_error, 1, &rb_message);
}

static void
noko_xml_sax_parser_cdata_block_callback(void *ctx, const xmlChar *value, int len)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE argv[] = { NOKOGIRI_STR_NEW(value, len) };
  noko_xml_sax_parser_call_handler(ctxt, id_cdata_block, 1, argv);
}

static void
noko_xml_sax_parser_processing_instruction_callback(void *ctx, const xmlChar *name, const xmlChar *content)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  VALUE rb_content = content ? NOKOGIRI_STR_NEW2(content) : Qnil;

  VALUE argv[] = { NOKOGIRI_STR_NEW2(name), rb_content };
  noko_xml_sax_parser_call_handler(ctxt, id_processing_instruction, 2, argv);
}

static void
noko_xml_sax_parser_reference_callback(void *ctx, const xmlChar *name)
{
  xmlParserCtxtPtr ctxt = (xmlParserCtxtPtr)ctx;
  xmlEntityPtr entity = xmlSAX2GetEntity(ctxt, name);

  VALUE argv[2];
  if (entity && entity->content) {
    argv[0] = NOKOGIRI_STR_NEW2(entity->name);
    argv[1] = NOKOGIRI_STR_NEW2(entity->content);
  } else {
    argv[0] = NOKOGIRI_STR_NEW2(name);
    argv[1] = Qnil;
  }
  noko_xml_sax_parser_call_handler(ctxt, id_reference, 2, argv);
}

static VALUE
noko_xml_sax_parser__initialize_native(VALUE self)
{
  xmlSAXHandlerPtr handler = noko_xml_sax_parser_unwrap(self);

  handler->startDocument = noko_xml_sax_parser_start_document_callback;
  handler->endDocument = noko_xml_sax_parser_end_document_callback;
  handler->startElement = noko_xml_sax_parser_start_element_callback;
  handler->endElement = noko_xml_sax_parser_end_element_callback;
  handler->startElementNs = noko_xml_sax_parser_start_element_ns_callback;
  handler->endElementNs = noko_xml_sax_parser_end_element_ns_callback;
  handler->characters = noko_xml_sax_parser_characters_callback;
  handler->comment = noko_xml_sax_parser_comment_callback;
  handler->warning = noko_xml_sax_parser_warning_callback;
  handler->error = noko_xml_sax_parser_error_callback;
  handler->cdataBlock = noko_xml_sax_parser_cdata_block_callback;
  handler->processingInstruction = noko_xml_sax_parser_processing_instruction_callback;
  handler->reference = noko_xml_sax_parser_reference_callback;

  /* use some of libxml2's default callbacks to managed DTDs and entities */
  handler->getEntity = xmlSAX2GetEntity;
  handler->internalSubset = xmlSAX2InternalSubset;
  handler->externalSubset = xmlSAX2ExternalSubset;
  handler->isStandalone = xmlSAX2IsStandalone;
  handler->hasInternalSubset = xmlSAX2HasInternalSubset;
  handler->hasExternalSubset = xmlSAX2HasExternalSubset;
  handler->resolveEntity = xmlSAX2ResolveEntity;
  handler->getParameterEntity = xmlSAX2GetParameterEntity;
  handler->entityDecl = xmlSAX2EntityDecl;
  handler->unparsedEntityDecl = xmlSAX2UnparsedEntityDecl;

  handler->initialized = XML_SAX2_MAGIC;

  return self;
}

static VALUE
noko_xml_sax_parser_allocate(VALUE klass)
{
  xmlSAXHandlerPtr handler;
  return TypedData_Make_Struct(klass, xmlSAXHandler, &xml_sax_parser_type, handler);
}

xmlSAXHandlerPtr
noko_xml_sax_parser_unwrap(VALUE rb_sax_handler)
{
  xmlSAXHandlerPtr c_sax_handler;
  TypedData_Get_Struct(rb_sax_handler, xmlSAXHandler, &xml_sax_parser_type, c_sax_handler);
  return c_sax_handler;
}

void
noko_init_xml_sax_parser(void)
{
  cNokogiriXmlSaxParser = rb_define_class_under(mNokogiriXmlSax, "Parser", rb_cObject);

  rb_define_alloc_func(cNokogiriXmlSaxParser, noko_xml_sax_parser_allocate);

  rb_define_private_method(cNokogiriXmlSaxParser, "initialize_native",
                           noko_xml_sax_parser__initialize_native, 0);

  id_start_document = rb_intern("start_document");
  id_end_document = rb_intern("end_document");
  id_start_element = rb_intern("start_element");
  id_end_element = rb_intern("end_element");
  id_comment = rb_intern("comment");
  id_characters = rb_intern("characters");
  id_xmldecl = rb_intern("xmldecl");
  id_error = rb_intern("error");
  id_warning = rb_intern("warning");
  id_cdata_block = rb_intern("cdata_block");
  id_start_element_namespace = rb_intern("start_element_namespace");
  id_end_element_namespace = rb_intern("end_element_namespace");
  id_processing_instruction = rb_intern("processing_instruction");
  id_reference = rb_intern("reference");
}
