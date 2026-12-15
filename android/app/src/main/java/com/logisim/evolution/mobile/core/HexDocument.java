package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Editable HEX image over a live RAM/ROM/Dual Port RAM store.
 *
 * <p>The document reads and writes the component's real memory contents directly; it is not a
 * detached text model. It parses the same text formats as the desktop {@code MemContents} HEX
 * loader ({@code v2.0 raw} with {@code count*value}, {@code v3.0 hex words plain/addressed},
 * {@code v3.0 hex bytes plain/addressed} big/little-endian, the optional {@code addr/data:}
 * wrapper and {@code #} comments), validates addresses and data widths before touching the
 * store, and exports images that round-trip through the parser.
 */
public final class HexDocument {

    /** Minimum address width accepted by a memory document. */
    public static final int MIN_ADDRESS_WIDTH = 1;
    /** Maximum address width accepted by a memory document. */
    public static final int MAX_ADDRESS_WIDTH = 24;
    /** Maximum data width accepted by a memory document. */
    public static final int MAX_DATA_WIDTH = 64;

    /** Save formats understood by the desktop HEX loader. */
    public enum HexFormat {
        V2_RAW,
        V3_WORDS_ADDRESSED,
        V3_BYTES_ADDRESSED_BIG_ENDIAN,
        V3_BYTES_ADDRESSED_LITTLE_ENDIAN
    }

    /** Minimal live access to a memory's words. */
    public interface WordStore {
        int addressWidth();

        int dataWidth();

        long read(long address);

        void write(long address, long value);

        void clear();
    }

    /** One parsed word entry. */
    public record Entry(long address, long value) {
    }

    private final WordStore store;
    private final int addressWidth;
    private final int dataWidth;
    private final long depth;
    private final long dataMask;
    private final String label;
    private boolean modified;
    private String sourceName;
    private int loadedWordCount;

    public HexDocument(WordStore store, String label) {
        this.store = Objects.requireNonNull(store, "store must not be null");
        this.addressWidth = validateAddressWidth(store.addressWidth());
        this.dataWidth = validateDataWidth(store.dataWidth());
        this.depth = 1L << addressWidth;
        this.dataMask = mask(dataWidth);
        this.label = label == null || label.isBlank() ? "Memory" : label;
        this.sourceName = null;
        this.modified = false;
    }

    /** Wraps a live RAM/ROM/Dual Port RAM definition; edits update the component's contents. */
    public static HexDocument forDefinition(MemoryComponents.Definition definition) {
        Objects.requireNonNull(definition, "definition must not be null");
        if (!definition.isMemory()) {
            throw new IllegalArgumentException(
                    definition.componentName() + " does not expose memory contents");
        }
        final int addressWidth = definition.addressWidth();
        final int dataWidth = definition.dataWidth();
        final WordStore store = new WordStore() {
            @Override
            public int addressWidth() {
                return addressWidth;
            }

            @Override
            public int dataWidth() {
                return dataWidth;
            }

            @Override
            public long read(long address) {
                final Value value = definition.read(address);
                long result = 0L;
                for (int i = 0; i < value.width() && i < 64; i++) {
                    if (value.get(i) == Value.Signal.TRUE) {
                        result |= 1L << i;
                    }
                }
                return result;
            }

            @Override
            public void write(long address, long value) {
                definition.write(address, Value.known(dataWidth, value));
            }

            @Override
            public void clear() {
                definition.clear();
            }
        };
        final String label = definition.componentName()
                + (definition.id() == null || definition.id().isBlank()
                        ? "" : " [" + definition.id() + "]");
        return new HexDocument(store, label);
    }

    public String label() {
        return label;
    }

    /** The live store this document reads and writes. */
    public WordStore store() {
        return store;
    }

    public int addressWidth() {
        return addressWidth;
    }

    public int dataWidth() {
        return dataWidth;
    }

    public long depth() {
        return depth;
    }

    public long dataMask() {
        return dataMask;
    }

    public String sourceName() {
        return sourceName;
    }

    public boolean isModified() {
        return modified;
    }

    public int loadedWordCount() {
        return loadedWordCount;
    }

    /** Number of hex digits needed for an address. */
    public int addressDigits() {
        return Math.max(1, (addressWidth + 3) / 4);
    }

    /** Number of hex digits needed for a word. */
    public int dataDigits() {
        return Math.max(1, (dataWidth + 3) / 4);
    }

    public String formatAddress(long address) {
        validateAddress(address);
        return paddingHex(address, addressDigits());
    }

    public String formatWord(long value) {
        validateValue(value);
        return paddingHex(value, dataDigits());
    }

    public String wordText(long address) {
        return formatWord(readWord(address));
    }

    public long readWord(long address) {
        validateAddress(address);
        return store.read(address) & dataMask;
    }

    /** Writes a word value, refusing out-of-range addresses and data-width overflow. */
    public void setWord(long address, long value) {
        validateAddress(address);
        validateValue(value);
        final long masked = value & dataMask;
        if (readWord(address) == masked) {
            return;
        }
        store.write(address, masked);
        modified = true;
    }

    /** Writes a hex word entered as text. */
    public void setWord(long address, String text) {
        setWord(address, parseWord(text, dataWidth));
    }

    /** Clears the live memory to zero known words. */
    public void clear() {
        store.clear();
        loadedWordCount = 0;
        modified = true;
    }

    /**
     * Loads a HEX image into the live memory after clearing it. Parsing and validation complete
     * before the memory is cleared, so an invalid image leaves the previous contents intact.
     */
    public void loadHex(String text, String imageName) {
        if (text == null) {
            throw new IllegalArgumentException("HEX text must not be null");
        }
        final List<Entry> entries = parseHex(text, addressWidth, dataWidth);
        store.clear();
        for (final Entry entry : entries) {
            store.write(entry.address(), entry.value() & dataMask);
        }
        loadedWordCount = entries.size();
        sourceName = imageName;
        modified = true;
    }

    /** Marks the current contents as saved under {@code imageName}. */
    public void markSaved(String imageName) {
        sourceName = imageName;
        modified = false;
    }

    public String exportHex() {
        return exportHex(HexFormat.V3_WORDS_ADDRESSED);
    }

    /** Serializes the current live memory contents in the requested HEX format. */
    public String exportHex(HexFormat format) {
        Objects.requireNonNull(format, "format must not be null");
        return switch (format) {
            case V2_RAW -> exportV2Raw();
            case V3_WORDS_ADDRESSED -> exportV3WordsAddressed();
            case V3_BYTES_ADDRESSED_BIG_ENDIAN ->
                    exportV3BytesAddressed(false);
            case V3_BYTES_ADDRESSED_LITTLE_ENDIAN ->
                    exportV3BytesAddressed(true);
        };
    }

    public long parseAddress(String input) {
        return parseAddress(input, addressWidth);
    }

    public long parseWord(String input) {
        return parseWord(input, dataWidth);
    }

    // ---------------------------------------------------------------------------------------
    // Parsing
    // ---------------------------------------------------------------------------------------

    public static long parseAddress(String input, int addressWidth) {
        validateAddressWidth(addressWidth);
        if (input == null) {
            throw new IllegalArgumentException("地址不能为空");
        }
        final String token = input.trim();
        if (token.isEmpty()) {
            throw new IllegalArgumentException("地址不能为空");
        }
        final long address = parseHexToken(token, -1, "地址");
        final long depth = 1L << addressWidth;
        if (address < 0 || address >= depth) {
            throw new IllegalArgumentException(String.format(Locale.ROOT,
                    "地址 %s 超出范围 0..%s（地址位宽 %d）",
                    token, Long.toHexString(depth - 1), addressWidth));
        }
        return address;
    }

    public static long parseWord(String input, int dataWidth) {
        validateDataWidth(dataWidth);
        if (input == null) {
            throw new IllegalArgumentException("数据不能为空");
        }
        final String token = input.trim();
        if (token.isEmpty()) {
            throw new IllegalArgumentException("数据不能为空");
        }
        final long value = parseHexToken(token, -1, "数据");
        if (dataWidth < 64 && (value & ~mask(dataWidth)) != 0L) {
            throw new IllegalArgumentException(String.format(Locale.ROOT,
                    "数据位宽溢出：值 0x%s 超过 %d 位最大值 0x%s",
                    Long.toHexString(value), dataWidth, Long.toHexString(mask(dataWidth))));
        }
        return value;
    }

    /**
     * Parses HEX text into validated entries without modifying any memory.
     *
     * @throws IllegalArgumentException for malformed tokens, data overflow or out-of-range
     *         addresses
     */
    public static List<Entry> parseHex(String text, int addressWidth, int dataWidth) {
        if (text == null) {
            throw new IllegalArgumentException("HEX text must not be null");
        }
        validateAddressWidth(addressWidth);
        validateDataWidth(dataWidth);
        final Parser parser = new Parser(addressWidth, dataWidth);
        return parser.parse(text);
    }

    private static final class Parser {
        private final int addressWidth;
        private final int dataWidth;
        private final long depth;
        private final long dataMask;
        private final List<Entry> entries = new ArrayList<>();

        Parser(int addressWidth, int dataWidth) {
            this.addressWidth = addressWidth;
            this.dataWidth = dataWidth;
            this.depth = 1L << addressWidth;
            this.dataMask = mask(dataWidth);
        }

        List<Entry> parse(String text) {
            final String normalized = text.replace("\r\n", "\n").replace('\r', '\n');
            final String[] lines = normalized.split("\n", -1);
            int headerIndex = -1;
            String header = null;
            for (int i = 0; i < lines.length; i++) {
                final String stripped = stripComment(lines[i]).trim();
                if (!stripped.isEmpty()) {
                    headerIndex = i;
                    header = stripped;
                    break;
                }
            }
            if (header == null) {
                return entries;
            }
            int start = headerIndex + 1;
            if (header.startsWith("addr/data:")) {
                header = null;
                start = lines.length;
                for (int i = headerIndex + 1; i < lines.length; i++) {
                    final String stripped = stripComment(lines[i]).trim();
                    if (!stripped.isEmpty()) {
                        header = stripped;
                        start = i + 1;
                        break;
                    }
                }
                if (header == null) {
                    return entries;
                }
            }
            final String lower = header.toLowerCase(Locale.ROOT);
            if (lower.startsWith("v2.0")) {
                parseRaw(lines, start);
            } else if (lower.startsWith("v3.0")) {
                final boolean little = lower.contains("little-endian");
                if (lower.contains("words")) {
                    if (lower.contains("addressed")) {
                        parseWordsAddressed(lines, start);
                    } else {
                        parseWordsPlain(lines, start);
                    }
                } else if (lower.contains("bytes")) {
                    if (lower.contains("addressed")
                            || (!lower.contains("plain") && hasColonLine(lines, start))) {
                        parseBytesAddressed(lines, start, little);
                    } else {
                        parseBytesPlain(lines, start, little);
                    }
                } else if (lower.contains("plain")) {
                    if (hasColonLine(lines, start)) {
                        parseWordsAddressed(lines, start);
                    } else {
                        parseWordsPlain(lines, start);
                    }
                } else if (hasColonLine(lines, start)) {
                    parseBytesAddressed(lines, start, little);
                } else {
                    parseBytesPlain(lines, start, little);
                }
            } else {
                parseRaw(lines, headerIndex);
            }
            return entries;
        }

        private boolean hasColonLine(String[] lines, int start) {
            for (int i = start; i < lines.length; i++) {
                final String s = stripComment(lines[i]).trim();
                if (!s.isEmpty()) {
                    return s.contains(":");
                }
            }
            return false;
        }

        private void parseRaw(String[] lines, int start) {
            long address = 0L;
            for (int i = start; i < lines.length; i++) {
                final String line = stripComment(lines[i]).trim();
                if (line.isEmpty()) {
                    continue;
                }
                for (final String token : line.split("\\s+")) {
                    if (token.isEmpty()) {
                        continue;
                    }
                    final int star = token.indexOf('*');
                    long count = 1L;
                    String valueToken = token;
                    if (star >= 0) {
                        final String countToken = token.substring(0, star);
                        if (countToken.isEmpty()) {
                            throw error(i + 1, "缺少重复次数: " + token);
                        }
                        for (int k = 0; k < countToken.length(); k++) {
                            if (!Character.isDigit(countToken.charAt(k))) {
                                throw error(i + 1, "非法重复次数: " + token);
                            }
                        }
                        try {
                            count = Long.parseUnsignedLong(countToken);
                        } catch (NumberFormatException e) {
                            throw error(i + 1, "重复次数溢出: " + token);
                        }
                        valueToken = token.substring(star + 1);
                    }
                    final long value = parseHexToken(valueToken, i + 1, "数据");
                    validateValueForWidth(value, dataWidth, i + 1);
                    if (count == 0) {
                        continue;
                    }
                    if (count > depth - address) {
                        throw error(i + 1, String.format(Locale.ROOT,
                                "地址越界：写入 %d 个字后超过深度 %d（地址位宽 %d）",
                                count, depth, addressWidth));
                    }
                    for (long n = 0; n < count; n++) {
                        entries.add(new Entry(address++, value));
                    }
                }
            }
        }

        private void parseWordsPlain(String[] lines, int start) {
            long address = 0L;
            for (int i = start; i < lines.length; i++) {
                final String line = stripComment(lines[i]).trim();
                if (line.isEmpty()) {
                    continue;
                }
                for (final String token : line.split("\\s+")) {
                    if (token.isEmpty()) {
                        continue;
                    }
                    final long value = parseHexToken(token, i + 1, "数据");
                    validateValueForWidth(value, dataWidth, i + 1);
                    if (address >= depth) {
                        throw error(i + 1, String.format(Locale.ROOT,
                                "地址 0x%s 越界（地址位宽 %d，深度 %d）",
                                Long.toHexString(address), addressWidth, depth));
                    }
                    entries.add(new Entry(address++, value));
                }
            }
        }

        private void parseWordsAddressed(String[] lines, int start) {
            for (int i = start; i < lines.length; i++) {
                final String[] parts = addressedParts(lines[i], i + 1);
                if (parts == null) {
                    continue;
                }
                long address;
                int tokenIndex;
                if (parts[0].endsWith(":")) {
                    address = parseHexToken(parts[0].substring(0, parts[0].length() - 1),
                            i + 1, "地址");
                    tokenIndex = 1;
                } else if (parts.length >= 2 && parts[1].equals(":")) {
                    address = parseHexToken(parts[0], i + 1, "地址");
                    tokenIndex = 2;
                } else {
                    address = parseHexToken(parts[0], i + 1, "地址");
                    tokenIndex = 1;
                }
                validateAddressForWidth(address, i + 1);
                for (int j = tokenIndex; j < parts.length; j++) {
                    final long value = parseHexToken(parts[j], i + 1, "数据");
                    validateValueForWidth(value, dataWidth, i + 1);
                    if (address >= depth) {
                        throw error(i + 1, String.format(Locale.ROOT,
                                "地址 0x%s 越界（地址位宽 %d，深度 %d）",
                                Long.toHexString(address), addressWidth, depth));
                    }
                    entries.add(new Entry(address++, value));
                }
            }
        }

        private void parseBytesPlain(String[] lines, int start, boolean little) {
            final StringBuilder digits = new StringBuilder();
            for (int i = start; i < lines.length; i++) {
                final String line = stripComment(lines[i]);
                if (line.trim().isEmpty()) {
                    continue;
                }
                for (final String token : line.trim().split("\\s+")) {
                    if (!token.isEmpty()) {
                        appendHexDigits(token, i + 1, digits);
                    }
                }
            }
            final byte[] bytes = digitsToBytes(digits.toString());
            final BitWriter writer = new BitWriter(addressWidth, dataWidth, dataMask, little, 0L);
            for (final byte b : bytes) {
                writer.writeByte(b);
            }
            writer.commit(entries);
        }

        private void parseBytesAddressed(String[] lines, int start, boolean little) {
            for (int i = start; i < lines.length; i++) {
                final String[] parts = addressedParts(lines[i], i + 1);
                if (parts == null) {
                    continue;
                }
                long byteAddress;
                int tokenIndex;
                if (parts[0].endsWith(":")) {
                    byteAddress = parseHexToken(parts[0].substring(0, parts[0].length() - 1),
                            i + 1, "地址");
                    tokenIndex = 1;
                } else if (parts.length >= 2 && parts[1].equals(":")) {
                    byteAddress = parseHexToken(parts[0], i + 1, "地址");
                    tokenIndex = 2;
                } else {
                    byteAddress = parseHexToken(parts[0], i + 1, "地址");
                    tokenIndex = 1;
                }
                final long totalBits = depth * (long) dataWidth;
                if (byteAddress > (totalBits - 1) / 8) {
                    throw error(i + 1, String.format(Locale.ROOT,
                            "字节地址 0x%s 越界（地址位宽 %d，数据位宽 %d）",
                            Long.toHexString(byteAddress), addressWidth, dataWidth));
                }
                final StringBuilder digits = new StringBuilder();
                for (int j = tokenIndex; j < parts.length; j++) {
                    appendHexDigits(parts[j], i + 1, digits);
                }
                if (digits.length() == 0) {
                    continue;
                }
                final BitWriter writer = new BitWriter(addressWidth, dataWidth, dataMask,
                        little, byteAddress * 8L);
                for (final byte b : digitsToBytes(digits.toString())) {
                    writer.writeByte(b);
                }
                try {
                    writer.commit(entries);
                } catch (IllegalArgumentException e) {
                    throw error(i + 1, e.getMessage());
                }
            }
        }

        private String[] addressedParts(String rawLine, int lineNo) {
            String line = stripComment(rawLine);
            if (line.trim().isEmpty()) {
                return null;
            }
            final int doubleSpace = line.indexOf("  ");
            if (doubleSpace >= 0) {
                line = line.substring(0, doubleSpace);
            }
            final String trimmed = line.trim();
            if (trimmed.isEmpty()) {
                return null;
            }
            return trimmed.split("\\s+");
        }

        private void appendHexDigits(String token, int lineNo, StringBuilder digits) {
            String t = token.trim();
            if (t.startsWith("0x") || t.startsWith("0X")) {
                t = t.substring(2);
            }
            for (int k = 0; k < t.length(); k++) {
                final char c = t.charAt(k);
                if (Character.digit(c, 16) < 0) {
                    throw error(lineNo, "非法 HEX 字节字符: " + c);
                }
                digits.append(c);
            }
        }

        private void validateAddressForWidth(long address, int lineNo) {
            if (address < 0 || address >= depth) {
                throw error(lineNo, String.format(Locale.ROOT,
                        "地址 %s 越界（地址位宽 %d，深度 %d）",
                        Long.toHexString(address), addressWidth, depth));
            }
        }

        private void validateValueForWidth(long value, int width, int lineNo) {
            if (width < 64 && (value & ~mask(width)) != 0L) {
                final String message = String.format(Locale.ROOT,
                        "数据位宽溢出：值 0x%s 超过 %d 位最大值 0x%s",
                        Long.toHexString(value), width, Long.toHexString(mask(width)));
                throw lineNo < 0 ? new IllegalArgumentException(message)
                        : error(lineNo, message);
            }
        }

        private final class BitWriter {
            private final int width;
            private final long mask;
            private final boolean little;
            private final Map<Long, Long> words = new LinkedHashMap<>();
            private long bitPosition;

            BitWriter(int addressWidth, int width, long mask, boolean little, long baseBit) {
                this.width = width;
                this.mask = mask;
                this.little = little;
                this.bitPosition = baseBit;
            }

            void writeByte(byte value) {
                if (little) {
                    for (int bit = 0; bit < 8; bit++) {
                        setBit(bitPosition++, ((value >> bit) & 1) != 0);
                    }
                } else {
                    for (int bit = 7; bit >= 0; bit--) {
                        setBit(bitPosition++, ((value >> bit) & 1) != 0);
                    }
                }
            }

            private void setBit(long streamPosition, boolean set) {
                final long wordAddress = streamPosition / width;
                if (wordAddress < 0 || wordAddress >= depth) {
                    throw new IllegalArgumentException(String.format(Locale.ROOT,
                            "字节流超出内存范围：字地址 0x%s（地址位宽 %d，深度 %d）",
                            Long.toHexString(wordAddress), addressWidth, depth));
                }
                final int offset = (int) (streamPosition % width);
                final int bitIndex = little ? offset : width - 1 - offset;
                final long old = words.getOrDefault(wordAddress, 0L);
                final long bitMask = 1L << bitIndex;
                words.put(wordAddress, set ? (old | bitMask) : (old & ~bitMask));
            }

            void commit(List<Entry> target) {
                for (final Map.Entry<Long, Long> entry : words.entrySet()) {
                    target.add(new Entry(entry.getKey(), entry.getValue() & mask));
                }
            }
        }
    }

    private static byte[] digitsToBytes(String digits) {
        if (digits.isEmpty()) {
            return new byte[0];
        }
        final int byteCount = (digits.length() + 1) / 2;
        final byte[] bytes = new byte[byteCount];
        for (int i = 0; i < byteCount; i++) {
            final int hi = Character.digit(digits.charAt(i * 2), 16);
            final int lo = i * 2 + 1 < digits.length()
                    ? Character.digit(digits.charAt(i * 2 + 1), 16) : 0;
            bytes[i] = (byte) ((hi << 4) | lo);
        }
        return bytes;
    }

    private static String stripComment(String line) {
        final int hash = line.indexOf('#');
        return hash >= 0 ? line.substring(0, hash) : line;
    }

    private static long parseHexToken(String token, int lineNo, String what) {
        String t = token == null ? "" : token.trim();
        if (t.startsWith("0x") || t.startsWith("0X")) {
            t = t.substring(2);
        }
        if (t.isEmpty()) {
            throw lineNo < 0 ? new IllegalArgumentException(what + "不能为空")
                    : error(lineNo, what + "不能为空");
        }
        for (int i = 0; i < t.length(); i++) {
            if (Character.digit(t.charAt(i), 16) < 0) {
                final String message = "非法" + what + "字符 '" + t.charAt(i) + "': " + token;
                throw lineNo < 0 ? new IllegalArgumentException(message)
                        : error(lineNo, message);
            }
        }
        try {
            return Long.parseUnsignedLong(t, 16);
        } catch (NumberFormatException e) {
            final String message = what + "溢出: " + token;
            throw lineNo < 0 ? new IllegalArgumentException(message)
                    : error(lineNo, message);
        }
    }

    private static IllegalArgumentException error(int lineNo, String message) {
        return new IllegalArgumentException("第 " + lineNo + " 行: " + message);
    }

    // ---------------------------------------------------------------------------------------
    // Export
    // ---------------------------------------------------------------------------------------

    private String exportV2Raw() {
        final StringBuilder out = new StringBuilder("v2.0 raw\n");
        final int digits = dataDigits();
        for (long address = 0; address < depth; address++) {
            if (address > 0) {
                if (address % 16 == 0) {
                    out.append('\n');
                } else {
                    out.append(' ');
                }
            }
            out.append(paddingHex(store.read(address) & dataMask, digits));
        }
        out.append('\n');
        return out.toString();
    }

    private String exportV3WordsAddressed() {
        final StringBuilder out = new StringBuilder("v3.0 hex words addressed\n");
        final int valueDigits = dataDigits();
        final int addressDigits = addressDigits();
        final int perLine = 16;
        long runStart = -1;
        int runCount = 0;
        for (long address = 0; address <= depth; address++) {
            final boolean nonZero = address < depth && (store.read(address) & dataMask) != 0L;
            if (nonZero) {
                if (runStart < 0) {
                    runStart = address;
                    runCount = 0;
                }
                if (runCount == 0) {
                    out.append(paddingHex(runStart, addressDigits)).append(':');
                }
                out.append(' ').append(paddingHex(store.read(address) & dataMask, valueDigits));
                runCount++;
                if (runCount == perLine) {
                    out.append('\n');
                    runStart = -1;
                    runCount = 0;
                }
            } else if (runStart >= 0) {
                out.append('\n');
                runStart = -1;
                runCount = 0;
            }
        }
        if (out.charAt(out.length() - 1) != '\n') {
            out.append('\n');
        }
        return out.toString();
    }

    private String exportV3BytesAddressed(boolean little) {
        if (dataWidth % 8 != 0) {
            throw new IllegalArgumentException(
                    "字节导出要求数据位宽为 8 的倍数，当前为 " + dataWidth);
        }
        final int bytesPerWord = dataWidth / 8;
        final int byteDigits = 2;
        final int addressDigits = paddingDigits(Math.max(1,
                addressWidth + bytesPerWord));
        final StringBuilder out = new StringBuilder();
        out.append(little
                ? "v3.0 hex bytes addressed little-endian\n"
                : "v3.0 hex bytes addressed big-endian\n");
        boolean any = false;
        for (long address = 0; address < depth; address++) {
            final long value = store.read(address) & dataMask;
            if (value == 0L) {
                continue;
            }
            any = true;
            final long byteAddress = address * (long) bytesPerWord;
            out.append(paddingHex(byteAddress, addressDigits)).append(':');
            for (int i = 0; i < bytesPerWord; i++) {
                final int shift = little ? i * 8 : dataWidth - 8 * (i + 1);
                final int b = (int) ((value >>> shift) & 0xFFL);
                out.append(' ').append(paddingHex(b, byteDigits));
            }
            out.append('\n');
        }
        if (!any) {
            out.append('\n');
        }
        return out.toString();
    }

    private static String paddingHex(long value, int digits) {
        final String hex = Long.toHexString(value).toUpperCase(Locale.ROOT);
        if (hex.length() >= digits) {
            return hex;
        }
        final StringBuilder out = new StringBuilder(digits);
        for (int i = hex.length(); i < digits; i++) {
            out.append('0');
        }
        out.append(hex);
        return out.toString();
    }

    private static int paddingDigits(int width) {
        return Math.max(1, (width + 3) / 4);
    }

    // ---------------------------------------------------------------------------------------
    // Validation helpers
    // ---------------------------------------------------------------------------------------

    private static int validateAddressWidth(int width) {
        if (width < MIN_ADDRESS_WIDTH || width > MAX_ADDRESS_WIDTH) {
            throw new IllegalArgumentException(
                    "地址位宽必须在 " + MIN_ADDRESS_WIDTH + " 到 " + MAX_ADDRESS_WIDTH
                            + " 之间: " + width);
        }
        return width;
    }

    private static int validateDataWidth(int width) {
        if (width < 1 || width > MAX_DATA_WIDTH) {
            throw new IllegalArgumentException(
                    "数据位宽必须在 1 到 " + MAX_DATA_WIDTH + " 之间: " + width);
        }
        return width;
    }

    private void validateAddress(long address) {
        if (address < 0 || address >= depth) {
            throw new IllegalArgumentException(String.format(Locale.ROOT,
                    "地址 0x%s 超出范围 0..0x%s（地址位宽 %d）",
                    Long.toHexString(address), Long.toHexString(depth - 1), addressWidth));
        }
    }

    private void validateValue(long value) {
        if (dataWidth < 64 && (value < 0 || (value & ~dataMask) != 0L)) {
            throw new IllegalArgumentException(String.format(Locale.ROOT,
                    "数据 0x%s 超出 %d 位范围（最大值 0x%s）",
                    Long.toHexString(value), dataWidth, Long.toHexString(dataMask)));
        }
    }

    private static long mask(int width) {
        return width == 64 ? -1L : (1L << width) - 1L;
    }
}
