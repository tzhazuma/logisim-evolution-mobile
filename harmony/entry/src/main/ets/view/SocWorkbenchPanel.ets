import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CircFileStore } from '../core/CircFileStore';
import { SocAssembler, SocAssemblyResult, SocDiagnostic, SocLineMapEntry } from '../core/SocAssembler';
import { SocDisassembler } from '../core/SocDisassembler';
import { SocReferenceCpu } from '../core/SocReferenceCpu';
import { SocDebugSession, SocRunResult } from './SocDebugSession';

const PANEL_BG: string = '#050a12';
const CARD_BG: string = '#111c2e';
const INPUT_BG: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';
const OK_TEXT: string = '#4ade80';
const MAX_STEPS: number = 100000;
const PICKER_CANCELLED_CODE: number = 13900042;

const ABI_NAMES: string[] = [
  'zero', 'ra', 'sp', 'gp', 'tp', 't0', 't1', 't2',
  's0', 's1', 'a0', 'a1', 'a2', 'a3', 'a4', 'a5',
  'a6', 'a7', 's2', 's3', 's4', 's5', 's6', 's7',
  's8', 's9', 's10', 's11', 't3', 't4', 't5', 't6'
];

const SAMPLE_PROGRAM: string = '# RV32IM 示例：计算 1+2+...+10，结果存入 a0\n' +
  '    .org 0x00000000\n' +
  'start:\n' +
  '    li    t0, 1        # i = 1\n' +
  '    li    t1, 11       # 上限\n' +
  '    li    a0, 0        # sum = 0\n' +
  'loop:\n' +
  '    add   a0, a0, t0   # sum += i\n' +
  '    addi  t0, t0, 1    # i++\n' +
  '    blt   t0, t1, loop\n' +
  '    ebreak             # 停机\n';

