package nokogiri.internals;

import java.io.IOException;
import java.io.StringReader;

import nokogiri.XmlDocument;

import org.apache.xerces.parsers.DOMParser;
import org.apache.xerces.xni.Augmentations;
import org.apache.xerces.xni.QName;
import org.apache.xerces.xni.XMLAttributes;
import org.apache.xerces.xni.XNIException;
import org.apache.xerces.xni.parser.XMLParserConfiguration;
import org.cyberneko.dtd.DTDConfiguration;
import org.w3c.dom.Document;
import org.xml.sax.Attributes;
import org.xml.sax.ContentHandler;
import org.xml.sax.InputSource;
import org.xml.sax.Locator;
import org.xml.sax.SAXException;

/**
 * Sets up a Xerces/XNI DOM Parser for use with Nokogiri.  Uses
 * NekoDTD to parse the DTD into a tree of Nodes.
 *
 * @author Patrick Mahoney <pat@polycrystal.org>
 */
public class NokogiriDomParser extends DOMParser
{
  private static final String XINCLUDE = "http://apache.org/xml/features/xinclude";

  protected DOMParser dtd;
  protected boolean xInclude;
  protected XMLParserConfiguration config;
  private NokogiriEntityManager entityManager;

  public
  NokogiriDomParser(XMLParserConfiguration config)
  {
    super(config);
    this.config = config;
    initialize();
  }

  public
  NokogiriDomParser(ParserContext.Options options)
  {
    this(new NokogiriXmlConfiguration(), options.xInclude);
  }

  private
  NokogiriDomParser(NokogiriXmlConfiguration config, boolean xInclude)
  {
    super(config);
    this.config = config;
    this.xInclude = xInclude;
    entityManager = config.getEntityManager();
    config.setFeature(XINCLUDE, xInclude);
    initialize();
  }

  protected void
  initialize()
  {
    DTDConfiguration dtdConfig = new DTDConfiguration();
    dtd = new DOMParser(dtdConfig);

    config.setDTDHandler(dtdConfig);
    config.setDTDContentModelHandler(dtdConfig);
  }

  @Override
  public void
  parse(InputSource source) throws SAXException, IOException
  {
    dtd.reset();
    if (xInclude) {
      setEntityResolver(new EmptyEntityResolver());
    }
    super.parse(source);
    Document doc = getDocument();
    if (doc == null) {
      throw new RuntimeException("null document");
    }

    doc.setUserData(XmlDocument.DTD_RAW_DOCUMENT, dtd.getDocument(), null);
  }

  // Xerces' emptyElement calls startElement, so this also charges empty elements.
  @Override
  public void
  startElement(QName element, XMLAttributes attributes, Augmentations augs) throws XNIException
  {
    if (entityManager != null) { entityManager.chargeDefaultedAttributes(attributes); }
    super.startElement(element, attributes, augs);
  }

  /**
   * Resolves every external entity and XInclude to an empty document. Xerces parses an included
   * document with a parser of its own, which NokogiriEntityManager does not limit.
   */
  private static class EmptyEntityResolver implements org.xml.sax.EntityResolver
  {
    @Override
    public InputSource
    resolveEntity(String publicId, String systemId)
    {
      InputSource source = new InputSource(new StringReader(""));
      source.setPublicId(publicId);
      source.setSystemId(systemId);
      return source;
    }
  }
}
