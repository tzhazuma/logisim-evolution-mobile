/**
 * External tool path settings, validation and deterministic script generation.
 *
 * Mobile apps cannot spawn arbitrary external executables or load JARs
 * directly. This service validates configured paths and prepares scripts
 * (.ys / .tcl / constraints placeholders) for export to a desktop toolchain or
 * a future controlled service. Nothing here executes an external process.
 */

import { fileIo } from '@kit.CoreFileKit';
import { PreferencesStore } from '../store/PreferencesStore';

export const EXTERNAL_EXECUTION_SUPPORTED: boolean = false;
export const JAR_LOADING_ALLOWED_BY_DEFAULT: boolean = false;
export const DEFAULT_VIVADO_PART: string = 'xc7a35tcpg236-1';
export const MAX_TOOL_PATH_LENGTH: number = 4096;

export enum Availability {
  EMPTY = 0,
  INVALID_SYNTAX = 1,
  NOT_FOUND = 2,
  NOT_EXECUTABLE = 3,
  AVAILABLE = 4
}

export enum FpgaVendor {
  VIVADO = 0,
  QUARTUS = 1
}

export class PathStatus {
  readonly rawValue: string;
  readonly normalizedPath: string;
  readonly availability: Availability;

  constructor(rawValue: string, normalizedPath: string, availability: Availability) {
    this.rawValue = rawValue;
    this.normalizedPath = normalizedPath;
    this.availability = availability;
  }

  isAvailable(): boolean {
    return this.availability === Availability.AVAILABLE;
  }

  isUsableForExport(): boolean {
    return this.availability !== Availability.INVALID_SYNTAX;
  }

  describe(): string {
    if (this.availability === Availability.EMPTY) {
      return '路径未配置';
    }
    if (this.availability === Availability.INVALID_SYNTAX) {
      return '路径语法无效（需为绝对本地路径，不能包含 .. 或控制字符）';
    }
    if (this.availability === Availability.NOT_FOUND) {
      return '本机不可访问或路径不存在';
    }
    if (this.availability === Availability.NOT_EXECUTABLE) {
      return '路径存在但移动端不可执行（仅可导出脚本）';
    }
    return '可访问（移动端仍不直接调用外部程序）';
  }
}

export class GeneratedFile {
  readonly fileName: string;
  readonly mimeType: string;
  readonly description: string;
  readonly content: string;

  constructor(fileName: string, mimeType: string, description: string, content: string) {
    this.fileName = fileName;
    this.mimeType = mimeType;
    this.description = description;
    this.content = content;
  }
}

export class ScriptDescriptor {
  readonly toolId: string;
  readonly title: string;
  readonly fileName: string;
  readonly mimeType: string;
  readonly content: string;
  readonly commandPreview: string;
  readonly companionFiles: GeneratedFile[];
  readonly notes: string[];

  constructor(toolId: string, title: string, fileName: string, mimeType: string,
    content: string, commandPreview: string, companionFiles: GeneratedFile[], notes: string[]) {
    this.toolId = toolId;
    this.title = title;
    this.fileName = fileName;
    this.mimeType = mimeType;
    this.content = content;
    this.commandPreview = commandPreview;
    this.companionFiles = companionFiles;
    this.notes = notes;
  }

  firstCompanion(): GeneratedFile | null {
    return this.companionFiles.length > 0 ? this.companionFiles[0] : null;
  }
}

export class ExternalToolService {
  private store: PreferencesStore;

  constructor(store: PreferencesStore) {
    this.store = store;
  }

  getVhdlSimulatorPath(): string {
    return this.store.getVhdlSimulatorPath();
  }

  getYosysPath(): string {
    return this.store.getYosysPath();
  }

  getFpgaToolsPath(): string {
    return this.store.getFpgaToolsPath();
  }

  validateVhdlSimulatorPath(): PathStatus {
    return ExternalToolService.validatePath(this.getVhdlSimulatorPath());
  }

  validateYosysPath(): PathStatus {
    return ExternalToolService.validatePath(this.getYosysPath());
  }

  validateFpgaToolsPath(): PathStatus {
    return ExternalToolService.validatePath(this.getFpgaToolsPath());
  }

