import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - native Verilog workbench.
 *
 * Uses VerilogCore for parsing, validation, canonical printing and
 * VerilogSimulator for four-state combinational/sequential evaluation.
 * Export uses CircTextExporter (system DocumentViewPicker), so no storage
 * permission is required.
 */

import { common } from '@kit.AbilityKit';
import { Value } from '../core/Value';
import {
  Diagnostic,
  Direction,
  Port,
  VerilogModel,
  VerilogModule,
  VerilogParseResult,
  VerilogSimulator,
  parseVerilog
} from '../core/VerilogCore';
import { CircTextExporter } from './CircDocumentExport';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';

const SAMPLE_VERILOG: string =
  'module adder4 (\n' +
  '  input [3:0] a,\n' +
  '  input [3:0] b,\n' +
  '  output [3:0] sum,\n' +
  '  output cout\n' +
  ');\n' +
  '  wire c1, c2, c3;\n' +
  '  assign sum[0] = a[0] ^ b[0];\n' +
  '  assign c1 = a[0] & b[0];\n' +
  '  assign sum[1] = a[1] ^ b[1] ^ c1;\n' +
  '  assign c2 = (a[1] & b[1]) | (c1 & (a[1] ^ b[1]));\n' +
  '  assign sum[2] = a[2] ^ b[2] ^ c2;\n' +
  '  assign c3 = (a[2] & b[2]) | (c2 & (a[2] ^ b[2]));\n' +
  '  assign sum[3] = a[3] ^ b[3] ^ c3;\n' +
  '  assign cout = (a[3] & b[3]) | (c3 & (a[3] ^ b[3]));\n' +
  'endmodule\n';

interface VerilogChecked {
  parsed: VerilogParseResult;
  diagnostics: Diagnostic[];
  errors: number;
  warnings: number;
}

@Component
export struct VerilogWorkbenchPanel {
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


  /** Optional initial Verilog source; the sample 4-bit adder loads when blank. */
  @Prop initialText: string = '';
  /** Optional circuit name used for the suggested export file name. */
  @Prop circuitName: string = '';
  /** Called when the user taps back. */
  onBack: () => void = () => {};

  @State sourceText: string = SAMPLE_VERILOG;
  @State stimulusText: string = 'a=3,b=1';
  @State clockOn: boolean = false;
  @State statusText: string = 'Verilog 工作台';
  @State statusError: boolean = false;
  @State resultText: string = '';
  @State resultError: boolean = false;
  @State exporting: boolean = false;

  private initialized: boolean = false;

  aboutToAppear(): void {
    this.refreshPreferences();
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    const provided: string = this.initialText.trim();
    this.sourceText = provided.length > 0 ? this.initialText : SAMPLE_VERILOG;
    const name: string = this.circuitName.trim();
    if (name.length > 0) {
      this.statusText = this.t('Verilog 工作台 · ', 'Verilog Workbench · ') + name;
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

  private describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : this.t('未知错误', 'Unknown error');
    }
    return String(err);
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

  private static countErrors(diagnostics: Diagnostic[]): number {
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
      lines.push(kind + ' ' + d.line + ':' + d.column + ' · ' + d.message);
    }
    return lines.join('\n');
  }

  private checkSource(): VerilogChecked {
    const parsed: VerilogParseResult = parseVerilog(this.sourceText);
    const diagnostics: Diagnostic[] = parsed.diagnostics.slice();
    const semantic: Diagnostic[] = parsed.model.validate();
    for (let i: number = 0; i < semantic.length; i++) {
      diagnostics.push(semantic[i]);
    }
    const errors: number = VerilogWorkbenchPanel.countErrors(diagnostics);
    const checked: VerilogChecked = {
      parsed: parsed,
      diagnostics: diagnostics,
      errors: errors,
      warnings: diagnostics.length - errors
    };
    return checked;
  }

