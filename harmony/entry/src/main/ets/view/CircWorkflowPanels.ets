/**
 * Workflow panels for the .circ document screen:
 * - FavoritesCatalogPanel: component catalog with favorite filter/toggle.
 * - CircLibraryManagerPanel: project <lib> list/add/remove and main circuit.
 */

import { CatalogEntry, catalogLibraries, filterCatalog } from './CircEditSupport';
import { componentFavoriteKey } from '../store/ComponentFavoritesStore';
import { CANONICAL_LIBRARIES, canonicalLibrary } from '../core/ProjectLibraryManager';
import type { LibraryInfo } from '../core/ProjectLibraryManager';

const PANEL_BG: string = '#111c2e';
const PANEL_DARK: string = '#0b1422';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';

@Component
export struct FavoritesCatalogPanel {
  entries: CatalogEntry[] = [];
  errorText: string = '';
  favoriteKeys: string[] = [];
  onPick: (entry: CatalogEntry) => void = () => {};
  onToggleFavorite: (entry: CatalogEntry) => void = () => {};

  @State query: string = '';
  @State library: string = '';
  @State onlyFavorites: boolean = false;

  private libraries(): string[] {
    return catalogLibraries(this.entries);
  }

  private isFavorite(entry: CatalogEntry): boolean {
    return this.favoriteKeys.indexOf(componentFavoriteKey(entry.library, entry.componentName)) >= 0;
  }