  updateVhdlSimulatorPath(path: string): PathStatus {
    this.store.setVhdlSimulatorPath(path);
    return this.validateVhdlSimulatorPath();
  }

  updateYosysPath(path: string): PathStatus {
    this.store.setYosysPath(path);
    return this.validateYosysPath();
  }

  updateFpgaToolsPath(path: string): PathStatus {
    this.store.setFpgaToolsPath(path);
    return this.validateFpgaToolsPath();
  }

  validateAll(): PathStatus[] {
    const list: PathStatus[] = [];
    list.push(this.validateVhdlSimulatorPath());
    list.push(this.validateYosysPath());
    list.push(this.validateFpgaToolsPath());
    return list;
  }

  static validatePath(rawPath: string): PathStatus {
    if (typeof rawPath !== 'string') {
      return new PathStatus('', '', Availability.EMPTY);
    }
    const trimmed: string = rawPath.trim();
    if (trimmed.length === 0) {
      return new PathStatus(rawPath, '', Availability.EMPTY);
    }
    if (!ExternalToolService.isValidLocalPathSyntax(trimmed)) {
      return new PathStatus(rawPath, trimmed, Availability.INVALID_SYNTAX);
    }
    let exists: boolean = false;
    try {
      exists = fileIo.accessSync(trimmed);
    } catch (err) {
      exists = false;
    }
    if (!exists) {
      return new PathStatus(rawPath, trimmed, Availability.NOT_FOUND);
    }
    // Harmony mobile sandbox cannot grant spawn permission for external tools.
    return new PathStatus(rawPath, trimmed, Availability.NOT_EXECUTABLE);
  }

  static isValidLocalPathSyntax(path: string): boolean {
    if (typeof path !== 'string') {
      return false;
    }
    const trimmed: string = path.trim();
    if (trimmed.length === 0 || trimmed.length > MAX_TOOL_PATH_LENGTH) {
      return false;
    }
    if (!ExternalToolService.isAbsoluteLocalPath(trimmed)) {
      return false;
    }
    if (trimmed.indexOf('://') >= 0) {
      return false;
    }
    for (let i: number = 0; i < trimmed.length; i++) {
      const code: number = trimmed.charCodeAt(i);
      if (code < 0x20 || code === 0x7F) {
        return false;
      }
    }
    const unified: string = trimmed.replace(/\\/g, '/');
    const segments: string[] = unified.split('/');
    for (let i: number = 0; i < segments.length; i++) {
      if (segments[i] === '..') {
        return false;
      }
    }
    return true;
  }

  private static isAbsoluteLocalPath(path: string): boolean {
    if (path.startsWith('/')) {
      return true;
    }
    if (path.startsWith('\\\\')) {
      return true;
    }
    if (path.length >= 3 && /[A-Za-z]/.test(path.charAt(0)) &&
      path.charAt(1) === ':' && (path.charAt(2) === '\\' || path.charAt(2) === '/')) {
      return true;
    }
    return false;
  }

  static extractVerilogTopName(verilogSource: string): string | null {
    if (typeof verilogSource !== 'string' || verilogSource.length === 0) {
      return null;
    }
    const pattern: RegExp = /^\s*module\s+([A-Za-z_][A-Za-z0-9_]*)/m;
    const match: RegExpExecArray | null = pattern.exec(verilogSource);
    if (match === null) {
      return null;
    }
    return ExternalToolService.sanitizeIdentifier(match[1], 'top');
  }

  static extractVhdlEntityName(vhdlSource: string): string | null {
    if (typeof vhdlSource !== 'string' || vhdlSource.length === 0) {
      return null;
    }
    const pattern: RegExp = /^\s*entity\s+([A-Za-z][A-Za-z0-9_]*)\s+is\b/im;
    const match: RegExpExecArray | null = pattern.exec(vhdlSource);
    if (match === null) {
      return null;
    }
    return ExternalToolService.sanitizeIdentifier(match[1], 'top');
  }

