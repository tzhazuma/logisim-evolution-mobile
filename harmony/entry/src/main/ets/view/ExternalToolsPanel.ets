import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
/**
 * Logisim Mobile - external tools configuration and script workbench.
 *
 * Reads/saves the three tool paths through PreferencesStore, shows path
 * availability and generates deterministic Yosys/Questa/Vivado scripts for
 * clipboard copy or DocumentViewPicker export. No external executable is
 * launched on the device.
 */

import { common } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import {
  Availability,
  DEFAULT_VIVADO_PART,
  ExternalToolService,
  FpgaVendor,
  GeneratedFile,
  PathStatus,
  ScriptDescriptor
} from '../core/ExternalToolService';
import { PreferencesStore } from '../store/PreferencesStore';
import { CircTextExporter } from './CircDocumentExport';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ERROR_TEXT: string = '#f87171';
const WARN_TEXT: string = '#fbbf24';
const OK_TEXT: string = '#4ade80';

const SAMPLE_VERILOG: string =
  'module top (\n' +
  '  input a,\n' +
  '  input b,\n' +
  '  output y\n' +
  ');\n' +
  '  assign y = a & b;\n' +
  'endmodule\n';

@Component
export struct ExternalToolsPanel {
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


  /** Called when the user taps back. */
  onBack: () => void = () => {};

  private store: PreferencesStore = new PreferencesStore();
  private service: ExternalToolService | null = null;

  @State vhdlPath: string = '';
  @State yosysPath: string = '';
  @State fpgaPath: string = '';
  @State vhdlStatus: string = '';
  @State yosysStatus: string = '';
  @State fpgaStatus: string = '';
  @State vhdlState: number = 0;
  @State yosysState: number = 0;
  @State fpgaState: number = 0;
  @State sourceText: string = SAMPLE_VERILOG;
  @State topName: string = 'top';
  @State previewText: string = 'Tap "Generate" to view script content, command preview and constraint placeholders';
  @State hasPreview: boolean = false;
  @State headerStatus: string = 'Ready · mobile only generates scripts';
  @State headerError: boolean = false;
  @State saving: boolean = false;

  aboutToAppear(): void {
    this.refreshPreferences();
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.store.open(context);
    this.service = new ExternalToolService(this.store);
    this.loadFromStore();
  }

  private loadFromStore(): void {
    this.vhdlPath = this.store.getVhdlSimulatorPath();
    this.yosysPath = this.store.getYosysPath();
    this.fpgaPath = this.store.getFpgaToolsPath();
    this.refreshSavedStatuses();
  }

  private refreshSavedStatuses(): void {
    this.applyStatus(0, ExternalToolService.validatePath(this.vhdlPath));
    this.applyStatus(1, ExternalToolService.validatePath(this.yosysPath));
    this.applyStatus(2, ExternalToolService.validatePath(this.fpgaPath));
  }

  private refreshCurrentStatuses(): void {
    this.applyStatus(0, ExternalToolService.validatePath(this.vhdlPath));
    this.applyStatus(1, ExternalToolService.validatePath(this.yosysPath));
    this.applyStatus(2, ExternalToolService.validatePath(this.fpgaPath));
    this.setHeader(this.t('就绪 · 移动端仅生成脚本', 'Ready · mobile only generates scripts'), false);
  }

  private applyStatus(fieldId: number, status: PathStatus): void {
    const text: string = status.describe();
    const state: number = status.isAvailable() ? 2
      : (status.availability === Availability.EMPTY ? 0 : 1);
    if (fieldId === 0) {
      this.vhdlStatus = text;
      this.vhdlState = state;
    } else if (fieldId === 1) {
      this.yosysStatus = text;
      this.yosysState = state;
    } else {
      this.fpgaStatus = text;
      this.fpgaState = state;
    }
  }

  private setHeader(text: string, error: boolean): void {
    this.headerStatus = text;
    this.headerError = error;
  }

  private statusColor(state: number): string {
    if (state === 2) {
      return OK_TEXT;
    }
    if (state === 1) {
      return WARN_TEXT;
    }
    return this.palette().muted;
  }

