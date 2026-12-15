/**
 * Standalone view helper for .circ project merge and subcircuit export:
 * pure list/format helpers plus the source-circuit chooser panel.
 */

import type { CircProject } from '../core/CircProject';
import type { MergeRename, MergeResult } from '../core/CircProjectMerger';

const PANEL_DARK: string = '#0b1422';
const PANEL_BG: string = '#111c2e';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';

/** Circuit names offered after a source .circ has been parsed. */
export function mergeCircuitChoices(project: CircProject): string[] {
  const out: string[] = [];
  for (let i: number = 0; i < project.circuits.length; i++) {
    out.push(project.circuits[i].name);
  }
  return out;
}

export function suggestCircFileName(circuitName: string): string {
  const trimmed: string = circuitName.trim();
  if (trimmed.length === 0) {
    return 'circuit.circ';
  }
  return trimmed.endsWith('.circ') ? trimmed : trimmed + '.circ';
}

export function formatRenameList(renamed: MergeRename[]): string {
  let text: string = '';
  for (let i: number = 0; i < renamed.length; i++) {
    if (text.length > 0) {
      text += '、';
    }
    text += renamed[i].originalName + '→' + renamed[i].mergedName;
  }
  return text;
}

export function formatMergeMessage(result: MergeResult): string {
  let text: string = '已合并子电路 ' + result.rootMergedName +
    '（共 ' + result.addedCircuits.length + ' 个电路';
  if (result.addedLibraries.length > 0) {
    text += '，新增库 ' + result.addedLibraries.join(',');
  }
  text += '）';
  if (result.renamed.length > 0) {
    text += '；重命名：' + formatRenameList(result.renamed);
  }
  return text;
}

export function formatExportMessage(exported: CircProject, rootName: string): string {
  return '已导出独立子电路 ' + rootName + '（' + exported.circuits.length +
    ' 个电路，' + exported.libraries.length + ' 个库）';
}

export function describeMergeFailure(err: Object): string {
  const error: Error = err as Error;
  if (error !== null && error !== undefined && error.message !== undefined &&
    error.message.length > 0) {
    return error.message;
  }
  return String(err);
}

/** Lists circuits of a freshly picked source project and runs the merge. */
@Component
export struct CircCircuitChoicePanel {
  title: string = '选择要合并的电路';
  subtitle: string = '';
  names: string[] = [];
  onPick: (name: string) => void = () => {};
  onCancel: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Column() {
          Text(this.title)
            .fontSize(14)
            .fontWeight(700)
            .fontColor(TEXT)
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(11)
              .fontColor(MUTED)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 2 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('取消')
          .fontSize(12)
          .fontColor('#fca5a5')
          .backgroundColor('#2b1215')
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.onCancel();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 6 })

      if (this.names.length === 0) {
        Text('该 .circ 文件没有可选电路')
          .fontSize(12)
          .fontColor(MUTED)
          .width('100%')
          .padding(16)
      }

      Scroll() {
        Column() {
          ForEach(this.names, (name: string) => {
            Row() {
              Text(name)
                .fontSize(14)
                .fontColor(TEXT)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('合并')
                .fontSize(11)
                .fontColor(ACCENT)
                .backgroundColor('#16233a')
                .borderRadius(7)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .backgroundColor(PANEL_BG)
            .border({ width: { bottom: 1 }, color: BORDER })
            .onClick(() => {
              this.onPick(name);
            })
          }, (name: string, index: number) => name + '#' + index)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(PANEL_DARK)
  }
}
