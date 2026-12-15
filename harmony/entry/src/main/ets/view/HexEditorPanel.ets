import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - embeddable RAM/ROM HEX editor panel.
 *
 * Backed by HexDocument over a real MemoryDefinition, so opening a HEX file,
 * editing a word, clearing, or jumping operates on the live memory evaluator
 * state. Open and Save use the system DocumentViewPicker; no storage
 * permission is required.
 */

import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CircFileStore } from '../core/CircFileStore';
import {
  HEX_FORMAT_V2_RAW,
  HexDocument
} from '../core/HexDocument';
import { MemoryDefinition } from '../core/MemoryComponents';
import { Value } from '../core/Value';

const PANEL_BG: string = '#0b1220';
const ROW_EVEN: string = '#111c2e';
const ROW_ODD: string = '#0e1728';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';
const PAGE_ROWS: number = 16;
const PICKER_CANCELLED_CODE: number = 13900042;

/** One visible address row in the hex table. */
class HexRowItem {
  readonly address: number;
  readonly addressText: string;
  readonly valueText: string;

  constructor(address: number, addressText: string, valueText: string) {
    this.address = address;
    this.addressText = addressText;
    this.valueText = valueText;
  }
}

@Component
export struct HexEditorPanel {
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


  memory: MemoryDefinition | null = null;

  @State rows: HexRowItem[] = [];
  @State status: string = '';
  @State statusError: boolean = false;
  @State dirty: boolean = false;
  @State sourceLabel: string = '';
  @State jumpText: string = '';
  @State editAddress: string = '';
  @State editValue: string = '';
  @State selectedAddress: number = -1;
  @State pageText: string = '';
  @State canPrev: boolean = false;
  @State canNext: boolean = false;
  @State isRom: boolean = false;

  private document: HexDocument | null = null;
  private pageStart: number = 0;
  private busy: boolean = false;

  aboutToAppear(): void {
    this.refreshPreferences();
    this.initialize();
    this.refresh();
  }

  /** Re-reads the live memory and geometry; useful after external writes. */
  refreshFromMemory(): void {
    this.initialize();
    this.refresh();
  }

  private initialize(): void {
    this.document = null;
    this.pageStart = 0;
    this.selectedAddress = -1;
    this.editAddress = '';
    this.editValue = '';
    this.rows = [];
    if (this.memory === null) {
      this.setStatus(this.t('没有可编辑的内存组件', 'No editable memory component'), true);
      return;
    }
    try {
      const doc: HexDocument = new HexDocument(this.memory);
      this.document = doc;
      this.isRom = this.memory.componentName === 'ROM';
      if (this.memory.componentName !== 'RAM' && this.memory.componentName !== 'ROM' &&
        this.memory.componentName !== 'Dual Port RAM') {
        this.setStatus(this.t('不支持的组件类型：', 'Unsupported component type: ') + this.memory.componentName, true);
        return;
      }
      this.setStatus(this.memory.componentName + ' · ' + doc.addrWidth + this.t(' 位地址 / ', '-bit address / ') +
        doc.dataWidth + this.t(' 位数据 · ', '-bit data · ') + doc.depth + this.t(' 字', ' words'), false);
    } catch (err) {
      this.document = null;
      this.setStatus(this.t('初始化失败：', 'Initialization failed: ') + this.describe(err), true);
    }
  }

  private refresh(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    const items: HexRowItem[] = [];
    const end: number = Math.min(doc.depth, this.pageStart + PAGE_ROWS);
    for (let address: number = this.pageStart; address < end; address++) {
      items.push(new HexRowItem(address, doc.formatAddress(address),
        doc.formatWord(doc.readWord(address))));
    }
    this.rows = items;
    this.dirty = doc.isDirty();
    const source: string = doc.sourceName();
    this.sourceLabel = source.length > 0 ? source : (doc.memory.componentName + this.t(' 当前内容', ' current contents'));
    this.pageText = doc.formatAddress(this.pageStart) + ' – ' +
      doc.formatAddress(Math.max(this.pageStart, end - 1));
    this.canPrev = this.pageStart > 0;
    this.canNext = end < doc.depth;
  }

  private setStatus(message: string, error: boolean): void {
    this.status = message;
    this.statusError = error;
  }

  private lastPageStart(doc: HexDocument): number {
    const pages: number = Math.ceil(doc.depth / PAGE_ROWS);
    return Math.max(0, (pages - 1) * PAGE_ROWS);
  }

