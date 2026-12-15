import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - native VHDL editor and validation workbench.
 *
 * Uses VhdlCore for parsing, validation, pretty printing, templates and
 * VhdlSimulator for four-state combinational/sequential evaluation. Export uses
 * CircTextExporter (system DocumentViewPicker), so no storage permission is
 * required.
 */

import { common } from '@kit.AbilityKit';
import { Value } from '../core/Value';
import {
  Diagnostic,
  Direction,
  Entity,
  Port,
  VhdlCore,
  VhdlModel,
  VhdlParseResult,
  VhdlSimulator
} from '../core/VhdlCore';
import { CircTextExporter } from './CircDocumentExport';
import {
  VhdlPortRow,
  VhdlSignalRow,
  VhdlStructuredResult,
  VhdlStructuredState,
  VhdlStructuredSupport
} from './VhdlStructuredSupport';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';

const SAMPLE_VHDL: string =
  'library ieee;\n' +
  'use ieee.std_logic_1164.all;\n' +
  '\n' +
  'entity half_adder is\n' +
  '  port(\n' +
  '    a : in std_logic;\n' +
  '    b : in std_logic;\n' +
  '    s : out std_logic;\n' +
  '    c : out std_logic\n' +
  '  );\n' +
  'end half_adder;\n' +
  '\n' +
  'architecture rtl of half_adder is\n' +
  'begin\n' +
  '  s <= a xor b;\n' +
  '  c <= a and b;\n' +
  'end rtl;\n';

@Component
export struct VhdlEditorPanel {
  @State lightMode: boolean = false;
  @State english: boolean = false;
  private preferencesStore: PreferencesStore = new PreferencesStore();

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  private refreshPreferences(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.preferencesStore.open(context);
    this.lightMode = resolveLightMode(this.preferencesStore, context);
    this.english = isEnglishLanguage(this.preferencesStore);
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
  }


  /** Optional initial VHDL source; the sample half adder loads when blank. */
  @Prop initialText: string = '';
  /** Optional circuit name used for the suggested export file name. */
  @Prop circuitName: string = '';
  /** Called when the user taps back. */
  onBack: () => void = () => {};
  /** Called whenever the source text is replaced programmatically. */
  onSourceChanged: (text: string) => void = () => {};

  @State sourceText: string = SAMPLE_VHDL;
  @State entityText: string = 'half_adder';
  @State portsText: string = 'a:in,b:in,s:out,c:out';
  @State stimulusText: string = 'a=1,b=0';
  @State clockOn: boolean = false;
  @State statusText: string = 'VHDL 编辑器';
  @State statusError: boolean = false;
  @State resultText: string = '';
  @State resultError: boolean = false;
  @State exporting: boolean = false;
  @State structExpanded: boolean = true;
  @State structEntity: string = '';
  @State structPorts: VhdlPortRow[] = [];
  @State structSignals: VhdlSignalRow[] = [];
  @State structStmts: string = '';

  private initialized: boolean = false;
  private structState: VhdlStructuredState = new VhdlStructuredState();

  aboutToAppear(): void {
    this.refreshPreferences();
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    const provided: string = this.initialText.trim();
    this.sourceText = provided.length > 0 ? this.initialText : SAMPLE_VHDL;
    const name: string = this.circuitName.trim();
    if (name.length > 0) {
      this.entityText = VhdlEditorPanel.sanitizeEntity(name);
      this.statusText = this.t('VHDL 编辑器 · ', 'VHDL Editor · ') + name;
    }
    this.loadStructuredFromSource(false);
  }

  private setStatus(message: string, error: boolean): void {
    this.statusText = message;
    this.statusError = error;
  }

  private showResult(text: string, error: boolean): void {
    this.resultText = text;
    this.resultError = error;
  }

