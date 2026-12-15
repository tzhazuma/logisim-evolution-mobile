import { CompType } from '../model/CircuitEngine';
import { LegacyCircMigrator } from '../core/LegacyCircMigrator';
import type { CircProject } from '../core/CircProject';
import { CircDocumentPanel } from '../view/CircDocumentPanel';
import { CircuitStore } from '../store/CircuitStore';
import { CircuitCanvas, MODE_SELECT, MODE_CONNECT, MODE_DELETE } from '../view/CircuitCanvas';

interface PaletteItem {
  type: CompType;
  label: string;
}

@Entry
@Component
struct Index {
  private canvas: CircuitCanvas = new CircuitCanvas();
  private store: CircuitStore = new CircuitStore();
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
  private migrationProject: CircProject | null = null;

  aboutToAppear(): void {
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
    this.ensureStore();
    const saved: string = this.store.load();
    if (saved.length > 0) {
      const error: string | null = this.canvas.engine.loadJson(saved);
      if (error === null) {
        this.status = '已恢复上次保存的电路：' + this.canvas.engine.circuit.name;
      }
    }
    this.refreshInfo();
  }

  private ensureStore(): void {
    if (!this.store.isOpen()) {
      this.store.open(this.getUIContext().getHostContext());
    }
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

  private saveCircuit(): void {
    this.ensureStore();
    if (!this.store.isOpen()) {
      this.toast('本机存储不可用，无法保存');
      return;
    }
    const json: string = this.canvas.engine.saveJson();
    if (this.store.save(json)) {
      this.toast('已保存 ' + this.canvas.engine.circuit.name + '（' +
        this.canvas.engine.circuit.components.length + ' 个元件）');
      this.status = '电路已保存到本机 preferences';
    } else {
      this.toast('保存失败');
    }
  }

  private restoreCircuit(): void {
    this.ensureStore();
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
    this.status = '已读取：' + this.canvas.engine.circuit.name;
    this.canvas.clearSelection();
    this.canvas.pendingSource = '';
    this.canvas.fitView();
    this.canvas.redraw();
    this.refreshInfo();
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
      this.migrationProject = null;
      this.showCirc = true;
    } else if (actionId === 5) {
      this.migrationProject = LegacyCircMigrator.toProject(this.canvas.engine.circuit);
      this.showCirc = true;
    } else if (actionId === 6) {
      this.undoAction();
    } else {
      this.redoAction();
    }
  }

  @Builder
  modeButton(label: string, value: number) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.modeNum === value ? 600 : 400)
      .fontColor(this.modeNum === value ? '#04121f' : '#cbd5e1')
      .backgroundColor(this.modeNum === value ? '#38bdf8' : '#152238')
      .borderRadius(16)
      .padding({ left: 16, right: 16, top: 7, bottom: 7 })
      .onClick(() => {
        this.setMode(value);
      })
  }

  @Builder
  paletteButton(item: PaletteItem) {
    Text(item.label)
      .fontSize(13)
      .fontColor('#dbeafe')
      .backgroundColor('#152238')
      .border({ width: 1, color: '#23334d' })
      .borderRadius(10)
      .padding({ left: 12, right: 12, top: 9, bottom: 9 })
      .margin({ right: 8 })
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
      .fontColor(enabled ? '#dbeafe' : '#475569')
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 8, bottom: 8 })
      .backgroundColor(enabled ? '#152238' : '#0a1322')
      .border({ width: 1, color: enabled ? '#23334d' : '#101a2b' })
      .borderRadius(9)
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
      .fontColor(enabled ? '#cbd5e1' : '#475569')
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 9, bottom: 9 })
      .backgroundColor(enabled ? '#111c2e' : '#0a1322')
      .borderRadius(9)
      .onClick(() => {
        if (enabled) {
          this.onFileAction(actionId);
        }
      })
  }

  build() {
    if (this.showCirc) {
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
          Text('Logisim Mobile')
            .fontSize(19)
            .fontWeight(700)
            .fontColor('#e2e8f0')
          Text(this.status)
            .fontSize(11)
            .fontColor('#8fa2ba')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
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
          Text(this.compCount + ' 元件 · ' + this.connCount + ' 连线')
            .fontSize(10)
            .fontColor('#64748b')
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.outputText.length > 0) {
        Text(this.outputText)
          .fontSize(12)
          .fontColor('#7dd3fc')
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })
      }

      Stack({ alignContent: Alignment.BottomEnd }) {
        Canvas(this.canvas.ctx)
          .width('100%')
          .height('100%')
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
            .fontColor('#cbd5e1')
            .width(34)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.zoomBy(0.8);
            })
          Text('适应')
            .fontSize(12)
            .fontColor('#cbd5e1')
            .width(44)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.fitView();
            })
          Text('+')
            .fontSize(20)
            .fontColor('#cbd5e1')
            .width(34)
            .height(34)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.canvas.zoomBy(1.25);
            })
          Text(this.zoomText)
            .fontSize(10)
            .fontColor('#7c8ba1')
            .width(40)
            .height(34)
            .textAlign(TextAlign.Center)
        }
        .backgroundColor('#0d1729e6')
        .borderRadius(10)
        .margin({ right: 12, bottom: 12 })
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        TextInput({ text: this.editLabel, placeholder: this.selectedId.length > 0 ? '元件标签' : '先选择元件再编辑标签' })
          .fontSize(13)
          .fontColor('#e2e8f0')
          .placeholderColor('#64748b')
          .backgroundColor('#111c2e')
          .borderRadius(9)
          .height(36)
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
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 10 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#050a12')
    }
  }
}
