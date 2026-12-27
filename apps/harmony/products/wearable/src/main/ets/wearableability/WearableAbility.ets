import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CardHelper, TodoStore, TodoSyncService } from 'common';

const DOMAIN: number = 0x3001;
const TAG: string = 'WearableAbility';

export default class WearableAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    TodoStore.getInstance().init(this.context);
    if (TodoStore.getInstance().getUsername().trim().length > 0) {
      TodoSyncService.getInstance().syncNow(TodoStore.getInstance(), () => {});
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    CardHelper.refreshAllForms(this.context);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
      }
    });
  }

  onForeground(): void {
    const store: TodoStore = TodoStore.getInstance();
    // 打开应用即刷新桌面卡片，并顺带纠正旧版本记录的卡片尺寸。
    CardHelper.refreshAllForms(this.context);
    TodoSyncService.getInstance().startPeriodic(store, (text: string, busy: boolean) => {
      hilog.info(DOMAIN, TAG, '%{public}s %{public}s', text, String(busy));
    });
  }

  onBackground(): void {
    TodoSyncService.getInstance().stopPeriodic();
  }
}
