import { CatalogEntry, catalogLibraries, filterCatalog } from './CircEditSupport';

const PANEL_BG: string = '#111c2e';
const PANEL_DARK: string = '#0b1422';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const FACING_OPTIONS: string[] = ['east', 'south', 'west', 'north'];

/** Searchable 198-component catalog backed by rawfile/component-catalog.json. */
@Component
export struct CircCatalogPanel {
  entries: CatalogEntry[] = [];
  errorText: string = '';
  onPick: (entry: CatalogEntry) => void = () => {};

  @State query: string = '';
  @State library: string = '';

  private libraries(): string[] {
    return catalogLibraries(this.entries);
  }

  private visible(): CatalogEntry[] {
    return filterCatalog(this.entries, this.query, this.library);
  }

  @Builder
  libraryChip(label: string, value: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.library === value ? '#0b1220' : '#cbd5e1')
      .fontWeight(this.library === value ? 700 : 400)
      .backgroundColor(this.library === value ? ACCENT : '#16233a')
      .borderRadius(8)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .onClick(() => {
        this.library = value;
      })
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        TextInput({ text: this.query, placeholder: '按名称/库搜索器件' })
          .fontSize(13)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(PANEL_DARK)
          .borderRadius(8)
          .height(36)
          .layoutWeight(1)
          .padding({ left: 10, right: 10 })
          .onChange((value: string) => {
            this.query = value;
          })
        Text(this.visible().length + '/' + this.entries.length)
          .fontSize(11)
          .fontColor(MUTED)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 6 })

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(12)
          .fontColor('#f87171')
          .width('100%')
          .padding({ left: 12, right: 12, bottom: 6 })
      }

      Scroll() {
        Row({ space: 6 }) {
          this.libraryChip('全部', '')
          ForEach(this.libraries(), (lib: string) => {
            this.libraryChip(lib, lib)
          }, (lib: string) => lib)
        }
        .padding({ left: 12, right: 12 })
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .padding({ bottom: 6 })

      Scroll() {
        Column() {
          if (this.entries.length === 0) {
            Text(this.errorText.length > 0 ? '目录不可用' : '正在加载器件目录…')
              .fontSize(13)
              .fontColor(MUTED)
              .width('100%')
              .padding(20)
          }
          ForEach(this.visible(), (entry: CatalogEntry, index: number) => {
            Row() {
              Column() {
                Text(entry.componentName)
                  .fontSize(13)
                  .fontColor(TEXT)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(entry.library + ' · ' + entry.category)
                  .fontSize(10)
                  .fontColor(MUTED)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('放置')
                .fontSize(11)
                .fontColor(ACCENT)
                .backgroundColor('#16233a')
                .borderRadius(7)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(index % 2 === 0 ? PANEL_BG : '#0e1728')
            .border({ width: { bottom: 1 }, color: '#1b2a40' })
            .onClick(() => {
              this.onPick(entry);
            })
          }, (entry: CatalogEntry, index: number) =>
            entry.library + '|' + entry.componentName + '|' + index)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0b1220')
  }
}

/** Property/rotate/delete panel for the currently selected component. */
@Component
export struct CircPropertyPanel {
  selectedIndex: number = -1;
  componentName: string = '';
  labelValue: string = '';
  facingValue: string = 'east';
  widthValue: string = '';
  inputsValue: string = '';
  onLabelChange: (value: string) => void = () => {};
  onFacingChange: (value: string) => void = () => {};
  onWidthChange: (value: string) => void = () => {};
  onInputsChange: (value: string) => void = () => {};
  onApply: () => void = () => {};
  onRotate: () => void = () => {};
  onDelete: () => void = () => {};

  @Builder
  facingChip(value: string) {
    Text(value)
      .fontSize(10)
      .fontColor(this.facingValue === value ? '#0b1220' : '#cbd5e1')
      .fontWeight(this.facingValue === value ? 700 : 400)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.facingValue === value ? ACCENT : '#16233a')
      .borderRadius(7)
      .height(30)
      .layoutWeight(1)
      .onClick(() => {
        this.onFacingChange(value);
      })
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text('#' + this.selectedIndex + ' ' + this.componentName)
          .fontSize(12)
          .fontWeight(600)
          .fontColor(TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('应用')
          .fontSize(12)
          .fontColor('#0b1220')
          .fontWeight(700)
          .backgroundColor(ACCENT)
          .borderRadius(7)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .onClick(() => {
            this.onApply();
          })
        Text('旋转')
          .fontSize(12)
          .fontColor(TEXT)
          .backgroundColor('#16233a')
          .borderRadius(7)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .onClick(() => {
            this.onRotate();
          })
        Text('删除')
          .fontSize(12)
          .fontColor('#fca5a5')
          .backgroundColor('#2b1215')
          .borderRadius(7)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .onClick(() => {
            this.onDelete();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('标签')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.labelValue, placeholder: 'label' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(PANEL_DARK)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.onLabelChange(value);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('朝向')
          .fontSize(11)
          .fontColor(MUTED)
        ForEach(FACING_OPTIONS, (value: string) => {
          this.facingChip(value)
        }, (value: string) => value)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('位宽')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.widthValue, placeholder: '默认' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(PANEL_DARK)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.onWidthChange(value);
          })
        Text('输入数')
          .fontSize(11)
          .fontColor(MUTED)
        TextInput({ text: this.inputsValue, placeholder: '默认' })
          .fontSize(12)
          .fontColor(TEXT)
          .placeholderColor('#64748b')
          .backgroundColor(PANEL_DARK)
          .borderRadius(8)
          .height(32)
          .layoutWeight(1)
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.onInputsChange(value);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(PANEL_BG)
    .border({ width: { top: 1, bottom: 1 }, color: BORDER })
  }
}