  private visible(): CatalogEntry[] {
    const base: CatalogEntry[] = filterCatalog(this.entries, this.query, this.library);
    if (!this.onlyFavorites) {
      return base;
    }
    const out: CatalogEntry[] = [];
    for (let i: number = 0; i < base.length; i++) {
      if (this.isFavorite(base[i])) {
        out.push(base[i]);
      }
    }
    return out;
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

      Row({ space: 8 }) {
        Text(this.onlyFavorites ? '★ 仅收藏' : '☆ 仅收藏')
          .fontSize(11)
          .fontColor(this.onlyFavorites ? '#0b1220' : '#cbd5e1')
          .fontWeight(this.onlyFavorites ? 700 : 400)
          .backgroundColor(this.onlyFavorites ? '#fbbf24' : '#16233a')
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .onClick(() => {
            this.onlyFavorites = !this.onlyFavorites;
          })
        Text('长按或点星标收藏/取消收藏')
          .fontSize(10)
          .fontColor(MUTED)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 })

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
          } else if (this.visible().length === 0) {
            Text(this.onlyFavorites ? '没有收藏的器件' : '没有匹配的器件')
              .fontSize(13)
              .fontColor(MUTED)
              .width('100%')
              .padding(20)
          }
          ForEach(this.visible(), (entry: CatalogEntry, index: number) => {
            Row({ space: 8 }) {
              Text(this.isFavorite(entry) ? '★' : '☆')
                .fontSize(17)
                .fontColor(this.isFavorite(entry) ? '#fbbf24' : '#64748b')
                .padding({ left: 4, right: 4, top: 6, bottom: 6 })
                .onClick(() => {
                  this.onToggleFavorite(entry);
                })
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
            .alignItems(VerticalAlign.Center)
            .padding({ left: 8, right: 12, top: 7, bottom: 7 })
            .backgroundColor(index % 2 === 0 ? PANEL_BG : '#0e1728')
            .border({ width: { bottom: 1 }, color: '#1b2a40' })
            .onClick(() => {
              this.onPick(entry);
            })
          }, (entry: CatalogEntry, index: number) =>
            entry.library + '|' + entry.componentName + '|' + this.isFavorite(entry) + '|' + index)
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

@Component
export struct CircLibraryManagerPanel {
  rows: LibraryInfo[] = [];
  statusText: string = '';
  circuitNames: string[] = [];
  currentMain: string = '';
  onAdd: (canonical: string) => void = () => {};
  onRemove: (libraryName: string) => void = () => {};
  onSetMain: (circuitName: string) => void = () => {};
  onClose: () => void = () => {};

  @State mode: string = '';

  private isDeclared(canonical: string): boolean {
    for (let i: number = 0; i < this.rows.length; i++) {
      const row: LibraryInfo = this.rows[i];
      if (canonicalLibrary(row.desc) === canonical || canonicalLibrary(row.name) === canonical) {
        return true;
      }
    }
    return false;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Column() {
          Text('项目库管理')
            .fontSize(14)
            .fontWeight(700)
            .fontColor(TEXT)
          if (this.statusText.length > 0) {
            Text(this.statusText)
              .fontSize(11)
              .fontColor(MUTED)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 2 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('关闭')
          .fontSize(12)
          .fontColor('#fca5a5')
          .backgroundColor('#2b1215')
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.onClose();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 6 })

      Row({ space: 8 }) {
        Text('添加库')
          .fontSize(12)
          .fontColor(this.mode === 'add' ? '#0b1220' : ACCENT)
          .fontWeight(this.mode === 'add' ? 700 : 400)
          .backgroundColor(this.mode === 'add' ? ACCENT : '#16233a')
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.mode = this.mode === 'add' ? '' : 'add';
          })
        Text('设为主电路')
          .fontSize(12)
          .fontColor(this.mode === 'main' ? '#0b1220' : ACCENT)
          .fontWeight(this.mode === 'main' ? 700 : 400)
          .backgroundColor(this.mode === 'main' ? ACCENT : '#16233a')
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.mode = this.mode === 'main' ? '' : 'main';
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 })

      if (this.mode === 'add') {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(CANONICAL_LIBRARIES, (canonical: string) => {
              Text(canonical + (this.isDeclared(canonical) ? ' ✓' : ''))
                .fontSize(11)
                .fontColor(this.isDeclared(canonical) ? MUTED : TEXT)
                .backgroundColor(this.isDeclared(canonical) ? '#0e1728' : '#16233a')
                .borderRadius(8)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .onClick(() => {
                  this.mode = '';
                  this.onAdd(canonical);
                })
            }, (canonical: string) => canonical + (this.isDeclared(canonical) ? 'y' : 'n'))
          }
          .padding({ left: 12, right: 12, bottom: 6 })
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      } else if (this.mode === 'main') {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.circuitNames, (name: string) => {
              Text(name + (name === this.currentMain ? ' [主]' : ''))
                .fontSize(11)
                .fontColor(name === this.currentMain ? '#0b1220' : TEXT)
                .fontWeight(name === this.currentMain ? 700 : 400)
                .backgroundColor(name === this.currentMain ? ACCENT : '#16233a')
                .borderRadius(8)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .onClick(() => {
                  this.mode = '';
                  this.onSetMain(name);
                })
            }, (name: string) => name + (name === this.currentMain ? 'm' : ''))
          }
          .padding({ left: 12, right: 12, bottom: 6 })
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      }

      if (this.rows.length === 0) {
        Text('工程中没有库声明')
          .fontSize(12)
          .fontColor(MUTED)
          .width('100%')
          .padding(16)
      }

      Scroll() {
        Column() {
          ForEach(this.rows, (row: LibraryInfo, index: number) => {
            Row({ space: 8 }) {
              Column() {
                Text(row.desc + '  (id=' + row.name + ')')
                  .fontSize(13)
                  .fontColor(TEXT)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(row.unused ? '未使用 · 可安全删除' : ('使用中 · ' + row.references + ' 个组件引用'))
                  .fontSize(10)
                  .fontColor(row.unused ? '#4ade80' : MUTED)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text(row.unused ? '删除' : '不可删除')
                .fontSize(11)
                .fontColor(row.unused ? '#fca5a5' : MUTED)
                .backgroundColor(row.unused ? '#2b1215' : '#0e1728')
                .borderRadius(7)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .onClick(() => {
                  this.onRemove(row.name);
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .backgroundColor(index % 2 === 0 ? PANEL_BG : '#0e1728')
            .border({ width: { bottom: 1 }, color: BORDER })
          }, (row: LibraryInfo, index: number) =>
            row.name + '|' + row.references + '|' + index)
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
