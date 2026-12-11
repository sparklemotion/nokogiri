package nokogiri.internals;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Set;
import java.util.Locale;

import org.apache.xerces.impl.XMLEntityManager;
import org.apache.xerces.impl.XMLErrorReporter;
import org.apache.xerces.util.MessageFormatter;
import org.apache.xerces.xni.XMLAttributes;
import org.apache.xerces.xni.XNIException;
import org.apache.xerces.xni.parser.XMLInputSource;

/**
 * Limits the text that entities and default attribute values expand to, the way libxml2 does:
 * once the expanded text passes ALLOWED_EXPANSION characters, it may be at most
 * MAX_AMPLIFICATION times the characters read from the document, its external DTD subset and
 * the first read of each external entity. Each reference also costs FIXED_COST, so that many
 * references to tiny entities count too.
 *
 * A second or later read of an external entity counts as expanded text, because Xerces reads the
 * entity again at each reference.
 */
public class NokogiriEntityManager extends XMLEntityManager
{
  private static final String DOMAIN = "http://nokogiri.org/xml/entity-expansion";
  private static final String AMPLIFICATION_EXCEEDED = "AmplificationExceeded";
  private static final long ALLOWED_EXPANSION = 1_000_000;
  private static final long FIXED_COST = 20;
  private static final long MAX_AMPLIFICATION = 5;

  private static final MessageFormatter MESSAGES = new MessageFormatter()
  {
    public String
    formatMessage(Locale locale, String key, Object[] arguments)
    {
      return "Maximum entity amplification factor exceeded";
    }
  };

  private long expandedSize;
  private long inputSize;
  private boolean amplificationExceeded;
  private final List<ScannedEntity> externalEntities = new ArrayList<ScannedEntity>();
  private final Set<String> entitiesRead = new HashSet<String>();

  @Override
  public void
  reset()
  {
    super.reset();
    expandedSize = 0;
    inputSize = 0;
    amplificationExceeded = false;
    externalEntities.clear();
    entitiesRead.clear();
  }

  @Override
  public void
  startEntity(String entityName, boolean literal) throws IOException, XNIException
  {
    Object entity = fEntities.get(entityName);
    if (entity instanceof InternalEntity) {
      if (!charge(((InternalEntity) entity).text.length() + FIXED_COST)) { return; }
    } else if (entity instanceof ExternalEntity && !((ExternalEntity) entity).isUnparsed()) {
      if (!charge(FIXED_COST)) { return; }
    }
    super.startEntity(entityName, literal);
  }

  @Override
  public String
  setupCurrentEntity(String name, XMLInputSource xmlInputSource, boolean literal, boolean isExternal)
  throws IOException, XNIException
  {
    String encoding = super.setupCurrentEntity(name, xmlInputSource, literal, isExternal);
    if (isExternal) { externalEntities.add(fCurrentEntity); }
    return encoding;
  }

  /**
   * Charges the default attribute values that the DTD added to an element. In recover mode,
   * once the limit is exceeded, removes them instead.
   */
  public void
  chargeDefaultedAttributes(XMLAttributes attributes)
  {
    for (int i = attributes.getLength() - 1; i >= 0; i--) {
      if (attributes.isSpecified(i)) { continue; }
      if (!charge(attributes.getValue(i).length() + FIXED_COST)) { attributes.removeAttributeAt(i); }
    }
  }

  /**
   * Adds to the expanded text, and returns false if that exceeds the limit. Reports the error
   * the first time.
   */
  private boolean
  charge(long size)
  {
    if (amplificationExceeded) { return false; }

    expandedSize += size;
    long read = charactersRead();
    if (expandedSize > ALLOWED_EXPANSION && expandedSize > MAX_AMPLIFICATION * read) {
      amplificationExceeded = true;
      fErrorReporter.putMessageFormatter(DOMAIN, MESSAGES);
      fErrorReporter.reportError(DOMAIN, AMPLIFICATION_EXCEEDED, null, XMLErrorReporter.SEVERITY_FATAL_ERROR);
      return false;
    }
    return true;
  }

  /**
   * Returns the characters read from input so far: each external entity's first read. Moves the
   * length of each external entity that has ended into inputSize, or into expandedSize if it was
   * read before, and stops tracking it.
   */
  private long
  charactersRead()
  {
    long active = 0;
    Iterator<ScannedEntity> iterator = externalEntities.iterator();
    while (iterator.hasNext()) {
      ScannedEntity entity = iterator.next();
      long length = length(entity);
      boolean firstRead = !entitiesRead.contains(entity.name);
      if (entity == fCurrentEntity || fEntityStack.contains(entity)) {
        if (firstRead) { active += length; }
        continue;
      }
      if (firstRead) {
        inputSize += length;
        entitiesRead.add(entity.name);
      } else {
        expandedSize += length;
      }
      iterator.remove();
    }
    return inputSize + active;
  }

  private static long
  length(ScannedEntity entity)
  {
    long length = (long) entity.baseCharOffset + (entity.position - entity.startPosition);
    return length < 0 ? Integer.MAX_VALUE : length;
  }
}