  private prevPage(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    this.pageStart = Math.max(0, this.pageStart - PAGE_ROWS);
    this.pageStart -= this.pageStart % PAGE_ROWS;
    this.refresh();
  }

  private nextPage(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    const next: number = this.pageStart + PAGE_ROWS;
    if (next < doc.depth) {
      this.pageStart = next;
      this.refresh();
    }
  }

  private selectRow(row: HexRowItem): void {
    this.selectedAddress = row.address;
    this.editAddress = row.addressText;
    this.editValue = row.valueText;
  }

  private jump(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    try {
      const address: number = doc.jumpTo(this.jumpText);
      this.pageStart = address - (address % PAGE_ROWS);
      this.selectedAddress = address;
      this.editAddress = doc.formatAddress(address);
      this.editValue = doc.wordText(address);
      this.refresh();
      this.setStatus(this.t('已跳转到地址 ', 'Jumped to address ') + doc.formatAddress(address), false);
    } catch (err) {
      this.setStatus(this.t('地址跳转失败：', 'Address jump failed: ') + this.describe(err), true);
    }
  }

  private applyEdit(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    try {
      const address: number = doc.addressFromText(this.editAddress);
      const value: Value = doc.writeWord(address, this.editValue);
      this.pageStart = address - (address % PAGE_ROWS);
      this.selectedAddress = address;
      this.editAddress = doc.formatAddress(address);
      this.editValue = doc.formatWord(value);
      this.refresh();
      this.setStatus(this.t('已写入地址 ', 'Wrote address ') + doc.formatAddress(address) + ' = ' +
        doc.formatWord(value), false);
    } catch (err) {
      this.setStatus(this.t('写入失败：', 'Write failed: ') + this.describe(err), true);
    }
  }

  private clearMemory(): void {
    const doc: HexDocument | null = this.document;
    if (doc === null) {
      return;
    }
    try {
      doc.clear();
      this.editValue = doc.wordText(doc.cursorAddress());
      this.refresh();
      this.setStatus(this.t('已清空内存内容（未保存）', 'Memory contents cleared (not saved)'), false);
    } catch (err) {
      this.setStatus(this.t('清空失败：', 'Clear failed: ') + this.describe(err), true);
    }
  }

