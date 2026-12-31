package relation

import static util.Assertions.*

/** A dimension's labels and their associated, possibly structured, values. */
final class Choices {
    private final Map entries

    Choices(Object source) {
        assertThat(source instanceof Map || source instanceof Collection, 'Expected a map or collection of choices')
        def result = new LinkedHashMap()
        if (source instanceof Map) {
            source.each { label, value -> add(result, label, value) }
        } else {
            source.each { label -> add(result, label, label) }
        }
        entries = result.asUnmodifiable()
    }

    static Choices from(Object source) {
        source instanceof Choices ? source : new Choices(source)
    }

    private static void add(Map result, Object label, Object value) {
        def key = normalizeLabel(label)
        assertThat(!result.containsKey(key), "Duplicate choice: ${label}")
        result[key] = Values.freeze(value)
    }

    /** Normalize only identity. A list choice retains its original value and numeric type. */
    static Object normalizeLabel(Object label) {
        if (label instanceof Boolean || label instanceof BigInteger) return label
        if (label instanceof Number) {
            try {
                def number = new BigDecimal(label.toString()).stripTrailingZeros()
                return number.scale() <= 0 ? number.toBigIntegerExact() : number
            } catch (NumberFormatException ignored) {
                throw new IllegalArgumentException("Invalid numeric label: ${label}")
            }
        }
        assertNonBlank(label, "Invalid choice label: ${label}")
        label
    }

    int size() { entries.size() }
    Set labels() { entries.keySet() }
    Collection values() { entries.values() }
    Map asMap() { entries }
    boolean contains(Object label) { entries.containsKey(normalizeLabel(label)) }

    // Override Groovy's property-based getAt(String) for named labels.
    Object getAt(String label) { lookup(label) }
    Object getAt(Object label) { lookup(label) }

    private Object lookup(Object label) {
        def key = normalizeLabel(label)
        assertThat(entries.containsKey(key), "Unknown choice: ${label}")
        entries[key]
    }
}
