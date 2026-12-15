import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - FPGA board editor panel.
 *
 * Loads the selected bundled board XML from rawfile through parseFpgaBoardXml,
 * converts it into an FpgaDraftBoard via FpgaBoardEditor.forBoard, and exposes
 * field / component / pin editing, validation diagnostics, XML preview and
 * export through CircTextExporter (DocumentViewPicker). Catalog JSON export is
 * available as an optional action.
 */

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { FpgaBoard, FpgaPinDirection, parseFpgaBoardXml } from '../core/FpgaBoardModel';
import {
  FpgaBoardDiagnostic,
  FpgaBoardEditor,
  FpgaBoardEditorError,
  FpgaBoardValidation,
  FpgaCatalogSaveResult,
  FpgaDraftBoard,
  FpgaDraftComponent,
  FpgaDraftPin,
  FPGA_EDITOR_ACTIVITY_LEVELS,
  FPGA_EDITOR_COMPONENT_TYPES,
  FPGA_EDITOR_DRIVE_STRENGTHS,
  FPGA_EDITOR_IO_STANDARDS,
  FPGA_EDITOR_PULL_BEHAVIORS
} from '../core/FpgaBoardEditor';
import { CircTextExporter } from './CircDocumentExport';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0b1422';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';
const OK_TEXT: string = '#4ade80';
const UTF8: string = 'utf-8';

const FIELD_ID: number = 0;
const FIELD_NAME: number = 1;
const FIELD_VENDOR: number = 2;
const FIELD_FAMILY: number = 3;
const FIELD_PART: number = 4;
const FIELD_PACKAGE: number = 5;
const FIELD_SPEED: number = 6;
const FIELD_CLOCK_PIN: number = 7;
const FIELD_CLOCK_FREQ: number = 8;
const FIELD_TEMPERATURE: number = 9;
const FIELD_FLASH: number = 10;

const EDIT_DIRECTIONS: FpgaPinDirection[] = ['input', 'output', 'bidir'];

@Component
struct EditorChip {
  label: string = '';
  selected: boolean = false;
  danger: boolean = false;
  disabled: boolean = false;
  @State lightMode: boolean = false;
  onTap: () => void = () => {};

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    const store: PreferencesStore = new PreferencesStore();
    store.open(context);
    this.lightMode = resolveLightMode(store, context);
  }

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  build() {
    Text(this.label)
      .fontSize(12)
      .fontWeight(this.selected ? 700 : 400)
      .fontColor(this.disabled ? this.palette().placeholder : (this.danger ? (this.palette().light ? '#b91c1c' : '#fca5a5') :
        (this.selected ? this.palette().onAccent : this.palette().label)))
      .backgroundColor(this.selected ? this.palette().accent :
        (this.danger ? (this.palette().light ? '#fee2e2' : '#2a1518') : this.palette().card))
      .borderRadius(9)
      .border({ width: 1, color: this.palette().border })
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        if (!this.disabled) {
          this.onTap();
        }
      })
  }
}

class EditorPinRow {
  readonly componentIndex: number;
  readonly name: string;
  readonly direction: string;
  readonly ioStandard: string;
  readonly pullBehavior: string;
  readonly activityLevel: string;
  readonly driveStrength: string;
  readonly isClock: boolean;
  readonly summary: string;
  readonly key: string;

  constructor(componentIndex: number, pin: FpgaDraftPin, isClock: boolean,
    rev: number, clockLabel: string) {
    this.componentIndex = componentIndex;
    this.name = pin.name;
    this.direction = pin.direction === null ? 'none' : pin.direction;
    this.ioStandard = pin.ioStandard;
    this.pullBehavior = pin.pullBehavior;
    this.activityLevel = pin.activityLevel.length > 0 ? pin.activityLevel : '—';
    this.driveStrength = pin.driveStrength;
    this.isClock = isClock;
    this.summary = pin.name + ' · ' + this.direction + ' · ' + this.ioStandard +
      ' · ' + this.pullBehavior + ' · ' + this.activityLevel + ' · ' +
      this.driveStrength + (isClock ? ' · ' + clockLabel : '');
    this.key = rev + ':' + componentIndex + ':' + pin.name;
  }
}

class EditorComponentRow {
  readonly index: number;
  readonly tag: string;
  readonly label: string;
  readonly direction: string;
  readonly pins: EditorPinRow[];
  readonly key: string;

  constructor(index: number, component: FpgaDraftComponent, pins: EditorPinRow[],
    rev: number, untitledLabel: string) {
    this.index = index;
    this.tag = component.tag;
    this.label = component.label.length > 0 ? component.label : untitledLabel;
    this.direction = component.direction();
    this.pins = pins;
    this.key = rev + ':' + index + ':' + this.tag;
  }
}

@Component
export struct FpgaBoardEditorPanel {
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


  boardId: string = '';
  rawfilePath: string = '';
  onBack: () => void = () => {};

  @State status: string = '';
  @State statusError: boolean = false;
  @State busy: boolean = false;
  @State rev: number = 0;
  @State diagnosticsText: string = '';
  @State diagnosticsOk: boolean = true;
  @State xmlPreview: string = '';
  @State xmlOpen: boolean = false;

  @State editingComponentIndex: number = -1;
  @State editingPinName: string = '';
  @State editName: string = '';
  @State editDirection: string = 'bidir';
  @State editIo: string = 'Default';
  @State editPull: string = 'Default';
  @State editActivity: string = '';
  @State editDrive: string = 'Default';

