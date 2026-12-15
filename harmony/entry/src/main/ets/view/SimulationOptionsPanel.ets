import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
import { common } from '@kit.AbilityKit';
import {
  MAX_SIMULATION_LIMIT,
  MIN_SIMULATION_LIMIT,
  SimulationOptionsConfig,
  UndefinedInputPolicy,
  copySimulationOptions,
  defaultSimulationOptions,
  parseSimulationLimitText,
  validateSimulationOptions
} from '../core/SimulationOptions';

const PANEL_BG: string = '#111c2e';
const PANEL_DARK: string = '#0b1422';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';

function policyToken(policy: UndefinedInputPolicy): string {
  if (policy === UndefinedInputPolicy.TreatAsZero) {
    return 'zero';
  }
  if (policy === UndefinedInputPolicy.TreatAsOne) {
    return 'one';
  }
  if (policy === UndefinedInputPolicy.Error) {
    return 'error';
  }
  return 'propagate';
}

function policyFromToken(token: string): UndefinedInputPolicy {
  if (token === 'zero') {
    return UndefinedInputPolicy.TreatAsZero;
  }
  if (token === 'one') {
    return UndefinedInputPolicy.TreatAsOne;
  }
  if (token === 'error') {
    return UndefinedInputPolicy.Error;
  }
  return UndefinedInputPolicy.Propagate;
}

function parseSeedText(raw: string): number {
  const text: string = raw.trim();
  if (text.length === 0 || !/^[+-]?\d+$/.test(text)) {
    throw new Error('randomSeed 必须是 64 位安全整数');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    throw new Error('randomSeed 必须是 64 位安全整数');
  }
  return value;
}

/** Compact editor for the current circuit's simulation options. */
@Component
export struct SimulationOptionsPanel {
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


  initial: SimulationOptionsConfig = defaultSimulationOptions();
  onApply: (config: SimulationOptionsConfig) => void = () => {};
  onCancel: () => void = () => {};

  @State limitText: string = String(MIN_SIMULATION_LIMIT);
  @State policy: string = 'propagate';
  @State seedText: string = '0';
  @State deterministic: boolean = false;
  @State memoryUnknown: boolean = false;
  @State errorText: string = '';

  aboutToAppear(): void {
    this.refreshPreferences();
    const config: SimulationOptionsConfig = copySimulationOptions(this.initial);
    this.limitText = String(config.simulationLimit);
    this.policy = policyToken(config.undefinedPolicy);
    this.seedText = String(config.randomSeed);
    this.deterministic = config.deterministicRandomization;
    this.memoryUnknown = config.memoryInitialUnknown;
    this.errorText = '';
  }

  private resetDefaults(): void {
    const config: SimulationOptionsConfig = defaultSimulationOptions();
    this.limitText = String(config.simulationLimit);
    this.policy = policyToken(config.undefinedPolicy);
    this.seedText = String(config.randomSeed);
    this.deterministic = config.deterministicRandomization;
    this.memoryUnknown = config.memoryInitialUnknown;
    this.errorText = '';
  }

  private apply(): void {
    try {
      const limit: number = parseSimulationLimitText(this.limitText);
      const seed: number = parseSeedText(this.seedText);
      const config: SimulationOptionsConfig = new SimulationOptionsConfig(
        limit, policyFromToken(this.policy), seed,
        this.deterministic, this.memoryUnknown);
      const error: string = validateSimulationOptions(config);
      if (error.length > 0) {
        this.errorText = '仿真选项无效：' + error;
        return;
      }
      this.errorText = '';
      this.onApply(config);
    } catch (err) {
      const error: Error = err as Error;
      const message: string = error !== null && error !== undefined &&
        error.message !== undefined && error.message.length > 0 ?
        error.message : String(err);
      this.errorText = '仿真选项无效：' + message;
    }
  }

  @Builder
  policyChip(label: string, value: string) {
    Text(label)
      .fontSize(12)
      .fontColor(this.policy === value ? '#0b1220' : '#cbd5e1')
      .fontWeight(this.policy === value ? 700 : 400)
      .backgroundColor(this.policy === value ? ACCENT : '#16233a')
      .borderRadius(8)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .onClick(() => {
        this.policy = value;
      })
  }