@Component
export struct SocWorkbenchPanel {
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
    const zhOutput: string = '就绪。点击「汇编」生成机器码，点击「运行」参考执行。';
    if (this.output === zhOutput || this.output === 'Ready. Tap "Assemble" to generate machine code, and "Run" to execute on the reference CPU.') {
      this.output = this.t(zhOutput, 'Ready. Tap "Assemble" to generate machine code, and "Run" to execute on the reference CPU.');
    }
    const zhStatus: string = 'SoC 汇编工作台 · RV32IM';
    if (this.status === zhStatus || this.status === 'SoC Assembly Workbench · RV32IM') {
      this.status = this.t(zhStatus, 'SoC Assembly Workbench · RV32IM');
    }
    const zhTrace: string = '调试轨迹为空。设置断点、运行/单步或注入内存后在此显示。';
    if (this.traceText === zhTrace || this.traceText === 'Trace is empty. Set a breakpoint, run/step, or inject memory to see entries here.') {
      this.traceText = this.t(zhTrace, 'Trace is empty. Set a breakpoint, run/step, or inject memory to see entries here.');
    }
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
  }


  onBack: () => void = () => {};

  @State source: string = SAMPLE_PROGRAM;
  @State output: string = '就绪。点击「汇编」生成机器码，点击「运行」参考执行。';
  @State status: string = 'SoC 汇编工作台 · RV32IM';
  @State statusError: boolean = false;
  @State bpInput: string = '';
  @State memAddrInput: string = '0x00001000';
  @State memValueInput: string = '0x12345678';
  @State memByte: boolean = false;
  @State traceText: string = '调试轨迹为空。设置断点、运行/单步或注入内存后在此显示。';

  private lastResult: SocAssemblyResult | null = null;
  private cpu: SocReferenceCpu | null = null;
  private debugSession: SocDebugSession | null = null;
  private busy: boolean = false;

  private setStatus(text: string, error: boolean): void {
    this.status = text;
    this.statusError = error;
  }

  private pad8(value: number): string {
    let text: string = (value >>> 0).toString(16).toUpperCase();
    while (text.length < 8) {
      text = '0' + text;
    }
    return text;
  }

  private assembleInternal(): boolean {
    const result: SocAssemblyResult = SocAssembler.assemble(this.source);
    this.lastResult = result;
    this.cpu = null;
    this.debugSession = null;
    if (!result.ok()) {
      const errors: SocDiagnostic[] = result.errors();
      let text: string = this.t('汇编失败（', 'Assembly failed (') + errors.length + this.t(' 个错误）：', ' errors):') + '\n';
      for (let i: number = 0; i < errors.length; i++) {
        const d: SocDiagnostic = errors[i];
        text += '  ' + this.t('第 ', '') + d.line + this.t(' 行，第 ', ' line, column ') + d.column + this.t(' 列: ', ': ') + d.message + '\n';
      }
      this.output = text;
      this.setStatus(this.t('汇编失败：', 'Assembly failed: ') + errors.length + this.t(' 个错误', ' errors'), true);
      return false;
    }
    return true;
  }

  private ensureAssembled(): boolean {
    if (this.lastResult !== null) {
      return true;
    }
    return this.assembleInternal();
  }

  private appendHex(): string {
    const result: SocAssemblyResult | null = this.lastResult;
    if (result === null) {
      return '';
    }
    const words: number[] = result.words();
    if (words.length === 0) {
      return this.t('  (空镜像)', '  (empty image)') + '\n';
    }
    let text: string = '@' + this.pad8(result.origin()) + '\n';
    for (let i: number = 0; i < words.length; i++) {
      text += this.pad8(words[i]);
      text += ((i & 7) === 7 || i === words.length - 1) ? '\n' : ' ';
    }
    return text;
  }

  private assembleAndReport(): void {
    if (!this.assembleInternal()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    let text: string = this.t('汇编成功', 'Assembly succeeded') + '\n' +
      this.t('起始地址: 0x', 'Origin: 0x') + this.pad8(result.origin()) + '\n' +
      this.t('指令数: ', 'Instructions: ') + result.wordCount() + '\n' +
      this.t('字节数: ', 'Bytes: ') + (result.wordCount() * 4) + '\n' +
      'CRC32: 0x' + this.pad8(result.crc32()) + '\n' +
      this.t('符号数: ', 'Symbols: ') + result.labels().size + '\n\n' + this.t('符号表:', 'Symbol table:') + '\n';
    let labelCount: number = 0;
    result.labels().forEach((value: number, key: string) => {
      labelCount++;
      let addr: string = this.pad8(value);
      text += '  ' + key + ' 0x' + addr + '\n';
    });
    if (labelCount === 0) {
      text += this.t('  (无)', '  (none)') + '\n';
    }
    text += '\nHEX:\n' + this.appendHex();
    this.output = text;
    this.setStatus(this.t('汇编成功：', 'Assembly succeeded: ') + result.wordCount() + this.t(' 条指令，起始地址 0x', ' instructions, origin 0x') +
      this.pad8(result.origin()), false);
  }

  private showDisassembly(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    this.output = SocDisassembler.formatResultListing(result);
    this.setStatus(this.t('反汇编 Listing（', 'Disassembly listing (') + result.wordCount() + this.t(' 条指令）', ' instructions)'), false);
  }

  private showListing(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    this.output = SocDisassembler.formatListingWithSource(result);
    this.setStatus(this.t('带源码行号的 Listing', 'Listing with source line numbers'), false);
  }

  private ensureCpu(): SocReferenceCpu | null {
    if (this.cpu !== null) {
      return this.cpu;
    }
    if (!this.ensureAssembled()) {
      return null;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    const target: SocReferenceCpu = new SocReferenceCpu();
    target.loadWords(result.origin(), result.words());
    target.reset(result.origin());
    this.cpu = target;
    this.debugSession = new SocDebugSession(target);
    return target;
  }

  private ensureSession(): SocDebugSession | null {
    if (this.debugSession !== null) {
      return this.debugSession;
    }
    this.ensureCpu();
    return this.debugSession;
  }

  private refreshTrace(): void {
    if (this.debugSession === null) {
      this.traceText = this.t('调试轨迹为空。设置断点、运行/单步或注入内存后在此显示。', 'Trace is empty. Set a breakpoint, run/step, or inject memory to see entries here.');
      return;
    }
    this.traceText = this.debugSession.formatTrace();
  }

  private parseNumber(raw: string): number | null {
    let text: string = raw.trim();
    if (text.length === 0) {
      return null;
    }
    let negative: boolean = false;
    if (text.startsWith('-')) {
      negative = true;
      text = text.substring(1);
    }
    let value: number = NaN;
    if (text.startsWith('0x') || text.startsWith('0X')) {
      const body: string = text.substring(2);
      if (!/^[0-9a-fA-F]+$/.test(body)) {
        return null;
      }
      value = parseInt(body, 16);
    } else if (/^[0-9]+$/.test(text)) {
      value = parseInt(text, 10);
    } else if (/^[0-9a-fA-F]+$/.test(text)) {
      value = parseInt(text, 16);
    } else {
      return null;
    }
    if (isNaN(value)) {
      return null;
    }
    const signed: number = negative ? -value : value;
    return signed | 0;
  }

  private addBreakpointFromInput(): void {
    const raw: string = this.bpInput.trim();
    if (raw.length === 0) {
      this.setStatus(this.t('请输入断点：源码行号、标签或 0x 地址', 'Enter a breakpoint: source line, label, or 0x address'), true);
      return;
    }
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    let address: number = -1;
    if (raw.startsWith('0x') || raw.startsWith('0X') || /^[0-9]+$/.test(raw)) {
      const parsed: number | null = this.parseNumber(raw);
      if (parsed === null) {
        this.setStatus(this.t('无法解析断点：', 'Cannot parse breakpoint: ') + raw, true);
        return;
      }
      if (/^[0-9]+$/.test(raw)) {
        let found: boolean = false;
        const map: SocLineMapEntry[] = result.lineMap();
        for (let i: number = 0; i < map.length; i++) {
          if (map[i].line === parsed) {
            address = map[i].address;
            found = true;
            break;
          }
        }
        if (!found) {
          this.setStatus(this.t('第 ', 'Line ') + parsed + this.t(' 行未生成任何指令', ' generated no instructions'), true);
          return;
        }
      } else {
        address = parsed;
      }
    } else {
      const label: number | undefined = result.labels().get(raw);
      if (label !== undefined) {
        address = label;
      } else {
        const parsed: number | null = this.parseNumber(raw);
        if (parsed === null) {
          this.setStatus(this.t('无法解析断点：', 'Cannot parse breakpoint: ') + raw, true);
          return;
        }
        address = parsed;
      }
    }
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    session.addBreakpoint(address);
    this.refreshTrace();
    this.setStatus(this.t('已设置断点 @ 0x', 'Breakpoint set @ 0x') + this.pad8(address), false);
  }

  private clearBreakpoints(): void {
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    session.clearBreakpoints();
    this.refreshTrace();
    this.setStatus(this.t('已清除全部断点', 'All breakpoints cleared'), false);
  }

  private togglePcBreakpoint(): void {
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    const pc: number = session.cpuRef().pc();
    const added: boolean = session.toggleBreakpoint(pc);
    this.refreshTrace();
    this.setStatus((added ? this.t('已设置', 'Set ') : this.t('已移除', 'Removed ')) + this.t('断点 @ PC=0x', 'breakpoint @ PC=0x') + this.pad8(pc), false);
  }

  private runToBreakpoint(): void {
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    if (session.breakpointCount() === 0) {
      this.setStatus(this.t('运行到断点：尚未设置断点', 'Run to breakpoint: no breakpoints set'), true);
      return;
    }
    const result: SocRunResult = session.run(MAX_STEPS, true);
    let header: string = '';
    if (result.hitBreakpoint) {
      header = this.t('断点命中 @ 0x', 'Breakpoint hit @ 0x') + this.pad8(result.breakpointAddress) +
        this.t('（步 ', ' (step ') + session.lastHitStep() + ')';
    } else if (result.halted) {
      header = this.t('运行结束（未命中后续断点）：执行 ', 'Run finished (no later breakpoint hit): executed ') + result.executed + this.t(' 条指令', ' instructions');
    } else if (result.reachedStepLimit) {
      header = this.t('到达步数上限 ', 'Reached step limit ') + MAX_STEPS + this.t('，执行 ', ', executed ') + result.executed + this.t(' 条指令', ' instructions');
    } else {
      header = this.t('运行结束：执行 ', 'Run finished: executed ') + result.executed + this.t(' 条指令', ' instructions');
    }
    this.renderCpuState(session.cpuRef(), header);
  }

  private injectMemory(): void {
    const address: number | null = this.parseNumber(this.memAddrInput);
    const value: number | null = this.parseNumber(this.memValueInput);
    if (address === null || value === null) {
      this.setStatus(this.t('请输入有效的地址和值（如 0x00001000 / 0x1234）', 'Enter a valid address and value (e.g. 0x00001000 / 0x1234)'), true);
      return;
    }
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    if (this.memByte) {
      session.injectByte(address, value);
      this.setStatus(this.t('已注入字节 0x', 'Injected byte 0x') + this.pad8(value & 0xFF) + ' -> 0x' +
        this.pad8(address), false);
    } else {
      session.injectWord(address, value);
      this.setStatus(this.t('已注入字 0x', 'Injected word 0x') + this.pad8(value) + ' -> 0x' + this.pad8(address), false);
    }
    this.refreshTrace();
  }

  private downloadToMemory(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    const words: number[] = result.words();
    const origin: number = result.origin();
    const target: SocReferenceCpu = session.cpuRef();
    session.loadImage(origin, words);
    target.reset(origin);
    this.refreshTrace();
    this.output = this.t('已下载映像到参考 CPU 内存', 'Image downloaded to reference CPU memory') + '\n' +
      this.t('加载地址: 0x', 'Load address: 0x') + this.pad8(origin) + '\n' +
      this.t('指令数: ', 'Instructions: ') + words.length + '\n' + this.t('字节数: ', 'Bytes: ') + (words.length * 4) + '\n' +
      this.t('复位后 PC: 0x', 'PC after reset: 0x') + this.pad8(target.pc()) + '\n\n' +
      this.t('说明：仅加载到内置 RV32IM 参考模拟器内存（供运行/单步/断点调试使用），并非硬件烧录。当前未接入实体 SoC 硬件适配器，无法将映像写入真实硬件；可导出 HEX/BIN 供外部工具加载。',
        'Note: this only loads into the built-in RV32IM reference simulator memory (for run/step/breakpoint debugging), not hardware flashing. No physical SoC adapter is connected, so the image cannot be written to real hardware; export HEX/BIN for external tools.') + '\n';
    this.setStatus(this.t('已下载 ', 'Loaded ') + words.length + this.t(' 字到参考 CPU 内存 @ 0x', ' words into reference CPU memory @ 0x') + this.pad8(origin) +
      this.t('（非硬件烧录）', ' (not hardware flashing)'), false);
  }

  private clearTrace(): void {
    if (this.debugSession !== null) {
      this.debugSession.clearTrace();
    }
    this.refreshTrace();
    this.setStatus(this.t('已清空调试轨迹', 'Debug trace cleared'), false);
  }

  private runProgram(): void {
    const target: SocReferenceCpu | null = this.ensureCpu();
    if (target === null) {
      return;
    }
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    const result: SocRunResult = session.run(MAX_STEPS, false);
    const header: string = result.reachedStepLimit
      ? this.t('到达步数上限 ', 'Reached step limit ') + MAX_STEPS + this.t('，执行 ', ', executed ') + result.executed + this.t(' 条指令', ' instructions')
      : this.t('运行结束：执行 ', 'Run finished: executed ') + result.executed + this.t(' 条指令', ' instructions');
    this.renderCpuState(target, header);
  }

  private stepProgram(): void {
    const target: SocReferenceCpu | null = this.ensureCpu();
    if (target === null) {
      return;
    }
    if (target.halted()) {
      this.renderCpuState(target, this.t('CPU 已停机，请先重置', 'CPU is halted; reset first'));
      return;
    }
    const session: SocDebugSession | null = this.ensureSession();
    if (session === null) {
      return;
    }
    const executed: boolean = session.stepTraced();
    const header: string = !executed ? this.t('单步执行失败', 'Single step failed')
      : (session.isBreakpointHit()
        ? this.t('单步命中断点 @ 0x', 'Step hit breakpoint @ 0x') + this.pad8(session.hitAddressValue())
        : this.t('单步执行完成', 'Single step completed'));
    this.renderCpuState(target, header);
  }

  private resetCpu(): void {
    this.cpu = null;
    this.debugSession = null;
    this.refreshTrace();
    this.output = this.t('已重置 CPU 状态。', 'CPU state reset.');
    this.setStatus(this.t('已重置', 'Reset'), false);
  }

  private renderCpuState(target: SocReferenceCpu, header: string): void {
    let text: string = header + '\n' +
      'PC: 0x' + this.pad8(target.pc()) + '\n' +
      this.t('步数: ', 'Steps: ') + target.stepCount() + '\n' +
      this.t('停机: ', 'Halted: ') + (target.halted() ? this.t('是', 'yes') : this.t('否', 'no')) + '\n';
    const reason: string = target.exitReason();
    text += this.t('结束原因: ', 'Exit reason: ') + (reason.length === 0 ? '-' : reason) + '\n';
    const error: string = target.lastError();
    if (error.length > 0) {
      text += this.t('错误: ', 'Error: ') + error + '\n';
    }
    text += '\n';
    const regs: number[] = target.registers();
    for (let i: number = 0; i < 32; i++) {
      const value: number = i < regs.length ? regs[i] : 0;
      let indexText: string = '' + i;
      while (indexText.length < 2) {
        indexText = ' ' + indexText;
      }
      let nameText: string = ABI_NAMES[i];
      while (nameText.length < 4) {
        nameText += ' ';
      }
      text += 'x' + indexText + ' ' + nameText + ' = 0x' + this.pad8(value);
      text += (i % 2 === 1) ? '\n' : '    ';
    }
    this.output = text;
    this.refreshTrace();
    this.setStatus(header + ' · PC=0x' + this.pad8(target.pc()), false);
  }

  private async exportText(content: string, fileName: string, suffix: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = [suffix];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, content);
      this.setStatus(this.t('已导出 ', 'Exported ') + fileName, false);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.setStatus(this.t('导出失败：', 'Export failed: ') + (error.message ? error.message : this.t('未知错误', 'Unknown error')), true);
    } finally {
      this.busy = false;
    }
  }

  private exportHex(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    this.exportText(this.appendHex(), 'program.hex', 'HEX 文件 (.hex)|.hex');
  }

  private exportListing(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    this.exportText(SocDisassembler.formatListingWithSource(result),
      'program.lss', 'Listing 文件 (.lss)|.lss');
  }

  private exportBinary(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    const words: number[] = result.words();
    const bytes: Uint8Array = new Uint8Array(words.length * 4);
    for (let i: number = 0; i < words.length; i++) {
      const word: number = words[i];
      bytes[i * 4] = word & 0xFF;
      bytes[i * 4 + 1] = (word >>> 8) & 0xFF;
      bytes[i * 4 + 2] = (word >>> 16) & 0xFF;
      bytes[i * 4 + 3] = (word >>> 24) & 0xFF;
    }
    const buffer: ArrayBuffer = bytes.buffer as ArrayBuffer;
    this.exportBytes(buffer, 'program.bin', '二进制镜像 (.bin)|.bin');
  }

  private async exportBytes(buffer: ArrayBuffer, fileName: string, suffix: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    let file: fileIo.File | null = null;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = [suffix];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
          return;
        }
        throw err as Error;
      }
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE |
        fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, buffer);
      this.setStatus(this.t('已导出 ', 'Exported ') + fileName, false);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.setStatus(this.t('导出失败：', 'Export failed: ') + (error.message ? error.message : this.t('未知错误', 'Unknown error')), true);
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (closeErr) {
          // Ignore close failure after the write attempt.
        }
      }
      this.busy = false;
    }
  }

  @Builder
  actionButton(label: string, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(this.palette().text)
      .textAlign(TextAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.palette().card)
      .border({ width: 1, color: this.palette().border })
      .borderRadius(9)
      .margin({ right: 6 })
      .onClick(() => {
        this.handleAction(actionId);
      })
  }

  private handleAction(actionId: number): void {
    if (actionId === 0) {
      this.assembleAndReport();
    } else if (actionId === 1) {
      this.showDisassembly();
    } else if (actionId === 2) {
      this.showListing();
    } else if (actionId === 3) {
      this.runProgram();
    } else if (actionId === 4) {
      this.stepProgram();
    } else if (actionId === 5) {
      this.resetCpu();
    } else if (actionId === 6) {
      this.exportHex();
    } else if (actionId === 7) {
      this.exportListing();
    } else if (actionId === 8) {
      this.addBreakpointFromInput();
    } else if (actionId === 9) {
      this.clearBreakpoints();
    } else if (actionId === 10) {
      this.togglePcBreakpoint();
    } else if (actionId === 11) {
      this.runToBreakpoint();
    } else if (actionId === 12) {
      this.injectMemory();
    } else if (actionId === 13) {
      this.downloadToMemory();
    } else if (actionId === 14) {
      this.clearTrace();
    } else if (actionId === 15) {
      this.exportBinary();
    }
  }


  aboutToAppear(): void {
    this.refreshPreferences();
  }

  build() {
    Column() {
      Row() {
        Text(this.t('SoC 汇编工作台', 'SoC Assembly Workbench'))
          .fontSize(20)
          .fontWeight(700)
          .fontColor(this.palette().text)
          .layoutWeight(1)
        Text(this.t('返回', 'Back'))
          .fontSize(13)
          .fontColor(ACCENT)
          .backgroundColor(this.palette().card)
          .borderRadius(9)
          .border({ width: 1, color: this.palette().border })
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .onClick(() => {
            this.onBack();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: 12, bottom: 8 })

      Text(this.status)
        .fontSize(12)
        .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 6 })

      Scroll() {
        Row() {
          this.actionButton(this.t('汇编', 'Assemble'), 0)
          this.actionButton(this.t('反汇编', 'Disassemble'), 1)
          this.actionButton('Listing', 2)
          this.actionButton(this.t('运行', 'Run'), 3)
          this.actionButton(this.t('单步', 'Step'), 4)
          this.actionButton(this.t('重置', 'Reset'), 5)
          this.actionButton(this.t('导出 HEX', 'Export HEX'), 6)
          this.actionButton(this.t('导出 Listing', 'Export Listing'), 7)
          this.actionButton(this.t('运行到断点', 'Run to breakpoint'), 11)
          this.actionButton(this.t('下载到内存', 'Load to memory'), 13)
          this.actionButton(this.t('导出 BIN', 'Export BIN'), 15)
          this.actionButton(this.t('清空轨迹', 'Clear trace'), 14)
        }
        .padding({ left: 16, right: 8 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .height(48)

      Row() {
        TextInput({ text: this.bpInput, placeholder: this.t('断点：行号 / 标签 / 0x地址', 'Breakpoint: line / label / 0x address') })
          .fontSize(11)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(8)
          .height(34)
          .layoutWeight(1)
          .onChange((value: string) => {
            this.bpInput = value;
          })
        this.actionButton(this.t('设断点', 'Set breakpoint'), 8)
        this.actionButton(this.t('清断点', 'Clear breakpoint'), 9)
        this.actionButton(this.t('PC断点', 'PC breakpoint'), 10)
      }
      .width('100%')
      .padding({ left: 16, right: 10, bottom: 4 })

      Row() {
        TextInput({ text: this.memAddrInput, placeholder: this.t('地址 0x...', 'Address 0x...') })
          .fontSize(11)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(8)
          .height(34)
          .layoutWeight(1)
          .onChange((value: string) => {
            this.memAddrInput = value;
          })
        TextInput({ text: this.memValueInput, placeholder: this.t('值 0x...', 'Value 0x...') })
          .fontSize(11)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(8)
          .height(34)
          .margin({ left: 6 })
          .layoutWeight(1)
          .onChange((value: string) => {
            this.memValueInput = value;
          })
        Checkbox()
          .select(this.memByte)
          .onChange((value: boolean) => {
            this.memByte = value;
          })
        Text(this.t('按字节', 'Byte mode'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        this.actionButton(this.t('内存注入', 'Inject memory'), 12)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 10, bottom: 4 })

      Text(this.t('汇编源码', 'Assembly source'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 4 })

      Column() {
        TextArea({ text: this.source, placeholder: this.t('在此输入 RV32IM 汇编代码', 'Enter RV32IM assembly here') })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
          .height(190)
          .width('100%')
          .onChange((value: string) => {
            this.source = value;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Text(this.t('输出 / 寄存器 / Listing', 'Output / registers / listing'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Scroll() {
        Text(this.output)
          .fontSize(11)
          .fontColor(this.statusError ? ERROR_TEXT : OK_TEXT)
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 6 })
      .scrollBar(BarState.Auto)

      Text(this.t('调试轨迹（执行 / 总线 / 断点）', 'Execution trace (exec / bus / breakpoints)'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })

      Scroll() {
        Text(this.traceText)
          .fontSize(10)
          .fontColor(this.palette().text)
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().panel)
  }
}
