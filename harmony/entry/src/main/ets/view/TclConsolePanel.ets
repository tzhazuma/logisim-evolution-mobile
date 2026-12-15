import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - interactive console for the bounded Tcl subset interpreter.
 *
 * TclInterpreter performs no filesystem, process or network I/O and bounds each
 * evaluation with a command budget. Variables and procedures persist across
 * runs while this panel stays mounted. Saving uses CircTextExporter (system
 * DocumentViewPicker), so no storage permission is required.
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TclInterpreter, TclOptions, TclResult } from '../core/TclInterpreter';
import { CircTextExporter } from './CircDocumentExport';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ERROR_TEXT: string = '#f87171';

const SAMPLE_SCRIPT: string =
  '# 计算 1 到 n 的平方和\n' +
  'set n 5\n' +
  '\n' +
  'proc square_sum {limit} {\n' +
  '    set total 0\n' +
  '    for {set i 1} {$i <= $limit} {incr i} {\n' +
  '        set sq [expr {$i * $i}]\n' +
  '        puts "i=$i  square=$sq"\n' +
  '        set total [expr {$total + $sq}]\n' +
  '    }\n' +
  '    return $total\n' +
  '}\n' +
  '\n' +
  'set answer [square_sum $n]\n' +
  'puts "平方和 = $answer"\n' +
  'set answer\n';

@Component
export struct TclConsolePanel {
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

  @State scriptText: string = SAMPLE_SCRIPT;
  @State outputText: string = '';
  @State statusText: string = 'Ready · step limit ' + String(TclInterpreter.DEFAULT_MAX_COMMANDS);
  @State statusError: boolean = false;
  @State outputError: boolean = false;
  @State saving: boolean = false;
  @State hasResult: boolean = false;

  private interpreter: TclInterpreter = new TclInterpreter(
    new TclOptions().setMaxCommands(TclInterpreter.DEFAULT_MAX_COMMANDS));

