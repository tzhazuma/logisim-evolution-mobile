package com.logisim.evolution.mobile.core;

import com.logisim.evolution.mobile.PreferencesStore;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * External tool path settings, validation and deterministic script generation.
 *
 * <p>Mobile apps cannot spawn arbitrary external executables or load JARs
 * directly. This service validates configured tool paths and prepares scripts
 * ({@code .ys} / {@code .tcl} / constraints placeholders) for export to a
 * desktop toolchain or a future controlled service. Nothing in this class
 * executes an external process or loads executable code.
 */
public final class ExternalToolService {

    /** External process execution is never performed by the mobile app. */
    public static final boolean EXTERNAL_EXECUTION_SUPPORTED = false;
    /** Loading external JARs is disallowed by default; libraries stay data. */
    public static final boolean JAR_LOADING_ALLOWED_BY_DEFAULT = false;

    public static final String DEFAULT_VIVADO_PART = "xc7a35tcpg236-1";
    public static final int MAX_PATH_LENGTH = 4096;

    private static final Pattern VERILOG_MODULE = Pattern.compile(
            "(?m)^\\s*module\\s+([A-Za-z_][A-Za-z0-9_$]*)");
    private static final Pattern VHDL_ENTITY = Pattern.compile(
            "(?im)^\\s*entity\\s+([A-Za-z][A-Za-z0-9_]*)\\s+is\\b");
    private static final Pattern SAFE_VERSION_TOKEN = Pattern.compile("[A-Za-z0-9._-]+");
    private static final Pattern SAFE_PART = Pattern.compile("[A-Za-z0-9._-]+");

    /** Classification of a configured tool path. */
    public enum Availability {
        EMPTY,
        INVALID_SYNTAX,
        NOT_FOUND,
        NOT_EXECUTABLE,
        DIRECTORY,
        AVAILABLE
    }

    /** Selects the FPGA script flavour. */
    public enum FpgaVendor {
        VIVADO,
        QUARTUS
    }

    /** Result of validating one configured path. */
    public static final class PathStatus {
        public final String rawValue;
        public final String normalizedPath;
        public final Availability availability;

        PathStatus(String rawValue, String normalizedPath, Availability availability) {
            this.rawValue = rawValue == null ? "" : rawValue;
            this.normalizedPath = normalizedPath == null ? "" : normalizedPath;
            this.availability = availability;
        }

        /** True for an executable file or an existing directory (tool root). */
        public boolean isAvailable() {
            return availability == Availability.AVAILABLE || availability == Availability.DIRECTORY;
        }

        /** True when the configured path can be referenced by generated scripts. */
        public boolean isUsableForExport() {
            return availability != Availability.INVALID_SYNTAX;
        }

        public String describe() {
            switch (availability) {
                case EMPTY:
                    return "路径未配置";
                case INVALID_SYNTAX:
                    return "路径语法无效（需为绝对本地路径，不能包含 .. 或控制字符）";
                case NOT_FOUND:
                    return "本机不可访问或路径不存在";
                case NOT_EXECUTABLE:
                    return "路径存在但不可执行（移动端仅可导出脚本）";
                case DIRECTORY:
                    return "目录可访问（工具根目录，移动端仅可导出脚本）";
                case AVAILABLE:
                default:
                    return "文件可访问且可执行（移动端仍不直接调用外部程序）";
            }
        }
    }

    /** A companion file generated alongside a main script. */
    public static final class GeneratedFile {
        public final String fileName;
        public final String mimeType;
        public final String description;
        public final String content;

        public GeneratedFile(String fileName, String mimeType, String description, String content) {
            this.fileName = fileName;
            this.mimeType = mimeType;
            this.description = description;
            this.content = content == null ? "" : content;
        }
    }

    /** Deterministic script descriptor prepared for copy/save/export. */
    public static final class ScriptDescriptor {
        public final String toolId;
        public final String title;
        public final String fileName;
        public final String mimeType;
        public final String content;
        public final String commandPreview;
        public final List<GeneratedFile> companionFiles;
        public final List<String> notes;

