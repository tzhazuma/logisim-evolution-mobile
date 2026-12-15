import { common } from '@kit.AbilityKit';
import { CompType, parseCircuitJson } from '../model/CircuitEngine';
import type { Circuit } from '../model/CircuitEngine';
import { LegacyCircMigrator } from '../core/LegacyCircMigrator';
import type { CircProject } from '../core/CircProject';
import { CircDocumentPanel } from '../view/CircDocumentPanel';
import { CircuitStore } from '../store/CircuitStore';
import { AutoSaveSession, AUTO_SAVE_DELAY_MS } from '../store/AutoSaveSession';
import type { SaveReason } from '../store/AutoSaveSession';
import { SystemTimerScheduler } from '../store/AutoSaveController';
import { DEFAULT_RECENT_LIMIT, RECENT_KIND_LEGACY, RecentProjects } from '../store/RecentProjects';
import type { RecentProject } from '../store/RecentProjects';
import { CircuitCanvas, MODE_SELECT, MODE_CONNECT, MODE_DELETE } from '../view/CircuitCanvas';
import { PreferencesPanel } from '../view/PreferencesPanel';
import { PreferencesStore } from '../store/PreferencesStore';
import type { PreferencePalette } from '../view/PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from '../view/PreferenceApplier';
import { SocWorkbenchPanel } from '../view/SocWorkbenchPanel';
import { VhdlEditorPanel } from '../view/VhdlEditorPanel';
import { VerilogWorkbenchPanel } from '../view/VerilogWorkbenchPanel';
import { TclConsolePanel } from '../view/TclConsolePanel';
import { ExternalToolsPanel } from '../view/ExternalToolsPanel';
import { subscribeWideLayout } from '../view/ResponsiveHelper';
import type { WideLayoutSubscription } from '../view/ResponsiveHelper';

interface PaletteItem {
  type: CompType;
  label: string;
}

@Entry
@Component
struct Index {
  private canvas: CircuitCanvas = new CircuitCanvas();
  private store: CircuitStore = new CircuitStore();
  private preferencesStore: PreferencesStore = new PreferencesStore();
  @State lightMode: boolean = false;
  @State english: boolean = false;
  private palette: PaletteItem[] = [
    { type: 'input', label: '输入' },
    { type: 'output', label: '输出' },
    { type: 'and', label: 'AND' },
    { type: 'or', label: 'OR' },
    { type: 'xor', label: 'XOR' },
    { type: 'not', label: 'NOT' },
    { type: 'nand', label: 'NAND' },
    { type: 'nor', label: 'NOR' }
  ];

  @State modeNum: number = MODE_SELECT;
  @State status: string = '点按输入元件可切换 0/1，拖动可移动元件';
  @State simText: string = '已稳定';
  @State outputText: string = '';
  @State compCount: number = 0;
  @State connCount: number = 0;
  @State undoEnabled: boolean = false;
  @State redoEnabled: boolean = false;
  @State zoomText: string = '100%';
  @State selectedId: string = '';
  @State selectedLabel: string = '';
  @State editLabel: string = '';
  @State clipboardReady: boolean = false;
  @State showCirc: boolean = false;
  @State dirty: boolean = false;
  @State saveStateText: string = '已保存';
  @State showRecent: boolean = false;
  @State showPreferences: boolean = false;
  @State showSocWorkbench: boolean = false;
  @State showVhdlEditor: boolean = false;
  @State showVerilogWorkbench: boolean = false;
  @State showTclConsole: boolean = false;
  @State showExternalTools: boolean = false;
  @State experimentalEnabled: boolean = false;
  @State isWide: boolean = false;
  private wideSub: WideLayoutSubscription | null = null;
  @State recentItems: RecentProject[] = [];
  private migrationProject: CircProject | null = null;
  private session: AutoSaveSession | null = null;
  private recoveryPendingDecision: boolean = false;
  private recoveryChecked: boolean = false;

