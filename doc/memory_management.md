# Memory Management

Nokogiri's DOM objects are thin Ruby wrappers around native data structures
(libxml2's `xmlDoc`, `xmlNode`, `xmlNs`, and so on). Those structures are not
managed by Ruby's garbage collector, so \Nokogiri coordinates their lifetimes
with Ruby's mark-and-sweep GC.

This page describes how that works for \CRuby's libxml2 implementation.

## Ownership of the native document

A Nokogiri::XML::Document owns a native `xmlDoc` tree. All of the nodes,
attributes, namespaces, and text in that tree are allocated by libxml2 and are
freed together when the Document is finalized by calling `xmlFreeDoc`.

Individual Nokogiri::XML::Node objects do not own their native `xmlNode`
structures. Instead, each native node points back to its Ruby wrapper through
libxml2's `_private` pointer, and each Ruby wrapper keeps a reference to its
Document. When a node is wrapped for the first time, its wrapper is also added
to the Document's `@node_cache` array.

This creates a two-way relationship:

- every Ruby Node marks its Document during the GC mark phase, and
- the Document marks its `@node_cache`, which contains every Ruby Node wrapper
  that has been created for that document.

As a result, the Document and all of its wrapped nodes stay alive as long as
_any_ one of them is referenced from Ruby. Only when the Document and every
wrapper are unreachable does Ruby finalize the Document, at which point
`xmlFreeDoc` frees the entire native tree.

This is why retaining a single node (or a NodeSet containing nodes) can keep an
entire large document in memory. To release a document's memory, drop all
references to the Document and to its nodes and node sets.

## NodeSets and namespaces

A Nokogiri::XML::NodeSet marks every Node it contains during the GC mark
phase, as well as its associated Document. This ensures that combining node
sets from different documents (for example, with `+`) does not allow one
document to be collected while another NodeSet still points at its nodes.

Namespaces (Nokogiri::XML::Namespace) are also kept in the Document's
`@node_cache` when they belong to a document. Namespace objects returned as
copies in an XPath result set have a separate, self-owned lifecycle because
they are not part of the document's namespace list.

## Unlinked nodes

When a node is unlinked or reparented, libxml2 may merge or free neighboring
nodes (for example, adjacent text nodes). To keep the native pointer valid,
Nokogiri pins nodes and namespaces that have been detached from the tree in a
per-document table (`unlinkedNodes`). These pinned structures are cleaned up
when the Document is finalized rather than when a node is unlinked.

## Finalization and the allocator

Ruby normally frees native objects immediately, but Nokogiri's Document type
defers finalization. During finalization libxml2 can perform allocations and
deallocations (for example, while merging text nodes), and those cannot safely
call back into Ruby's allocator after Ruby's object space has begun shutting
down.

By default on non-Windows platforms, \Nokogiri configures libxml2 to use
Ruby's `ruby_xmalloc`/`ruby_xfree` memory functions. This allows Ruby to account
for libxml2's heap usage and trigger GC based on total memory consumption. On
Windows, where libxml2 is loaded as a DLL, Nokogiri uses libxml2's default
(system) allocator to avoid calling Ruby's allocation functions after Ruby has
shut down.

You can override the choice with the `NOKOGIRI_LIBXML_MEMORY_MANAGEMENT`
environment variable:

| Value     | Behavior                                                        |
|-----------|-----------------------------------------------------------------|
| `ruby`    | Use Ruby's `ruby_xmalloc`/`ruby_xfree` functions.               |
| `default` | Use libxml2's default allocator (usually the system allocator). |

The value in effect is exposed as `Nokogiri::LIBXML_MEMORY_MANAGEMENT` and is
included in `Nokogiri::VERSION_INFO`.

See also the architecture decision record in
[`adr/2023-04-libxml-memory-management.md`](../adr/2023-04-libxml-memory-management.md)
for the rationale and known tradeoffs.