  static sanitizeIdentifier(raw: string, fallback: string): string {
    const base: string = typeof raw === 'string' ? raw.trim() : '';
    if (base.length > 0 && base.length <= 64 && /^[A-Za-z_][A-Za-z0-9_]*$/.test(base)) {
      return base;
    }
    const trimmedFallback: string = typeof fallback === 'string' ? fallback.trim() : '';
    const source: string = base.length > 0 ? base : trimmedFallback;
    let builder: string = '';
    for (let i: number = 0; i < source.length && builder.length < 64; i++) {
      const ch: string = source.charAt(i);
      if (/[A-Za-z0-9_]/.test(ch)) {
        builder += ch;
      } else {
        builder += '_';
      }
    }
    let cleaned: string = builder;
    if (cleaned.length === 0 || cleaned.replace(/_/g, '').length === 0) {
      cleaned = 'top';
    }
    if (/^[0-9]/.test(cleaned)) {
      cleaned = 't_' + cleaned;
    }
    return cleaned;
  }

  private static sanitizePart(part: string): string {
    const base: string = typeof part === 'string' ? part.trim() : '';
    if (base.length === 0 || base.length > 64 || !/^[A-Za-z0-9._-]+$/.test(base) ||
      base.indexOf('..') >= 0) {
      return DEFAULT_VIVADO_PART;
    }
    return base;
  }

  static buildYosysScript(topName: string, sourceFileName: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = ExternalToolService.sanitizeFileName(sourceFileName, top + '.v');
    return '# Yosys script generated by Logisim Mobile\n' +
      '# Place ' + source + ' in the same working directory.\n' +
      'read_verilog ' + source + '\n' +
      'hierarchy -check -top ' + top + '\n' +
      'proc\n' +
      'opt\n' +
      'synth -top ' + top + '\n' +
      'stat\n' +
      'write_json ' + top + '.json\n';
  }

  static buildYosysDescriptor(verilogSource: string, fallbackTop: string,
    configuredToolPath: string): ScriptDescriptor {
    const extracted: string | null = ExternalToolService.extractVerilogTopName(verilogSource);
    const top: string = ExternalToolService.sanitizeIdentifier(
      extracted !== null ? extracted : fallbackTop, 'top');
    const sourceName: string = top + '.v';
    const fileName: string = 'yosys_' + top + '.ys';
    const content: string = ExternalToolService.buildYosysScript(top, sourceName);
    const notes: string[] = [];
    notes.push('脚本引用 ' + sourceName + '，请与生成的 .ys 放在同一目录后在桌面端运行。');
    notes.push('移动端仅生成与导出脚本，不调用 Yosys 可执行文件。');
    return new ScriptDescriptor(
      'yosys',
      'Yosys 综合脚本',
      fileName,
      'text/plain',
      content,
      ExternalToolService.buildToolCommand(configuredToolPath, 'yosys') + ' -s ' +
        ExternalToolService.quoteArg(fileName),
      [],
      notes);
  }

  createYosysDescriptor(verilogSource: string, fallbackTop: string): ScriptDescriptor {
    return ExternalToolService.buildYosysDescriptor(verilogSource, fallbackTop, this.getYosysPath());
  }

  static buildQuestaScript(topName: string, vhdlFileName: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = ExternalToolService.sanitizeFileName(vhdlFileName, top + '.vhd');
    return '# ModelSim/Questa batch script generated by Logisim Mobile\n' +
      '# Place ' + source + ' in the same working directory.\n' +
      'if {[file exists work]} { file delete -force work }\n' +
      'vlib work\n' +
      'vmap work work\n' +
      'vcom -2008 ' + source + '\n' +
      'vsim -c ' + top + ' -do "run -all; quit -f"\n';
  }

  static buildQuestaDescriptor(topName: string, vhdlFileName: string,
    configuredToolPath: string): ScriptDescriptor {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = ExternalToolService.sanitizeFileName(vhdlFileName, top + '.vhd');
    const fileName: string = 'questa_' + top + '.tcl';
    const content: string = ExternalToolService.buildQuestaScript(top, source);
    const notes: string[] = [];
    notes.push('脚本执行 vlib/vmap/vcom 后以 vsim -c 批处理运行 ' + top + '。');
    notes.push('移动端仅生成与导出脚本，不调用 vsim/Questa 可执行文件。');
    return new ScriptDescriptor(
      'questa',
      'Questa/ModelSim 仿真脚本',
      fileName,
      'text/plain',
      content,
      ExternalToolService.buildToolCommand(configuredToolPath, 'vsim') + ' -c -do ' +
        ExternalToolService.quoteArg(fileName),
      [],
      notes);
  }