  aboutToAppear(): void {
    this.refreshPreferences();
    this.wideSub = subscribeWideLayout((wide: boolean): void => {
      this.isWide = wide;
    });
    this.canvas.onStatus = (text: string): void => {
      this.status = text;
    };
    this.canvas.onChanged = (): void => {
      this.refreshInfo();
    };
    this.canvas.onSelection = (): void => {
      this.syncSelection(true);
    };
    this.canvas.onZoom = (value: number): void => {
      this.zoomText = Math.round(value * 100) + '%';
    };
    this.ensureSession();
    if (this.session === null) {
      return;
    }
    this.recentItems = this.session.loadStoredRecent();
    const saved: string = this.store.load();
    if (saved.length > 0) {
      const error: string | null = this.canvas.engine.loadJson(saved);
      if (error === null) {
        this.status = '已恢复上次保存的电路：' + this.canvas.engine.circuit.name;
      }
    }
    this.session.initialize(this.canvas.engine.saveJson(), this.canvas.engine.circuit.name);
    this.refreshInfo();
  }

  onPageShow(): void {
    this.refreshPreferences();
    if (this.recoveryChecked) {
      return;
    }
    this.recoveryChecked = true;
    setTimeout((): void => {
      this.promptRecoveryIfNeeded();
    }, 0);
  }

  onPageHide(): void {
    this.flushForLifecycle('hide');
  }

  aboutToDisappear(): void {
    this.flushForLifecycle('hide');
    if (this.wideSub !== null) {
      this.wideSub.dispose();
      this.wideSub = null;
    }
  }

  private refreshPreferences(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.preferencesStore.open(context);
    this.lightMode = resolveLightMode(this.preferencesStore, context);
    this.english = isEnglishLanguage(this.preferencesStore);
    this.canvas.setRenderPreferences(
      this.lightMode,
      this.preferencesStore.getShowPinValues(),
      this.preferencesStore.getShowWireValues()
    );
    this.canvas.setCanvasPreferences(
      this.preferencesStore.getShowGrid(),
      this.preferencesStore.getSnapToGrid(),
      this.preferencesStore.getGridSize()
    );
    this.experimentalEnabled = this.preferencesStore.getExperimentalFeatures();
    if (!this.experimentalEnabled) {
      this.showExternalTools = false;
    }
  }

  private uiPalette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  private bgColor(): string {
    return this.uiPalette().bg;
  }

  private panelColor(): string {
    return this.uiPalette().panel;
  }

  private cardColor(): string {
    return this.uiPalette().card;
  }

  private resolveBorderColor(): string {
    return this.uiPalette().border;
  }

  private textColor(): string {
    return this.uiPalette().text;
  }

  private mutedColor(): string {
    return this.uiPalette().muted;
  }

  private accentColor(): string {
    return this.lightMode ? '#0369a1' : '#7dd3fc';
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
  }

  private ensureStore(): void {
    if (!this.store.isOpen()) {
      this.store.open(this.getUIContext().getHostContext());
    }
  }

  private ensureSession(): void {
    this.ensureStore();
    if (this.session !== null) {
      return;
    }
    const session: AutoSaveSession = new AutoSaveSession(
      this.store,
      new SystemTimerScheduler(),
      this.preferencesStore.getAutoSaveDelayMs(AUTO_SAVE_DELAY_MS),
      DEFAULT_RECENT_LIMIT
    );
    session.onStateChanged = (dirty: boolean, stateText: string): void => {
      this.dirty = dirty;
      this.saveStateText = stateText;
    };
    session.onRecentChanged = (items: RecentProject[]): void => {
      this.recentItems = items;
    };
    session.onSaved = (reason: SaveReason, name: string, json: string): void => {
      this.handleSaved(reason, name);
    };
    this.session = session;
  }

  private syncSelection(resetInput: boolean): void {
    const comp = this.canvas.selectedComponent();
    this.selectedId = comp === undefined ? '' : comp.id;
    this.selectedLabel = comp === undefined ? '' : comp.label;
    if (resetInput) {
      this.editLabel = comp === undefined ? '' : comp.label;
    }
    this.clipboardReady = this.canvas.hasClipboard();
  }

