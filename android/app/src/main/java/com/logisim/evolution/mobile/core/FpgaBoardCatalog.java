package com.logisim.evolution.mobile.core;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.stream.Stream;

/**
 * Collection of parsed FPGA boards loaded from upstream board XML resources.
 *
 * <p>Android callers can implement {@link AssetSource} on top of
 * {@code AssetManager}: {@code open(path)} returns {@code assets.open(path)}
 * and {@code list(directory)} returns {@code assets.list(directory)}. The
 * bundled resources are stored as {@code assets/boards/*.xml}; the companion
 * {@code assets/board-catalog.json} is a static reference generated from the
 * same upstream files.
 *
 * <p>Every XML file in the board directory is actually parsed through
 * {@link FpgaBoard#parse(InputStream, String, String)}; the board id is the
 * file stem (matching {@code shared/board-catalog.json}). Missing directories,
 * empty directories, duplicate board ids and malformed XML are reported as
 * explicit {@link FpgaBoard.FpgaParseException}s naming the failing resource.
 */
public final class FpgaBoardCatalog {

    /** Minimal file access abstraction that works for Android assets and the filesystem. */
    public interface AssetSource {
        InputStream open(String path) throws IOException;

        List<String> list(String directory) throws IOException;
    }

    private final List<FpgaBoard> boards;
    private final Map<String, FpgaBoard> byId;

    private FpgaBoardCatalog(List<FpgaBoard> boards) {
        final var sorted = new ArrayList<>(boards);
        sorted.sort(Comparator.comparing(FpgaBoard::id));
        final var map = new LinkedHashMap<String, FpgaBoard>();
        for (final var board : sorted) {
            if (map.put(board.id(), board) != null) {
                throw new IllegalArgumentException("duplicate board id: " + board.id());
            }
        }
        this.boards = Collections.unmodifiableList(sorted);
        this.byId = Collections.unmodifiableMap(map);
    }

    /** Wraps already parsed boards. */
    public static FpgaBoardCatalog of(List<FpgaBoard> boards) {
        Objects.requireNonNull(boards, "boards");
        return new FpgaBoardCatalog(boards);
    }

    /** Loads every {@code *.xml} board file in a directory. */
    public static FpgaBoardCatalog loadFromDirectory(Path boardDirectory)
            throws IOException, FpgaBoard.FpgaParseException {
        Objects.requireNonNull(boardDirectory, "boardDirectory");
        if (!Files.isDirectory(boardDirectory)) {
            throw new FpgaBoard.FpgaParseException(boardDirectory.toString(),
                    "board directory does not exist or is not a directory");
        }
        final var files = new ArrayList<Path>();
        try (Stream<Path> stream = Files.list(boardDirectory)) {
            stream.filter(Files::isRegularFile)
                    .filter(path -> path.getFileName().toString().toLowerCase(java.util.Locale.ROOT)
                            .endsWith(".xml"))
                    .sorted()
                    .forEach(files::add);
        }
        if (files.isEmpty()) {
            throw new FpgaBoard.FpgaParseException(boardDirectory.toString(),
                    "no board XML files found");
        }
        final var boards = new ArrayList<FpgaBoard>();
        for (final var file : files) {
            boards.add(FpgaBoard.parseFile(file));
        }
        return ofUnique(boards);
    }

    /** Loads all board XML files from an asset-like source. */
    public static FpgaBoardCatalog loadFromAssets(AssetSource source, String boardDirectory)
            throws IOException, FpgaBoard.FpgaParseException {
        Objects.requireNonNull(source, "source");
        final String directory = boardDirectory == null || boardDirectory.isBlank()
                ? "boards" : boardDirectory;
        final List<String> names = source.list(directory);
        if (names == null || names.isEmpty()) {
            throw new FpgaBoard.FpgaParseException(directory,
                    "no board XML assets found in directory");
        }
        final var xmlNames = new ArrayList<String>();
        for (final var name : names) {
            if (name != null && name.toLowerCase(java.util.Locale.ROOT).endsWith(".xml")) {
                xmlNames.add(name);
            }
        }
        Collections.sort(xmlNames);
        if (xmlNames.isEmpty()) {
            throw new FpgaBoard.FpgaParseException(directory, "no board XML assets found");
        }
        final var boards = new ArrayList<FpgaBoard>();
        for (final var fileName : xmlNames) {
            final String path = directory + "/" + fileName;
            try (InputStream input = source.open(path)) {
                if (input == null) {
                    throw new FpgaBoard.FpgaParseException(path, "asset could not be opened");
                }
                final String boardId = fileName.substring(0, fileName.length() - 4);
                boards.add(FpgaBoard.parse(input, path, boardId));
            }
        }
        return ofUnique(boards);
    }

    /** Loads boards from an in-memory map of file name to XML text. */
    public static FpgaBoardCatalog loadFromXmlStrings(Map<String, String> files)
            throws FpgaBoard.FpgaParseException {
        Objects.requireNonNull(files, "files");
        if (files.isEmpty()) {
            throw new FpgaBoard.FpgaParseException("", "no board XML entries supplied");
        }
        final var boards = new ArrayList<FpgaBoard>();
        for (final var entry : files.entrySet()) {
            final String fileName = entry.getKey();
            String boardId = fileName;
            final int slash = Math.max(boardId.lastIndexOf('/'), boardId.lastIndexOf('\\'));
            if (slash >= 0) {
                boardId = boardId.substring(slash + 1);
            }
            if (boardId.toLowerCase(java.util.Locale.ROOT).endsWith(".xml")) {
                boardId = boardId.substring(0, boardId.length() - 4);
            }
            boards.add(FpgaBoard.parseXml(entry.getValue(), fileName, boardId));
        }
        return ofUnique(boards);
    }

    private static FpgaBoardCatalog ofUnique(List<FpgaBoard> boards)
            throws FpgaBoard.FpgaParseException {
        final var seen = new LinkedHashMap<String, FpgaBoard>();
        for (final var board : boards) {
            if (seen.containsKey(board.id())) {
                throw new FpgaBoard.FpgaParseException(board.sourceName(),
                        "duplicate board id '" + board.id() + "'");
            }
            seen.put(board.id(), board);
        }
        return new FpgaBoardCatalog(boards);
    }

    public List<FpgaBoard> boards() {
        return boards;
    }

    public int size() {
        return boards.size();
    }

    /** Finds a board by id (case-insensitive); returns {@code null} when absent. */
    public FpgaBoard board(String id) {
        if (id == null) {
            return null;
        }
        final var direct = byId.get(id);
        if (direct != null) {
            return direct;
        }
        for (final var board : boards) {
            if (board.id().equalsIgnoreCase(id) || board.name().equalsIgnoreCase(id)) {
                return board;
            }
        }
        return null;
    }

    public FpgaBoard require(String id) {
        final FpgaBoard board = board(id);
        if (board == null) {
            throw new IllegalArgumentException("unknown FPGA board: " + id);
        }
        return board;
    }

    @Override
    public String toString() {
        return "FpgaBoardCatalog{boards=" + boards.size() + "}";
    }
}
