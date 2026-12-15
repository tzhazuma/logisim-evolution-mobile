import { common } from '@kit.AbilityKit';
import {
  PREF_AUTOSAVE_INTERVAL_LABELS,
  PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX,
  PREF_DEFAULT_GRID_SIZE_INDEX,
  PREF_DEFAULT_SIM_SPEED_INDEX,
  PREF_GRID_SIZE_LABELS,
  PREF_LANGUAGE_EN,
  PREF_LANGUAGE_SYSTEM,
  PREF_LANGUAGE_ZH,
  PREF_SPEED_LABELS,
  PREF_THEME_DARK,
  PREF_THEME_LIGHT,
  PREF_THEME_SYSTEM,
  PreferencesStore
} from '../store/PreferencesStore';

const DARK_BG: string = '#050a12';
const DARK_CARD: string = '#111c2e';
const DARK_BORDER: string = '#23334d';
const DARK_TEXT: string = '#e2e8f0';
const DARK_MUTED: string = '#8fa2ba';
const LIGHT_BG: string = '#f1f5f9';
const LIGHT_CARD: string = '#ffffff';
const LIGHT_BORDER: string = '#cbd5e1';
const LIGHT_TEXT: string = '#0f172a';
const LIGHT_MUTED: string = '#475569';
const ACCENT: string = '#38bdf8';

@Component
export struct PreferencesPanel {
  onBack: () => void = () => {};

  private store: PreferencesStore = new PreferencesStore();