  private savePaths(): void {
    if (this.service === null) {
      this.setHeader(this.t('本机存储不可用', 'Local storage unavailable'), true);
      return;
    }
    this.service.updateVhdlSimulatorPath(this.vhdlPath);
    this.service.updateYosysPath(this.yosysPath);
    this.service.updateFpgaToolsPath(this.fpgaPath);
    this.vhdlPath = this.store.getVhdlSimulatorPath();
    this.yosysPath = this.store.getYosysPath();
    this.fpgaPath = this.store.getFpgaToolsPath();
    this.refreshSavedStatuses();
    this.setHeader(this.t('路径已保存', 'Paths saved'), false);
  }

  private effectiveTop(): string {
    const trimmed: string = this.topName.trim();
    return trimmed.length > 0 ? trimmed : 'top';
  }

  private buildDescriptor(kind: number): ScriptDescriptor | null {
    if (this.service === null) {
      return null;
    }
    const top: string = this.effectiveTop();
    if (kind === 0) {
      return this.service.createYosysDescriptor(this.sourceText, top);
    }
    if (kind === 1) {
      return this.service.createFpgaDescriptor(top, FpgaVendor.VIVADO, DEFAULT_VIVADO_PART);
    }
    return this.service.createQuestaDescriptor(top, top + '.vhd');
  }

  private formatPreview(descriptor: ScriptDescriptor): string {
    const lines: string[] = [];
    lines.push(descriptor.title + ' (' + descriptor.fileName + ')');
    lines.push(this.t('命令预览: ', 'Command preview: ') + descriptor.commandPreview);
    lines.push('----------------------------------------');
    lines.push(descriptor.content);
    for (let i: number = 0; i < descriptor.companionFiles.length; i++) {
      const companion: GeneratedFile = descriptor.companionFiles[i];
      lines.push('----------------------------------------');
      lines.push(this.t('约束/伴随文件：', 'Constraint/companion file: ') + companion.fileName + ' · ' + companion.description);
      lines.push(companion.content);
    }
    if (descriptor.notes.length > 0) {
      lines.push('----------------------------------------');
      lines.push(this.t('说明：', 'Notes: ') + descriptor.notes.join(' '));
    }
    return lines.join('\n');
  }

  private copyTextForDescriptor(descriptor: ScriptDescriptor): string {
    const lines: string[] = [descriptor.content];
    for (let i: number = 0; i < descriptor.companionFiles.length; i++) {
      const companion: GeneratedFile = descriptor.companionFiles[i];
      lines.push('# --- ' + companion.fileName + ' ---');
      lines.push(companion.content);
    }
    return lines.join('\n');
  }

  private showDescriptor(kind: number): void {
    const descriptor: ScriptDescriptor | null = this.buildDescriptor(kind);
    if (descriptor === null) {
      this.setHeader(this.t('本机存储不可用', 'Local storage unavailable'), true);
      return;
    }
    this.previewText = this.formatPreview(descriptor);
    this.hasPreview = true;
    this.setHeader(descriptor.title + ' · ' + descriptor.fileName, false);
  }

