package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * Deterministic validation policy for custom library descriptors.
 *
 * <p>Custom libraries are declared and preserved as data only. Loading JARs or
 * executable/class files is disallowed by default. A library manifest is a JSON
 * object with required fields {@code id}, {@code name}, {@code version} and
 * {@code entries}, where every entry is a safe relative path with an allowlisted
 * data extension.
 */
public final class CustomLibraryPolicy {

    /** JAR/bytecode loading is never enabled by this policy. */
    public static final boolean JAR_LOADING_ALLOWED_BY_DEFAULT = false;
    public static final int MAX_ENTRIES = 256;
    public static final int MAX_PATH_LENGTH = 200;
    public static final int MAX_NAME_LENGTH = 100;
    public static final int MAX_ID_LENGTH = 64;
    public static final int MAX_VERSION_LENGTH = 32;
    public static final int MAX_DESCRIPTOR_BYTES = 1024 * 1024;

    private static final Pattern SAFE_ID = Pattern.compile("[a-z][a-z0-9._-]{1,63}");
    private static final Pattern SAFE_VERSION = Pattern.compile("[0-9]+(\\.[0-9]+){0,3}");
    private static final Pattern ENTRY_SEGMENT = Pattern.compile("[A-Za-z0-9._-]+");
    private static final Pattern SAFE_EXTENSION = Pattern.compile("\\.[a-z0-9]+");

    /** Extensions accepted as declarative library data. */
    public static final List<String> ALLOWED_EXTENSIONS = Collections.unmodifiableList(
            Arrays.asList(".circ", ".json", ".xml", ".txt", ".md", ".csv",
                    ".png", ".svg", ".vhd", ".vhdl", ".v", ".sv", ".hex"));

    /** Explicitly rejected binary/executable/archive extensions. */
    public static final List<String> REJECTED_EXTENSIONS = Collections.unmodifiableList(
            Arrays.asList(".jar", ".class", ".dex", ".apk", ".so", ".dll", ".dylib",
                    ".jnilib", ".exe", ".bat", ".cmd", ".com", ".msi", ".ps1", ".sh",
                    ".app", ".war", ".ear", ".zip", ".py", ".rb"));

    /** Parsed or caller-built manifest descriptor. */
    public static final class Manifest {
        public final String id;
        public final String name;
        public final String version;
        public final List<String> entries;

        public Manifest(String id, String name, String version, List<String> entries) {
            this.id = id;
            this.name = name;
            this.version = version;
            this.entries = entries == null
                    ? Collections.<String>emptyList()
                    : Collections.unmodifiableList(new ArrayList<>(entries));
        }
    }

    /** Deterministic validation result with error/warning messages. */
    public static final class ValidationResult {
        public final boolean valid;
        public final List<String> errors;
        public final List<String> warnings;

        ValidationResult(boolean valid, List<String> errors, List<String> warnings) {
            this.valid = valid;
            this.errors = Collections.unmodifiableList(new ArrayList<>(errors));
            this.warnings = Collections.unmodifiableList(new ArrayList<>(warnings));
        }

        public boolean isValid() {
            return valid;
        }

        public String summary() {
            if (errors.isEmpty()) {
                return warnings.isEmpty() ? "OK" : "OK; " + join(warnings, " | ");
            }
            return join(errors, " | ");
        }
    }

    private static final class ParseException extends Exception {
        ParseException(String message) {
            super(message);
        }
    }

    private CustomLibraryPolicy() {
    }

    /** Validates a structured manifest descriptor. */
    public static ValidationResult validate(Manifest manifest) {
        final List<String> errors = new ArrayList<>();
        final List<String> warnings = new ArrayList<>();
        if (manifest == null) {
            errors.add("manifest is required");
            return new ValidationResult(false, errors, warnings);
        }
        validateId(manifest.id, errors);
        validateName(manifest.name, errors);
        validateVersion(manifest.version, errors);
        if (manifest.entries == null || manifest.entries.isEmpty()) {
            errors.add("entries must be a non-empty array of relative data file paths");
        } else {
            if (manifest.entries.size() > MAX_ENTRIES) {
                errors.add("entries exceeds limit of " + MAX_ENTRIES);
            }
            final Set<String> seen = new LinkedHashSet<>();
            for (int i = 0; i < manifest.entries.size(); i++) {
                final String entry = manifest.entries.get(i);
                final String pathError = entryPathError(entry);
                if (pathError != null) {
                    errors.add("entries[" + i + "]: " + pathError);
                } else if (!seen.add(entry)) {
                    errors.add("entries[" + i + "]: duplicate entry '" + entry + "'");
                }
            }
        }
        return new ValidationResult(errors.isEmpty(), errors, warnings);
    }