  private refreshInfo(): void {
    this.syncSelection(false);
    const engine = this.canvas.engine;
    this.compCount = engine.circuit.components.length;
    this.connCount = engine.circuit.connections.length;
    this.undoEnabled = engine.canUndo();
    this.redoEnabled = engine.canRedo();
    this.outputText = engine.outputText();
    if (engine.sim.hasOscillation()) {
      this.simText = '振荡';
    } else if (!engine.sim.converged) {
      this.simText = '未收敛';
    } else {
      this.simText = '已稳定';
    }
    if (this.session !== null) {
      this.session.noteModel(engine.saveJson(), engine.circuit.name);
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
  }

  private setMode(mode: number): void {
    this.modeNum = mode;
    this.canvas.setMode(mode);
    if (mode === MODE_SELECT) {
      this.status = '选择模式：点按输入切换 0/1，拖动元件，空白处拖动平移';
    } else if (mode === MODE_CONNECT) {
      this.status = '连线模式：先点按源元件，再点按目标元件的输入端口位置';
    } else {
      this.status = '删除模式：点按元件删除它，点按连线删除该连线';
    }
  }

  private handleSaved(reason: SaveReason, name: string): void {
    if (reason === 'manual') {
      this.toast('已保存 ' + name + '（' + this.canvas.engine.circuit.components.length + ' 个元件）');
      this.status = '电路已保存到本机 preferences';
    } else if (reason === 'auto') {
      this.status = '已自动保存：' + name;
    }
  }

  private flushForLifecycle(reason: SaveReason): void {
    if (this.recoveryPendingDecision) {
      return;
    }
    if (this.session === null || !this.store.isOpen()) {
      return;
    }
    this.session.saveNow(reason);
  }

  private flushBeforeSwitch(): void {
    this.showRecent = false;
    this.flushForLifecycle('switch');
  }

  private saveCircuit(): void {
    this.ensureSession();
    if (this.session === null) {
      return;
    }
    if (!this.store.isOpen()) {
      this.toast('本机存储不可用，无法保存');
      return;
    }
    const ok: boolean = this.session.saveNow('manual');
    if (!ok) {
      this.toast('保存失败');
    }
  }

  private restoreCircuit(): void {
    this.ensureSession();
    if (this.session === null) {
      return;
    }
    const saved: string = this.store.load();
    if (saved.length === 0) {
      this.toast('还没有保存过电路');
      return;
    }
    const error: string | null = this.canvas.engine.loadJson(saved);
    if (error !== null) {
      this.toast(error);
      return;
    }
    const name: string = this.canvas.engine.circuit.name;
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.canvas.fitView();
    this.canvas.redraw();
    this.session.adoptProject(this.canvas.engine.saveJson(), name, false, 'restore');
    this.status = '已读取：' + name;
    this.refreshInfo();
  }

  private promptRecoveryIfNeeded(): void {
    if (this.session === null) {
      return;
    }
    if (!this.session.hasPendingRecovery()) {
      if (this.session.hasCorruptRecovery()) {
        this.session.discardRecovery();
        this.status = '已忽略损坏的恢复快照';
        this.toast('恢复快照已损坏，已忽略');
      }
      return;
    }
    const snapshot = this.session.pendingRecovery();
    if (snapshot === null) {
      return;
    }
    const parsed: Circuit | null = parseCircuitJson(snapshot.json);
    if (parsed === null) {
      this.session.discardRecovery();
      this.status = '恢复快照已失效，已丢弃';
      this.toast('恢复快照已失效，已丢弃');
      return;
    }
    const snapshotName: string = parsed.name;
    this.recoveryPendingDecision = true;
    AlertDialog.show({
      title: '恢复未保存的电路',
      message: '上次编辑未正常结束，发现「' + snapshotName + '」的临时恢复快照。是否恢复？',
      primaryButton: {
        value: '丢弃',
        fontColor: '#ef4444',
        action: () => {
          this.discardRecovery();
        }
      },
      secondaryButton: {
        value: '恢复',
        action: () => {
          this.recoverSnapshot();
        }
      }
    });
  }

  private recoverSnapshot(): void {
    this.recoveryPendingDecision = false;
    if (this.session === null) {
      return;
    }
    const snapshot = this.session.pendingRecovery();
    if (snapshot === null) {
      this.toast('没有可恢复的临时快照');
      return;
    }
    const error: string | null = this.canvas.engine.loadJson(snapshot.json);
    if (error !== null) {
      this.session.discardRecovery();
      this.toast('恢复失败：' + error);
      return;
    }
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.canvas.fitView();
    this.canvas.redraw();
    this.status = '已恢复临时快照：' + this.canvas.engine.circuit.name + '（尚未保存）';
    this.refreshInfo();
  }

  private discardRecovery(): void {
    this.recoveryPendingDecision = false;
    if (this.session === null) {
      return;
    }
    this.session.discardRecovery();
    const saved: string = this.store.load();
    let loaded: boolean = false;
    if (saved.length > 0) {
      const error: string | null = this.canvas.engine.loadJson(saved);
      loaded = error === null;
    }
    if (!loaded) {
      this.canvas.engine.loadSample();
    }
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.canvas.fitView();
    this.canvas.redraw();
    this.session.adoptProject(
      this.canvas.engine.saveJson(),
      this.canvas.engine.circuit.name,
      false,
      'restore'
    );
    this.status = '已丢弃临时恢复快照，保留上次保存的电路';
    this.refreshInfo();
  }

  private deleteRecent(id: string): void {
    if (this.session === null) {
      return;
    }
    if (this.session.removeRecent(id)) {
      this.toast('已删除最近项目');
    }
  }

  private openRecent(id: string): void {
    this.ensureSession();
    if (this.session === null) {
      return;
    }
    const item: RecentProject | null = this.session.findRecent(id);
    if (item === null) {
      this.recentItems = this.session.recentList();
      this.toast('最近项目不存在');
      return;
    }
    if (item.kind !== RECENT_KIND_LEGACY) {
      this.toast('该项目需在对应编辑器中打开');
      return;
    }
    if (RecentProjects.isUnusable(item)) {
      this.session.removeRecent(id);
      this.toast('该项目内容缺失，已从最近列表移除');
      return;
    }
    if (parseCircuitJson(item.payload) === null) {
      this.session.removeRecent(id);
      this.toast('该项目已失效，已从最近列表移除');
      return;
    }
    if (this.session.isDirty()) {
      this.session.saveNow('switch');
    }
    const error: string | null = this.canvas.engine.loadJson(item.payload);
    if (error !== null) {
      this.session.removeRecent(id);
      this.toast(error);
      return;
    }
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.canvas.fitView();
    this.canvas.redraw();
    this.session.removeRecent(item.id);
    const canonical: string = this.canvas.engine.saveJson();
    const name: string = this.canvas.engine.circuit.name;
    this.session.adoptProject(canonical, name, true, 'recent');
    this.status = '已打开最近项目：' + name;
    this.refreshInfo();
  }

  private openPreferences(): void {
    this.showRecent = false;
    this.showPreferences = true;
  }

  private openSocWorkbench(): void {
    this.showRecent = false;
    this.showPreferences = false;
    this.showVhdlEditor = false;
    this.showVerilogWorkbench = false;
    this.showSocWorkbench = true;
  }

  private openVhdlEditor(): void {
    this.showRecent = false;
    this.showPreferences = false;
    this.showSocWorkbench = false;
    this.showVerilogWorkbench = false;
    this.showTclConsole = false;
    this.showExternalTools = false;
    this.showVhdlEditor = true;
  }

  private openVerilogWorkbench(): void {
    this.showRecent = false;
    this.showPreferences = false;
    this.showSocWorkbench = false;
    this.showVhdlEditor = false;
    this.showTclConsole = false;
    this.showExternalTools = false;
    this.showVerilogWorkbench = true;
  }

  private openTclConsole(): void {
    this.showRecent = false;
    this.showPreferences = false;
    this.showSocWorkbench = false;
    this.showVhdlEditor = false;
    this.showVerilogWorkbench = false;
    this.showExternalTools = false;
    this.showTclConsole = true;
  }

  private openExternalTools(): void {
    this.showRecent = false;
    this.showPreferences = false;
    this.showSocWorkbench = false;
    this.showVhdlEditor = false;
    this.showVerilogWorkbench = false;
    this.showTclConsole = false;
    this.showExternalTools = true;
  }

  private pad2(value: number): string {
    return value < 10 ? '0' + value : '' + value;
  }

  private formatRecentTime(timestamp: number): string {
    if (timestamp <= 0) {
      return '未知时间';
    }
    const date: Date = new Date(timestamp);
    if (Number.isNaN(date.getTime())) {
      return '未知时间';
    }
    return date.getFullYear() + '-' + this.pad2(date.getMonth() + 1) + '-' + this.pad2(date.getDate()) +
      ' ' + this.pad2(date.getHours()) + ':' + this.pad2(date.getMinutes());
  }

  private recentSubtitle(item: RecentProject): string {
    const time: string = this.formatRecentTime(item.updatedAt);
    if (RecentProjects.isUnusable(item)) {
      return time + ' · 内容缺失';
    }
    if (item.kind === RECENT_KIND_LEGACY && parseCircuitJson(item.payload) === null) {
      return time + ' · 已失效';
    }
    return time + ' · ' + item.kind;
  }

  private loadSample(): void {
    this.canvas.engine.resetSample();
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.status = '已加载默认半加器：A、B 为输入，S 为和，C 为进位';
    this.canvas.fitView();
    this.canvas.redraw();
    this.refreshInfo();
  }

  private undoAction(): void {
    if (!this.canvas.engine.undo()) {
      this.toast('没有可撤销的操作');
      return;
    }
    this.canvas.afterHistoryChange('已撤销上一步编辑');
    this.syncSelection(true);
  }

  private redoAction(): void {
    if (!this.canvas.engine.redo()) {
      this.toast('没有可重做的操作');
      return;
    }
    this.canvas.afterHistoryChange('已重做编辑');
    this.syncSelection(true);
  }

  private applyLabelEdit(): void {
    if (this.selectedId.length === 0) {
      this.toast('请先在画布上选择元件');
      return;
    }
    const text: string = this.editLabel.trim();
    if (text.length === 0) {
      this.toast('标签不能为空');
      return;
    }
    if (this.canvas.renameSelected(text)) {
      this.editLabel = text;
      this.syncSelection(true);
      this.refreshInfo();
    } else {
      this.editLabel = this.selectedLabel;
      this.toast(this.selectedLabel === text ? '标签未修改' : '标签无法修改');
    }
  }

  private copySelected(): void {
    if (!this.canvas.copySelected()) {
      this.toast('请先选择要复制的元件');
      return;
    }
    this.clipboardReady = this.canvas.hasClipboard();
  }

  private pasteClipboard(): void {
    if (!this.canvas.pasteClipboard()) {
      this.toast('剪贴板为空，请先复制元件');
    }
  }

  private duplicateSelected(): void {
    if (!this.canvas.duplicateSelected()) {
      this.toast('请先选择要创建副本的元件');
    }
  }

  private clearCircuit(): void {
    AlertDialog.show({
      title: '清空电路',
      message: '将删除画布上的所有元件和连线，已保存的电路不受影响。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: '#ef4444',
        action: () => {
          this.canvas.engine.clear();
          this.canvas.clearSelection();
          this.canvas.pendingSource = '';
          this.status = '画布已清空，点按下方元件按钮开始搭建';
          this.canvas.redraw();
          this.refreshInfo();
        }
      }
    });
  }

