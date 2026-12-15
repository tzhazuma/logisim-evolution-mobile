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

  private initialized: boolean = false;

  aboutToAppear(): void {
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    const provided: string = this.initialText.trim();
    this.sourceText = provided.length > 0 ? this.initialText : SAMPLE_VHDL;
    const name: string = this.circuitName.trim();
    if (name.length > 0) {
      this.entityText = VhdlEditorPanel.sanitizeEntity(name);
      this.statusText = 'VHDL 编辑器 · ' + name;
    }
  }

  private setStatus(message: string, error: boolean): void {
    this.statusText = message;
    this.statusError = error;
  }

  private showResult(text: string, error: boolean): void {
    this.resultText = text;
    this.resultError = error;
  }

  private static describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : '未知错误';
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
      const kind: string = d.error ? '错误' : '警告';
      lines.push(kind + ' 第 ' + d.line + ' 行 第 ' + d.column + ' 列：' + d.message);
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
        const summary: string = '校验通过：' + entities + ' 个实体，' + arches +
          ' 个结构体，' + warnings + ' 个警告';
        const text: string = warnings > 0 ? summary + '\n' + this.formatDiagnostics(diagnostics) :
          summary;
        this.setStatus(summary, false);
        this.showResult(text, false);
      } else {
        const summary: string = '校验失败：' + errors + ' 个错误，' + warnings + ' 个警告';
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
      }
    } catch (err) {
      this.setStatus('校验失败：' + VhdlEditorPanel.describe(err), true);
      this.showResult('校验失败：' + VhdlEditorPanel.describe(err), true);
    }
  }

  private normalizeVhdl(): void {
    try {
      const parsed: VhdlParseResult = VhdlCore.parse(this.sourceText);
      const diagnostics: Diagnostic[] = this.collectDiagnostics(parsed);
      const errors: number = this.countErrors(diagnostics);
      if (errors > 0) {
        const summary: string = '校验失败：' + errors + ' 个错误';
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
        return;
      }
      const pretty: string = VhdlCore.toVhdl(parsed.model);
      this.sourceText = pretty;
      this.onSourceChanged(pretty);
      this.setStatus('已生成规范 VHDL', false);
      this.showResult(pretty, false);
    } catch (err) {
      this.setStatus('生成失败：' + VhdlEditorPanel.describe(err), true);
      this.showResult('生成失败：' + VhdlEditorPanel.describe(err), true);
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
            this.setStatus('端口格式无效：' + token + '（应为 name:in|out|inout[:width]）', true);
            return;
          }
          const direction: Direction | null = this.parseDirection(
            parts[1].trim().toLowerCase());
          if (direction === null) {
            this.setStatus('端口格式无效：' + token + '（应为 name:in|out|inout[:width]）', true);
            return;
          }
          let width: number = 1;
          if (parts.length === 3) {
            const widthText: string = parts[2].trim();
            if (!/^\d+$/.test(widthText)) {
              this.setStatus('端口 ' + parts[0].trim() + ' 的位宽无效（1–64）', true);
              return;
            }
            width = Number(widthText);
            if (!Number.isSafeInteger(width) || width < 1 || width > 64) {
              this.setStatus('端口 ' + parts[0].trim() + ' 的位宽无效（1–64）', true);
              return;
            }
          }
          ports.push(VhdlCore.port(parts[0].trim().toLowerCase(), direction, width));
        }
      }
      const text: string = VhdlCore.template(entityName, ports);
      this.sourceText = text;
      this.onSourceChanged(text);
      const shownName: string = entityName.length === 0 ? 'circuit' : entityName;
      this.setStatus('已生成模板：实体 ' + shownName + '，' + ports.length + ' 个端口', false);
      this.showResult(text, false);
    } catch (err) {
      this.setStatus('生成模板失败：' + VhdlEditorPanel.describe(err), true);
    }
  }

  private static parseValue(port: Port, raw: string): Value {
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
      throw new Error('端口 ' + port.name + ' 的值无效：' + raw);
    }
    if (text.length === 0 || text.length > width) {
      throw new Error('端口 ' + port.name + ' 的值无效：' + raw);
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
        throw new Error('端口 ' + port.name + ' 的值无效：' + raw);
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
        const summary: string = '校验失败：' + errors + ' 个错误';
        this.setStatus(summary, true);
        this.showResult(summary + '\n' + this.formatDiagnostics(diagnostics), true);
        return;
      }
      const model: VhdlModel = parsed.model;
      if (model.entities.length === 0) {
        this.setStatus('没有可仿真的实体', true);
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
            this.setStatus('激励格式无效：' + token + '（应为 name=value）', true);
            return;
          }
          const name: string = token.substring(0, eq).trim().toLowerCase();
          const valueText: string = token.substring(eq + 1).trim();
          const port: Port | undefined = inputByLower.get(name);
          if (port === undefined) {
            this.setStatus('未知输入端口：' + name, true);
            return;
          }
          stimulus.set(port.name, VhdlEditorPanel.parseValue(port, valueText));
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
        outLines.push('（没有输出端口）');
      }
      const mode: string = this.clockOn ? '时钟上升沿' : '组合逻辑';
      let head: string = mode;
      if (inParts.length > 0) {
        head += ' · ' + inParts.join(', ');
      }
      head += simulator.isSequential() ? ' · 时序' : ' · 组合';
      const lastError: string = simulator.lastErrorMessage();
      if (lastError !== undefined && lastError.length > 0) {
        head += ' · ' + lastError;
      }
      this.setStatus('仿真完成', false);
      this.showResult('仿真结果（' + head + '）\n' + outLines.join('\n'), false);
    } catch (err) {
      this.setStatus('仿真失败：' + VhdlEditorPanel.describe(err), true);
      this.showResult('仿真失败：' + VhdlEditorPanel.describe(err), true);
    }
  }

  private async exportVhdl(): Promise<void> {
    if (this.exporting) {
      return;
    }
    if (this.sourceText.trim().length === 0) {
      this.setStatus('没有可导出的 VHDL 源码', true);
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
        this.setStatus('已取消导出', false);
        return;
      }
      this.setStatus('已导出：' + CircTextExporter.fileName(base, '.vhd', 'circuit.vhd'), false);
    } catch (err) {
      this.setStatus('保存失败：' + VhdlEditorPanel.describe(err), true);
    } finally {
      this.exporting = false;
    }
  }

  @Builder
  actionButton(label: string, accent: boolean, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(accent ? '#0b1220' : ACCENT)
      .backgroundColor(accent ? ACCENT : '#16233a')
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
          Text('VHDL 编辑器')
            .fontSize(17)
            .fontWeight(700)
            .fontColor(TEXT)
          Text(this.statusText)
            .fontSize(11)
            .fontColor(this.statusError ? ERROR_TEXT : MUTED)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('返回')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .backgroundColor(CARD_BG)
          .border({ width: 1, color: BORDER })
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.onBack();
          })
      }
      .width('100%')

      Scroll() {
        Row({ space: 6 }) {
          this.actionButton('解析/校验', true, 0)
          this.actionButton('生成规范 VHDL', false, 1)
          this.actionButton('模板', false, 2)
          this.actionButton('仿真', false, 3)
          this.actionButton('导出/保存', false, 4)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')

      TextArea({ text: this.sourceText, placeholder: '在此输入 VHDL 源码（实体与结构体）' })
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor(TEXT)
        .placeholderColor('#64748b')
        .backgroundColor(CARD_DARK)
        .border({ width: 1, color: BORDER })
        .borderRadius(8)
        .width('100%')
        .layoutWeight(1)
        .onChange((value: string) => {
          this.sourceText = value;
        })

      Row({ space: 6 }) {
        Text('实体')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.entityText, placeholder: 'half_adder' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(CARD_DARK)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.entityText = value;
          })
        Text('端口')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.portsText, placeholder: 'a:in,b:in,s:out,c:out' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(CARD_DARK)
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
        Text('激励')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.stimulusText, placeholder: 'a=1,b=0（逗号分隔）' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(CARD_DARK)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.stimulusText = value;
          })
        Text(this.clockOn ? '时钟上升沿：开' : '时钟上升沿：关')
          .fontSize(11)
          .fontColor(this.clockOn ? '#0b1220' : '#cbd5e1')
          .backgroundColor(this.clockOn ? ACCENT : '#16233a')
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
          .fontColor(this.resultError ? ERROR_TEXT : '#cbd5e1')
          .width('100%')
      }
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .width('100%')
      .height(130)
      .padding(8)
      .backgroundColor(CARD_DARK)
      .border({ width: 1, color: BORDER })
      .borderRadius(8)
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor(PANEL_BG)
  }
}