        ScriptDescriptor(String toolId, String title, String fileName, String mimeType,
                String content, String commandPreview, List<GeneratedFile> companionFiles,
                List<String> notes) {
            this.toolId = toolId == null ? "" : toolId;
            this.title = title == null ? "" : title;
            this.fileName = fileName == null ? "" : fileName;
            this.mimeType = mimeType == null ? "text/plain" : mimeType;
            this.content = content == null ? "" : content;
            this.commandPreview = commandPreview == null ? "" : commandPreview;
            this.companionFiles = companionFiles == null
                    ? Collections.<GeneratedFile>emptyList()
                    : Collections.unmodifiableList(new ArrayList<>(companionFiles));
            this.notes = notes == null
                    ? Collections.<String>emptyList()
                    : Collections.unmodifiableList(new ArrayList<>(notes));
        }

        public GeneratedFile firstCompanion() {
            return companionFiles.isEmpty() ? null : companionFiles.get(0);
        }
    }

    private final PreferencesStore store;

    public ExternalToolService(PreferencesStore store) {
        if (store == null) {
            throw new IllegalArgumentException("store must not be null");
        }
        this.store = store;
    }

    public String getVhdlSimulatorPath() {
        return store.getVhdlSimulatorPath();
    }

    public String getYosysPath() {
        return store.getYosysPath();
    }

    public String getFpgaToolsPath() {
        return store.getFpgaToolsPath();
    }

    public PathStatus validateVhdlSimulatorPath() {
        return validatePath(getVhdlSimulatorPath());
    }

    public PathStatus validateYosysPath() {
        return validatePath(getYosysPath());
    }

    public PathStatus validateFpgaToolsPath() {
        return validatePath(getFpgaToolsPath());
    }

    public PathStatus updateVhdlSimulatorPath(String path) {
        store.setVhdlSimulatorPath(path);
        return validateVhdlSimulatorPath();
    }

    public PathStatus updateYosysPath(String path) {
        store.setYosysPath(path);
        return validateYosysPath();
    }

    public PathStatus updateFpgaToolsPath(String path) {
        store.setFpgaToolsPath(path);
        return validateFpgaToolsPath();
    }

    public List<PathStatus> validateAll() {
        return Collections.unmodifiableList(Arrays.asList(
                validateVhdlSimulatorPath(),
                validateYosysPath(),
                validateFpgaToolsPath()));
    }

    /**
     * Validates a configured local tool path without running anything.
     *
     * <p>Checks: non-empty after trimming, local absolute path syntax without
     * {@code ..} segments or control characters, then a guarded existence check
     * with {@link File}. On mobile sandboxes most desktop paths are not
     * visible; they are reported as {@link Availability#NOT_FOUND}.
     */
    public static PathStatus validatePath(String rawPath) {
        if (rawPath == null) {
            return new PathStatus("", "", Availability.EMPTY);
        }
        final String trimmed = rawPath.trim();
        if (trimmed.isEmpty()) {
            return new PathStatus(rawPath, "", Availability.EMPTY);
        }
        if (!isValidLocalPathSyntax(trimmed)) {
            return new PathStatus(rawPath, trimmed, Availability.INVALID_SYNTAX);
        }
        boolean exists;
        boolean directory;
        boolean executable;
        try {
            final File file = new File(trimmed);
            exists = file.exists();
            directory = exists && file.isDirectory();
            executable = exists && !directory && file.canExecute();
        } catch (RuntimeException error) {
            return new PathStatus(rawPath, trimmed, Availability.NOT_FOUND);
        }
        if (!exists) {
            return new PathStatus(rawPath, trimmed, Availability.NOT_FOUND);
        }
        if (directory) {
            return new PathStatus(rawPath, trimmed, Availability.DIRECTORY);
        }
        if (!executable) {
            return new PathStatus(rawPath, trimmed, Availability.NOT_EXECUTABLE);
        }
        return new PathStatus(rawPath, trimmed, Availability.AVAILABLE);
    }