  @State language: string = PREF_LANGUAGE_SYSTEM;
  @State theme: string = PREF_THEME_DARK;
  @State speedIndex: number = PREF_DEFAULT_SIM_SPEED_INDEX;
  @State showPinValues: boolean = true;
  @State showWireValues: boolean = true;
  @State vhdlPath: string = '';
  @State yosysPath: string = '';
  @State fpgaPath: string = '';
  @State experimental: boolean = false;
  @State showGrid: boolean = true;
  @State snapToGrid: boolean = true;
  @State gridSizeIndex: number = PREF_DEFAULT_GRID_SIZE_INDEX;
  @State autoSaveIndex: number = PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX;
  @State effectiveLanguage: string = PREF_LANGUAGE_ZH;
  @State lightMode: boolean = false;
  @State savedText: string = '';

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.store.open(context);
    this.loadFromStore();
  }

  private loadFromStore(): void {
    this.language = this.store.getLanguage();
    this.theme = this.store.getTheme();
    this.speedIndex = this.store.getSimSpeedIndex();
    this.showPinValues = this.store.getShowPinValues();
    this.showWireValues = this.store.getShowWireValues();
    this.vhdlPath = this.store.getVhdlSimulatorPath();
    this.yosysPath = this.store.getYosysPath();
    this.fpgaPath = this.store.getFpgaToolsPath();
    this.experimental = this.store.getExperimentalFeatures();
    this.showGrid = this.store.getShowGrid();
    this.snapToGrid = this.store.getSnapToGrid();
    this.gridSizeIndex = this.store.getGridSizeIndex();
    this.autoSaveIndex = this.store.getAutoSaveIntervalIndex();
    this.effectiveLanguage = this.store.resolveEffectiveLanguage();
    this.lightMode = this.store.resolveEffectiveTheme(this.getUIContext().getHostContext()) === PREF_THEME_LIGHT;
  }

  private saveAll(): void {
    if (!this.store.isOpen()) {
      this.savedText = this.t('本机存储不可用', 'Local storage unavailable');
      return;
    }
    this.store.setLanguage(this.language);
    this.store.setTheme(this.theme);
    this.store.setSimSpeedIndex(this.speedIndex);
    this.store.setShowPinValues(this.showPinValues);
    this.store.setShowWireValues(this.showWireValues);
    this.store.setVhdlSimulatorPath(this.vhdlPath);
    this.store.setYosysPath(this.yosysPath);
    this.store.setFpgaToolsPath(this.fpgaPath);
    this.store.setExperimentalFeatures(this.experimental);
    this.store.setShowGrid(this.showGrid);
    this.store.setSnapToGrid(this.snapToGrid);
    this.store.setGridSizeIndex(this.gridSizeIndex);
    this.store.setAutoSaveIntervalIndex(this.autoSaveIndex);
    this.effectiveLanguage = this.store.resolveEffectiveLanguage();
    this.lightMode = this.store.resolveEffectiveTheme(this.getUIContext().getHostContext()) === PREF_THEME_LIGHT;
    this.savedText = this.t('已保存', 'Saved');
  }

  private resetAll(): void {
    if (!this.store.isOpen()) {
      this.savedText = this.t('本机存储不可用', 'Local storage unavailable');
      return;
    }
    this.store.resetToDefaults();
    this.loadFromStore();
    this.savedText = this.t('已恢复默认设置', 'Reset to defaults');
  }

  private t(zh: string, en: string): string {
    return this.effectiveLanguage === PREF_LANGUAGE_EN ? en : zh;
  }

  private bgColor(): string {
    return this.lightMode ? LIGHT_BG : DARK_BG;
  }

  private cardColor(): string {
    return this.lightMode ? LIGHT_CARD : DARK_CARD;
  }

  private resolveBorderColor(): string {
    return this.lightMode ? LIGHT_BORDER : DARK_BORDER;
  }

  private textColor(): string {
    return this.lightMode ? LIGHT_TEXT : DARK_TEXT;
  }

  private mutedColor(): string {
    return this.lightMode ? LIGHT_MUTED : DARK_MUTED;
  }

  private accentColor(): string {
    return this.lightMode ? '#0284c7' : ACCENT;
  }

  private dangerTextColor(): string {
    return this.lightMode ? '#b91c1c' : '#fca5a5';
  }

  private onAccentColor(): string {
    return '#0b1220';
  }

  private handleOption(groupId: number, value: number): void {
    if (groupId === 0) {
      if (value === 0) {
        this.language = PREF_LANGUAGE_SYSTEM;
      } else if (value === 1) {
        this.language = PREF_LANGUAGE_ZH;
      } else {
        this.language = PREF_LANGUAGE_EN;
      }
    } else if (groupId === 1) {
      if (value === 0) {
        this.theme = PREF_THEME_DARK;
      } else if (value === 1) {
        this.theme = PREF_THEME_LIGHT;
      } else {
        this.theme = PREF_THEME_SYSTEM;
      }
    } else if (groupId === 2) {
      this.speedIndex = value;
    } else if (groupId === 3) {
      this.gridSizeIndex = value;
    } else {
      this.autoSaveIndex = value;
    }
    this.saveAll();
  }

  private handleToggle(toggleId: number, value: boolean): void {
    if (toggleId === 0) {
      this.showPinValues = value;
    } else if (toggleId === 1) {
      this.showWireValues = value;
    } else if (toggleId === 2) {
      this.experimental = value;
    } else if (toggleId === 3) {
      this.showGrid = value;
    } else {
      this.snapToGrid = value;
    }
    this.saveAll();
  }

  private handlePath(fieldId: number, value: string): void {
    if (fieldId === 0) {
      this.vhdlPath = value;
    } else if (fieldId === 1) {
      this.yosysPath = value;
    } else {
      this.fpgaPath = value;
    }
  }

  private optionLabel(groupId: number, value: number): string {
    if (groupId === 0) {
      if (value === 0) {
        return this.t('跟随系统', 'System');
      }
      if (value === 1) {
        return '中文';
      }
      return 'English';
    }
    if (groupId === 1) {
      if (value === 0) {
        return this.t('深色', 'Dark');
      }
      if (value === 1) {
        return this.t('浅色', 'Light');
      }
      return this.t('跟随系统', 'System');
    }
    if (groupId === 2) {
      return PREF_SPEED_LABELS[value];
    }
    if (groupId === 3) {
      return PREF_GRID_SIZE_LABELS[value];
    }
    if (value === 0) {
      return this.t(PREF_AUTOSAVE_INTERVAL_LABELS[0], 'Default');
    }
    if (value === 4) {
      return this.t(PREF_AUTOSAVE_INTERVAL_LABELS[4], 'Off');
    }
    return (value * 15) + 's';
  }

  private optionSelected(groupId: number, value: number): boolean {
    if (groupId === 0) {
      if (value === 0) {
        return this.language === PREF_LANGUAGE_SYSTEM;
      }
      if (value === 1) {
        return this.language === PREF_LANGUAGE_ZH;
      }
      return this.language === PREF_LANGUAGE_EN;
    }
    if (groupId === 1) {
      if (value === 0) {
        return this.theme === PREF_THEME_DARK;
      }
      if (value === 1) {
        return this.theme === PREF_THEME_LIGHT;
      }
      return this.theme === PREF_THEME_SYSTEM;
    }
    if (groupId === 2) {
      return this.speedIndex === value;
    }
    if (groupId === 3) {
      return this.gridSizeIndex === value;
    }
    return this.autoSaveIndex === value;
  }

  @Builder
  optionChip(groupId: number, value: number) {
    Text(this.optionLabel(groupId, value))
      .fontSize(13)
      .fontWeight(this.optionSelected(groupId, value) ? 600 : 400)
      .fontColor(this.optionSelected(groupId, value) ? this.onAccentColor() : this.textColor())
      .backgroundColor(this.optionSelected(groupId, value) ? this.accentColor() : this.bgColor())
      .border({ width: 1, color: this.resolveBorderColor() })
      .borderRadius(9)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        this.handleOption(groupId, value);
      })
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(14)
      .fontWeight(700)
      .fontColor(this.textColor())
      .margin({ bottom: 6 })
  }

  @Builder
  sectionHint(text: string) {
    Text(text)
      .fontSize(11)
      .fontColor(this.mutedColor())
      .margin({ top: 4 })
  }

  @Builder
  toggleRow(label: string, isOn: boolean, toggleId: number) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(this.textColor())
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(this.accentColor())
        .onChange((value: boolean) => {
          this.handleToggle(toggleId, value);
        })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  pathField(label: string, hint: string, value: string, fieldId: number) {
    Column() {
      Text(label)
        .fontSize(12)
        .fontColor(this.mutedColor())
        .margin({ top: 8, bottom: 4 })
      TextInput({ text: value, placeholder: hint })
        .fontSize(13)
        .fontColor(this.textColor())
        .placeholderColor(this.mutedColor())
        .backgroundColor(this.bgColor())
        .border({ width: 1, color: this.resolveBorderColor() })
        .borderRadius(8)
        .height(38)
        .width('100%')
        .onChange((text: string) => {
          this.handlePath(fieldId, text);
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  build() {
    Column() {
      Row() {
        Text(this.t('设置', 'Preferences'))
          .fontSize(20)
          .fontWeight(700)
          .fontColor(this.textColor())
          .layoutWeight(1)
        Text(this.t('返回', 'Back'))
          .fontSize(13)
          .fontColor(this.accentColor())
          .backgroundColor(this.cardColor())
          .borderRadius(9)
          .border({ width: 1, color: this.resolveBorderColor() })
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .onClick(() => {
            this.saveAll();
            this.onBack();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 8 })

      Scroll() {
        Column() {
          Column() {
            this.sectionTitle(this.t('语言', 'Language'))
            Row() {
              this.optionChip(0, 0)
              this.optionChip(0, 1)
              this.optionChip(0, 2)
            }
            this.sectionHint(this.t('作用于支持运行时切换的主要界面与次级工作台界面',
              'Applies to primary and secondary workbench screens that support runtime switching'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('主题', 'Theme'))
            Row() {
              this.optionChip(1, 0)
              this.optionChip(1, 1)
              this.optionChip(1, 2)
            }
            this.sectionHint(this.t('主界面与次级工作台界面会随主题设置即时应用配色',
              'Primary and secondary workbench screens apply the theme palette'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('默认模拟更新速度', 'Default simulation speed'))
            Row() {
              ForEach(PREF_SPEED_LABELS, (label: string, index: number) => {
                this.optionChip(2, index)
              }, (label: string) => label)
            }
            this.sectionHint(this.t('作为默认速度保存；模拟界面保留各自的速度选择器',
              'Stored as the default speed; simulation screens keep their own selector'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('模拟显示', 'Simulation display'))
            this.toggleRow(this.t('显示引脚值', 'Show pin values'), this.showPinValues, 0)
            this.toggleRow(this.t('显示导线值', 'Show wire values'), this.showWireValues, 1)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('画布与编辑器默认值', 'Canvas & editor defaults'))
            this.toggleRow(this.t('显示网格', 'Show grid'), this.showGrid, 3)
            this.toggleRow(this.t('吸附到网格', 'Snap to grid'), this.snapToGrid, 4)
            Text(this.t('网格大小', 'Grid size'))
              .fontSize(12)
              .fontColor(this.mutedColor())
              .margin({ top: 6, bottom: 4 })
            Row() {
              ForEach(PREF_GRID_SIZE_LABELS, (label: string, index: number) => {
                this.optionChip(3, index)
              }, (label: string) => label)
            }
            Text(this.t('自动保存间隔', 'Auto-save interval'))
              .fontSize(12)
              .fontColor(this.mutedColor())
              .margin({ top: 6, bottom: 4 })
            Row() {
              ForEach(PREF_AUTOSAVE_INTERVAL_LABELS, (label: string, index: number) => {
                this.optionChip(4, index)
              }, (label: string) => label)
            }
            this.sectionHint(this.t(
              '网格显示与吸附应用于 .circ 画布与旧版画布；网格大小仅应用于 .circ 建模；自动保存“默认”沿用原有防抖，关闭后仅保留切后台/手动保存',
              'Grid/snap apply to .circ and legacy canvases; grid size applies to .circ editing; Default keeps legacy debounce and Off keeps lifecycle/manual saves'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('外部工具路径', 'External tool paths'))
            this.sectionHint(this.t('仅以字符串保存路径，暂不调用外部工具',
              'Paths are stored as strings only; no external tool is launched'))
            this.pathField(this.t('VHDL 仿真器路径', 'VHDL simulator path'), 'e.g. /usr/bin/ghdl',
              this.vhdlPath, 0)
            this.pathField(this.t('Yosys 路径', 'Yosys path'), 'e.g. /usr/local/bin/yosys',
              this.yosysPath, 1)
            this.pathField(this.t('FPGA 工具路径', 'FPGA tools path'), 'e.g. /opt/oss-cad-suite/bin',
              this.fpgaPath, 2)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('实验性功能', 'Experimental features'))
            this.toggleRow(this.t('启用实验性功能', 'Enable experimental features'), this.experimental, 2)
            this.sectionHint(this.t('开启后在主界面显示外部工具工作台入口等实验性功能',
              'Shows experimental entries such as the External Tools workbench on main screens'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Column() {
            this.sectionTitle(this.t('关于', 'About'))
            Text('Logisim Evolution Mobile · v0.1.0')
              .fontSize(13)
              .fontColor(this.textColor())
              .margin({ top: 2 })
            this.sectionHint(this.t('设置保存在本机；恢复默认设置会重置全部偏好',
              'Preferences are stored locally; reset restores every preference to default'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Text(this.t('恢复默认设置', 'Reset to defaults'))
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.dangerTextColor())
            .textAlign(TextAlign.Center)
            .width('100%')
            .backgroundColor(this.cardColor())
            .border({ width: 1, color: this.resolveBorderColor() })
            .borderRadius(9)
            .padding({ top: 9, bottom: 9 })
            .margin({ bottom: 12 })
            .onClick(() => {
              this.resetAll();
            })

          Row() {
            Text(this.t('保存', 'Save'))
              .fontSize(14)
              .fontWeight(600)
              .fontColor(this.onAccentColor())
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .backgroundColor(this.accentColor())
              .borderRadius(9)
              .padding({ top: 10, bottom: 10 })
              .onClick(() => {
                this.saveAll();
              })
            Text(this.savedText)
              .fontSize(12)
              .fontColor(this.mutedColor())
              .margin({ left: 12 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ bottom: 24 })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bgColor())
  }
}
