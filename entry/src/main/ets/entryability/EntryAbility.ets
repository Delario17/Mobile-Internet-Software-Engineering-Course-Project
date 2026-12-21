import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { AppContainer } from '../composition/AppContainer';

const DOMAIN = 0xA0D10;
const TAG = 'AudioPatchEntry';

export default class EntryAbility extends UIAbility {
  private container?: AppContainer;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.container = AppContainer.create(this.context);
    this.container.install();
    hilog.info(DOMAIN, TAG, '%{public}s', 'AudioPatch ability created');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (error) => {
      if (error.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load AudioPatch UI. code=%{public}d', error.code);
        return;
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'AudioPatch UI loaded');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'AudioPatch window destroyed');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'AudioPatch entered foreground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'AudioPatch entered background');
  }
}