    /** Deterministic local path syntax check (does not touch the filesystem). */
    public static boolean isValidLocalPathSyntax(String path) {
        if (path == null) {
            return false;
        }
        final String trimmed = path.trim();
        if (trimmed.isEmpty() || trimmed.length() > MAX_PATH_LENGTH) {
            return false;
        }
        if (!isAbsoluteLocalPath(trimmed)) {
            return false;
        }
        if (trimmed.contains("://")) {
            return false;
        }
        for (int i = 0; i < trimmed.length(); i++) {
            final char ch = trimmed.charAt(i);
            if (ch < 0x20 || ch == 0x7F) {
                return false;
            }
        }
        final String unified = trimmed.replace('\\', '/');
        final String[] segments = unified.split("/", -1);
        for (String segment : segments) {
            if ("..".equals(segment)) {
                return false;
            }
        }
        return true;
    }

    private static boolean isAbsoluteLocalPath(String path) {
        if (path.startsWith("/")) {
            return true;
        }
        if (path.startsWith("\\\\")) {
            return true;
        }
        if (path.length() >= 3 && Character.isLetter(path.charAt(0))
                && path.charAt(1) == ':' && (path.charAt(2) == '\\' || path.charAt(2) == '/')) {
            return true;
        }
        return false;
    }

    // ---------------------------------------------------------------------
    // Script generation
    // ---------------------------------------------------------------------

    /** Extracts the first Verilog module name, or {@code null} when absent. */
    public static String extractVerilogTopName(String verilogSource) {
        if (verilogSource == null) {
            return null;
        }
        final Matcher matcher = VERILOG_MODULE.matcher(verilogSource);
        if (!matcher.find()) {
            return null;
        }
        return sanitizeIdentifier(matcher.group(1), "top");
    }

    /** Extracts the first VHDL entity name, or {@code null} when absent. */
    public static String extractVhdlEntityName(String vhdlSource) {
        if (vhdlSource == null) {
            return null;
        }
        final Matcher matcher = VHDL_ENTITY.matcher(vhdlSource);
        if (!matcher.find()) {
            return null;
        }
        return sanitizeIdentifier(matcher.group(1), "top");
    }