  @State addPinOpen: boolean = false;
  @State addPinComponentIndex: number = -1;
  @State addPinName: string = '';
  @State addPinDirection: string = 'input';

  @State bulkOpen: boolean = false;
  @State bulkComponentIndex: number = -1;
  @State bulkNames: string = '';
  @State bulkDirection: string = 'input';

  @State addComponentOpen: boolean = false;
  @State newComponentType: string = FPGA_EDITOR_COMPONENT_TYPES[0];
  @State newComponentLabel: string = '';

  @State renameComponentIndex: number = -1;
  @State renameComponentLabel: string = '';

  private editor: FpgaBoardEditor | null = null;
  private draft: FpgaDraftBoard | null = null;

  aboutToAppear(): void {
    this.refreshPreferences();
    this.loadDraft();
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  private static toDirection(value: string): FpgaPinDirection {
    if (value === 'input') {
      return 'input';
    }
    if (value === 'output') {
      return 'output';
    }
    return 'bidir';
  }

  private setStatus(message: string, error: boolean): void {
    this.status = message;
    this.statusError = error;
  }

  private async loadDraft(): Promise<void> {
    this.busy = true;
    this.setStatus(this.t('正在载入开发板 ', 'Loading board ') + this.boardId + '…', false);
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const raw: Uint8Array = await context.resourceManager.getRawFileContent(this.rawfilePath);
      const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
      const text: string = decoder.decodeToString(raw);
      const board: FpgaBoard = parseFpgaBoardXml(text, this.rawfilePath, this.boardId);
      this.editor = FpgaBoardEditor.forBoard(board);
      this.draft = this.editor.board;
      this.rev++;
      this.setStatus(this.t('已载入开发板 ', 'Loaded board ') + board.id + this.t('（', ' (') + board.name + ')', false);
    } catch (err) {
      this.editor = null;
      this.draft = null;
      this.setStatus(this.t('开发板加载失败：', 'Failed to load board: ') + FpgaBoardEditorPanel.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  // -------------------------------------------------------------------------------------------
  // Board field helpers

  private boardText(fieldKey: number): string {
    const draft: FpgaDraftBoard | null = this.draft;
    if (draft === null) {
      return '';
    }
    if (fieldKey === FIELD_ID) {
      return draft.id;
    }
    if (fieldKey === FIELD_NAME) {
      return draft.name;
    }
    if (fieldKey === FIELD_VENDOR) {
      return draft.vendor;
    }
    if (fieldKey === FIELD_FAMILY) {
      return draft.family;
    }
    if (fieldKey === FIELD_PART) {
      return draft.part;
    }
    if (fieldKey === FIELD_PACKAGE) {
      return draft.packageName;
    }
    if (fieldKey === FIELD_SPEED) {
      return draft.speedGrade;
    }
    if (fieldKey === FIELD_CLOCK_PIN) {
      return draft.clockPin;
    }
    if (fieldKey === FIELD_CLOCK_FREQ) {
      return String(draft.clockFrequencyHz);
    }
    if (fieldKey === FIELD_TEMPERATURE) {
      return draft.temperature;
    }
    return draft.flashName;
  }

  private updateBoardField(fieldKey: number, value: string): void {
    const draft: FpgaDraftBoard | null = this.draft;
    if (draft === null) {
      return;
    }
    if (fieldKey === FIELD_ID) {
      draft.id = value;
    } else if (fieldKey === FIELD_NAME) {
      draft.name = value;
    } else if (fieldKey === FIELD_VENDOR) {
      draft.vendor = value;
    } else if (fieldKey === FIELD_FAMILY) {
      draft.family = value;
    } else if (fieldKey === FIELD_PART) {
      draft.part = value;
    } else if (fieldKey === FIELD_PACKAGE) {
      draft.packageName = value;
    } else if (fieldKey === FIELD_SPEED) {
      draft.speedGrade = value;
    } else if (fieldKey === FIELD_CLOCK_PIN) {
      draft.clockPin = value;
    } else if (fieldKey === FIELD_CLOCK_FREQ) {
      const parsed: number = Number.parseInt(value.trim(), 10);
      draft.clockFrequencyHz = Number.isSafeInteger(parsed) && /^[0-9]+$/.test(value.trim()) ?
        parsed : -1;
    } else if (fieldKey === FIELD_TEMPERATURE) {
      draft.temperature = value;
    } else if (fieldKey === FIELD_FLASH) {
      draft.flashName = value;
    }
  }

  private setClockIo(value: string): void {
    if (this.draft !== null) {
      this.draft.clockIoStandard = value;
      this.rev++;
    }
  }

  private setClockPull(value: string): void {
    if (this.draft !== null) {
      this.draft.clockPullBehavior = value;
      this.rev++;
    }
  }

  private setDefaultIo(value: string): void {
    if (this.draft !== null) {
      this.draft.defaultIoStandard = value;
      this.rev++;
    }
  }

  private setUnusedPull(value: string): void {
    if (this.draft !== null) {
      this.draft.unusedPinsPullBehavior = value;
      this.rev++;
    }
  }

  private toggleUsbTmc(): void {
    if (this.draft !== null) {
      this.draft.usbTmc = !this.draft.usbTmc;
      this.rev++;
    }
  }

  private isClockIo(value: string): boolean {
    return this.draft !== null && this.draft.clockIoStandard === value;
  }

  private isClockPull(value: string): boolean {
    return this.draft !== null && this.draft.clockPullBehavior === value;
  }

  private isDefaultIo(value: string): boolean {
    return this.draft !== null && this.draft.defaultIoStandard === value;
  }

  private isUnusedPull(value: string): boolean {
    return this.draft !== null && this.draft.unusedPinsPullBehavior === value;
  }

  private usbTmcLabel(): string {
    return this.draft !== null && this.draft.usbTmc ?
      this.t('USBTMC：开启', 'USBTMC: On') : this.t('USBTMC：关闭', 'USBTMC: Off');
  }

  // -------------------------------------------------------------------------------------------
  // Snapshots for rendering

  private componentRows(): EditorComponentRow[] {
    const rows: EditorComponentRow[] = [];
    const draft: FpgaDraftBoard | null = this.draft;
    if (draft === null) {
      return rows;
    }
    const clockKey: string = draft.clockPin.trim().toUpperCase();
    for (let c: number = 0; c < draft.components.length; c++) {
      const component: FpgaDraftComponent = draft.components[c];
      const pins: EditorPinRow[] = [];
      for (let p: number = 0; p < component.pins.length; p++) {
        const pin: FpgaDraftPin = component.pins[p];
        pins.push(new EditorPinRow(c, pin,
          clockKey.length > 0 && pin.name.trim().toUpperCase() === clockKey, this.rev,
          this.t('★时钟', '★clock')));
      }
      rows.push(new EditorComponentRow(c, component, pins, this.rev,
        this.t('（无标签）', '(untitled)')));
    }
    return rows;
  }

  // -------------------------------------------------------------------------------------------
  // Validation, preview and saving

  private reportDiagnostics(diagnostics: FpgaBoardDiagnostic[], prefix: string): void {
    const lines: string[] = [];
    for (let i: number = 0; i < diagnostics.length; i++) {
      lines.push(diagnostics[i].toString());
    }
    this.diagnosticsOk = diagnostics.length === 0;
    this.diagnosticsText = diagnostics.length === 0 ?
      this.t('校验通过：没有错误', 'Validation passed: no errors') : lines.join('\n');
    if (diagnostics.length === 0) {
      this.setStatus(prefix + this.t('校验通过', 'Validation passed'), false);
    } else {
      this.setStatus(prefix + this.t('校验失败：', 'Validation failed: ') + diagnostics.length +
        this.t(' 个问题', ' issues'), true);
    }
  }

  private validateDraft(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const validation: FpgaBoardValidation = editor.validate();
    this.reportDiagnostics(validation.diagnostics, '');
  }

  private serializeOrDiagnose(): string | null {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return null;
    }
    try {
      const xml: string = editor.serializeXml();
      this.diagnosticsOk = true;
      this.diagnosticsText = this.t('校验通过：没有错误', 'Validation passed: no errors');
      return xml;
    } catch (err) {
      if (err instanceof FpgaBoardEditorError) {
        const typed: FpgaBoardEditorError = err as FpgaBoardEditorError;
        this.reportDiagnostics(typed.diagnostics, this.t('无法生成 XML：', 'Failed to generate XML: '));
      } else {
        this.setStatus(this.t('序列化失败：', 'Serialization failed: ') + FpgaBoardEditorPanel.describe(err), true);
      }
      return null;
    }
  }

  private previewXml(): void {
    const xml: string | null = this.serializeOrDiagnose();
    if (xml === null) {
      return;
    }
    this.xmlPreview = xml;
    this.xmlOpen = true;
    this.setStatus(this.t('已生成 XML 预览', 'XML preview generated'), false);
  }

  private async saveXml(): Promise<void> {
    if (this.busy) {
      return;
    }
    const xml: string | null = this.serializeOrDiagnose();
    if (xml === null) {
      return;
    }
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const nameBase: string = this.boardId.length > 0 ? this.boardId : 'board';
      const uri: string | null = await CircTextExporter.saveText(context, xml, nameBase,
        '.xml', 'board.xml', ['Board XML (.xml)|.xml']);
      if (uri === null) {
        this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
        return;
      }
      this.setStatus(this.t('已保存：', 'Saved: ') + CircTextExporter.fileName(nameBase, '.xml', 'board.xml'), false);
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + FpgaBoardEditorPanel.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  private async saveCatalogJson(): Promise<void> {
    if (this.busy) {
      return;
    }
    const draft: FpgaDraftBoard | null = this.draft;
    if (draft === null) {
      return;
    }
    let json: string = '';
    try {
      const result: FpgaCatalogSaveResult = FpgaBoardEditor.saveDrafts([draft]);
      json = result.catalogJson;
      this.diagnosticsOk = true;
      this.diagnosticsText = this.t('校验通过：没有错误', 'Validation passed: no errors');
    } catch (err) {
      if (err instanceof FpgaBoardEditorError) {
        const typed: FpgaBoardEditorError = err as FpgaBoardEditorError;
        this.reportDiagnostics(typed.diagnostics, this.t('无法生成目录 JSON：', 'Failed to generate catalog JSON: '));
      } else {
        this.setStatus(this.t('目录 JSON 生成失败：', 'Catalog JSON generation failed: ') + FpgaBoardEditorPanel.describe(err), true);
      }
      return;
    }
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, json,
        'board-catalog', '.json', 'board-catalog.json',
        [this.t('JSON 文件 (.json)|.json', 'JSON file (.json)|.json')]);
      if (uri === null) {
        this.setStatus(this.t('已取消保存', 'Save cancelled'), false);
        return;
      }
      this.setStatus(this.t('已保存：', 'Saved: ') + 'board-catalog.json', false);
    } catch (err) {
      this.setStatus(this.t('保存失败：', 'Save failed: ') + FpgaBoardEditorPanel.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  private resetDraft(): void {
    if (this.editor === null) {
      return;
    }
    // Reload the pristine board by re-parsing the rawfile asynchronously.
    this.xmlPreview = '';
    this.xmlOpen = false;
    this.cancelPinEdit();
    this.addPinOpen = false;
    this.bulkOpen = false;
    this.addComponentOpen = false;
    this.renameComponentIndex = -1;
    this.rev++;
    this.loadDraft();
  }

  // -------------------------------------------------------------------------------------------
  // Components and pins mutations

  private afterMutation(diagnostic: FpgaBoardDiagnostic | null,
    okMessage: string): boolean {
    if (diagnostic !== null) {
      this.setStatus(diagnostic.toString(), true);
      this.diagnosticsOk = false;
      this.diagnosticsText = diagnostic.toString();
      return false;
    }
    this.rev++;
    this.setStatus(okMessage, false);
    return true;
  }

  private startRenameComponent(index: number, label: string): void {
    this.renameComponentIndex = index;
    this.renameComponentLabel = label;
    this.rev++;
  }

  private applyRenameComponent(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null || this.renameComponentIndex < 0) {
      return;
    }
    const diagnostic: FpgaBoardDiagnostic | null =
      editor.renameComponent(this.renameComponentIndex, this.renameComponentLabel);
    if (this.afterMutation(diagnostic, this.t('已重命名组件', 'Component renamed'))) {
      this.renameComponentIndex = -1;
      this.renameComponentLabel = '';
      this.rev++;
    }
  }

  private removeComponent(index: number): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const diagnostic: FpgaBoardDiagnostic | null = editor.removeComponent(index);
    if (this.afterMutation(diagnostic, this.t('已删除组件', 'Component removed'))) {
      if (this.editingComponentIndex === index) {
        this.cancelPinEdit();
      }
      this.renameComponentIndex = -1;
    }
  }

  private openAddComponent(): void {
    this.addComponentOpen = true;
    this.newComponentType = FPGA_EDITOR_COMPONENT_TYPES[0];
    this.newComponentLabel = '';
    this.rev++;
  }

  private confirmAddComponent(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const component: FpgaDraftComponent =
      new FpgaDraftComponent(this.newComponentType, this.newComponentLabel);
    const diagnostic: FpgaBoardDiagnostic | null = editor.addComponent(component);
    if (this.afterMutation(diagnostic, this.t('已添加组件 ', 'Component added: ') + this.newComponentType)) {
      this.addComponentOpen = false;
      this.newComponentLabel = '';
      this.rev++;
    }
  }

  private openPinEdit(componentIndex: number, pinName: string): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const pin: FpgaDraftPin | null = editor.findPin(pinName);
    if (pin === null) {
      this.setStatus(this.t('未找到引脚：', 'Pin not found: ') + pinName, true);
      return;
    }
    this.editingComponentIndex = componentIndex;
    this.editingPinName = pin.name;
    this.editName = pin.name;
    this.editDirection = pin.direction === null ? 'bidir' : pin.direction;
    this.editIo = pin.ioStandard;
    this.editPull = pin.pullBehavior;
    this.editActivity = pin.activityLevel;
    this.editDrive = pin.driveStrength;
    this.rev++;
  }

  private cancelPinEdit(): void {
    this.editingComponentIndex = -1;
    this.editingPinName = '';
    this.rev++;
  }

  private applyPinEdit(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null || this.editingPinName.length === 0) {
      return;
    }
    const oldName: string = this.editingPinName;
    let workingName: string = oldName;
    const nextName: string = this.editName.trim();
    if (nextName.length === 0) {
      this.setStatus(this.t('EMPTY_PIN_NAME: 新引脚名称不能为空',
        'EMPTY_PIN_NAME: New pin name cannot be empty'), true);
      return;
    }
    if (nextName !== oldName) {
      const renamed: FpgaBoardDiagnostic | null = editor.renamePin(oldName, nextName);
      if (renamed !== null) {
        this.afterMutation(renamed, '');
        return;
      }
      workingName = nextName;
    }
    let diagnostic: FpgaBoardDiagnostic | null =
      editor.setPinDirection(workingName,
        FpgaBoardEditorPanel.toDirection(this.editDirection));
    if (diagnostic === null) {
      diagnostic = editor.setPinIoStandard(workingName, this.editIo);
    }
    if (diagnostic === null && this.editPull !== 'Default') {
      diagnostic = editor.setPinPullBehavior(workingName, this.editPull);
    }
    if (diagnostic === null) {
      diagnostic = editor.setPinActivityLevel(workingName, this.editActivity);
    }
    if (diagnostic === null) {
      diagnostic = editor.setPinDriveStrength(workingName, this.editDrive);
    }
    if (this.afterMutation(diagnostic, this.t('已更新引脚 ', 'Pin updated: ') + workingName)) {
      this.editingComponentIndex = -1;
      this.editingPinName = '';
      this.rev++;
    }
  }

