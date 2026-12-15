import { common } from '@kit.AbilityKit';
import {
  PREF_DEFAULT_SIM_SPEED_INDEX,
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
    this.effectiveLanguage = this.store.resolveEffectiveLanguage();
    this.lightMode = this.store.resolveEffectiveTheme(this.getUIContext().getHostContext()) === PREF_THEME_LIGHT;
    this.savedText = this.t('已保存', 'Saved');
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
    } else {
      this.speedIndex = value;
    }
    this.saveAll();
  }

  private handleToggle(toggleId: number, value: boolean): void {
    if (toggleId === 0) {
      this.showPinValues = value;
    } else if (toggleId === 1) {
      this.showWireValues = value;
    } else {
      this.experimental = value;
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
    return PREF_SPEED_LABELS[value];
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
    return this.speedIndex === value;
  }

  @Builder
  optionChip(groupId: number, value: number) {
    Text(this.optionLabel(groupId, value))
      .fontSize(13)
      .fontWeight(this.optionSelected(groupId, value) ? 600 : 400)
      .fontColor(this.optionSelected(groupId, value) ? '#04121f' : this.textColor())
      .backgroundColor(this.optionSelected(groupId, value) ? ACCENT : this.bgColor())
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
        .selectedColor(ACCENT)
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
          .fontColor(ACCENT)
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
            this.sectionHint(this.t('仅作用于设置界面；其余界面目前使用中文字符串',
              'Applies to this settings screen; other screens currently use Chinese text'))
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
            this.sectionHint(this.t('主界面使用固定深色配色；设置界面会即时应用主题',
              'The main screen uses a fixed dark palette; this settings screen applies the theme live'))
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
            this.sectionHint(this.t('预留开关，暂未启用实验性行为',
              'Reserved toggle; no experimental behaviour is enabled yet'))
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(12)
          .backgroundColor(this.cardColor())
          .border({ width: 1, color: this.resolveBorderColor() })
          .borderRadius(10)
          .margin({ bottom: 12 })

          Row() {
            Text(this.t('保存', 'Save'))
              .fontSize(14)
              .fontWeight(600)
              .fontColor('#04121f')
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .backgroundColor(ACCENT)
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
