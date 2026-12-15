import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN: number = 0x0000;
const TAG: string = 'LogisimMobile';
const DARK_BAR_COLOR: string = '#0b1220';
const DARK_BAR_CONTENT_COLOR: string = '#f1f5f9';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
      try {
        const mainWindow: window.Window = windowStage.getMainWindowSync();
        // Keep the default non-fullscreen layout so the system reserves safe areas for the
        // status/navigation bars and cutouts on every page, including secondary panels.
        mainWindow.setWindowLayoutFullScreen(false).catch((error: BusinessError) => {
          hilog.error(DOMAIN, TAG, 'Failed to set window layout. Cause: %{public}s',
            JSON.stringify(error));
        });
        mainWindow.setWindowSystemBarProperties({
          statusBarColor: DARK_BAR_COLOR,
          navigationBarColor: DARK_BAR_COLOR,
          statusBarContentColor: DARK_BAR_CONTENT_COLOR,
          navigationBarContentColor: DARK_BAR_CONTENT_COLOR
        }).catch((error: BusinessError) => {
          hilog.error(DOMAIN, TAG, 'Failed to set system bar properties. Cause: %{public}s',
            JSON.stringify(error));
        });
      } catch (error) {
        hilog.error(DOMAIN, TAG, 'Failed to configure window. Cause: %{public}s',
          JSON.stringify(error));
      }
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
  }
}