    /**
     * Parses a JSON manifest and validates required fields. Rejects malformed
     * JSON, unknown types, path traversal and disallowed entry extensions.
     */
    public static ValidationResult validateManifestJson(String json) {
        final List<String> errors = new ArrayList<>();
        final List<String> warnings = new ArrayList<>();
        if (json == null) {
            errors.add("manifest JSON is required");
            return new ValidationResult(false, errors, warnings);
        }
        if (json.length() > MAX_DESCRIPTOR_BYTES) {
            errors.add("manifest JSON exceeds " + MAX_DESCRIPTOR_BYTES + " characters");
            return new ValidationResult(false, errors, warnings);
        }
        final Object parsed;
        try {
            parsed = new JsonReader(json).readDocument();
        } catch (ParseException error) {
            errors.add("invalid JSON: " + error.getMessage());
            return new ValidationResult(false, errors, warnings);
        }
        if (!(parsed instanceof Map)) {
            errors.add("manifest root must be a JSON object");
            return new ValidationResult(false, errors, warnings);
        }
        @SuppressWarnings("unchecked")
        final Map<String, Object> root = (Map<String, Object>) parsed;
        if (root.containsKey("schemaVersion")) {
            final Object schemaVersion = root.get("schemaVersion");
            if (!(schemaVersion instanceof Number)) {
                errors.add("schemaVersion must be the number 1");
            } else if (((Number) schemaVersion).doubleValue() != 1.0) {
                errors.add("schemaVersion must be 1");
            }
        }
        final String id = requireString(root, "id", errors);
        final String name = requireString(root, "name", errors);
        final String version = requireString(root, "version", errors);
        final List<String> entries = new ArrayList<>();
        final Object rawEntries = root.get("entries");
        if (rawEntries == null) {
            errors.add("entries is required");
        } else if (!(rawEntries instanceof List)) {
            errors.add("entries must be an array of strings");
        } else {
            @SuppressWarnings("unchecked")
            final List<Object> list = (List<Object>) rawEntries;
            if (list.size() > MAX_ENTRIES) {
                errors.add("entries exceeds limit of " + MAX_ENTRIES);
            }
            for (int i = 0; i < list.size() && i < MAX_ENTRIES + 1; i++) {
                final Object item = list.get(i);
                if (!(item instanceof String)) {
                    errors.add("entries[" + i + "]: must be a string");
                } else {
                    entries.add((String) item);
                }
            }
        }
        final Manifest manifest = new Manifest(id, name, version, entries);
        final ValidationResult structural = validate(manifest);
        final List<String> combinedErrors = new ArrayList<>(errors);
        combinedErrors.addAll(structural.errors);
        final List<String> combinedWarnings = new ArrayList<>(warnings);
        combinedWarnings.addAll(structural.warnings);
        return new ValidationResult(combinedErrors.isEmpty(), combinedErrors, combinedWarnings);
    }

    private static String requireString(Map<String, Object> root, String key,
            List<String> errors) {
        final Object value = root.get(key);
        if (value == null) {
            errors.add(key + " is required");
            return "";
        }
        if (!(value instanceof String)) {
            errors.add(key + " must be a string");
            return "";
        }
        return (String) value;
    }

    private static void validateId(String id, List<String> errors) {
        if (id == null || id.isEmpty()) {
            errors.add("id is required");
            return;
        }
        if (id.length() > MAX_ID_LENGTH || !SAFE_ID.matcher(id).matches() || id.contains("..")) {
            errors.add("id must match [a-z][a-z0-9._-]{1,63} without path traversal");
        }
    }

