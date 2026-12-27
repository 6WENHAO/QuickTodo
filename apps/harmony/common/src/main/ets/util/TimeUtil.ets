export const APPLE_EPOCH_OFFSET: number = 978307200;

/** Apple epoch seconds (2001-01-01 UTC) with millisecond precision (Apple = Unix - offset). */
export function nowApple(): number {
  return Math.round((Date.now() / 1000 - APPLE_EPOCH_OFFSET) * 1000) / 1000;
}

/**
 * 旧版鸿蒙实现把时间存成了 Unix + offset（相当于真 Apple 值再多加 2×offset，约 2088 年）。
 * 对明显超出合理范围的年份（> 2045）做一次性回退修正，保证与 macOS/服务端数据一致。
 */
export function repairLegacyApple(value: number | null | undefined): number | null {
  if (value === null || value === undefined) {
    return null;
  }
  if (value > 1400000000) {
    return value - APPLE_EPOCH_OFFSET * 2;
  }
  return value;
}

export function nextTimestamp(previous: number): number {
  let value: number = nowApple();
  if (value <= previous) {
    value = Math.round((previous + 0.001) * 1000) / 1000;
  }
  return value;
}

export function formatDateTime(apple: number | null): string {
  if (apple === null || apple <= 0) {
    return '';
  }
  const d: Date = new Date(Math.round((apple + APPLE_EPOCH_OFFSET) * 1000));
  const month: string = (d.getMonth() + 1).toString().padStart(2, '0');
  const day: string = d.getDate().toString().padStart(2, '0');
  const hour: string = d.getHours().toString().padStart(2, '0');
  const minute: string = d.getMinutes().toString().padStart(2, '0');
  return `${month}-${day} ${hour}:${minute}`;
}

export interface DeadlineInfo {
  label: string;
  overdue: boolean;
  today: boolean;
}

/** Format an Apple-epoch deadline as 今天/明天/已逾期/M-D, aligned with desktop QtTime.DeadlineText. */
export function deadlineInfo(deadline: number | null, now: number): DeadlineInfo {
  if (deadline === null || deadline <= 0) {
    return { label: '', overdue: false, today: false };
  }
  const d: Date = new Date(Math.round((deadline + APPLE_EPOCH_OFFSET) * 1000));
  const n: Date = new Date(Math.round((now + APPLE_EPOCH_OFFSET) * 1000));
  const startToday: number = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
  const startDue: number = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const dayDiff: number = Math.round((startDue - startToday) / 86400000);
  const shortDate: string = `${d.getMonth() + 1}/${d.getDate()}`;
  if (dayDiff < 0) {
    return { label: `已逾期 ${shortDate}`, overdue: true, today: false };
  }
  if (dayDiff === 0) {
    return { label: `今天 ${d.getHours().toString().padStart(2, '0')}:${d.getMinutes().toString().padStart(2, '0')}`, overdue: false, today: true };
  }
  if (dayDiff === 1) {
    return { label: '明天', overdue: false, today: false };
  }
  return { label: shortDate, overdue: false, today: false };
}

export function todayLabel(now: number): string {
  const d: Date = new Date(Math.round((now + APPLE_EPOCH_OFFSET) * 1000));
  const week: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  return `${d.getMonth() + 1}月${d.getDate()}日 ${week[d.getDay()]}`;
}
