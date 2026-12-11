package nokogiri.internals;

import org.apache.xerces.parsers.SAXParser;
import org.apache.xerces.xni.Augmentations;
import org.apache.xerces.xni.QName;
import org.apache.xerces.xni.XMLAttributes;
import org.apache.xerces.xni.XNIException;

/**
 * Extends SAXParser in order to receive xmlDecl events and pass them
 * on to a handler.
 *
 * @author Patrick Mahoney <pat@polycrystal.org>
 */
public class XmlSaxParser extends SAXParser
{

  protected XmlDeclHandler xmlDeclHandler = null;
  private final NokogiriEntityManager entityManager;

  public
  XmlSaxParser()
  {
    this(new NokogiriXmlConfiguration());
  }

  private
  XmlSaxParser(NokogiriXmlConfiguration configuration)
  {
    super(configuration);
    entityManager = configuration.getEntityManager();
    fConfiguration.setFeature(NOTIFY_BUILTIN_REFS, true);
  }

  // Xerces' emptyElement calls startElement, so this also charges empty elements.
  @Override
  public void
  startElement(QName element, XMLAttributes attributes, Augmentations augs) throws XNIException
  {
    entityManager.chargeDefaultedAttributes(attributes);
    super.startElement(element, attributes, augs);
  }

  public void
  setXmlDeclHandler(XmlDeclHandler xmlDeclHandler)
  {
    this.xmlDeclHandler = xmlDeclHandler;
  }

  @Override
  public void
  xmlDecl(String version, String encoding, String standalone,
          Augmentations augs) throws XNIException
  {
    super.xmlDecl(version, encoding, standalone, augs);
    if (xmlDeclHandler != null) {
      xmlDeclHandler.xmlDecl(version, encoding, standalone);
    }
  }
}
