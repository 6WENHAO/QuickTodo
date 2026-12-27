import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x1003;
const TAG: string = 'HoldingHand';
const MOTION_SYSCAP: string = 'SystemCapability.MultimodalAwareness.Motion';

function statusLabel(status: motion.HoldingHandStatus): string {
  switch (status) {
    case motion.HoldingHandStatus.LEFT_HAND_HELD:
      return '左手握持';
    case motion.HoldingHandStatus.RIGHT_HAND_HELD:
      return '右手握持';
    case motion.HoldingHandStatus.BOTH_HANDS_HELD:
      return '双手握持';
    case motion.HoldingHandStatus.NOT_HELD:
      return '未握持';
    default:
      return '握姿未知';
  }
}

function statusSide(status: motion.HoldingHandStatus): string {
  if (status === motion.HoldingHandStatus.LEFT_HAND_HELD) {
    return 'left';
  }
  if (status === motion.HoldingHandStatus.RIGHT_HAND_HELD) {
    return 'right';
  }
  return 'other';
}

/**
 * Official MultimodalAwareness motion API for holding-hand changes.
 * Requires ohos.permission.DETECT_GESTURE (normal / system_grant).
 * Guarded by canIUse because motion syscap is not present on all devices.
 * Note: Tabs.barFloatingStyle({ adaptToHandedness: true }) is built into ArkUI and needs no monitor;
 * this monitor only positions custom floating controls and displays status.
 */
export class HoldingHandMonitor {
  private subscribed: boolean = false;
  private onUpdate: ((label: string, side: string) => void) | null = null;
  private onError: ((message: string) => void) | null = null;

  private readonly callback: Callback<motion.HoldingHandStatus> = (status: motion.HoldingHandStatus) => {
    if (this.onUpdate !== null) {
      this.onUpdate(statusLabel(status), statusSide(status));
    }
  };

  start(onUpdate: (label: string, side: string) => void, onError?: (message: string) => void): void {
    this.stop();
    this.onUpdate = onUpdate;
    this.onError = onError ?? null;
    if (!canIUse(MOTION_SYSCAP)) {
      this.onUpdate('当前设备不支持智感握姿能力', 'right');
      return;
    }
    try {
      motion.on('holdingHandChanged', this.callback);
      this.subscribed = true;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'subscribe holdingHandChanged failed: %{public}d', err.code);
      if (this.onError !== null) {
        this.onError(`握姿监听不可用（错误码 ${err.code}）`);
      }
    }
  }

  stop(): void {
    if (this.subscribed) {
      try {
        motion.off('holdingHandChanged', this.callback);
      } catch (e) {
        const err = e as BusinessError;
        hilog.warn(DOMAIN, TAG, 'unsubscribe holdingHandChanged failed: %{public}d', err.code);
      }
      this.subscribed = false;
    }
    this.onUpdate = null;
    this.onError = null;
  }
}
