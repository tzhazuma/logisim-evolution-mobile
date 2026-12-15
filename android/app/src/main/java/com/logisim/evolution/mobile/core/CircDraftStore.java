package com.logisim.evolution.mobile.core;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.UnsupportedEncodingException;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Objects;

/**
 * Crash-safe draft storage for {@code .circ} workspaces.
 *
 * <p>The draft lives in a single application-private file. Its payload is the
 * project serialised with {@link CircXmlWriter}; metadata (circuit name,
 * timestamp, source URI and label) is stored as URL-encoded header fields, so
 * loading never deserialises arbitrary Java classes. Writes go to a temporary
 * file in the same directory, are flushed to disk and then atomically moved
 * over the previous draft, so a crash or an exception cannot leave a partial
 * draft behind.
 *
 * <p>Malformed headers and unparsable XML are reported as
 * {@link LoadResult.Status#CORRUPT} instead of throwing, allowing the caller
 * to explain the problem and ignore the draft without touching any external
 * {@code .circ} file.
 */
public final class CircDraftStore {

    /** Metadata and parsed project recovered from a valid draft. */
    public static final class Draft {
        private final String circuitName;
        private final String sourceUri;
        private final String sourceLabel;
        private final long timestamp;
        private final String xml;
        private final CircProject project;

        Draft(String circuitName, String sourceUri, String sourceLabel,
                long timestamp, String xml, CircProject project) {
            this.circuitName = circuitName == null ? "" : circuitName;
            this.sourceUri = sourceUri == null ? "" : sourceUri;
            this.sourceLabel = sourceLabel == null ? "" : sourceLabel;
            this.timestamp = timestamp;
            this.xml = xml;
            this.project = Objects.requireNonNull(project, "project");
        }

        public String circuitName() {
            return circuitName;
        }

        public String sourceUri() {
            return sourceUri;
        }

        public String sourceLabel() {
            return sourceLabel;
        }

        public long timestamp() {
            return timestamp;
        }

        public String xml() {
            return xml;
        }

        public CircProject project() {
            return project;
        }
    }

    /** Result of reading the draft slot. */
    public static final class LoadResult {
        public enum Status { NONE, VALID, CORRUPT }

        private final Status status;
        private final Draft draft;
        private final String message;

        private LoadResult(Status status, Draft draft, String message) {
            this.status = status;
            this.draft = draft;
            this.message = message == null ? "" : message;
        }

        static LoadResult none() {
            return new LoadResult(Status.NONE, null, "");
        }

        static LoadResult valid(Draft draft) {
            return new LoadResult(Status.VALID, draft, "");
        }

        static LoadResult corrupt(String message) {
            return new LoadResult(Status.CORRUPT, null, message);
        }

        public Status status() {
            return status;
        }

        public Draft draft() {
            return draft;
        }

        public String message() {
            return message;
        }
    }

    private static final String HEADER = "circ-draft-v1";
    private static final String FILE_NAME = "circ_draft.dat";
    private static final String TEMP_PREFIX = "circ_draft-";
    private static final String TEMP_SUFFIX = ".tmp";
    private static final long MAX_DRAFT_BYTES = 64L * 1024 * 1024;
    private static final int MAX_FIELD_LENGTH = 4096;

    private final File directory;
    private final File draftFile;
    private final Object lock = new Object();

    public CircDraftStore(File directory) {
        this.directory = Objects.requireNonNull(directory, "directory");
        this.draftFile = new File(directory, FILE_NAME);
    }

    public File draftFile() {
        return draftFile;
    }

    /**
     * Atomically replaces the draft with the serialised project and metadata.
     * Returns {@code false} on any serialisation or storage failure while
     * leaving the previous draft untouched.
     */
    public boolean save(CircProject project, String circuitName, String sourceUri,
            String sourceLabel, long timestamp) {
        if (project == null) {
            return false;
        }
        final String payload;
        try {
            final String xml = CircXmlWriter.write(project);
            payload = HEADER + "\n"
                    + Math.max(0L, timestamp) + "\t"
                    + encodeField(circuitName) + "\t"
                    + encodeField(sourceUri) + "\t"
                    + encodeField(sourceLabel) + "\n"
                    + xml;
        } catch (RuntimeException error) {
            return false;
        }
        final byte[] bytes = payload.getBytes(StandardCharsets.UTF_8);
        synchronized (lock) {
            File temp = null;
            try {
                if (!directory.isDirectory() && !directory.mkdirs()) {
                    return false;
                }
                cleanStaleTemps();
                temp = File.createTempFile(TEMP_PREFIX, TEMP_SUFFIX, directory);
                try (FileOutputStream output = new FileOutputStream(temp)) {
                    output.write(bytes);
                    output.flush();
                    output.getFD().sync();
                }
                atomicReplace(temp, draftFile);
                temp = null;
                return true;
            } catch (IOException | RuntimeException error) {
                return false;
            } finally {
                if (temp != null && temp.exists()) {
                    // Best effort cleanup; the previous draft file is intact.
                    temp.delete();
                }
            }
        }
    }