  @Builder
  toggleRow(label: string, value: string, enabled: boolean, onTap: () => void) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(13)
        .fontColor(this.palette().text)
        .layoutWeight(1)
      Text(value)
        .fontSize(12)
        .fontColor(enabled ? '#4ade80' : this.palette().muted)
        .backgroundColor(enabled ? '#10281c' : this.palette().panel)
        .borderRadius(8)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    }
    .width('100%')
    .padding({ top: 8, bottom: 4 })
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.t('仿真选项', 'Simulation Options'))
          .fontSize(17)
          .fontWeight(700)
          .fontColor(this.palette().text)
          .layoutWeight(1)
        Text(this.t('返回', 'Back'))
          .fontSize(12)
          .fontColor('#cbd5e1')
          .backgroundColor(this.palette().panel)
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.onCancel();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 8 })

      Scroll() {
        Column() {
          Text('传播步数上限（simlimit，' + MIN_SIMULATION_LIMIT + '–' +
            MAX_SIMULATION_LIMIT + '）')
            .fontSize(12)
            .fontColor(this.palette().muted)
            .width('100%')
          TextInput({ text: this.limitText, placeholder: '1000' })
            .type(InputType.Number)
            .fontSize(13)
            .fontColor(this.palette().text)
            .backgroundColor(this.palette().panel)
            .borderRadius(8)
            .height(38)
            .width('100%')
            .margin({ top: 4, bottom: 10 })
            .onChange((value: string) => {
              this.limitText = value;
            })

          Text(this.t('未定义输入策略', 'Undefined input policy'))
            .fontSize(12)
            .fontColor(this.palette().muted)
            .width('100%')
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            this.policyChip('传播', 'propagate')
            this.policyChip('视为 0', 'zero')
            this.policyChip('视为 1', 'one')
            this.policyChip('报错', 'error')
          }
          .width('100%')
          .padding({ top: 4, bottom: 10 })

          Text('随机种子（randomSeed）')
            .fontSize(12)
            .fontColor(this.palette().muted)
            .width('100%')
          TextInput({ text: this.seedText, placeholder: '0' })
            .fontSize(13)
            .fontColor(this.palette().text)
            .backgroundColor(this.palette().panel)
            .borderRadius(8)
            .height(38)
            .width('100%')
            .margin({ top: 4, bottom: 8 })
            .onChange((value: string) => {
              this.seedText = value;
            })

          this.toggleRow('确定性随机（deterministicRandom）',
            this.deterministic ? '开启' : '关闭', this.deterministic, (): void => {
              this.deterministic = !this.deterministic;
            })
          this.toggleRow('存储器初值未知（memStartUnknown）',
            this.memoryUnknown ? '开启' : '关闭', this.memoryUnknown, (): void => {
              this.memoryUnknown = !this.memoryUnknown;
            })

          if (this.errorText.length > 0) {
            Text(this.errorText)
              .fontSize(12)
              .fontColor('#f87171')
              .width('100%')
              .padding({ top: 8 })
          }

          Row({ space: 10 }) {
            Text(this.t('恢复默认', 'Restore defaults'))
              .fontSize(13)
              .fontColor('#cbd5e1')
              .backgroundColor(this.palette().panel)
              .borderRadius(9)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .onClick(() => {
                this.resetDefaults();
              })
            Blank()
            Text(this.t('取消', 'Cancel'))
              .fontSize(13)
              .fontColor('#cbd5e1')
              .backgroundColor(this.palette().panel)
              .borderRadius(9)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .onClick(() => {
                this.onCancel();
              })
            Text(this.t('应用', 'Apply'))
              .fontSize(13)
              .fontWeight(700)
              .fontColor('#0b1220')
              .backgroundColor(ACCENT)
              .borderRadius(9)
              .padding({ left: 16, right: 16, top: 9, bottom: 9 })
              .onClick(() => {
                this.apply();
              })
          }
          .width('100%')
          .padding({ top: 12 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
        .alignItems(HorizontalAlign.Start)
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