    private static void validateName(String name, List<String> errors) {
        if (name == null || name.trim().isEmpty()) {
            errors.add("name is required");
            return;
        }
        if (name.length() > MAX_NAME_LENGTH) {
            errors.add("name exceeds " + MAX_NAME_LENGTH + " characters");
        }
        for (int i = 0; i < name.length(); i++) {
            final char ch = name.charAt(i);
            if (ch < 0x20 || ch == 0x7F || ch == '/' || ch == '\\') {
                errors.add("name contains control characters or path separators");
                break;
            }
        }
    }

    private static void validateVersion(String version, List<String> errors) {
        if (version == null || version.isEmpty()) {
            errors.add("version is required");
            return;
        }
        if (version.length() > MAX_VERSION_LENGTH || !SAFE_VERSION.matcher(version).matches()) {
            errors.add("version must match numeric dotted form such as 1.0.0");
        }
    }

    /** Returns an error message for an invalid entry path, or null when valid. */
    public static String entryPathError(String entry) {
        if (entry == null || entry.isEmpty()) {
            return "entry path is empty";
        }
        if (entry.length() > MAX_PATH_LENGTH) {
            return "entry path exceeds " + MAX_PATH_LENGTH + " characters";
        }
        if (entry.startsWith("/") || entry.startsWith("\\")) {
            return "entry path must be relative";
        }
        if (entry.indexOf('\\') >= 0) {
            return "entry path must use forward slashes";
        }
        if (entry.indexOf(':') >= 0) {
            return "entry path must not contain a drive or scheme prefix";
        }
        for (int i = 0; i < entry.length(); i++) {
            final char ch = entry.charAt(i);
            if (ch < 0x20 || ch == 0x7F) {
                return "entry path contains control characters";
            }
        }
        final String[] segments = entry.split("/", -1);
        for (String segment : segments) {
            if (segment.isEmpty()) {
                return "entry path contains an empty segment";
            }
            if (".".equals(segment) || "..".equals(segment)) {
                return "entry path contains path traversal";
            }
            if (!ENTRY_SEGMENT.matcher(segment).matches()) {
                return "entry path contains unsafe characters";
            }
        }
        final String lower = entry.toLowerCase(Locale.ROOT);
        for (String rejected : REJECTED_EXTENSIONS) {
            if (lower.endsWith(rejected)) {
                return "executable/JAR/binary entries are rejected (" + rejected + ")";
            }
        }
        final int slash = lower.lastIndexOf('/');
        final String fileName = slash >= 0 ? lower.substring(slash + 1) : lower;
        final int dot = fileName.lastIndexOf('.');
        if (dot <= 0) {
            return "entry has no file extension";
        }
        final String extension = fileName.substring(dot);
        if (!SAFE_EXTENSION.matcher(extension).matches()
                || !ALLOWED_EXTENSIONS.contains(extension)) {
            return "entry extension is not in the data allowlist";
        }
        return null;
    }

    public static boolean isAllowedEntryPath(String entry) {
        return entryPathError(entry) == null;
    }