    /** Reads and validates the draft. Never throws on malformed content. */
    public LoadResult load() {
        synchronized (lock) {
            cleanStaleTempsIfDirectory();
            if (!draftFile.isFile()) {
                return LoadResult.none();
            }
            if (draftFile.length() > MAX_DRAFT_BYTES) {
                return LoadResult.corrupt("草稿文件过大");
            }
            final String text;
            try {
                final byte[] data = readAll(draftFile);
                text = StandardCharsets.UTF_8.newDecoder()
                        .onMalformedInput(CodingErrorAction.REPORT)
                        .onUnmappableCharacter(CodingErrorAction.REPORT)
                        .decode(ByteBuffer.wrap(data))
                        .toString();
            } catch (CharacterCodingException error) {
                return LoadResult.corrupt("草稿不是有效的 UTF-8 文本");
            } catch (IOException error) {
                return LoadResult.corrupt("无法读取草稿：" + describe(error));
            }
            return parse(text);
        }
    }

    /** Removes the draft and any temporary files left by interrupted writes. */
    public void clear() {
        synchronized (lock) {
            if (draftFile.exists() && !draftFile.delete() && draftFile.exists()) {
                // Fall through: Files.deleteIfExists reports a more useful failure,
                // but callers have no recovery action beyond a later retry.
                try {
                    Files.deleteIfExists(draftFile.toPath());
                } catch (IOException ignored) {
                    // The next save or completion attempt will retry deletion.
                }
            }
            cleanStaleTempsIfDirectory();
        }
    }

    private static LoadResult parse(String text) {
        final int firstBreak = text.indexOf('\n');
        if (firstBreak <= 0) {
            return LoadResult.corrupt("草稿缺少文件头");
        }
        if (!HEADER.equals(text.substring(0, firstBreak))) {
            return LoadResult.corrupt("草稿头格式不受支持");
        }
        final int secondBreak = text.indexOf('\n', firstBreak + 1);
        if (secondBreak < 0) {
            return LoadResult.corrupt("草稿元数据不完整");
        }
        final String metaLine = text.substring(firstBreak + 1, secondBreak);
        final String[] fields = metaLine.split("\t", -1);
        if (fields.length != 4) {
            return LoadResult.corrupt("草稿元数据字段数量不正确");
        }
        final long timestamp;
        try {
            timestamp = Long.parseLong(fields[0]);
        } catch (NumberFormatException error) {
            return LoadResult.corrupt("草稿时间戳无效");
        }
        if (timestamp < 0) {
            return LoadResult.corrupt("草稿时间戳无效");
        }
        final String circuitName = decodeField(fields[1]);
        final String sourceUri = decodeField(fields[2]);
        final String sourceLabel = decodeField(fields[3]);
        if (circuitName == null || sourceUri == null || sourceLabel == null) {
            return LoadResult.corrupt("草稿元数据编码无效");
        }
        if (circuitName.length() > MAX_FIELD_LENGTH
                || sourceUri.length() > MAX_FIELD_LENGTH
                || sourceLabel.length() > MAX_FIELD_LENGTH) {
            return LoadResult.corrupt("草稿元数据过长");
        }
        final String xml = text.substring(secondBreak + 1);
        if (xml.trim().isEmpty()) {
            return LoadResult.corrupt("草稿不包含工程 XML");
        }
        final CircProject project;
        try {
            project = CircXmlReader.read(xml);
        } catch (IOException | RuntimeException error) {
            return LoadResult.corrupt("草稿 XML 无法解析：" + describe(error));
        }
        if (project == null || project.circuits().isEmpty()) {
            return LoadResult.corrupt("草稿不包含任何电路");
        }
        return LoadResult.valid(new Draft(circuitName, sourceUri, sourceLabel,
                timestamp, xml, project));
    }

    private static void atomicReplace(File temp, File target) throws IOException {
        try {
            Files.move(temp.toPath(), target.toPath(),
                    StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (AtomicMoveNotSupportedException error) {
            Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING);
        }
    }

    private void cleanStaleTemps() {
        final File[] files = directory.listFiles();
        if (files == null) {
            return;
        }
        for (File file : files) {
            final String name = file.getName();
            if (name.startsWith(TEMP_PREFIX) && name.endsWith(TEMP_SUFFIX)) {
                file.delete();
            }
        }
    }

    private void cleanStaleTempsIfDirectory() {
        if (directory.isDirectory()) {
            cleanStaleTemps();
        }
    }

    private static byte[] readAll(File file) throws IOException {
        try (InputStream input = new FileInputStream(file)) {
            final ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            final byte[] chunk = new byte[8192];
            long total = 0;
            int read;
            while ((read = input.read(chunk)) != -1) {
                total += read;
                if (total > MAX_DRAFT_BYTES) {
                    throw new IOException("草稿文件过大");
                }
                buffer.write(chunk, 0, read);
            }
            return buffer.toByteArray();
        }
    }

    private static String describe(Throwable error) {
        final String message = error == null ? null : error.getMessage();
        return message == null || message.isEmpty()
                ? (error == null ? "未知错误" : error.getClass().getSimpleName())
                : message;
    }

    private static String encodeField(String value) {
        if (value == null) {
            return "";
        }
        try {
            return URLEncoder.encode(value, "UTF-8");
        } catch (UnsupportedEncodingException error) {
            throw new IllegalStateException(error);
        }
    }

    private static String decodeField(String value) {
        try {
            return URLDecoder.decode(value == null ? "" : value, "UTF-8");
        } catch (UnsupportedEncodingException error) {
            throw new IllegalStateException(error);
        } catch (IllegalArgumentException error) {
            return null;
        }
    }
}