  private copyDescriptor(kind: number): void {
    const descriptor: ScriptDescriptor | null = this.buildDescriptor(kind);
    if (descriptor === null) {
      this.setHeader(this.t('本机存储不可用', 'Local storage unavailable'), true);
      return;
    }
    this.previewText = this.formatPreview(descriptor);
    this.hasPreview = true;
    try {
      const data: pasteboard.PasteData =
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.copyTextForDescriptor(descriptor));
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.setHeader(this.t('已复制脚本：', 'Script copied: ') + descriptor.fileName, false);
    } catch (err) {
      this.setHeader(this.t('复制失败：', 'Copy failed: ') + this.describe(err as Object), true);
    }
  }

  private suffixOf(fileName: string): string {
    const dot: number = fileName.lastIndexOf('.');
    return dot >= 0 ? fileName.substring(dot) : '.txt';
  }

  private async saveDescriptor(kind: number): Promise<void> {
    if (this.saving) {
      return;
    }
    const descriptor: ScriptDescriptor | null = this.buildDescriptor(kind);
    if (descriptor === null) {
      this.setHeader(this.t('本机存储不可用', 'Local storage unavailable'), true);
      return;
    }
    this.previewText = this.formatPreview(descriptor);
    this.hasPreview = true;
    this.saving = true;
    this.setHeader(this.t('正在保存…', 'Saving…'), false);
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const suffix: string = this.suffixOf(descriptor.fileName);
      const text: string = this.copyTextForDescriptor(descriptor);
      const choices: string[] = [descriptor.title + ' (' + suffix + ')|' + suffix];
      const uri: string | null = await CircTextExporter.saveText(
        context, text, descriptor.fileName, suffix, descriptor.fileName, choices);
      if (uri === null) {
        this.setHeader(this.t('已取消保存', 'Save cancelled'), false);
      } else {
        this.setHeader(this.t('已保存：', 'Saved: ') + uri, false);
      }
    } catch (err) {
      this.setHeader(this.t('保存失败：', 'Save failed: ') + this.describe(err as Object), true);
    } finally {
      this.saving = false;
    }
  }

  private toolAction(actionId: number): void {
    if (actionId === 0) {
      this.showDescriptor(0);
    } else if (actionId === 1) {
      this.copyDescriptor(0);
    } else if (actionId === 2) {
      this.saveDescriptor(0);
    } else if (actionId === 3) {
      this.showDescriptor(1);
    } else if (actionId === 4) {
      this.copyDescriptor(1);
    } else if (actionId === 5) {
      this.saveDescriptor(1);
    } else if (actionId === 6) {
      this.showDescriptor(2);
    } else if (actionId === 7) {
      this.copyDescriptor(2);
    } else if (actionId === 8) {
      this.saveDescriptor(2);
    }
  }

  private describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : this.t('未知错误', 'Unknown error');
    }
    const biz: BusinessError = err as BusinessError;
    if (biz !== null && biz !== undefined && biz.message !== undefined &&
      biz.message.length > 0) {
      return biz.message;
    }
    return String(err);
  }

  @Builder
  actionButton(label: string, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(this.palette().label)
      .textAlign(TextAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(this.palette().card)
      .border({ width: 1, color: this.palette().border })
      .borderRadius(9)
      .onClick(() => {
        this.toolAction(actionId);
      })
  }

  @Builder
  pathField(label: string, hint: string, value: string, status: string, state: number,
    fieldId: number) {
    Column() {
      Text(label)
        .fontSize(11)
        .fontColor(this.palette().muted)
        .margin({ top: 8, bottom: 4 })
      TextInput({ text: value, placeholder: hint })
        .fontSize(12)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(8)
        .height(38)
        .width('100%')
        .onChange((text: string) => {
          if (fieldId === 0) {
            this.vhdlPath = text;
          } else if (fieldId === 1) {
            this.yosysPath = text;
          } else {
            this.fpgaPath = text;
          }
        })
      Text(status)
        .fontSize(11)
        .fontColor(this.statusColor(state))
        .margin({ top: 3 })
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(700)
      .fontColor(this.palette().text)
      .margin({ bottom: 4 })
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(this.t('外部工具工作台', 'External Tools Workbench'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.headerStatus)
            .fontSize(11)
            .fontColor(this.headerError ? ERROR_TEXT : this.palette().muted)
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
        Column() {
          Column() {
            this.sectionTitle(this.t('工具路径（保存到偏好设置）', 'Tool paths (saved to preferences)'))
            Text(this.t('路径仅保存并校验可用性；移动端不会启动外部可执行程序。', 'Paths are only stored and validated; no external executable is launched on mobile.'))
              .fontSize(11)
              .fontColor(this.palette().muted)
              .width('100%')
            this.pathField(this.t('VHDL 仿真器路径（ModelSim/Questa vsim）', 'VHDL simulator path (ModelSim/Questa vsim)'),
              this.t('例如 /opt/questa/bin/vsim', 'e.g. /opt/questa/bin/vsim'), this.vhdlPath, this.vhdlStatus, this.vhdlState, 0)
            this.pathField(this.t('Yosys 路径', 'Yosys path'), this.t('例如 /usr/local/bin/yosys', 'e.g. /usr/local/bin/yosys'),
              this.yosysPath, this.yosysStatus, this.yosysState, 1)
            this.pathField(this.t('FPGA 工具路径（Vivado/Quartus）', 'FPGA tools path (Vivado/Quartus)'),
              this.t('例如 /opt/Xilinx/Vivado/bin', 'e.g. /opt/Xilinx/Vivado/bin'),
              this.fpgaPath, this.fpgaStatus, this.fpgaState, 2)
            Row({ space: 6 }) {
              Text(this.t('保存路径', 'Save paths'))
                .fontSize(12)
                .fontColor(this.palette().onAccent)
                .fontWeight(600)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.palette().accent)
                .borderRadius(9)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.savePaths();
                })
              Text(this.t('刷新状态', 'Refresh status'))
                .fontSize(12)
                .fontColor(this.palette().label)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.palette().card)
                .border({ width: 1, color: this.palette().border })
                .borderRadius(9)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.refreshCurrentStatuses();
                })
            }
            .width('100%')
            .margin({ top: 10 })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette().card)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
          .margin({ bottom: 10 })

          Column() {
            this.sectionTitle(this.t('源与顶层', 'Source and top'))
            Text(this.t('Verilog 源（用于提取顶层并生成 Yosys 脚本）', 'Verilog source (used to extract top and generate Yosys script)'))
              .fontSize(11)
              .fontColor(this.palette().muted)
              .width('100%')
            TextArea({ text: this.sourceText, placeholder: this.t('在此输入 Verilog 源', 'Enter Verilog source here') })
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(this.palette().text)
              .placeholderColor(this.palette().placeholder)
              .backgroundColor(this.palette().panel)
              .border({ width: 1, color: this.palette().border })
              .borderRadius(8)
              .width('100%')
              .height(120)
              .margin({ top: 4 })
              .onChange((value: string) => {
                this.sourceText = value;
              })
            Text(this.t('顶层名称（用于 Questa/FPGA 脚本）', 'Top name (for Questa/FPGA scripts)'))
              .fontSize(11)
              .fontColor(this.palette().muted)
              .width('100%')
              .margin({ top: 8, bottom: 4 })
            TextInput({ text: this.topName, placeholder: this.t('例如 top', 'e.g. top') })
              .fontSize(12)
              .fontColor(this.palette().text)
              .placeholderColor(this.palette().placeholder)
              .backgroundColor(this.palette().panel)
              .border({ width: 1, color: this.palette().border })
              .borderRadius(8)
              .height(38)
              .width('100%')
              .onChange((value: string) => {
                this.topName = value;
              })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette().card)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
          .margin({ bottom: 10 })

          Scroll() {
            Row({ space: 6 }) {
              this.actionButton(this.t('生成 Yosys', 'Generate Yosys'), 0)
              this.actionButton(this.t('复制 Yosys', 'Copy Yosys'), 1)
              this.actionButton(this.t('保存 Yosys', 'Save Yosys'), 2)
              this.actionButton(this.t('生成 Vivado', 'Generate Vivado'), 3)
              this.actionButton(this.t('复制 Vivado', 'Copy Vivado'), 4)
              this.actionButton(this.t('保存 Vivado', 'Save Vivado'), 5)
              this.actionButton(this.t('生成 Questa', 'Generate Questa'), 6)
              this.actionButton(this.t('复制 Questa', 'Copy Questa'), 7)
              this.actionButton(this.t('保存 Questa', 'Save Questa'), 8)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
          .width('100%')
          .margin({ bottom: 10 })

          Column() {
            this.sectionTitle(this.t('脚本预览', 'Script preview'))
            Text(this.previewText)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(this.hasPreview ? this.palette().label : this.palette().placeholder)
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette().panel)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)
          .margin({ bottom: 10 })

          Text(this.t('沙箱与限制说明：\n' +
            '1. 移动应用不能直接启动任意外部可执行程序或加载外部 JAR；本界面只校验路径并生成确定性脚本' +
            '（.ys/.tcl 及约束占位文件）。\n' +
            '2. 生成的脚本与路径用于导出到桌面端工具链，或未来受控执行服务。\n' +
            '3. 自定义库仅作为数据通过 JSON 清单与扩展名白名单校验，默认禁止 JAR/可执行/二进制条目。',
            'Sandbox and limitations:\n' +
            '1. Mobile apps cannot launch arbitrary external executables or load external JARs; this screen only validates paths and generates deterministic scripts (.ys/.tcl and constraint placeholders).\n' +
            '2. Generated scripts and paths are meant for export to desktop toolchains or future controlled execution services.\n' +
            '3. Custom libraries are treated as data validated through JSON manifests and extension allowlists; JAR/executable/binary entries are disallowed by default.'))
            .fontSize(11)
            .fontColor(this.palette().muted)
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().card)
            .border({ width: 1, color: this.palette().border })
            .borderRadius(10)
            .margin({ bottom: 16 })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor(this.palette().panel)
  }
}