  createQuestaDescriptor(topName: string, vhdlFileName: string): ScriptDescriptor {
    return ExternalToolService.buildQuestaDescriptor(topName, vhdlFileName,
      this.getVhdlSimulatorPath());
  }

  static buildQuestaDescriptorFromSource(vhdlSource: string, fallbackTop: string): ScriptDescriptor {
    const extracted: string | null = ExternalToolService.extractVhdlEntityName(vhdlSource);
    const top: string = ExternalToolService.sanitizeIdentifier(
      extracted !== null ? extracted : fallbackTop, 'top');
    return ExternalToolService.buildQuestaDescriptor(top, top + '.vhd', '');
  }

  static buildVivadoScript(topName: string, sourceFileName: string,
    constraintsFileName: string, part: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = ExternalToolService.sanitizeFileName(sourceFileName, top + '.v');
    const xdc: string = ExternalToolService.sanitizeFileName(constraintsFileName, top + '.xdc');
    const targetPart: string = ExternalToolService.sanitizePart(part);
    return '# Vivado batch script placeholder generated by Logisim Mobile\n' +
      'set top ' + top + '\n' +
      'read_verilog ' + source + '\n' +
      'read_xdc ' + xdc + '\n' +
      'synth_design -top $top -part ' + targetPart + '\n' +
      'opt_design\n' +
      'place_design\n' +
      'route_design\n' +
      'report_timing_summary -file ${top}_timing.rpt\n' +
      'write_bitstream -force ${top}.bit\n';
  }

  static buildVivadoConstraints(topName: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    return '# XDC constraints placeholder for ' + top + '\n' +
      '# Generated by Logisim Mobile. Replace placeholders with board pin assignments.\n' +
      '# set_property PACKAGE_PIN <pin> [get_ports <port>]\n' +
      '# set_property IOSTANDARD LVCMOS33 [get_ports <port>]\n';
  }

  static buildQuartusScript(topName: string, sourceFileName: string,
    constraintsFileName: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = ExternalToolService.sanitizeFileName(sourceFileName, top + '.v');
    const sdc: string = ExternalToolService.sanitizeFileName(constraintsFileName, top + '.sdc');
    return '# Quartus batch script placeholder generated by Logisim Mobile\n' +
      'load_package flow\n' +
      'project_new ' + top + ' -overwrite\n' +
      'set_global_assignment -name VERILOG_FILE ' + source + '\n' +
      'set_global_assignment -name SDC_FILE ' + sdc + '\n' +
      'set_global_assignment -name TOP_LEVEL_ENTITY ' + top + '\n' +
      'execute_module -tool map\n' +
      'execute_module -tool fit\n' +
      'execute_module -tool asm\n' +
      'project_close\n';
  }

  static buildQuartusConstraints(topName: string): string {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    return '# SDC constraints placeholder for ' + top + '\n' +
      '# Generated by Logisim Mobile. Adjust clock/period and pin assignments.\n' +
      '# create_clock -name clk -period 20.000 [get_ports clk]\n';
  }