  private parseAndValidate(): void {
    try {
      const checked: VerilogChecked = this.checkSource();
      if (checked.errors === 0) {
        const modules: number = checked.parsed.model.modules.length;
        const summary: string = this.t('校验通过：', 'Validation passed: ') + modules + this.t(' 个模块，', ' modules, ') +
          checked.warnings + this.t(' 个警告', ' warnings');
        const details: string = this.formatDiagnostics(checked.diagnostics);
        this.setStatus(summary, false);
        this.showResult(details.length > 0 ? summary + '\n' + details : summary, false);
      } else {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + checked.errors + this.t(' 个错误，', ' errors, ') +
          checked.warnings + this.t(' 个警告', ' warnings');
        const details: string = this.formatDiagnostics(checked.diagnostics);
        this.setStatus(summary, true);
        this.showResult(details.length > 0 ? summary + '\n' + details : summary, true);
      }
    } catch (err) {
      const message: string = this.t('校验失败：', 'Validation failed: ') + this.describe(err);
      this.setStatus(message, true);
      this.showResult(message, true);
    }
  }

  private normalizeVerilog(): void {
    try {
      const checked: VerilogChecked = this.checkSource();
      if (checked.errors > 0) {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + checked.errors + this.t(' 个错误', ' errors');
        this.setStatus(summary, true);
        this.showResult(summary + '\n' +
          this.formatDiagnostics(checked.diagnostics), true);
        return;
      }
      const pretty: string = checked.parsed.model.toVerilog();
      this.sourceText = pretty;
      this.setStatus(this.t('已生成规范 Verilog', 'Normalized Verilog generated'), false);
      this.showResult(pretty, false);
    } catch (err) {
      const message: string = this.t('生成失败：', 'Generation failed: ') + this.describe(err);
      this.setStatus(message, true);
      this.showResult(message, true);
    }
  }

  private clearSource(): void {
    this.sourceText = '';
    this.stimulusText = '';
    this.setStatus(this.t('已清空', 'Cleared'), false);
    this.showResult('', false);
  }

  private static digitValue(ch: string, base: number): number {
    const code: number = ch.charCodeAt(0);
    let digit: number = -1;
    if (code >= 48 && code <= 57) {
      digit = code - 48;
    } else if (code >= 97 && code <= 102) {
      digit = code - 87;
    } else if (code >= 65 && code <= 70) {
      digit = code - 55;
    }
    if (digit < 0 || digit >= base) {
      return -1;
    }
    return digit;
  }

  private static emptyKnown(width: number): Value {
    const values: boolean[] = new Array<boolean>(width).fill(false);
    return Value.known(width, values);
  }