  private removePin(componentIndex: number, pinName: string): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const diagnostic: FpgaBoardDiagnostic | null =
      editor.removePinFrom(componentIndex, pinName);
    if (this.afterMutation(diagnostic, this.t('已移除引脚 ', 'Pin removed: ') + pinName)) {
      if (this.editingPinName === pinName &&
        this.editingComponentIndex === componentIndex) {
        this.editingComponentIndex = -1;
        this.editingPinName = '';
      }
    }
  }

  private setClockPin(pinName: string): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null) {
      return;
    }
    const diagnostic: FpgaBoardDiagnostic | null = editor.setClockPin(pinName);
    this.afterMutation(diagnostic, this.t('已将 ', 'Set clock pin: ') + pinName);
  }

  private openAddPin(componentIndex: number): void {
    this.addPinOpen = true;
    this.addPinComponentIndex = componentIndex;
    this.addPinName = '';
    this.addPinDirection = 'input';
    this.rev++;
  }

  private confirmAddPin(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null || this.addPinComponentIndex < 0) {
      return;
    }
    const diagnostic: FpgaBoardDiagnostic | null = editor.addPinNamed(
      this.addPinComponentIndex, this.addPinName,
      FpgaBoardEditorPanel.toDirection(this.addPinDirection));
    if (this.afterMutation(diagnostic, this.t('已添加引脚 ', 'Pin added: ') + this.addPinName.trim())) {
      this.addPinOpen = false;
      this.addPinName = '';
      this.addPinComponentIndex = -1;
      this.rev++;
    }
  }

  private openBulkAdd(componentIndex: number): void {
    this.bulkOpen = true;
    this.bulkComponentIndex = componentIndex;
    this.bulkNames = '';
    this.bulkDirection = 'input';
    this.rev++;
  }

  private confirmBulkAdd(): void {
    const editor: FpgaBoardEditor | null = this.editor;
    if (editor === null || this.bulkComponentIndex < 0) {
      return;
    }
    const names: string[] = [];
    const parts: string[] = this.bulkNames.split(',');
    for (let i: number = 0; i < parts.length; i++) {
      const name: string = parts[i].trim();
      if (name.length > 0) {
        names.push(name);
      }
    }
    const diagnostic: FpgaBoardDiagnostic | null = editor.bulkAddPins(
      this.bulkComponentIndex, names,
      FpgaBoardEditorPanel.toDirection(this.bulkDirection));
    if (this.afterMutation(diagnostic, this.t('已批量添加 ', 'Bulk added ') + names.length + this.t(' 个引脚', ' pins'))) {
      this.bulkOpen = false;
      this.bulkNames = '';
      this.bulkComponentIndex = -1;
      this.rev++;
    }
  }

  // -------------------------------------------------------------------------------------------
  // UI builders

  @Builder
  boardField(label: string, value: string, fieldKey: number) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      TextInput({ text: value, placeholder: label })
        .fontSize(13)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .borderRadius(8)
        .height(36)
        .padding({ left: 10, right: 10 })
        .onChange((input: string): void => {
          this.updateBoardField(fieldKey, input);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: 6 })
  }

  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(700)
      .fontColor(this.palette().text)
      .width('100%')
      .margin({ top: 4, bottom: 6 })
  }

  @Builder
  pinEditForm() {
    Column({ space: 6 }) {
      Text(this.t('编辑引脚 ', 'Edit pin ') + this.editingPinName)
        .fontSize(12)
        .fontWeight(600)
        .fontColor(ACCENT)
        .width('100%')
      TextInput({ text: this.editName, placeholder: this.t('引脚名称', 'Pin name') })
        .fontSize(13)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .borderRadius(8)
        .height(34)
        .padding({ left: 10, right: 10 })
        .onChange((value: string): void => {
          this.editName = value;
        })
      Text(this.t('方向', 'Direction'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(EDIT_DIRECTIONS, (dir: FpgaPinDirection) => {
          EditorChip({
            label: dir,
            selected: this.editDirection === dir,
            onTap: (): void => {
              this.editDirection = dir;
              this.rev++;
            }
          })
        }, (dir: FpgaPinDirection) => dir)
      }
      .width('100%')
      Text(this.t('IO 标准', 'IO standard'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(FPGA_EDITOR_IO_STANDARDS, (value: string) => {
          EditorChip({
            label: value,
            selected: this.editIo === value,
            onTap: (): void => {
              this.editIo = value;
              this.rev++;
            }
          })
        }, (value: string) => value)
      }
      .width('100%')
      Text(this.t('上下拉行为', 'Pull behavior'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(FPGA_EDITOR_PULL_BEHAVIORS, (value: string) => {
          EditorChip({
            label: value,
            selected: this.editPull === value,
            onTap: (): void => {
              this.editPull = value;
              this.rev++;
            }
          })
        }, (value: string) => value)
      }
      .width('100%')
      Text(this.t('活动电平', 'Activity level'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        EditorChip({
          label: this.t('（空）', '(none)'),
          selected: this.editActivity.length === 0,
          onTap: (): void => {
            this.editActivity = '';
            this.rev++;
          }
        })
        ForEach(FPGA_EDITOR_ACTIVITY_LEVELS, (value: string) => {
          EditorChip({
            label: value,
            selected: this.editActivity === value,
            onTap: (): void => {
              this.editActivity = value;
              this.rev++;
            }
          })
        }, (value: string) => value)
      }
      .width('100%')
      Text(this.t('驱动强度', 'Drive strength'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(FPGA_EDITOR_DRIVE_STRENGTHS, (value: string) => {
          EditorChip({
            label: value,
            selected: this.editDrive === value,
            onTap: (): void => {
              this.editDrive = value;
              this.rev++;
            }
          })
        }, (value: string) => value)
      }
      .width('100%')
      Row({ space: 6 }) {
        EditorChip({
          label: this.t('应用', 'Apply'),
          selected: true,
          onTap: (): void => {
            this.applyPinEdit();
          }
        })
        EditorChip({
          label: this.t('取消', 'Cancel'),
          onTap: (): void => {
            this.cancelPinEdit();
          }
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor(this.palette().panel)
    .borderRadius(8)
    .border({ width: 1, color: this.palette().border })
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 6 })
  }

  @Builder
  addPinForm(componentIndex: number) {
    Column({ space: 6 }) {
      Text(this.t('添加引脚到 ', 'Add pin to component #') + (componentIndex + 1))
        .fontSize(12)
        .fontWeight(600)
        .fontColor(ACCENT)
        .width('100%')
      TextInput({ text: this.addPinName, placeholder: this.t('引脚名称', 'Pin name') })
        .fontSize(13)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .borderRadius(8)
        .height(34)
        .padding({ left: 10, right: 10 })
        .onChange((value: string): void => {
          this.addPinName = value;
        })
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(EDIT_DIRECTIONS, (dir: FpgaPinDirection) => {
          EditorChip({
            label: dir,
            selected: this.addPinDirection === dir,
            onTap: (): void => {
              this.addPinDirection = dir;
              this.rev++;
            }
          })
        }, (dir: FpgaPinDirection) => dir)
      }
      .width('100%')
      Row({ space: 6 }) {
        EditorChip({
          label: this.t('添加', 'Add'),
          selected: true,
          onTap: (): void => {
            this.confirmAddPin();
          }
        })
        EditorChip({
          label: this.t('取消', 'Cancel'),
          onTap: (): void => {
            this.addPinOpen = false;
            this.addPinComponentIndex = -1;
            this.rev++;
          }
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor(this.palette().panel)
    .borderRadius(8)
    .border({ width: 1, color: this.palette().border })
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 6 })
  }

  @Builder
  bulkAddForm(componentIndex: number) {
    Column({ space: 6 }) {
      Text(this.t('批量添加引脚到 ', 'Bulk add pins to component #') + (componentIndex + 1))
        .fontSize(12)
        .fontWeight(600)
        .fontColor(ACCENT)
        .width('100%')
      TextInput({ text: this.bulkNames, placeholder: this.t('引脚1, 引脚2, …（逗号分隔）', 'pin1, pin2, … (comma separated)') })
        .fontSize(13)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .borderRadius(8)
        .height(34)
        .padding({ left: 10, right: 10 })
        .onChange((value: string): void => {
          this.bulkNames = value;
        })
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(EDIT_DIRECTIONS, (dir: FpgaPinDirection) => {
          EditorChip({
            label: dir,
            selected: this.bulkDirection === dir,
            onTap: (): void => {
              this.bulkDirection = dir;
              this.rev++;
            }
          })
        }, (dir: FpgaPinDirection) => dir)
      }
      .width('100%')
      Row({ space: 6 }) {
        EditorChip({
          label: this.t('批量添加', 'Bulk add'),
          selected: true,
          onTap: (): void => {
            this.confirmBulkAdd();
          }
        })
        EditorChip({
          label: this.t('取消', 'Cancel'),
          onTap: (): void => {
            this.bulkOpen = false;
            this.bulkComponentIndex = -1;
            this.rev++;
          }
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor(this.palette().panel)
    .borderRadius(8)
    .border({ width: 1, color: this.palette().border })
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 6 })
  }

  @Builder
  addComponentForm() {
    Column({ space: 6 }) {
      Text(this.t('添加 IO 组件', 'Add IO component'))
        .fontSize(12)
        .fontWeight(600)
        .fontColor(ACCENT)
        .width('100%')
      Text(this.t('组件类型', 'Component type'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(FPGA_EDITOR_COMPONENT_TYPES, (type: string) => {
          EditorChip({
            label: type,
            selected: this.newComponentType === type,
            onTap: (): void => {
              this.newComponentType = type;
              this.rev++;
            }
          })
        }, (type: string) => type)
      }
      .width('100%')
      TextInput({ text: this.newComponentLabel, placeholder: this.t('组件标签', 'Component label') })
        .fontSize(13)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().placeholder)
        .backgroundColor(this.palette().panel)
        .borderRadius(8)
        .height(34)
        .padding({ left: 10, right: 10 })
        .onChange((value: string): void => {
          this.newComponentLabel = value;
        })
      Row({ space: 6 }) {
        EditorChip({
          label: this.t('添加组件', 'Add component'),
          selected: true,
          onTap: (): void => {
            this.confirmAddComponent();
          }
        })
        EditorChip({
          label: this.t('取消', 'Cancel'),
          onTap: (): void => {
            this.addComponentOpen = false;
            this.rev++;
          }
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor(this.palette().panel)
    .borderRadius(8)
    .border({ width: 1, color: this.palette().border })
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: 8 })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text(this.t('← 返回', '← Back'))
          .fontSize(13)
          .fontColor(this.palette().label)
          .backgroundColor(this.palette().card)
          .borderRadius(9)
          .padding(8)
          .onClick(() => {
            this.onBack();
          })
        Column() {
          Text(this.t('开发板编辑器', 'Board Editor'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.boardId + ' · ' + this.rawfilePath)
            .fontSize(11)
            .fontColor(this.palette().muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 8 })

      Scroll() {
        Column({ space: 8 }) {
          Text(this.status)
            .fontSize(11)
            .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
            .width('100%')

          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            EditorChip({
              label: this.t('校验', 'Validate'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.validateDraft();
              }
            })
            EditorChip({
              label: this.t('预览 XML', 'Preview XML'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.previewXml();
              }
            })
            EditorChip({
              label: this.t('保存 XML', 'Save XML'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.saveXml();
              }
            })
            EditorChip({
              label: this.t('导出目录 JSON', 'Export catalog JSON'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.saveCatalogJson();
              }
            })
            EditorChip({
              label: this.t('添加组件', 'Add component'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.openAddComponent();
              }
            })
            EditorChip({
              label: this.t('重置', 'Reset'),
              disabled: this.busy || this.draft === null,
              onTap: (): void => {
                this.resetDraft();
              }
            })
          }
          .width('100%')

          if (this.addComponentOpen) {
            this.addComponentForm()
          }

          if (this.draft !== null) {
            Column({ space: 2 }) {
              this.sectionTitle(this.t('板卡信息', 'Board information'))
              this.boardField(this.t('板卡 ID', 'Board ID'), this.boardText(FIELD_ID), FIELD_ID)
              this.boardField(this.t('XML 根名称', 'XML root name'), this.boardText(FIELD_NAME), FIELD_NAME)
              this.boardField(this.t('厂商 (Vendor)', 'Vendor'), this.boardText(FIELD_VENDOR), FIELD_VENDOR)
              this.boardField(this.t('系列 (Family)', 'Family'), this.boardText(FIELD_FAMILY), FIELD_FAMILY)
              this.boardField(this.t('型号 (Part)', 'Part'), this.boardText(FIELD_PART), FIELD_PART)
              this.boardField(this.t('封装 (Package)', 'Package'), this.boardText(FIELD_PACKAGE), FIELD_PACKAGE)
              this.boardField(this.t('速度等级 (Speedgrade)', 'Speed grade'), this.boardText(FIELD_SPEED), FIELD_SPEED)
              this.boardField(this.t('时钟引脚', 'Clock pin'), this.boardText(FIELD_CLOCK_PIN), FIELD_CLOCK_PIN)
              this.boardField(this.t('时钟频率 (Hz)', 'Clock frequency (Hz)'), this.boardText(FIELD_CLOCK_FREQ), FIELD_CLOCK_FREQ)
              this.boardField(this.t('温度等级 (Temperature)', 'Temperature grade'),
                this.boardText(FIELD_TEMPERATURE), FIELD_TEMPERATURE)
              this.boardField(this.t('Flash 名称', 'Flash name'), this.boardText(FIELD_FLASH), FIELD_FLASH)
              EditorChip({
                label: this.usbTmcLabel(),
                selected: this.draft !== null && this.draft.usbTmc,
                onTap: (): void => {
                  this.toggleUsbTmc();
                }
              })
              Text(this.t('时钟 IO 标准', 'Clock IO standard'))
                .fontSize(11)
                .fontColor(this.palette().muted)
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(FPGA_EDITOR_IO_STANDARDS, (value: string) => {
                  EditorChip({
                    label: value,
                    selected: this.isClockIo(value),
                    onTap: (): void => {
                      this.setClockIo(value);
                    }
                  })
                }, (value: string) => value)
              }
              .width('100%')
              Text(this.t('时钟上下拉', 'Clock pull behavior'))
                .fontSize(11)
                .fontColor(this.palette().muted)
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(FPGA_EDITOR_PULL_BEHAVIORS, (value: string) => {
                  EditorChip({
                    label: value,
                    selected: this.isClockPull(value),
                    onTap: (): void => {
                      this.setClockPull(value);
                    }
                  })
                }, (value: string) => value)
              }
              .width('100%')
              Text(this.t('默认 IO 标准', 'Default IO standard'))
                .fontSize(11)
                .fontColor(this.palette().muted)
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(FPGA_EDITOR_IO_STANDARDS, (value: string) => {
                  EditorChip({
                    label: value,
                    selected: this.isDefaultIo(value),
                    onTap: (): void => {
                      this.setDefaultIo(value);
                    }
                  })
                }, (value: string) => value)
              }
              .width('100%')
              Text(this.t('未使用引脚上下拉', 'Unused pin pull behavior'))
                .fontSize(11)
                .fontColor(this.palette().muted)
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(FPGA_EDITOR_PULL_BEHAVIORS, (value: string) => {
                  EditorChip({
                    label: value,
                    selected: this.isUnusedPull(value),
                    onTap: (): void => {
                      this.setUnusedPull(value);
                    }
                  })
                }, (value: string) => value)
              }
              .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().card)
            .borderRadius(10)
            .border({ width: 1, color: this.palette().border })
            .alignItems(HorizontalAlign.Start)

            if (this.xmlOpen && this.xmlPreview.length > 0) {
              Column({ space: 4 }) {
                Text(this.t('XML 预览', 'XML preview'))
                  .fontSize(12)
                  .fontWeight(700)
                  .fontColor(this.palette().text)
                  .width('100%')
                Text(this.xmlPreview)
                  .fontSize(10)
                  .fontColor(this.palette().label)
                  .fontFamily('monospace')
                  .width('100%')
                EditorChip({
                  label: this.t('收起预览', 'Hide preview'),
                  onTap: (): void => {
                    this.xmlOpen = false;
                    this.rev++;
                  }
                })
              }
              .width('100%')
              .padding(10)
              .backgroundColor(this.palette().panel)
              .borderRadius(10)
              .border({ width: 1, color: this.palette().border })
              .alignItems(HorizontalAlign.Start)
            }

            Text(this.t('IO 组件与引脚（', 'IO components and pins (') + this.componentRows().length + this.t(' 个组件）', ' components)'))
              .fontSize(12)
              .fontColor(this.palette().muted)
              .width('100%')

            ForEach(this.componentRows(), (component: EditorComponentRow) => {
              Column({ space: 4 }) {
                Text(component.tag + ' · ' + component.label + ' · ' + component.direction)
                  .fontSize(13)
                  .fontWeight(600)
                  .fontColor(ACCENT)
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  EditorChip({
                    label: this.t('重命名', 'Rename'),
                    onTap: (): void => {
                      this.startRenameComponent(component.index, component.label);
                    }
                  })
                  EditorChip({
                    label: this.t('＋引脚', '+ Pin'),
                    onTap: (): void => {
                      this.openAddPin(component.index);
                    }
                  })
                  EditorChip({
                    label: this.t('批量添加', 'Bulk add'),
                    onTap: (): void => {
                      this.openBulkAdd(component.index);
                    }
                  })
                  EditorChip({
                    label: this.t('删除', 'Delete'),
                    danger: true,
                    onTap: (): void => {
                      this.removeComponent(component.index);
                    }
                  })
                }
                .width('100%')

                if (this.renameComponentIndex === component.index) {
                  Row({ space: 6 }) {
                    TextInput({ text: this.renameComponentLabel, placeholder: this.t('组件标签', 'Component label') })
                      .fontSize(13)
                      .fontColor(this.palette().text)
                      .placeholderColor(this.palette().placeholder)
                      .backgroundColor(this.palette().panel)
                      .borderRadius(8)
                      .height(34)
                      .padding({ left: 10, right: 10 })
                      .layoutWeight(1)
                      .onChange((value: string): void => {
                        this.renameComponentLabel = value;
                      })
                    Text(this.t('应用', 'Apply'))
                      .fontSize(12)
                      .fontColor(this.palette().onAccent)
                      .fontWeight(600)
                      .backgroundColor(ACCENT)
                      .borderRadius(8)
                      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                      .onClick(() => {
                        this.applyRenameComponent();
                      })
                    Text(this.t('取消', 'Cancel'))
                      .fontSize(12)
                      .fontColor(this.palette().label)
                      .backgroundColor(this.palette().panel)
                      .borderRadius(8)
                      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                      .onClick(() => {
                        this.renameComponentIndex = -1;
                        this.renameComponentLabel = '';
                        this.rev++;
                      })
                  }
                  .width('100%')
                }

                if (component.pins.length === 0) {
                  Text(this.t('无引脚', 'No pins'))
                    .fontSize(11)
                    .fontColor(this.palette().muted)
                    .width('100%')
                } else {
                  ForEach(component.pins, (pin: EditorPinRow) => {
                    Column({ space: 4 }) {
                      Text(pin.summary)
                        .fontSize(11)
                        .fontColor(this.palette().text)
                        .width('100%')
                      Flex({ wrap: FlexWrap.Wrap }) {
                        EditorChip({
                          label: this.t('编辑', 'Edit'),
                          onTap: (): void => {
                            this.openPinEdit(pin.componentIndex, pin.name);
                          }
                        })
                        EditorChip({
                          label: this.t('设时钟', 'Set clock'),
                          onTap: (): void => {
                            this.setClockPin(pin.name);
                          }
                        })
                        EditorChip({
                          label: this.t('移除', 'Remove'),
                          danger: true,
                          onTap: (): void => {
                            this.removePin(pin.componentIndex, pin.name);
                          }
                        })
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding({ left: 8, top: 4, bottom: 4 })
                    .backgroundColor(this.palette().panel)
                    .borderRadius(8)
                    .alignItems(HorizontalAlign.Start)
                  }, (pin: EditorPinRow) => pin.key)
                }

                if (this.editingComponentIndex === component.index &&
                  this.editingPinName.length > 0) {
                  this.pinEditForm()
                }
                if (this.addPinOpen && this.addPinComponentIndex === component.index) {
                  this.addPinForm(component.index)
                }
                if (this.bulkOpen && this.bulkComponentIndex === component.index) {
                  this.bulkAddForm(component.index)
                }
              }
              .width('100%')
              .padding(10)
              .backgroundColor(this.palette().card)
              .borderRadius(10)
              .border({ width: 1, color: this.palette().border })
              .alignItems(HorizontalAlign.Start)
            }, (component: EditorComponentRow) => component.key)
          }

          if (this.diagnosticsText.length > 0) {
            Column({ space: 4 }) {
              Text(this.t('校验诊断', 'Validation diagnostics'))
                .fontSize(12)
                .fontColor(this.palette().muted)
                .width('100%')
              Text(this.diagnosticsText)
                .fontSize(11)
                .fontColor(this.diagnosticsOk ? OK_TEXT : ERROR_TEXT)
                .fontFamily('monospace')
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().panel)
            .borderRadius(10)
            .border({ width: 1, color: this.palette().border })
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 4, bottom: 16 })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().panel)
  }
}