  static buildFpgaDescriptor(topName: string, vendor: FpgaVendor, part: string,
    configuredFpgaPath: string): ScriptDescriptor {
    const top: string = ExternalToolService.sanitizeIdentifier(topName, 'top');
    const source: string = top + '.v';
    const companions: GeneratedFile[] = [];
    const notes: string[] = [];
    notes.push('生成的顶层/约束文件为占位内容，需在桌面端补充引脚与时序约束。');
    notes.push('移动端仅生成与导出脚本，不调用 Vivado/Quartus 可执行文件。');
    if (vendor === FpgaVendor.QUARTUS) {
      const sdc: string = top + '.sdc';
      const fileName: string = 'quartus_' + top + '.tcl';
      companions.push(new GeneratedFile(sdc, 'text/plain',
        'Quartus SDC 约束占位文件', ExternalToolService.buildQuartusConstraints(top)));
      const content: string = ExternalToolService.buildQuartusScript(top, source, sdc);
      return new ScriptDescriptor(
        'fpga',
        'Quartus 批处理脚本',
        fileName,
        'text/plain',
        content,
        ExternalToolService.buildToolCommand(configuredFpgaPath, 'quartus_sh') + ' -t ' +
          ExternalToolService.quoteArg(fileName),
        companions,
        notes);
    }
    const xdc: string = top + '.xdc';
    const fileName: string = 'vivado_' + top + '.tcl';
    companions.push(new GeneratedFile(xdc, 'text/plain',
      'Vivado XDC 约束占位文件', ExternalToolService.buildVivadoConstraints(top)));
    const content: string = ExternalToolService.buildVivadoScript(top, source, xdc, part);
    return new ScriptDescriptor(
      'fpga',
      'Vivado 批处理脚本',
      fileName,
      'text/plain',
      content,
      ExternalToolService.buildToolCommand(configuredFpgaPath, 'vivado') + ' -mode batch -source ' +
        ExternalToolService.quoteArg(fileName),
      companions,
      notes);
  }

  createFpgaDescriptor(topName: string, vendor: FpgaVendor, part: string): ScriptDescriptor {
    return ExternalToolService.buildFpgaDescriptor(topName, vendor, part, this.getFpgaToolsPath());
  }

  private static sanitizeFileName(raw: string, fallback: string): string {
    const base: string = typeof raw === 'string' ? raw.trim() : '';
    if (base.length === 0 || base.length > 120 || base.indexOf('/') >= 0 ||
      base.indexOf('\\') >= 0 || base.indexOf('..') >= 0 || base.indexOf(':') >= 0 ||
      !/^[A-Za-z0-9._-]+$/.test(base)) {
      return fallback;
    }
    return base;
  }

  private static buildToolCommand(configuredPath: string, defaultExecutable: string): string {
    const trimmed: string = typeof configuredPath === 'string' ? configuredPath.trim() : '';
    if (trimmed.length === 0 || !ExternalToolService.isValidLocalPathSyntax(trimmed)) {
      return defaultExecutable;
    }
    const unified: string = trimmed.replace(/\\/g, '/');
    const last: string = unified.substring(unified.lastIndexOf('/') + 1).toLowerCase();
    if (last.startsWith(defaultExecutable)) {
      return ExternalToolService.quoteArg(trimmed);
    }
    const separator: string = trimmed.endsWith('/') || trimmed.endsWith('\\') ? '' : '/';
    return ExternalToolService.quoteArg(trimmed + separator + defaultExecutable);
  }

  private static quoteArg(value: string): string {
    if (typeof value !== 'string' || value.length === 0) {
      return '';
    }
    if (/^[A-Za-z0-9_.:/\\-]+$/.test(value)) {
      return value;
    }
    return '"' + value.replace(/"/g, '\\"') + '"';
  }

  static isExternalExecutionSupported(): boolean {
    return EXTERNAL_EXECUTION_SUPPORTED;
  }

  static isJarLoadingAllowed(): boolean {
    return JAR_LOADING_ALLOWED_BY_DEFAULT;
  }

  static describeSandboxPolicy(): string {
    return '沙箱与外部工具策略：\n' +
      '1. 移动应用不能直接启动任意外部可执行程序（Yosys/Questa/Vivado/Quartus 等），' +
      '本模块只校验路径并生成脚本，供导出到桌面端或未来受控服务执行。\n' +
      '2. 默认禁止加载外部 JAR/字节码；自定义库只作为数据声明与保存，' +
      '必须符合 CustomLibraryPolicy 的 JSON 清单与扩展名白名单。\n' +
      '3. 所有生成的脚本与约束文件均为确定性文本，不包含自动执行指令或网络访问。\n';
  }

  static sandboxPolicyLines(): string[] {
    return [
      '移动端不启动外部程序：仅校验路径并生成 .ys/.tcl/约束占位文件。',
      '脚本与路径用于导出到桌面端工具链或未来受控执行服务。',
      '默认禁止加载外部 JAR/类；自定义库须通过清单与扩展名白名单校验。'
    ];
  }
}