    public static boolean isRejectedBinaryName(String path) {
        if (path == null) {
            return false;
        }
        final String lower = path.toLowerCase(Locale.ROOT);
        for (String rejected : REJECTED_EXTENSIONS) {
            if (lower.endsWith(rejected)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Validates an entry path and its leading bytes for binary magic numbers
     * (ZIP/JAR, Java class, ELF, PE, Mach-O).
     */
    public static ValidationResult validateEntryBytes(String entryPath, byte[] prefix) {
        final List<String> errors = new ArrayList<>();
        final List<String> warnings = new ArrayList<>();
        final String pathError = entryPathError(entryPath);
        if (pathError != null) {
            errors.add(pathError);
        }
        if (hasRejectedBinarySignature(prefix)) {
            errors.add("entry content looks like an executable/JAR/class binary");
        }
        return new ValidationResult(errors.isEmpty(), errors, warnings);
    }

    public static boolean hasRejectedBinarySignature(byte[] prefix) {
        if (prefix == null || prefix.length < 2) {
            return false;
        }
        final int b0 = prefix[0] & 0xFF;
        final int b1 = prefix[1] & 0xFF;
        // ZIP/JAR: PK\x03\x04 or PK\x05\x06
        if (b0 == 0x50 && b1 == 0x4B && prefix.length >= 4
                && ((prefix[2] == 0x03 && prefix[3] == 0x04)
                || (prefix[2] == 0x05 && prefix[3] == 0x06))) {
            return true;
        }
        // Java class: CA FE BA BE
        if (b0 == 0xCA && b1 == 0xFE && prefix.length >= 4
                && (prefix[2] & 0xFF) == 0xBA && (prefix[3] & 0xFF) == 0xBE) {
            return true;
        }
        // ELF: 7F 45 4C 46
        if (b0 == 0x7F && b1 == 0x45 && prefix.length >= 4
                && prefix[2] == 0x4C && prefix[3] == 0x46) {
            return true;
        }
        // PE/COFF: 4D 5A (MZ)
        if (b0 == 0x4D && b1 == 0x5A) {
            return true;
        }
        // Mach-O 32/64: FE ED FA CE / FE ED FA CF / CF FA ED FE
        if (prefix.length >= 4) {
            final int b2 = prefix[2] & 0xFF;
            final int b3 = prefix[3] & 0xFF;
            if (b0 == 0xFE && b1 == 0xED && b2 == 0xFA && (b3 == 0xCE || b3 == 0xCF)) {
                return true;
            }
            if (b0 == 0xCF && b1 == 0xFA && b2 == 0xED && b3 == 0xFE) {
                return true;
            }
        }
        return false;
    }

    public static boolean isJarLoadingAllowed() {
        return JAR_LOADING_ALLOWED_BY_DEFAULT;
    }

    public static String describePolicy() {
        return "自定义库沙箱策略：\n"
                + "1. 默认禁止加载外部 JAR/字节码，库仅作为数据声明、保存与校验。\n"
                + "2. 清单必须是 JSON 对象，包含 id/name/version/entries 字段。\n"
                + "3. 条目必须为安全相对路径，拒绝路径穿越、绝对路径与危险字符。\n"
                + "4. 仅允许数据扩展名白名单：" + join(ALLOWED_EXTENSIONS, ", ") + "。\n"
                + "5. 拒绝 JAR/可执行/二进制扩展名与二进制魔数（PK/CAFEBABE/ELF/MZ/Mach-O）。\n";
    }

    private static String join(List<String> items, String separator) {
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < items.size(); i++) {
            if (i > 0) {
                builder.append(separator);
            }
            builder.append(items.get(i));
        }
        return builder.toString();
    }

    /** Minimal strict JSON reader for manifest objects, arrays, strings and numbers. */
    private static final class JsonReader {
        private final String text;
        private int index;

        JsonReader(String text) {
            this.text = text;
        }

        Object readDocument() throws ParseException {
            skipWhitespace();
            final Object value = readValue();
            skipWhitespace();
            if (index != text.length()) {
                throw new ParseException("trailing characters at position " + index);
            }
            return value;
        }

        private Object readValue() throws ParseException {
            skipWhitespace();
            if (index >= text.length()) {
                throw new ParseException("unexpected end of input");
            }
            final char ch = text.charAt(index);
            if (ch == '{') {
                return readObject();
            }
            if (ch == '[') {
                return readArray();
            }
            if (ch == '"') {
                return readString();
            }
            if (ch == 't' && text.startsWith("true", index)) {
                index += 4;
                return Boolean.TRUE;
            }
            if (ch == 'f' && text.startsWith("false", index)) {
                index += 5;
                return Boolean.FALSE;
            }
            if (ch == 'n' && text.startsWith("null", index)) {
                index += 4;
                return null;
            }
            if (ch == '-' || (ch >= '0' && ch <= '9')) {
                return readNumber();
            }
            throw new ParseException("unexpected character '" + ch + "' at position " + index);
        }

        private Map<String, Object> readObject() throws ParseException {
            final Map<String, Object> map = new LinkedHashMap<>();
            index++;
            skipWhitespace();
            if (index < text.length() && text.charAt(index) == '}') {
                index++;
                return map;
            }
            while (true) {
                skipWhitespace();
                if (index >= text.length() || text.charAt(index) != '"') {
                    throw new ParseException("expected string key at position " + index);
                }
                final String key = readString();
                if (map.containsKey(key)) {
                    throw new ParseException("duplicate key '" + key + "'");
                }
                skipWhitespace();
                if (index >= text.length() || text.charAt(index) != ':') {
                    throw new ParseException("expected ':' at position " + index);
                }
                index++;
                map.put(key, readValue());
                skipWhitespace();
                if (index >= text.length()) {
                    throw new ParseException("unterminated object");
                }
                final char sep = text.charAt(index);
                if (sep == ',') {
                    index++;
                    continue;
                }
                if (sep == '}') {
                    index++;
                    return map;
                }
                throw new ParseException("expected ',' or '}' at position " + index);
            }
        }

        private List<Object> readArray() throws ParseException {
            final List<Object> list = new ArrayList<>();
            index++;
            skipWhitespace();
            if (index < text.length() && text.charAt(index) == ']') {
                index++;
                return list;
            }
            while (true) {
                list.add(readValue());
                skipWhitespace();
                if (index >= text.length()) {
                    throw new ParseException("unterminated array");
                }
                final char sep = text.charAt(index);
                if (sep == ',') {
                    index++;
                    continue;
                }
                if (sep == ']') {
                    index++;
                    return list;
                }
                throw new ParseException("expected ',' or ']' at position " + index);
            }
        }

        private String readString() throws ParseException {
            index++;
            final StringBuilder builder = new StringBuilder();
            while (index < text.length()) {
                final char ch = text.charAt(index++);
                if (ch == '"') {
                    return builder.toString();
                }
                if (ch == '\\') {
                    if (index >= text.length()) {
                        throw new ParseException("unterminated escape sequence");
                    }
                    final char esc = text.charAt(index++);
                    switch (esc) {
                        case '"':
                        case '\\':
                        case '/':
                            builder.append(esc);
                            break;
                        case 'b':
                            builder.append('\b');
                            break;
                        case 'f':
                            builder.append('\f');
                            break;
                        case 'n':
                            builder.append('\n');
                            break;
                        case 'r':
                            builder.append('\r');
                            break;
                        case 't':
                            builder.append('\t');
                            break;
                        case 'u':
                            if (index + 4 > text.length()) {
                                throw new ParseException("invalid unicode escape");
                            }
                            final String hex = text.substring(index, index + 4);
                            try {
                                builder.append((char) Integer.parseInt(hex, 16));
                            } catch (NumberFormatException error) {
                                throw new ParseException("invalid unicode escape");
                            }
                            index += 4;
                            break;
                        default:
                            throw new ParseException("invalid escape '\\" + esc + "'");
                    }
                } else if (ch < 0x20) {
                    throw new ParseException("control character in string");
                } else {
                    builder.append(ch);
                }
            }
            throw new ParseException("unterminated string");
        }

        private Number readNumber() throws ParseException {
            final int start = index;
            if (text.charAt(index) == '-') {
                index++;
            }
            while (index < text.length()
                    && ((text.charAt(index) >= '0' && text.charAt(index) <= '9')
                    || text.charAt(index) == '.' || text.charAt(index) == 'e'
                    || text.charAt(index) == 'E' || text.charAt(index) == '+'
                    || text.charAt(index) == '-')) {
                index++;
            }
            final String token = text.substring(start, index);
            try {
                if (token.indexOf('.') >= 0 || token.indexOf('e') >= 0 || token.indexOf('E') >= 0) {
                    return Double.valueOf(token);
                }
                return Long.valueOf(token);
            } catch (NumberFormatException error) {
                throw new ParseException("invalid number '" + token + "'");
            }
        }

        private void skipWhitespace() {
            while (index < text.length()) {
                final char ch = text.charAt(index);
                if (ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t') {
                    index++;
                } else {
                    break;
                }
            }
        }
    }
}
