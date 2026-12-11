package nokogiri.internals;

import org.apache.xerces.parsers.XIncludeAwareParserConfiguration;

/**
 * Xerces' default parser configuration, with an entity manager that limits entity expansion.
 */
public class NokogiriXmlConfiguration extends XIncludeAwareParserConfiguration
{
  public
  NokogiriXmlConfiguration()
  {
    super();
    // XML11Configuration creates its entity manager in its constructor, and has no factory method
    // to override.
    fCommonComponents.remove(fEntityManager);
    fEntityManager = new NokogiriEntityManager();
    fProperties.put(ENTITY_MANAGER, fEntityManager);
    addCommonComponent(fEntityManager);
    fErrorReporter.setDocumentLocator(fEntityManager.getEntityScanner());
  }

  public NokogiriEntityManager
  getEntityManager()
  {
    return (NokogiriEntityManager) fEntityManager;
  }
}