  /**
   * Parses stimulus values: decimal literals ("3"), binary/octal/hex with a
   * base prefix ("0b1010", "0xAF", "0o17"), or Verilog style literals
   * ("4'b1010", "8'hA5", "'d9"). Single-letter x/z/u/- yields unknown bits.
   */
  private parseStimulusValue(port: Port, raw: string): Value {
    const width: number = port.width();
    let text: string = raw.trim();
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      text = text.substring(1, text.length - 1).trim();
    }
    if (text.length === 0) {
      throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
    }
    const lower: string = text.toLowerCase();
    if (lower === 'x' || lower === 'z' || lower === 'u' || lower === '-' || lower === '?') {
      return Value.unknown(width);
    }
    let base: number = 0;
    let digits: string = '';
    if (lower.startsWith('0b')) {
      base = 2;
      digits = lower.substring(2);
    } else if (lower.startsWith('0o')) {
      base = 8;
      digits = lower.substring(2);
    } else if (lower.startsWith('0x')) {
      base = 16;
      digits = lower.substring(2);
    } else if (lower.startsWith('0d')) {
      base = 10;
      digits = lower.substring(2);
    } else if (lower.indexOf('\'') >= 0) {
      const quote: number = lower.indexOf('\'');
      const sizePart: string = lower.substring(0, quote);
      if (sizePart.length > 0) {
        if (!/^[0-9]+$/.test(sizePart) || Number(sizePart) !== width) {
          throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
        }
      }
      if (quote + 2 > lower.length) {
        throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
      }
      const conv: string = lower.charAt(quote + 1);
      digits = lower.substring(quote + 2);
      if (conv === 'b') {
        base = 2;
      } else if (conv === 'o') {
        base = 8;
      } else if (conv === 'h') {
        base = 16;
      } else if (conv === 'd') {
        base = 10;
      } else {
        throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
      }
    } else if (/^[0-9]+$/.test(lower)) {
      base = 10;
      digits = lower;
    } else if (/^[0-9a-f]+$/.test(lower)) {
      base = 16;
      digits = lower;
    } else {
      throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
    }
    digits = digits.replace(/_/g, '');
    if (digits.length === 0) {
      throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
    }
    if (base === 10) {
      if (!/^[0-9]+$/.test(digits)) {
        throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
      }
      const bitList: number[] = [];
      let dec: string = digits.replace(/^0+/, '');
      while (dec.length > 0) {
        let rem: number = 0;
        let next: string = '';
        for (let i: number = 0; i < dec.length; i++) {
          const cur: number = rem * 10 + (dec.charCodeAt(i) - 48);
          const q: number = Math.floor(cur / 2);
          rem = cur % 2;
          if (next.length > 0 || q > 0) {
            next += q.toString();
          }
        }
        bitList.push(rem);
        if (bitList.length > width) {
          throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
        }
        dec = next;
      }
      let decValue: Value = VerilogWorkbenchPanel.emptyKnown(width);
      for (let b: number = 0; b < bitList.length; b++) {
        if (bitList[b] !== 0) {
          decValue = decValue.set(b, Value.TRUE);
        }
      }
      return decValue;
    }
    const bitsPerDigit: number = base === 2 ? 1 : (base === 8 ? 3 : 4);
    let value: Value = VerilogWorkbenchPanel.emptyKnown(width);
    let bitPos: number = 0;
    for (let i: number = digits.length - 1; i >= 0; i--) {
      const ch: string = digits.charAt(i);
      if (ch === 'x' || ch === 'z' || ch === '?' || ch === 'u') {
        for (let b: number = 0; b < bitsPerDigit; b++) {
          if (bitPos + b < width) {
            value = value.set(bitPos + b, Value.UNKNOWN);
          }
        }
        bitPos += bitsPerDigit;
        continue;
      }
      const digit: number = VerilogWorkbenchPanel.digitValue(ch, base);
      if (digit < 0) {
        throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
      }
      for (let b: number = 0; b < bitsPerDigit; b++) {
        const one: boolean = ((digit >> b) & 1) !== 0;
        if (bitPos + b >= width) {
          if (one) {
            throw new Error(this.t('端口 ', 'Port ') + port.name + this.t(' 的值无效：', ' has an invalid value: ') + raw);
          }
          continue;
        }
        value = value.set(bitPos + b, one ? Value.TRUE : Value.FALSE);
      }
      bitPos += bitsPerDigit;
    }
    return value;
  }

  private static formatValue(name: string, value: Value): string {
    let line: string = name + ' = ' + value.toBinaryString();
    if (value.width() > 1) {
      line += ' (0x' + value.toHexString() + ')';
    }
    return line;
  }

  private simulate(): void {
    try {
      const checked: VerilogChecked = this.checkSource();
      if (checked.errors > 0) {
        const summary: string = this.t('校验失败：', 'Validation failed: ') + checked.errors + this.t(' 个错误', ' errors');
        this.setStatus(summary, true);
        this.showResult(summary + '\n' +
          this.formatDiagnostics(checked.diagnostics), true);
        return;
      }
      const model: VerilogModel = checked.parsed.model;
      if (model.modules.length === 0) {
        this.setStatus(this.t('没有可仿真的模块', 'No module available to simulate'), true);
        return;
      }
      const simulator: VerilogSimulator = new VerilogSimulator(model);
      const module: VerilogModule = model.modules[0];
      const inputByLower: Map<string, Port> = new Map<string, Port>();
      for (let i: number = 0; i < module.ports.length; i++) {
        const port: Port = module.ports[i];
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
          stimulus.set(port.name, this.parseStimulusValue(port, valueText));
        }
      }
      for (let i: number = 0; i < module.ports.length; i++) {
        const port: Port = module.ports[i];
        if ((port.direction === Direction.IN || port.direction === Direction.INOUT) &&
          !stimulus.has(port.name)) {
          stimulus.set(port.name, Value.unknown(port.width()));
        }
      }
      const outputs: Map<string, Value> = this.clockOn
        ? simulator.evaluateClock(stimulus, true)
        : simulator.evaluate(stimulus);
      const inParts: string[] = [];
      stimulus.forEach((value: Value, key: string) => {
        inParts.push(VerilogWorkbenchPanel.formatValue(key, value));
      });
      const outLines: string[] = [];
      const keys: string[] = Array.from(outputs.keys());
      for (let i: number = 0; i < keys.length; i++) {
        const outValue: Value | undefined = outputs.get(keys[i]);
        if (outValue !== undefined) {
          outLines.push(VerilogWorkbenchPanel.formatValue(keys[i], outValue));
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
      const message: string = this.t('仿真失败：', 'Simulation failed: ') + this.describe(err);
      this.setStatus(message, true);
      this.showResult(message, true);
    }
  }

  private async exportVerilog(): Promise<void> {
    if (this.exporting) {
      return;
    }
    if (this.sourceText.trim().length === 0) {
      this.setStatus(this.t('没有可导出的 Verilog 源码', 'No Verilog source to export'), true);
      return;
    }
    this.exporting = true;
    try {
      let base: string = this.circuitName.trim();
      if (base.length === 0) {
        try {
          const parsed: VerilogParseResult = parseVerilog(this.sourceText);
          if (parsed.model.modules.length > 0) {
            base = parsed.model.modules[0].name;
          }
        } catch (err) {
          base = '';
        }
      }
      if (base.length === 0) {
        base = 'circuit';
      }
      base = VerilogWorkbenchPanel.sanitizeFileName(base);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const choices: string[] = ['Verilog 源码 (.v)|.v'];
      const uri: string | null = await CircTextExporter.saveText(context, this.sourceText,
        base, '.v', 'circuit.v', choices);
      if (uri === null) {
        this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
        return;
      }
      this.setStatus(this.t('已导出：', 'Exported: ') + CircTextExporter.fileName(base, '.v', 'circuit.v'), false);
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + this.describe(err), true);
    } finally {
      this.exporting = false;
    }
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
          this.normalizeVerilog();
        } else if (actionId === 2) {
          this.simulate();
        } else if (actionId === 3) {
          this.clearSource();
        } else if (actionId === 4) {
          this.exportVerilog();
        }
      })
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(this.t('Verilog 工作台', 'Verilog Workbench'))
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
          this.actionButton(this.t('规范化输出', 'Normalize output'), false, 1)
          this.actionButton(this.t('仿真', 'Simulate'), false, 2)
          this.actionButton(this.t('清空', 'Clear'), false, 3)
          this.actionButton(this.t('导出 Verilog', 'Export Verilog'), false, 4)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')

      TextArea({ text: this.sourceText, placeholder: this.t('在此输入 Verilog 源码（module / endmodule）', 'Enter Verilog source here (module / endmodule)') })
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
        Text(this.t('激励', 'Stimulus'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.stimulusText, placeholder: this.t('a=3,b=1,clk=1（逗号分隔）', 'a=3,b=1,clk=1 (comma-separated)') })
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