  private describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : this.t('未知错误', 'Unknown error');
    }
    return String(err);
  }

  private static sanitizeEntity(name: string): string {
    const lower: string = name.trim().toLowerCase();
    let out: string = '';
    for (let i: number = 0; i < lower.length; i++) {
      const ch: string = lower.charAt(i);
      if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch === '_') {
        out += ch;
      } else {
        out += '_';
      }
    }
    if (out.length === 0 || !(out.charAt(0) >= 'a' && out.charAt(0) <= 'z')) {
      return 'circuit';
    }
    return out;
  }

  private static sanitizeFileName(name: string): string {
    const trimmed: string = name.trim();
    let out: string = '';
    for (let i: number = 0; i < trimmed.length; i++) {
      const ch: string = trimmed.charAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' ||
        ch === '"' || ch === '<' || ch === '>' || ch === '|') {
        out += '_';
      } else {
        out += ch;
      }
    }
    return out.length === 0 ? 'circuit' : out;
  }

  private collectDiagnostics(parsed: VhdlParseResult): Diagnostic[] {
    const all: Diagnostic[] = [];
    for (let i: number = 0; i < parsed.diagnostics.length; i++) {
      all.push(parsed.diagnostics[i]);
    }
    if (parsed.model !== null && parsed.model !== undefined) {
      const semantic: Diagnostic[] = VhdlCore.validate(parsed.model);
      for (let i: number = 0; i < semantic.length; i++) {
        all.push(semantic[i]);
      }
    }
    return all;
  }

  private countErrors(diagnostics: Diagnostic[]): number {
    let errors: number = 0;
    for (let i: number = 0; i < diagnostics.length; i++) {
      if (diagnostics[i].error) {
        errors++;
      }
    }
    return errors;
  }

  private formatDiagnostics(diagnostics: Diagnostic[]): string {
    const lines: string[] = [];
    for (let i: number = 0; i < diagnostics.length; i++) {
      const d: Diagnostic = diagnostics[i];
      const kind: string = d.error ? this.t('错误', 'Error') : this.t('警告', 'Warning');
      lines.push(kind + this.t(' 第 ', ' at line ') + d.line + this.t(' 行 第 ', ', column ') + d.column + this.t(' 列：', ': ') + d.message);
    }
    return lines.join('\n');
  }

  private parseAndValidate(): void {
    try {
      const parsed: VhdlParseResult = VhdlCore.parse(this.sourceText);
      const diagnostics: Diagnostic[] = this.collectDiagnostics(parsed);
      const errors: number = this.countErrors(diagnostics);
      const warnings: number = diagnostics.length - errors;
      if (errors === 0) {
        const entities: number = parsed.model === null || parsed.model === undefined ?
          0 : parsed.model.entities.length;
        const arches: number = parsed.model === null || parsed.model === undefined ?
          0 : parsed.model.architectures.length;
        const summary: string = this.t('校验通过：', 'Validation passed: ') + entities + this.t(' 个实体，', ' entities, ') + arches +
          this.t(' 个结构体，', ' architectures, ') + warnings + this.t(' 个警告', ' warnings');
        const text: string = warnings > 0 ? summary + '\n' + this.formatDiagnostics(diagnostics) :
          summary;
        this.setStatus(summary, false);
        this.showResult(text, false);
        this.loadStructuredFromSource(false);
      } else {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + errors + this.t(' 个错误，', ' errors, ') + warnings + this.t(' 个警告', ' warnings');
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
      }
    } catch (err) {
      const failMsg: string = this.t('校验失败：', 'Validation failed: ') + this.describe(err);
      this.setStatus(failMsg, true);
      this.showResult(failMsg, true);
    }
  }

  private normalizeVhdl(): void {
    try {
      const parsed: VhdlParseResult = VhdlCore.parse(this.sourceText);
      const diagnostics: Diagnostic[] = this.collectDiagnostics(parsed);
      const errors: number = this.countErrors(diagnostics);
      if (errors > 0) {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + errors + this.t(' 个错误', ' errors');
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
        return;
      }
      const pretty: string = VhdlCore.toVhdl(parsed.model);
      this.sourceText = pretty;
      this.onSourceChanged(pretty);
      this.loadStructuredFromSource(false);
      this.setStatus(this.t('已生成规范 VHDL', 'Normalized VHDL generated'), false);
      this.showResult(pretty, false);
    } catch (err) {
      const genMsg: string = this.t('生成失败：', 'Generation failed: ') + this.describe(err);
      this.setStatus(genMsg, true);
      this.showResult(genMsg, true);
    }
  }

  private parseDirection(text: string): Direction | null {
    if (text === 'in') {
      return Direction.IN;
    }
    if (text === 'out') {
      return Direction.OUT;
    }
    if (text === 'inout') {
      return Direction.INOUT;
    }
    return null;
  }

  private generateTemplate(): void {
    try {
      const entityName: string = this.entityText.trim();
      const ports: Port[] = [];
      const rawPorts: string = this.portsText.trim();
      if (rawPorts.length > 0) {
        const tokens: string[] = rawPorts.split(/[,;\s]+/);
        for (let i: number = 0; i < tokens.length; i++) {
          const token: string = tokens[i];
          if (token.length === 0) {
            continue;
          }
          const parts: string[] = token.split(':');
          if (parts.length < 2 || parts.length > 3 || parts[0].trim().length === 0) {
            this.setStatus(this.t('端口格式无效：', 'Invalid port format: ') + token + this.t('（应为 name:in|out|inout[:width]）', ' (expected name:in|out|inout[:width])'), true);
            return;
          }
          const direction: Direction | null = this.parseDirection(
            parts[1].trim().toLowerCase());
          if (direction === null) {
            this.setStatus(this.t('端口格式无效：', 'Invalid port format: ') + token + this.t('（应为 name:in|out|inout[:width]）', ' (expected name:in|out|inout[:width])'), true);
            return;
          }
          let width: number = 1;
          if (parts.length === 3) {
            const widthText: string = parts[2].trim();
            if (!/^\d+$/.test(widthText)) {
              this.setStatus(this.t('端口 ', 'Port ') + parts[0].trim() + this.t(' 的位宽无效（1–64）', ' has an invalid width (1–64)'), true);
              return;
            }
            width = Number(widthText);
            if (!Number.isSafeInteger(width) || width < 1 || width > 64) {
              this.setStatus(this.t('端口 ', 'Port ') + parts[0].trim() + this.t(' 的位宽无效（1–64）', ' has an invalid width (1–64)'), true);
              return;
            }
          }
          ports.push(VhdlCore.port(parts[0].trim().toLowerCase(), direction, width));
        }
      }
      const text: string = VhdlCore.template(entityName, ports);
      this.sourceText = text;
      this.onSourceChanged(text);
      this.loadStructuredFromSource(false);
      const shownName: string = entityName.length === 0 ? 'circuit' : entityName;
      this.setStatus(this.t('已生成模板：实体 ', 'Template generated: entity ') + shownName + ', ' + ports.length + this.t(' 个端口', ' ports'), false);
      this.showResult(text, false);
    } catch (err) {
      this.setStatus(this.t('生成模板失败：', 'Template generation failed: ') + this.describe(err), true);
    }
  }

  private parseValue(port: Port, raw: string): Value {
    let text: string = raw.trim();
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      text = text.substring(1, text.length - 1);
    }
    const width: number = port.width();
    if (text.length === 1 && width === 1) {
      const upper: string = text.toUpperCase();
      if (upper === '0') {
        return Value.FALSE;
      }
      if (upper === '1') {
        return Value.TRUE;
      }
      if (upper === 'X' || upper === 'U' || upper === 'Z') {
        return Value.UNKNOWN;
      }
      if (upper === 'E') {
        return Value.ERROR;
      }
      throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
    }
    if (text.length === 0 || text.length > width) {
      throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
    }
    let value: Value = Value.unknown(width);
    const offset: number = width - text.length;
    for (let i: number = 0; i < text.length; i++) {
      const upper: string = text.charAt(i).toUpperCase();
      const bitIndex: number = width - 1 - (offset + i);
      if (upper === '0') {
        value = value.set(bitIndex, Value.FALSE);
      } else if (upper === '1') {
        value = value.set(bitIndex, Value.TRUE);
      } else if (upper === 'X' || upper === 'U' || upper === 'Z' || upper === '-') {
        value = value.set(bitIndex, Value.UNKNOWN);
      } else if (upper === 'E') {
        value = value.set(bitIndex, Value.ERROR);
      } else {
        throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
      }
    }
    return value;
  }

  private simulate(): void {
    try {
      const parsed: VhdlParseResult = VhdlCore.parse(this.sourceText);
      const diagnostics: Diagnostic[] = this.collectDiagnostics(parsed);
      const errors: number = this.countErrors(diagnostics);
      if (errors > 0) {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + errors + this.t(' 个错误', ' errors');
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
        return;
      }
      const model: VhdlModel = parsed.model;
      if (model.entities.length === 0) {
        this.setStatus(this.t('没有可仿真的实体', 'No entity available to simulate'), true);
        return;
      }
      const simulator: VhdlSimulator = VhdlCore.simulator(model);
      const entity: Entity = model.entities[0];
      const inputByLower: Map<string, Port> = new Map<string, Port>();
      for (let i: number = 0; i < entity.ports.length; i++) {
        const port: Port = entity.ports[i];
        if (port.direction === Direction.IN || port.direction === Direction.INOUT) {
          inputByLower.set(port.name.toLowerCase(), port);
        }
      }
      const stimulus: Map<string, Value> = new Map<string, Value>();
      const raw: string = this.stimulusText.trim();
      if (raw.length > 0) {
        const tokens: string[] = raw.split(/[,;\s]+/);
        for (let i: number = 0; i < tokens.length; i++) {
          const token: string = tokens[i];
          if (token.length === 0) {
            continue;
          }
          const eq: number = token.indexOf('=');
          if (eq <= 0 || eq === token.length - 1) {
            this.setStatus(this.t('激励格式无效：', 'Invalid stimulus format: ') + token + this.t('（应为 name=value）', ' (expected name=value)'), true);
            return;
          }
          const name: string = token.substring(0, eq).trim().toLowerCase();
          const valueText: string = token.substring(eq + 1).trim();
          const port: Port | undefined = inputByLower.get(name);
          if (port === undefined) {
            this.setStatus(this.t('未知输入端口：', 'Unknown input port: ') + name, true);
            return;
          }
          stimulus.set(port.name, this.parseValue(port, valueText));
        }
      }
      for (let i: number = 0; i < entity.ports.length; i++) {
        const port: Port = entity.ports[i];
        if ((port.direction === Direction.IN || port.direction === Direction.INOUT) &&
          !stimulus.has(port.name)) {
          stimulus.set(port.name, Value.unknown(port.width()));
        }
      }
      const outputs: Map<string, Value> = simulator.evaluateClock(stimulus, this.clockOn);
      const inParts: string[] = [];
      stimulus.forEach((value: Value, key: string) => {
        inParts.push(key + '=' + value.toBinaryString());
      });
      const outLines: string[] = [];
      const keys: string[] = Array.from(outputs.keys());
      for (let i: number = 0; i < keys.length; i++) {
        const outValue: Value | undefined = outputs.get(keys[i]);
        if (outValue !== undefined) {
          outLines.push(keys[i] + ' = ' + outValue.toBinaryString());
        }
      }
      if (outLines.length === 0) {
        outLines.push(this.t('（没有输出端口）', '(no output ports)'));
      }
      const mode: string = this.clockOn ? this.t('时钟上升沿', 'rising clock edge') : this.t('组合逻辑', 'combinational logic');
      let head: string = mode;
      if (inParts.length > 0) {
        head += ' · ' + inParts.join(', ');
      }
      head += simulator.isSequential() ? this.t(' · 时序', ' · sequential') : this.t(' · 组合', ' · combinational');
      const lastError: string = simulator.lastErrorMessage();
      if (lastError !== undefined && lastError.length > 0) {
        head += ' · ' + lastError;
      }
      this.setStatus(this.t('仿真完成', 'Simulation complete'), false);
      this.showResult(this.t('仿真结果（', 'Simulation result (') + head + this.t('）', ')') + '\n' + outLines.join('\n'), false);
    } catch (err) {
      const simMsg: string = this.t('仿真失败：', 'Simulation failed: ') + this.describe(err);
      this.setStatus(simMsg, true);
      this.showResult(simMsg, true);
    }
  }

  private async exportVhdl(): Promise<void> {
    if (this.exporting) {
      return;
    }
    if (this.sourceText.trim().length === 0) {
      this.setStatus(this.t('没有可导出的 VHDL 源码', 'No VHDL source to export'), true);
      return;
    }
    this.exporting = true;
    try {
      let base: string = this.circuitName.trim();
      if (base.length === 0) {
        base = this.entityText.trim();
      }
      if (base.length === 0) {
        base = 'circuit';
      }
      base = VhdlEditorPanel.sanitizeFileName(base);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const choices: string[] = ['VHDL 源码 (.vhd)|.vhd'];
      const uri: string | null = await CircTextExporter.saveText(context, this.sourceText,
        base, '.vhd', 'circuit.vhd', choices);
      if (uri === null) {
        this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
        return;
      }
      this.setStatus(this.t('已导出：', 'Exported: ') + CircTextExporter.fileName(base, '.vhd', 'circuit.vhd'), false);
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + this.describe(err), true);
    } finally {
      this.exporting = false;
    }
  }

  private loadStructuredFromSource(announce: boolean): void {
    const error: string = VhdlStructuredSupport.loadFromSource(this.sourceText, this.structState);
    if (error.length > 0) {
      if (announce) {
        this.setStatus(this.t('当前源码解析失败，未修改源码：', 'Failed to parse current source; source unchanged: ') + error, true);
        this.showResult(error, true);
      }
      return;
    }
    this.structEntity = this.structState.entityName;
    this.structPorts = this.structState.ports.slice();
    this.structSignals = this.structState.signals.slice();
    this.structStmts = this.structState.statements.join('\n');
    if (announce) {
      const syncMsg: string = this.t('已从源码同步结构化视图', 'Structured view synced from source');
      this.setStatus(syncMsg, false);
      this.showResult(syncMsg, false);
    }
  }

  private syncStructuredState(): void {
    this.structState.entityName = this.structEntity.trim();
    this.structState.ports = this.structPorts.slice();
    this.structState.signals = this.structSignals.slice();
    const lines: string[] = this.structStmts.split('\n');
    const statements: string[] = [];
    for (let i: number = 0; i < lines.length; i++) {
      const trimmed: string = lines[i].trim();
      if (trimmed.length > 0) {
        statements.push(trimmed);
      }
    }
    this.structState.statements = statements;
  }

  private applyStructured(): void {
    this.syncStructuredState();
    const result: VhdlStructuredResult = VhdlStructuredSupport.apply(this.structState);
    if (result.error.length > 0) {
      const firstLine: string = result.error.split('\n')[0];
      this.setStatus(this.t('结构化编辑未应用：', 'Structured edit not applied: ') + firstLine, true);
      this.showResult(this.t('结构化编辑未应用：', 'Structured edit not applied: ') + result.error, true);
      return;
    }
    this.sourceText = result.text;
    this.onSourceChanged(result.text);
    this.parseAndValidate();
    this.setStatus(this.t('结构化编辑已应用：', 'Structured edit applied: ') + this.structState.ports.length + this.t(' 个端口，', ' ports, ') +
      this.structState.signals.length + this.t(' 个信号，', ' signals, ') + this.structState.statements.length +
      this.t(' 条语句', ' statements'), false);
  }

  private addStructuredPort(): void {
    this.syncStructuredState();
    let index: number = this.structPorts.length + 1;
    let name: string = 'p' + index;
    while (this.hasPortNamed(name)) {
      index++;
      name = 'p' + index;
    }
    this.structPorts = this.structPorts.concat([new VhdlPortRow(name, Direction.IN, 1)]);
    this.applyStructured();
  }

  private hasPortNamed(name: string): boolean {
    for (let i: number = 0; i < this.structPorts.length; i++) {
      if (this.structPorts[i].name.toLowerCase() === name.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  private addStructuredSignal(): void {
    this.syncStructuredState();
    let index: number = this.structSignals.length + 1;
    let name: string = 'sig' + index;
    while (this.hasSignalNamed(name)) {
      index++;
      name = 'sig' + index;
    }
    this.structSignals = this.structSignals.concat([new VhdlSignalRow(name, 1)]);
    this.applyStructured();
  }

  private hasSignalNamed(name: string): boolean {
    for (let i: number = 0; i < this.structSignals.length; i++) {
      if (this.structSignals[i].name.toLowerCase() === name.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  private removeStructuredPort(row: VhdlPortRow): void {
    this.structPorts = this.structPorts.filter((item: VhdlPortRow) => item.key !== row.key);
    this.applyStructured();
  }

  private removeStructuredSignal(row: VhdlSignalRow): void {
    this.structSignals = this.structSignals.filter((item: VhdlSignalRow) => item.key !== row.key);
    this.applyStructured();
  }

  private cyclePortDirection(row: VhdlPortRow): void {
    row.direction = VhdlStructuredSupport.nextDirection(row.direction);
    this.structPorts = this.structPorts.slice();
    this.applyStructured();
  }

  private parseWidth(raw: string): number {
    const trimmed: string = raw.trim();
    if (!/^\d+$/.test(trimmed)) {
      return -1;
    }
    const value: number = Number(trimmed);
    if (!Number.isSafeInteger(value) || value < 1 || value > 64) {
      return -1;
    }
    return value;
  }

  private leftPorts(): VhdlPortRow[] {
    return this.structPorts.filter((row: VhdlPortRow) => row.direction !== Direction.OUT);
  }

  private rightPorts(): VhdlPortRow[] {
    return this.structPorts.filter((row: VhdlPortRow) => row.direction === Direction.OUT);
  }

  private portLabel(row: VhdlPortRow): string {
    const name: string = row.name.trim().length > 0 ? row.name.trim() : '?';
    return row.width > 1 ? name + '[' + (row.width - 1) + ':0]' : name;
  }

  @Builder
  structAction(label: string, actionId: number) {
    Text(label)
      .fontSize(11)
      .fontColor(ACCENT)
      .backgroundColor(this.palette().controlBg)
      .borderRadius(7)
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .onClick(() => {
        if (actionId === 0) {
          this.applyStructured();
        } else if (actionId === 1) {
          this.loadStructuredFromSource(true);
        } else if (actionId === 2) {
          this.addStructuredPort();
        } else if (actionId === 3) {
          this.addStructuredSignal();
        } else if (actionId === 4) {
          const current: string = this.structStmts;
          const addition: string = 'y <= a and b;';
          this.structStmts = current.length > 0 ? current + '\n' + addition : addition;
        }
      })
  }

  @Builder
  portRowEditor(row: VhdlPortRow) {
    Row({ space: 4 }) {
      TextInput({ text: row.name, placeholder: this.t('名称', 'Name') })
        .fontSize(12)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().card)
        .borderRadius(6)
        .height(30)
        .layoutWeight(1)
        .padding({ left: 6, right: 6 })
        .onChange((value: string) => {
          row.name = value;
          this.structPorts = this.structPorts.slice();
        })
      Text(VhdlStructuredSupport.directionText(row.direction))
        .fontSize(11)
        .fontColor(this.palette().text)
        .backgroundColor(this.palette().controlBg)
        .borderRadius(6)
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          this.cyclePortDirection(row);
        })
      TextInput({ text: String(row.width), placeholder: this.t('位宽', 'Width') })
        .fontSize(12)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().card)
        .borderRadius(6)
        .height(30)
        .width(48)
        .padding({ left: 4, right: 4 })
        .onChange((value: string) => {
          const width: number = this.parseWidth(value);
          if (width > 0) {
            row.width = width;
            this.structPorts = this.structPorts.slice();
          }
        })
      Text('×')
        .fontSize(13)
        .fontColor(ERROR_TEXT)
        .padding({ left: 6, right: 6, top: 4, bottom: 4 })
        .onClick(() => {
          this.removeStructuredPort(row);
        })
    }
    .width('100%')
  }

  @Builder
  signalRowEditor(row: VhdlSignalRow) {
    Row({ space: 4 }) {
      TextInput({ text: row.name, placeholder: this.t('名称', 'Name') })
        .fontSize(12)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().card)
        .borderRadius(6)
        .height(30)
        .layoutWeight(1)
        .padding({ left: 6, right: 6 })
        .onChange((value: string) => {
          row.name = value;
          this.structSignals = this.structSignals.slice();
        })
      TextInput({ text: String(row.width), placeholder: this.t('位宽', 'Width') })
        .fontSize(12)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().card)
        .borderRadius(6)
        .height(30)
        .width(56)
        .padding({ left: 4, right: 4 })
        .onChange((value: string) => {
          const width: number = this.parseWidth(value);
          if (width > 0) {
            row.width = width;
            this.structSignals = this.structSignals.slice();
          }
        })
      Text('×')
        .fontSize(13)
        .fontColor(ERROR_TEXT)
        .padding({ left: 6, right: 6, top: 4, bottom: 4 })
        .onClick(() => {
          this.removeStructuredSignal(row);
        })
    }
    .width('100%')
  }

  @Builder
  entityDiagram() {
    Row({ space: 4 }) {
      Column({ space: 2 }) {
        ForEach(this.leftPorts(), (row: VhdlPortRow) => {
          Text(this.portLabel(row))
            .fontSize(10)
            .fontColor(this.palette().text)
            .maxLines(1)
        }, (row: VhdlPortRow) => row.key.toString())
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column() {
        Text(this.structEntity.trim().length > 0 ? this.structEntity.trim() : 'entity')
          .fontSize(11)
          .fontColor(this.palette().text)
          .maxLines(1)
      }
      .justifyContent(FlexAlign.Center)
      .height(54)
      .width(110)
      .backgroundColor(this.palette().card)
      .border({ width: 1, color: ACCENT })
      .borderRadius(8)

      Column({ space: 2 }) {
        ForEach(this.rightPorts(), (row: VhdlPortRow) => {
          Text(this.portLabel(row))
            .fontSize(10)
            .fontColor(this.palette().text)
            .maxLines(1)
        }, (row: VhdlPortRow) => row.key.toString())
      }
      .alignItems(HorizontalAlign.End)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  structuredEditor() {
    Column({ space: 4 }) {
      Row({ space: 4 }) {
        Text(this.t('实体名', 'Entity name'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.structEntity, placeholder: 'half_adder' })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .borderRadius(6)
          .height(30)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.structEntity = value;
          })
        this.structAction(this.t('应用修改', 'Apply changes'), 0)
        this.structAction(this.t('从源码同步', 'Sync from source'), 1)
      }
      .width('100%')

      this.entityDiagram()

      Row({ space: 4 }) {
        Text(this.t('端口列表', 'Port list'))
          .fontSize(11)
          .fontColor(this.palette().muted)
          .layoutWeight(1)
        this.structAction(this.t('添加端口', 'Add port'), 2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      ForEach(this.structPorts, (row: VhdlPortRow) => {
        this.portRowEditor(row)
      }, (row: VhdlPortRow) => row.key.toString())

      Row({ space: 4 }) {
        Text(this.t('信号列表', 'Signal list'))
          .fontSize(11)
          .fontColor(this.palette().muted)
          .layoutWeight(1)
        this.structAction(this.t('添加信号', 'Add signal'), 3)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      ForEach(this.structSignals, (row: VhdlSignalRow) => {
        this.signalRowEditor(row)
      }, (row: VhdlSignalRow) => row.key.toString())

      Row({ space: 4 }) {
        Text(this.t('并发语句（每行一条）', 'Concurrent statements (one per line)'))
          .fontSize(11)
          .fontColor(this.palette().muted)
          .layoutWeight(1)
        this.structAction(this.t('插入赋值模板', 'Insert assignment template'), 4)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      TextArea({ text: this.structStmts, placeholder: 's <= a xor b;' })
        .fontSize(11)
        .fontFamily('monospace')
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(6)
        .width('100%')
        .height(56)
        .onChange((value: string) => {
          this.structStmts = value;
        })
    }
    .width('100%')
    .padding(6)
    .backgroundColor(this.palette().card)
    .border({ width: 1, color: this.palette().border })
    .borderRadius(8)
  }

  @Builder
  actionButton(label: string, accent: boolean, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(accent ? this.palette().onAccent : ACCENT)
      .backgroundColor(accent ? ACCENT : this.palette().controlBg)
      .borderRadius(8)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .onClick(() => {
        if (actionId === 0) {
          this.parseAndValidate();
        } else if (actionId === 1) {
          this.normalizeVhdl();
        } else if (actionId === 2) {
          this.generateTemplate();
        } else if (actionId === 3) {
          this.simulate();
        } else if (actionId === 4) {
          this.exportVhdl();
        }
      })
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(this.t('VHDL 编辑器', 'VHDL Editor'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.statusText)
            .fontSize(11)
            .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.t('返回', 'Back'))
          .fontSize(13)
          .fontColor(this.palette().label)
          .backgroundColor(this.palette().card)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.onBack();
          })
      }
      .width('100%')

      Scroll() {
        Row({ space: 6 }) {
          this.actionButton(this.t('解析/校验', 'Parse/Validate'), true, 0)
          this.actionButton(this.t('生成规范 VHDL', 'Normalize VHDL'), false, 1)
          this.actionButton(this.t('模板', 'Template'), false, 2)
          this.actionButton(this.t('仿真', 'Simulate'), false, 3)
          this.actionButton(this.t('导出/保存', 'Export/Save'), false, 4)
          Text(this.structExpanded ? this.t('收起结构化编辑', 'Hide structured editor') : this.t('结构化编辑', 'Structured editor'))
            .fontSize(12)
            .fontColor(ACCENT)
            .backgroundColor(this.palette().controlBg)
            .borderRadius(8)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .onClick(() => {
              this.structExpanded = !this.structExpanded;
            })
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')

      if (this.structExpanded) {
        Scroll() {
          this.structuredEditor()
        }
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Auto)
        .width('100%')
        .height(230)
      }

      TextArea({ text: this.sourceText, placeholder: this.t('在此输入 VHDL 源码（实体与结构体）', 'Enter VHDL source here (entity and architecture)') })
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(8)
        .width('100%')
        .layoutWeight(1)
        .onChange((value: string) => {
          this.sourceText = value;
        })

      Row({ space: 6 }) {
        Text(this.t('实体', 'Entity'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.entityText, placeholder: 'half_adder' })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.entityText = value;
          })
        Text(this.t('端口', 'Ports'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.portsText, placeholder: 'a:in,b:in,s:out,c:out' })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .borderRadius(8)
          .height(32)
          .layoutWeight(2)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.portsText = value;
          })
      }
      .width('100%')

      Row({ space: 6 }) {
        Text(this.t('激励', 'Stimulus'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.stimulusText, placeholder: this.t('a=1,b=0（逗号分隔）', 'a=1,b=0 (comma-separated)') })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.stimulusText = value;
          })
        Text(this.clockOn ? this.t('时钟上升沿：开', 'Rising clock edge: on') : this.t('时钟上升沿：关', 'Rising clock edge: off'))
          .fontSize(11)
          .fontColor(this.clockOn ? this.palette().onAccent : this.palette().label)
          .backgroundColor(this.clockOn ? ACCENT : this.palette().controlBg)
          .borderRadius(8)
          .padding({ left: 8, right: 8, top: 7, bottom: 7 })
          .onClick(() => {
            this.clockOn = !this.clockOn;
          })
      }
      .width('100%')

      Scroll() {
        Text(this.resultText)
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(this.resultError ? ERROR_TEXT : this.palette().label)
          .width('100%')
      }
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .width('100%')
      .height(130)
      .padding(8)
      .backgroundColor(this.palette().panel)
      .border({ width: 1, color: this.palette().border })
      .borderRadius(8)
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor(this.palette().panel)
  }
}