    /** Produces a safe HDL/file identifier from arbitrary user input. */
    public static String sanitizeIdentifier(String raw, String fallback) {
        final String base = raw == null ? "" : raw.trim();
        if (!base.isEmpty() && base.length() <= 64
                && Pattern.matches("[A-Za-z_][A-Za-z0-9_]*", base)) {
            return base;
        }
        final String trimmedFallback = fallback == null ? "" : fallback.trim();
        final String source = base.isEmpty() ? trimmedFallback : base;
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < source.length() && builder.length() < 64; i++) {
            final char ch = source.charAt(i);
            if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '_') {
                builder.append(ch);
            } else {
                builder.append('_');
            }
        }
        String cleaned = builder.toString();
        if (cleaned.isEmpty() || cleaned.replace("_", "").isEmpty()) {
            cleaned = "top";
        }
        if (Character.isDigit(cleaned.charAt(0))) {
            cleaned = "t_" + cleaned;
        }
        return cleaned;
    }

    private static String sanitizeFileToken(String raw, String fallback) {
        final String base = raw == null ? "" : raw.trim();
        if (base.isEmpty() || base.length() > 80 || !SAFE_VERSION_TOKEN.matcher(base).matches()
                || base.contains("..")) {
            return fallback;
        }
        return base;
    }

    private static String sanitizePart(String part) {
        final String base = part == null ? "" : part.trim();
        if (base.isEmpty() || base.length() > 64 || !SAFE_PART.matcher(base).matches()
                || base.contains("..")) {
            return DEFAULT_VIVADO_PART;
        }
        return base;
    }

    /** Deterministic Yosys script driving read_verilog, synth, stat and write_json. */
    public static String buildYosysScript(String topName, String sourceFileName) {
        final String top = sanitizeIdentifier(topName, "top");
        final String source = sanitizeFileName(sourceFileName, top + ".v");
        return "# Yosys script generated by Logisim Mobile\n"
                + "# Place " + source + " in the same working directory.\n"
                + "read_verilog " + source + "\n"
                + "hierarchy -check -top " + top + "\n"
                + "proc\n"
                + "opt\n"
                + "synth -top " + top + "\n"
                + "stat\n"
                + "write_json " + top + ".json\n";
    }

    /** Builds the Yosys descriptor using the module name found in the source. */
    public static ScriptDescriptor buildYosysDescriptor(String verilogSource, String fallbackTop) {
        return buildYosysDescriptor(verilogSource, fallbackTop, null);
    }

    public static ScriptDescriptor buildYosysDescriptor(String verilogSource, String fallbackTop,
            String configuredToolPath) {
        final String extracted = extractVerilogTopName(verilogSource);
        final String top = sanitizeIdentifier(extracted != null ? extracted : fallbackTop, "top");
        final String sourceName = top + ".v";
        final String fileName = "yosys_" + top + ".ys";
        final String content = buildYosysScript(top, sourceName);
        final List<String> notes = new ArrayList<>();
        notes.add("脚本引用 " + sourceName + "，请与生成的 .ys 放在同一目录后在桌面端运行。");
        notes.add("移动端仅生成与导出脚本，不调用 Yosys 可执行文件。");
        return new ScriptDescriptor(
                "yosys",
                "Yosys 综合脚本",
                fileName,
                "text/plain",
                content,
                buildToolCommand(configuredToolPath, "yosys") + " -s " + quoteArg(fileName),
                Collections.<GeneratedFile>emptyList(),
                notes);
    }

    /** Instance variant using the stored Yosys path for the command preview. */
    public ScriptDescriptor createYosysDescriptor(String verilogSource, String fallbackTop) {
        return buildYosysDescriptor(verilogSource, fallbackTop, getYosysPath());
    }

    /** Deterministic ModelSim/Questa batch script for a single VHDL file. */
    public static String buildQuestaScript(String topName, String vhdlFileName) {
        final String top = sanitizeIdentifier(topName, "top");
        final String source = sanitizeFileName(vhdlFileName, top + ".vhd");
        return "# ModelSim/Questa batch script generated by Logisim Mobile\n"
                + "# Place " + source + " in the same working directory.\n"
                + "if {[file exists work]} { file delete -force work }\n"
                + "vlib work\n"
                + "vmap work work\n"
                + "vcom -2008 " + source + "\n"
                + "vsim -c " + top + " -do \"run -all; quit -f\"\n";
    }

    public static ScriptDescriptor buildQuestaDescriptor(String topName, String vhdlFileName) {
        return buildQuestaDescriptor(topName, vhdlFileName, null);
    }

    public static ScriptDescriptor buildQuestaDescriptor(String topName, String vhdlFileName,
            String configuredToolPath) {
        final String top = sanitizeIdentifier(topName, "top");
        final String source = sanitizeFileName(vhdlFileName, top + ".vhd");
        final String fileName = "questa_" + top + ".tcl";
        final String content = buildQuestaScript(top, source);
        final List<String> notes = new ArrayList<>();
        notes.add("脚本执行 vlib/vmap/vcom 后以 vsim -c 批处理运行 " + top + "。");
        notes.add("移动端仅生成与导出脚本，不调用 vsim/Questa 可执行文件。");
        return new ScriptDescriptor(
                "questa",
                "Questa/ModelSim 仿真脚本",
                fileName,
                "text/plain",
                content,
                buildToolCommand(configuredToolPath, "vsim") + " -c -do " + quoteArg(fileName),
                Collections.<GeneratedFile>emptyList(),
                notes);
    }

    /** Instance variant using the stored VHDL simulator path for the command preview. */
    public ScriptDescriptor createQuestaDescriptor(String topName, String vhdlFileName) {
        return buildQuestaDescriptor(topName, vhdlFileName, getVhdlSimulatorPath());
    }

    public static ScriptDescriptor buildQuestaDescriptorFromSource(String vhdlSource,
            String fallbackTop) {
        final String extracted = extractVhdlEntityName(vhdlSource);
        final String top = sanitizeIdentifier(extracted != null ? extracted : fallbackTop, "top");
        return buildQuestaDescriptor(top, top + ".vhd");
    }

    /** Deterministic Vivado batch Tcl placeholder. */
    public static String buildVivadoScript(String topName, String sourceFileName,
            String constraintsFileName, String part) {
        final String top = sanitizeIdentifier(topName, "top");
        final String source = sanitizeFileName(sourceFileName, top + ".v");
        final String xdc = sanitizeFileName(constraintsFileName, top + ".xdc");
        final String targetPart = sanitizePart(part);
        return "# Vivado batch script placeholder generated by Logisim Mobile\n"
                + "set top " + top + "\n"
                + "read_verilog " + source + "\n"
                + "read_xdc " + xdc + "\n"
                + "synth_design -top $top -part " + targetPart + "\n"
                + "opt_design\n"
                + "place_design\n"
                + "route_design\n"
                + "report_timing_summary -file ${top}_timing.rpt\n"
                + "write_bitstream -force ${top}.bit\n";
    }

    /** Placeholder XDC constraints content for the Vivado flow. */
    public static String buildVivadoConstraints(String topName) {
        final String top = sanitizeIdentifier(topName, "top");
        return "# XDC constraints placeholder for " + top + "\n"
                + "# Generated by Logisim Mobile. Replace placeholders with board pin assignments.\n"
                + "# set_property PACKAGE_PIN <pin> [get_ports <port>]\n"
                + "# set_property IOSTANDARD LVCMOS33 [get_ports <port>]\n";
    }

    /** Deterministic Quartus batch Tcl placeholder. */
    public static String buildQuartusScript(String topName, String sourceFileName,
            String constraintsFileName) {
        final String top = sanitizeIdentifier(topName, "top");
        final String source = sanitizeFileName(sourceFileName, top + ".v");
        final String sdc = sanitizeFileName(constraintsFileName, top + ".sdc");
        return "# Quartus batch script placeholder generated by Logisim Mobile\n"
                + "load_package flow\n"
                + "project_new " + top + " -overwrite\n"
                + "set_global_assignment -name VERILOG_FILE " + source + "\n"
                + "set_global_assignment -name SDC_FILE " + sdc + "\n"
                + "set_global_assignment -name TOP_LEVEL_ENTITY " + top + "\n"
                + "execute_module -tool map\n"
                + "execute_module -tool fit\n"
                + "execute_module -tool asm\n"
                + "project_close\n";
    }

    /** Placeholder SDC constraints content for the Quartus flow. */
    public static String buildQuartusConstraints(String topName) {
        final String top = sanitizeIdentifier(topName, "top");
        return "# SDC constraints placeholder for " + top + "\n"
                + "# Generated by Logisim Mobile. Adjust clock/period and pin assignments.\n"
                + "# create_clock -name clk -period 20.000 [get_ports clk]\n";
    }

    public static ScriptDescriptor buildFpgaDescriptor(String topName) {
        return buildFpgaDescriptor(topName, FpgaVendor.VIVADO, DEFAULT_VIVADO_PART, null);
    }

    public ScriptDescriptor createFpgaDescriptor(String topName, FpgaVendor vendor, String part) {
        return buildFpgaDescriptor(topName, vendor, part, getFpgaToolsPath());
    }

    public static ScriptDescriptor buildFpgaDescriptor(String topName, FpgaVendor vendor,
            String part) {
        return buildFpgaDescriptor(topName, vendor, part, null);
    }

    public static ScriptDescriptor buildFpgaDescriptor(String topName, FpgaVendor vendor,
            String part, String configuredFpgaPath) {
        final String top = sanitizeIdentifier(topName, "top");
        final FpgaVendor effective = vendor == null ? FpgaVendor.VIVADO : vendor;
        final String source = top + ".v";
        final List<GeneratedFile> companions = new ArrayList<>();
        final List<String> notes = new ArrayList<>();
        notes.add("生成的顶层/约束文件为占位内容，需在桌面端补充引脚与时序约束。");
        notes.add("移动端仅生成与导出脚本，不调用 Vivado/Quartus 可执行文件。");
        if (effective == FpgaVendor.QUARTUS) {
            final String sdc = top + ".sdc";
            final String fileName = "quartus_" + top + ".tcl";
            companions.add(new GeneratedFile(sdc, "text/plain",
                    "Quartus SDC 约束占位文件", buildQuartusConstraints(top)));
            final String content = buildQuartusScript(top, source, sdc);
            return new ScriptDescriptor(
                    "fpga",
                    "Quartus 批处理脚本",
                    fileName,
                    "text/plain",
                    content,
                    buildToolCommand(configuredFpgaPath, "quartus_sh") + " -t " + quoteArg(fileName),
                    companions,
                    notes);
        }
        final String xdc = top + ".xdc";
        final String fileName = "vivado_" + top + ".tcl";
        companions.add(new GeneratedFile(xdc, "text/plain",
                "Vivado XDC 约束占位文件", buildVivadoConstraints(top)));
        final String content = buildVivadoScript(top, source, xdc, part);
        return new ScriptDescriptor(
                "fpga",
                "Vivado 批处理脚本",
                fileName,
                "text/plain",
                content,
                buildToolCommand(configuredFpgaPath, "vivado") + " -mode batch -source "
                        + quoteArg(fileName),
                companions,
                notes);
    }

    private static String sanitizeFileName(String raw, String fallback) {
        final String base = raw == null ? "" : raw.trim();
        if (base.isEmpty() || base.length() > 120 || base.contains("/") || base.contains("\\")
                || base.contains("..") || base.indexOf(':') >= 0) {
            return fallback;
        }
        for (int i = 0; i < base.length(); i++) {
            final char ch = base.charAt(i);
            if (!((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '.' || ch == '_' || ch == '-')) {
                return fallback;
            }
        }
        return base;
    }

    private static String buildToolCommand(String configuredPath, String defaultExecutable) {
        final String trimmed = configuredPath == null ? "" : configuredPath.trim();
        if (trimmed.isEmpty() || !isValidLocalPathSyntax(trimmed)) {
            return defaultExecutable;
        }
        final String unified = trimmed.replace('\\', '/');
        final String last = unified.substring(unified.lastIndexOf('/') + 1).toLowerCase(Locale.ROOT);
        if (last.startsWith(defaultExecutable)) {
            return quoteArg(trimmed);
        }
        final String separator = trimmed.endsWith("/") || trimmed.endsWith("\\") ? "" : "/";
        return quoteArg(trimmed + separator + defaultExecutable);
    }

    private static String quoteArg(String value) {
        if (value == null) {
            return "";
        }
        boolean safe = !value.isEmpty();
        for (int i = 0; i < value.length() && safe; i++) {
            final char ch = value.charAt(i);
            final boolean ok = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '_' || ch == '-' || ch == '.'
                    || ch == '/' || ch == ':' || ch == '\\';
            safe = ok;
        }
        if (safe) {
            return value;
        }
        return "\"" + value.replace("\"", "\\\"") + "\"";
    }

    // ---------------------------------------------------------------------
    // Sandbox / policy description
    // ---------------------------------------------------------------------

    public static boolean isExternalExecutionSupported() {
        return EXTERNAL_EXECUTION_SUPPORTED;
    }

    public static boolean isJarLoadingAllowed() {
        return JAR_LOADING_ALLOWED_BY_DEFAULT;
    }

    /** Concise, deterministic sandbox/policy statement shared with the UI and docs. */
    public static String describeSandboxPolicy() {
        return "沙箱与外部工具策略：\n"
                + "1. 移动应用不能直接启动任意外部可执行程序（Yosys/Questa/Vivado/Quartus 等），"
                + "本模块只校验路径并生成脚本，供导出到桌面端或未来受控服务执行。\n"
                + "2. 默认禁止加载外部 JAR/字节码；自定义库只作为数据声明与保存，"
                + "必须符合 CustomLibraryPolicy 的 JSON 清单与扩展名白名单。\n"
                + "3. 所有生成的脚本与约束文件均为确定性文本，不包含自动执行指令或网络访问。\n";
    }

    public static List<String> sandboxPolicyLines() {
        return Collections.unmodifiableList(Arrays.asList(
                "移动端不启动外部程序：仅校验路径并生成 .ys/.tcl/约束占位文件。",
                "脚本与路径用于导出到桌面端工具链或未来受控执行服务。",
                "默认禁止加载外部 JAR/类；自定义库须通过清单与扩展名白名单校验。"));
    }
}