  private onFileAction(actionId: number): void {
    if (actionId === 0) {
      this.saveCircuit();
    } else if (actionId === 1) {
      this.restoreCircuit();
    } else if (actionId === 2) {
      this.loadSample();
    } else if (actionId === 3) {
      this.clearCircuit();
    } else if (actionId === 4) {
      this.flushBeforeSwitch();
      this.migrationProject = null;
      this.showCirc = true;
    } else if (actionId === 5) {
      this.flushBeforeSwitch();
      this.migrationProject = LegacyCircMigrator.toProject(this.canvas.engine.circuit);
      this.showCirc = true;
    } else if (actionId === 6) {
      this.undoAction();
    } else if (actionId === 7) {
      this.redoAction();
    } else {
      this.ensureSession();
      if (this.session !== null) {
        this.recentItems = this.session.recentList();
      }
      this.showRecent = !this.showRecent;
    }
  }

  @Builder
  modeButton(label: string, value: number) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.modeNum === value ? 600 : 400)
      .fontColor(this.modeNum === value ? '#04121f' : this.textColor())
      .backgroundColor(this.modeNum === value ? '#38bdf8' : this.cardColor())
      .borderRadius(16)
      .padding({ left: 16, right: 16, top: 7, bottom: 7 })
      .maxLines(1)
      .accessibilityText(label)
      .accessibilityLevel('yes')
      .onClick(() => {
        this.setMode(value);
      })
  }

  @Builder
  paletteButton(item: PaletteItem) {
    Text(item.label)
      .fontSize(13)
      .fontColor(this.textColor())
      .backgroundColor(this.cardColor())
      .border({ width: 1, color: '#23334d' })
      .borderRadius(10)
      .padding({ left: 12, right: 12, top: 9, bottom: 9 })
      .margin({ right: 8 })
      .accessibilityText(item.label)
      .accessibilityLevel('yes')
      .onClick(() => {
        this.canvas.addAtCenter(item.type);
      })
  }

  private onOpAction(actionId: number): void {
    if (actionId === 0) {
      this.applyLabelEdit();
    } else if (actionId === 1) {
      this.copySelected();
    } else if (actionId === 2) {
      this.pasteClipboard();
    } else {
      this.duplicateSelected();
    }
  }

  @Builder
  opButton(label: string, actionId: number, enabled: boolean) {
    Text(label)
      .fontSize(12)
      .fontColor(enabled ? this.textColor() : this.mutedColor())
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 8, bottom: 8 })
      .backgroundColor(enabled ? this.cardColor() : this.panelColor())
      .border({ width: 1, color: this.resolveBorderColor() })
      .borderRadius(9)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .accessibilityText(label)
      .accessibilityLevel('yes')
      .onClick(() => {
        if (enabled) {
          this.onOpAction(actionId);
        }
      })
  }

  @Builder
  fileButton(label: string, actionId: number, enabled: boolean) {
    Text(label)
      .fontSize(12)
      .fontColor(enabled ? this.textColor() : this.mutedColor())
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 9, bottom: 9 })
      .backgroundColor(enabled ? this.cardColor() : this.panelColor())
      .borderRadius(9)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .accessibilityText(label)
      .accessibilityLevel('yes')
      .onClick(() => {
        if (enabled) {
          this.onFileAction(actionId);
        }
      })
  }

  build() {
    if (this.showExternalTools) {
      ExternalToolsPanel({
        onBack: (): void => {
          this.showExternalTools = false;
        }
      })
    } else if (this.showTclConsole) {
      TclConsolePanel({
        onBack: (): void => {
          this.showTclConsole = false;
        }
      })
    } else if (this.showVhdlEditor) {
      VhdlEditorPanel({
        onBack: (): void => {
          this.showVhdlEditor = false;
        }
      })
    } else if (this.showVerilogWorkbench) {
      VerilogWorkbenchPanel({
        onBack: (): void => {
          this.showVerilogWorkbench = false;
        }
      })
    } else if (this.showSocWorkbench) {
      SocWorkbenchPanel({
        onBack: (): void => {
          this.showSocWorkbench = false;
        }
      })
    } else if (this.showPreferences) {
      PreferencesPanel({
        onBack: (): void => {
          this.showPreferences = false;
          this.refreshPreferences();
        }
      })
    } else if (this.showCirc) {
      CircDocumentPanel({
        initialProject: this.migrationProject,
        onBack: (): void => {
          this.showCirc = false;
        }
      })
    } else {
    Column() {
      Row() {
        Column() {
          Scroll() {
            Row({ space: 8 }) {
              Text('Logisim Mobile')
                .fontSize(19)
                .fontWeight(700)
                .fontColor(this.textColor())
              Text(this.t('SoC 汇编', 'SoC ASM'))
                .fontSize(11)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.openSocWorkbench();
                })
              Text('VHDL')
                .fontSize(11)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.openVhdlEditor();
                })
              Text('Verilog')
                .fontSize(11)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.openVerilogWorkbench();
                })
              Text('Tcl')
                .fontSize(11)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.openTclConsole();
                })
              if (this.experimentalEnabled) {
                Text(this.t('外部工具', 'Tools'))
                  .fontSize(11)
                  .fontColor(this.accentColor())
                  .backgroundColor(this.cardColor())
                  .borderRadius(8)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.openExternalTools();
                  })
              }
              Text(this.t('设置', 'Settings'))
                .fontSize(11)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.openPreferences();
                })
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          Row({ space: 6 }) {
            Text(this.saveStateText)
              .fontSize(10)
              .fontColor(this.saveStateText === '保存失败' ? '#f87171' : (this.dirty ? '#fbbf24' : '#4ade80'))
              .backgroundColor(this.saveStateText === '保存失败' ? '#2b1215' : (this.dirty ? '#2b2110' : '#10281c'))
              .borderRadius(8)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            Text(this.status)
              .fontSize(11)
              .fontColor(this.mutedColor())
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column() {
          Text(this.simText)
            .fontSize(11)
            .fontColor(this.simText === '已稳定' ? '#4ade80' : '#f87171')
            .backgroundColor(this.simText === '已稳定' ? '#10281c' : '#2b1215')
            .borderRadius(9)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          Text(this.compCount + this.t(' 元件 · ', ' components · ') + this.connCount +
            this.t(' 连线', ' wires'))
            .fontSize(10)
            .fontColor(this.mutedColor())
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.outputText.length > 0) {
        Text(this.outputText)
          .fontSize(12)
          .fontColor(this.accentColor())
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })
      }

      if (this.showRecent) {
        Column() {
          Row() {
            Text('最近项目')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.textColor())
              .layoutWeight(1)
            Text('关闭')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .padding({ left: 8, right: 4, top: 2, bottom: 2 })
              .onClick(() => {
                this.showRecent = false;
              })
          }
          .width('100%')
          .padding({ bottom: 4 })

          if (this.recentItems.length === 0) {
            Text('暂无最近项目，保存或编辑后会自动记录')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .padding({ top: 8, bottom: 8 })
          } else {
            List({ space: 4 }) {
              ForEach(this.recentItems, (item: RecentProject) => {
                ListItem() {
                  Row({ space: 6 }) {
                    Column() {
                      Text(item.name)
                        .fontSize(12)
                        .fontColor(this.textColor())
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(this.recentSubtitle(item))
                        .fontSize(10)
                        .fontColor(RecentProjects.isUnusable(item) ? '#f87171' : '#64748b')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .margin({ top: 2 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text('打开')
                      .fontSize(11)
                      .fontColor(this.accentColor())
                      .backgroundColor(this.cardColor())
                      .borderRadius(8)
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .onClick(() => {
                        this.openRecent(item.id);
                      })
                    Text('删除')
                      .fontSize(11)
                      .fontColor(this.mutedColor())
                      .backgroundColor(this.panelColor())
                      .borderRadius(8)
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .onClick(() => {
                        this.deleteRecent(item.id);
                      })
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                  .backgroundColor(this.cardColor())
                  .borderRadius(8)
                }
              }, (item: RecentProject) => item.id + ':' + item.updatedAt + ':' + item.payload.length)
            }
            .width('100%')
            .height(180)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 6 })
        .backgroundColor(this.panelColor())
      }

      Stack({ alignContent: Alignment.BottomEnd }) {
        Canvas(this.canvas.ctx)
          .width('100%')
          .height('100%')
          .accessibilityText(this.t('电路画布：点按输入引脚切换电平，拖动元件或平移画布，双指缩放',
            'Circuit canvas: tap an input pin to toggle, drag to move, pinch to zoom'))
          .accessibilityLevel('yes')
          .onReady(() => {
            this.canvas.markReady();
            this.canvas.fitView();
            this.canvas.redraw();
            this.zoomText = Math.round(this.canvas.zoom * 100) + '%';
          })
          .onTouch((event: TouchEvent) => {
            this.canvas.handleTouch(event);
          })

        Row() {
          Text('−')
            .fontSize(20)
            .accessibilityText(this.t('缩小', 'Zoom out'))
            .accessibilityLevel('yes')
            .fontColor(this.textColor())
            .width(34)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.zoomBy(0.8);
            })
          Text('适应')
            .fontSize(12)
            .accessibilityText(this.t('适应视图', 'Fit view'))
            .accessibilityLevel('yes')
            .fontColor(this.textColor())
            .width(44)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.fitView();
            })
          Text('+')
            .fontSize(20)
            .accessibilityText(this.t('放大', 'Zoom in'))
            .accessibilityLevel('yes')
            .fontColor(this.textColor())
            .width(34)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.zoomBy(1.25);
            })
          Text(this.zoomText)
            .fontSize(10)
            .fontColor(this.mutedColor())
            .width(40)
            .height(34)
            .textAlign(TextAlign.Center)
        }
        .backgroundColor(this.cardColor())
        .borderRadius(10)
        .margin({ right: 12, bottom: 12 })
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        TextInput({ text: this.editLabel, placeholder: this.selectedId.length > 0 ? '元件标签' : '先选择元件再编辑标签' })
          .fontSize(13)
          .fontColor(this.textColor())
          .placeholderColor(this.mutedColor())
          .backgroundColor(this.cardColor())
          .borderRadius(9)
          .constraintSize({ minHeight: 40 })
          .layoutWeight(1)
          .enabled(this.selectedId.length > 0)
          .onChange((value: string) => {
            this.editLabel = value;
          })
          .onSubmit(() => {
            this.applyLabelEdit();
          })
        this.opButton('应用标签', 0, this.selectedId.length > 0)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 6, bottom: 4 })

      Row({ space: 6 }) {
        this.opButton('复制', 1, this.selectedId.length > 0)
        this.opButton('粘贴', 2, this.clipboardReady)
        this.opButton('创建副本', 3, this.selectedId.length > 0)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 4 })

      Row({ space: 8 }) {
        this.modeButton('选择', MODE_SELECT)
        this.modeButton('连线', MODE_CONNECT)
        this.modeButton('删除', MODE_DELETE)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 6 })

      Scroll() {
        Row() {
          ForEach(this.palette, (item: PaletteItem) => {
            this.paletteButton(item);
          }, (item: PaletteItem) => item.type)
        }
        .padding({ left: 12, right: 12 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ bottom: 6 })

      Row({ space: 5 }) {
        this.fileButton('撤销', 6, this.undoEnabled)
        this.fileButton('重做', 7, this.redoEnabled)
        this.fileButton('保存', 0, true)
        this.fileButton('读取', 1, true)
        this.fileButton('重置', 2, true)
        this.fileButton('清空', 3, true)
        this.fileButton('.circ', 4, true)
        this.fileButton('迁移', 5, true)
        this.fileButton('最近', 8, true)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 10 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: this.isWide ? 24 : 0, right: this.isWide ? 24 : 0 })
    .backgroundColor(this.bgColor())
    }
  }
}