  private describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : this.t('未知错误', 'Unknown error');
    }
    const biz: BusinessError = err as BusinessError;
    if (biz.message !== undefined && biz.message.length > 0) {
      return biz.message;
    }
    return String(err);
  }

  private setStatus(message: string, error: boolean): void {
    this.statusText = message;
    this.statusError = error;
  }

  private readyStatus(): string {
    return this.t('就绪 · 步数上限 ', 'Ready · step limit ') + String(TclInterpreter.DEFAULT_MAX_COMMANDS);
  }

  private runScript(): void {
    try {
      const result: TclResult = this.interpreter.eval(this.scriptText);
      const lines: string[] = [];
      if (result.success) {
        lines.push(this.t('结果：', 'Result:'));
        lines.push(result.result.length > 0 ? result.result : this.t('（无返回值）', '(no return value)'));
        lines.push('');
        lines.push(this.t('puts 输出：', 'puts output:'));
        lines.push(result.output.length > 0 ? result.output : this.t('（无输出）', '(no output)'));
        this.outputText = lines.join('\n');
        this.outputError = false;
        this.hasResult = true;
        this.setStatus(this.t('运行成功 · 执行 ', 'Run succeeded · executed ') + String(result.commandsExecuted) +
          this.t(' 条命令 · 步数上限 ', ' commands · step limit ') + String(TclInterpreter.DEFAULT_MAX_COMMANDS), false);
      } else {
        lines.push(this.t('错误：', 'Error:'));
        lines.push(result.error);
        if (result.output.length > 0) {
          lines.push('');
          lines.push(this.t('puts 输出：', 'puts output:'));
          lines.push(result.output);
        }
        this.outputText = lines.join('\n');
        this.outputError = true;
        this.hasResult = true;
        this.setStatus(this.t('运行失败 · 执行 ', 'Run failed · executed ') + String(result.commandsExecuted) +
          this.t(' 条命令 · ', ' commands · ') + result.error, true);
      }
    } catch (err) {
      const message: string = this.describe(err as Object);
      this.outputText = this.t('错误：', 'Error:') + '\n' + message;
      this.outputError = true;
      this.hasResult = true;
      this.setStatus(message, true);
    }
  }

  private insertSample(): void {
    this.scriptText = SAMPLE_SCRIPT;
    this.setStatus(this.readyStatus(), false);
  }

  private clearEditor(): void {
    this.scriptText = '';
  }

  private clearOutput(): void {
    this.outputText = '';
    this.outputError = false;
    this.hasResult = false;
    this.setStatus(this.readyStatus(), false);
  }

  private async saveText(script: boolean): Promise<void> {
    if (this.saving) {
      return;
    }
    const text: string = script ? this.scriptText : this.outputText;
    if (text.trim().length === 0) {
      this.setStatus(script ? this.t('编辑器为空，没有可保存的脚本', 'Editor is empty; nothing to save') : this.t('输出为空，没有可保存的内容', 'Output is empty; nothing to save'), true);
      return;
    }
    this.saving = true;
    this.setStatus(this.t('正在保存…', 'Saving…'), false);
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = script ?
        await CircTextExporter.saveText(context, text, '', '.tcl', 'script.tcl', ['.tcl']) :
        await CircTextExporter.saveText(context, text, '', '.txt', 'tcl_output.txt', ['.txt']);
      if (uri === null) {
        this.setStatus(script ? this.t('已取消保存脚本', 'Cancelled saving script') : this.t('已取消保存输出', 'Cancelled saving output'), false);
      } else {
        this.setStatus(script ? this.t('已保存脚本：', 'Script saved: ') + uri : this.t('已保存输出：', 'Output saved: ') + uri, false);
      }
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + this.describe(err as Object), true);
    } finally {
      this.saving = false;
    }
  }

  @Builder
  actionButton(label: string, enabled: boolean, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(enabled ? this.palette().label : this.palette().placeholder)
      .textAlign(TextAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(enabled ? this.palette().card : this.palette().panel)
      .border({ width: 1, color: enabled ? this.palette().border : this.palette().border })
      .borderRadius(9)
      .onClick(() => {
        if (actionId === 0) {
          this.runScript();
        } else if (actionId === 1) {
          this.insertSample();
        } else if (actionId === 2) {
          this.clearEditor();
        } else if (actionId === 3) {
          this.clearOutput();
        } else if (actionId === 4) {
          this.saveText(true);
        } else if (actionId === 5) {
          this.saveText(false);
        }
      })
  }


  aboutToAppear(): void {
    this.refreshPreferences();
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(this.t('Tcl 控制台', 'Tcl Console'))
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
          this.actionButton(this.t('运行', 'Run'), true, 0)
          this.actionButton(this.t('插入示例', 'Insert sample'), true, 1)
          this.actionButton(this.t('清空编辑器', 'Clear editor'), true, 2)
          this.actionButton(this.t('清空输出', 'Clear output'), this.outputText.length > 0, 3)
          this.actionButton(this.t('保存脚本', 'Save script'), !this.saving, 4)
          this.actionButton(this.t('保存输出', 'Save output'), !this.saving && this.outputText.length > 0, 5)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')

      Text(this.t('Tcl 脚本（有界子集，无文件/网络命令）', 'Tcl script (bounded subset, no file/network commands)'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')

      TextArea({ text: this.scriptText, placeholder: this.t('在此输入 Tcl 脚本', 'Enter Tcl script here') })
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(8)
        .width('100%')
        .layoutWeight(1.2)
        .onChange((value: string) => {
          this.scriptText = value;
        })

      Text(this.t('输出', 'Output'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')

      Scroll() {
        Text(this.hasResult ? this.outputText : this.t('运行结果与 puts 输出显示在此处', 'Run results and puts output appear here'))
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(this.hasResult ? (this.outputError ? ERROR_TEXT : this.palette().label) : this.palette().placeholder)
          .width('100%')
      }
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .width('100%')
      .layoutWeight(1)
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