  /** Opens a .hex file through the system picker and loads it into memory. */
  async openHex(): Promise<void> {
    const doc: HexDocument | null = this.document;
    if (doc === null || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['HEX 文件 (.hex)|.hex'];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).select(options);
        if (uris.length === 0) {
          this.setStatus(this.t('已取消打开', 'Open cancelled'), false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus(this.t('已取消打开', 'Open cancelled'), false);
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      const text: string = await store.readText(uri);
      const name: string = HexEditorPanel.fileNameFromUri(uri);
      const count: number = doc.loadHex(text, name);
      this.pageStart = 0;
      this.selectedAddress = -1;
      this.editAddress = doc.formatAddress(0);
      this.editValue = doc.wordText(0);
      this.refresh();
      this.setStatus(this.t('已加载 ', 'Loaded ') + name + ' · ' + count + this.t(' 个字', ' words'), false);
    } catch (err) {
      this.setStatus(this.t('打开失败：', 'Open failed: ') + this.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  /** Saves the full live memory as v2.0 raw HEX through the system picker. */
  async saveHex(): Promise<void> {
    const doc: HexDocument | null = this.document;
    if (doc === null || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [this.suggestedFileName()];
      options.fileSuffixChoices = ['HEX 文件 (.hex)|.hex'];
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
      const text: string = doc.exportHex(HEX_FORMAT_V2_RAW);
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, text);
      const name: string = HexEditorPanel.fileNameFromUri(uri);
      doc.markSaved(name);
      this.refresh();
      this.setStatus(this.t('已保存 ', 'Saved ') + name + this.t('（', ' (') + doc.depth + this.t(' 个字，v2.0 raw）', ' words, v2.0 raw)'), false);
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + this.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  private suggestedFileName(): string {
    const doc: HexDocument | null = this.document;
    let base: string = 'memory';
    if (doc !== null) {
      const source: string = doc.sourceName();
      if (source.length > 0) {
        base = HexEditorPanel.stripHexSuffix(source);
      } else {
        base = doc.memory.componentName.toLowerCase().replace(/\s+/g, '_');
      }
    }
    return HexEditorPanel.stripHexSuffix(base) + '.hex';
  }

  private static stripHexSuffix(name: string): string {
    const lower: string = name.toLowerCase();
    if (lower.endsWith('.hex')) {
      return name.substring(0, name.length - 4);
    }
    return name;
  }

  private static fileNameFromUri(uri: string): string {
    const slash: number = Math.max(uri.lastIndexOf('/'), uri.lastIndexOf('\\'));
    const name: string = slash >= 0 ? uri.substring(slash + 1) : uri;
    return name.length > 0 ? name : 'memory.hex';
  }

  private describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : this.t('未知错误', 'Unknown error');
    }
    return String(err);
  }

  @Builder
  actionButton(label: string, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(ACCENT)
      .backgroundColor(this.palette().controlBg)
      .borderRadius(8)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .onClick(() => {
        this.onAction(actionId);
      })
  }

  private onAction(actionId: number): void {
    if (actionId === 0) {
      this.jump();
    } else if (actionId === 1) {
      this.openHex();
    } else if (actionId === 2) {
      this.saveHex();
    } else if (actionId === 3) {
      this.clearMemory();
    } else if (actionId === 4) {
      this.refreshFromMemory();
    } else if (actionId === 5) {
      this.prevPage();
    } else if (actionId === 6) {
      this.nextPage();
    } else if (actionId === 7) {
      this.applyEdit();
    }
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.t('HEX 编辑器', 'HEX Editor'))
          .fontSize(15)
          .fontWeight(700)
          .fontColor(this.palette().text)
        Text(this.sourceLabel + (this.dirty ? this.t(' · 未保存', ' · unsaved') : ''))
          .fontSize(11)
          .fontColor(this.dirty ? '#fbbf24' : this.palette().muted)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.isRom) {
          Text('ROM')
            .fontSize(10)
            .fontColor(ACCENT)
            .backgroundColor(this.palette().controlBg)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
        }
      }
      .width('100%')

      Row({ space: 6 }) {
        TextInput({ text: this.jumpText, placeholder: this.t('地址（十六进制，如 0010）', 'Address (hex, e.g. 0010)') })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().inputBg)
          .borderRadius(8)
          .height(34)
          .layoutWeight(1)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.jumpText = value;
          })
        this.actionButton(this.t('跳转', 'Jump'), 0)
      }
      .width('100%')

      Row({ space: 6 }) {
        this.actionButton(this.t('打开 HEX', 'Open HEX'), 1)
        this.actionButton(this.t('保存 HEX', 'Save HEX'), 2)
        this.actionButton(this.t('清空', 'Clear'), 3)
        this.actionButton(this.t('刷新', 'Refresh'), 4)
      }
      .width('100%')

      Row({ space: 6 }) {
        this.actionButton(this.t('上一页', 'Prev'), 5)
        Text(this.pageText)
          .fontSize(11)
          .fontColor(this.palette().muted)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
        this.actionButton(this.t('下一页', 'Next'), 6)
      }
      .width('100%')

      Row() {
        Text(this.t('地址', 'Address'))
          .fontSize(11)
          .fontColor(this.palette().muted)
          .width(64)
        Text(this.t('值', 'Value'))
          .fontSize(11)
          .fontColor(this.palette().muted)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 10 })

      Scroll() {
        Column() {
          ForEach(this.rows, (row: HexRowItem, index: number) => {
            Row() {
              Text(row.addressText)
                .fontSize(12)
                .fontColor(this.palette().muted)
                .width(64)
              Text(row.valueText)
                .fontSize(12)
                .fontColor(this.palette().text)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(row.address === this.selectedAddress ?
              (this.palette().light ? '#dbeafe' : '#1e3a5f') :
              (index % 2 === 0 ? this.palette().card : this.palette().panel))
            .border({ width: { bottom: 1 }, color: this.palette().border })
            .onClick(() => {
              this.selectRow(row);
            })
          }, (row: HexRowItem) => row.address.toString() + ':' + row.valueText)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .border({ width: 1, color: this.palette().border })
      .borderRadius(8)
      .width('100%')

      Row({ space: 6 }) {
        TextInput({ text: this.editAddress, placeholder: this.t('地址', 'Address') })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().inputBg)
          .borderRadius(8)
          .height(34)
          .width(84)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.editAddress = value;
          })
        TextInput({ text: this.editValue, placeholder: this.t('字值（十六进制）', 'Word value (hex)') })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().inputBg)
          .borderRadius(8)
          .height(34)
          .layoutWeight(1)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.editValue = value;
          })
        this.actionButton(this.t('写入', 'Write'), 7)
      }
      .width('100%')

      if (this.status.length > 0) {
        Text(this.status)
          .fontSize(11)
          .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
          .width('100%')
          .maxLines(3)
      }
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor(this.palette().panel)
  }
}
