import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CircFileStore } from '../core/CircFileStore';
import { SocAssembler, SocAssemblyResult, SocDiagnostic } from '../core/SocAssembler';
import { SocDisassembler } from '../core/SocDisassembler';
import { SocReferenceCpu } from '../core/SocReferenceCpu';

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
  onBack: () => void = () => {};

  @State source: string = SAMPLE_PROGRAM;
  @State output: string = '就绪。点击「汇编」生成机器码，点击「运行」参考执行。';
  @State status: string = 'SoC 汇编工作台 · RV32IM';
  @State statusError: boolean = false;

  private lastResult: SocAssemblyResult | null = null;
  private cpu: SocReferenceCpu | null = null;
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
    if (!result.ok()) {
      const errors: SocDiagnostic[] = result.errors();
      let text: string = '汇编失败（' + errors.length + ' 个错误）：\n';
      for (let i: number = 0; i < errors.length; i++) {
        const d: SocDiagnostic = errors[i];
        text += '  第 ' + d.line + ' 行，第 ' + d.column + ' 列: ' + d.message + '\n';
      }
      this.output = text;
      this.setStatus('汇编失败：' + errors.length + ' 个错误', true);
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
      return '  (空镜像)\n';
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
    let text: string = '汇编成功\n起始地址: 0x' + this.pad8(result.origin()) + '\n' +
      '指令数: ' + result.wordCount() + '\n' +
      '字节数: ' + (result.wordCount() * 4) + '\n' +
      'CRC32: 0x' + this.pad8(result.crc32()) + '\n' +
      '符号数: ' + result.labels().size + '\n\n符号表:\n';
    let labelCount: number = 0;
    result.labels().forEach((value: number, key: string) => {
      labelCount++;
      let addr: string = this.pad8(value);
      text += '  ' + key + ' 0x' + addr + '\n';
    });
    if (labelCount === 0) {
      text += '  (无)\n';
    }
    text += '\nHEX:\n' + this.appendHex();
    this.output = text;
    this.setStatus('汇编成功：' + result.wordCount() + ' 条指令，起始地址 0x' +
      this.pad8(result.origin()), false);
  }

  private showDisassembly(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    this.output = SocDisassembler.formatResultListing(result);
    this.setStatus('反汇编 Listing（' + result.wordCount() + ' 条指令）', false);
  }

  private showListing(): void {
    if (!this.ensureAssembled()) {
      return;
    }
    const result: SocAssemblyResult = this.lastResult as SocAssemblyResult;
    this.output = SocDisassembler.formatListingWithSource(result);
    this.setStatus('带源码行号的 Listing', false);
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
    return target;
  }

  private runProgram(): void {
    const target: SocReferenceCpu | null = this.ensureCpu();
    if (target === null) {
      return;
    }
    const executed: number = target.run(MAX_STEPS);
    this.renderCpuState(target, '运行结束：执行 ' + executed + ' 条指令');
  }

  private stepProgram(): void {
    const target: SocReferenceCpu | null = this.ensureCpu();
    if (target === null) {
      return;
    }
    if (target.halted()) {
      this.renderCpuState(target, 'CPU 已停机，请先重置');
      return;
    }
    const executed: boolean = target.step();
    this.renderCpuState(target, executed ? '单步执行完成' : '单步执行失败');
  }

  private resetCpu(): void {
    this.cpu = null;
    this.output = '已重置 CPU 状态。';
    this.setStatus('已重置', false);
  }

  private renderCpuState(target: SocReferenceCpu, header: string): void {
    let text: string = header + '\n' +
      'PC: 0x' + this.pad8(target.pc()) + '\n' +
      '步数: ' + target.stepCount() + '\n' +
      '停机: ' + (target.halted() ? '是' : '否') + '\n';
    const reason: string = target.exitReason();
    text += '结束原因: ' + (reason.length === 0 ? '-' : reason) + '\n';
    const error: string = target.lastError();
    if (error.length > 0) {
      text += '错误: ' + error + '\n';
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
          this.setStatus('已取消保存', false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus('已取消保存', false);
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, content);
      this.setStatus('已导出 ' + fileName, false);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.setStatus('导出失败：' + (error.message ? error.message : '未知错误'), true);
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

  @Builder
  actionButton(label: string, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(TEXT)
      .textAlign(TextAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(CARD_BG)
      .border({ width: 1, color: BORDER })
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
    }
  }

  build() {
    Column() {
      Row() {
        Text('SoC 汇编工作台')
          .fontSize(20)
          .fontWeight(700)
          .fontColor(TEXT)
          .layoutWeight(1)
        Text('返回')
          .fontSize(13)
          .fontColor(ACCENT)
          .backgroundColor(CARD_BG)
          .borderRadius(9)
          .border({ width: 1, color: BORDER })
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
        .fontColor(this.statusError ? ERROR_TEXT : MUTED)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 6 })

      Scroll() {
        Row() {
          this.actionButton('汇编', 0)
          this.actionButton('反汇编', 1)
          this.actionButton('Listing', 2)
          this.actionButton('运行', 3)
          this.actionButton('单步', 4)
          this.actionButton('重置', 5)
          this.actionButton('导出 HEX', 6)
          this.actionButton('导出 Listing', 7)
        }
        .padding({ left: 16, right: 8 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .height(48)

      Text('汇编源码')
        .fontSize(11)
        .fontColor(MUTED)
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 4 })

      Column() {
        TextArea({ text: this.source, placeholder: '在此输入 RV32IM 汇编代码' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(INPUT_BG)
          .border({ width: 1, color: BORDER })
          .borderRadius(10)
          .height(190)
          .width('100%')
          .onChange((value: string) => {
            this.source = value;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Text('输出 / 寄存器 / Listing')
        .fontSize(11)
        .fontColor(MUTED)
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Scroll() {
        Text(this.output)
          .fontSize(11)
          .fontColor(this.statusError ? ERROR_TEXT : OK_TEXT)
          .width('100%')
          .padding(12)
          .backgroundColor(INPUT_BG)
          .border({ width: 1, color: BORDER })
          .borderRadius(10)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(PANEL_BG)
  }
}
