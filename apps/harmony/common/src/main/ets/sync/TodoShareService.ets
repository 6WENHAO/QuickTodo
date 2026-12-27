import { http } from '@kit.NetworkKit';
import { ProgressStep, ProgressStepWire, TodoItem, TodoItemWire, TagRule, TagRuleWire } from '../model/TodoModels';
import { APPLE_EPOCH_OFFSET, nowApple } from '../util/TimeUtil';

/** 分享快照格式与 macOS / Windows / 服务端一致：展示用文本字段，而不是 Apple epoch 数字。 */
export interface ShareStep {
  title: string;
  done: boolean;
}

export interface ShareTask {
  title: string;
  done: boolean;
  importance: string;
  deadline: string | null;
  deadlineOverdue: boolean;
  completedAt: string | null;
  tags: string[];
  progress: ShareStep[];
}

function pad2(n: number): string {
  return n.toString().padStart(2, '0');
}

function shareDateText(apple: number, withTime: boolean): string {
  const d: Date = new Date(Math.round((apple + APPLE_EPOCH_OFFSET) * 1000));
  const day: string = `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
  if (!withTime) {
    return day;
  }
  return `${day} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

function parseShareDate(text: string, defaultHour: number, defaultMinute: number): number | null {
  const s: string = text.trim();
  if (s.length === 0) {
    return null;
  }
  const parts: string[] = s.split(' ');
  const dateParts: string[] = parts[0].split('-');
  if (dateParts.length !== 3) {
    return null;
  }
  const year: number = Number(dateParts[0]);
  const month: number = Number(dateParts[1]);
  const day: number = Number(dateParts[2]);
  if (isNaN(year) || isNaN(month) || isNaN(day) || month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  let hh: number = defaultHour;
  let mm: number = defaultMinute;
  if (parts.length > 1) {
    const timeParts: string[] = parts[1].split(':');
    if (timeParts.length >= 2) {
      const h: number = Number(timeParts[0]);
      const m: number = Number(timeParts[1]);
      if (!isNaN(h) && !isNaN(m)) {
        hh = h;
        mm = m;
      }
    }
  }
  const d: Date = new Date(year, month - 1, day, hh, mm, 0);
  if (isNaN(d.getTime())) {
    return null;
  }
  return Math.round(d.getTime() / 1000 - APPLE_EPOCH_OFFSET);
}

function toShareTask(item: TodoItem): ShareTask {
  const done: boolean = item.done === true;
  const hasDeadline: boolean = item.deadline !== null && item.deadline > 0;
  const deadline: string | null = hasDeadline ? shareDateText(item.deadline as number, false) : null;
  const overdue: boolean = !done && hasDeadline && (item.deadline as number) < nowApple();
  const hasCompleted: boolean = done && item.completedAt !== null && item.completedAt > 0;
  const completedAt: string | null = hasCompleted ? shareDateText(item.completedAt as number, true) : null;
  let importance: string = '中';
  if (item.importance === 0) {
    importance = '高';
  } else if (item.importance === 2) {
    importance = '低';
  }
  const progress: ShareStep[] = item.progress.map((p: ProgressStep) => {
    const step: ShareStep = { title: p.title, done: p.done };
    return step;
  });
  const out: ShareTask = {
    title: item.title,
    done: done,
    importance: importance,
    deadline: deadline,
    deadlineOverdue: overdue,
    completedAt: completedAt,
    tags: item.tags.slice(),
    progress: progress
  };
  return out;
}

function shareTaskToWire(snap: ShareTask): TodoItemWire {
  const done: boolean = snap.done === true;
  const deadline: number | null = typeof snap.deadline === 'string' ? parseShareDate(snap.deadline, 23, 59) : null;
  const completedAt: number | null = done && typeof snap.completedAt === 'string'
    ? parseShareDate(snap.completedAt, 0, 0)
    : null;
  let importance: number = 1;
  if (snap.importance === '高') {
    importance = 0;
  } else if (snap.importance === '低') {
    importance = 2;
  }
  const progress: ProgressStepWire[] = [];
  if (Array.isArray(snap.progress)) {
    snap.progress.forEach((s: ShareStep) => {
      const step: ProgressStepWire = { title: s.title ?? '', done: s.done === true };
      progress.push(step);
    });
  }
  const tags: string[] = Array.isArray(snap.tags) ? snap.tags : [];
  const out: TodoItemWire = {
    title: typeof snap.title === 'string' ? snap.title : '',
    done: done,
    importance: importance,
    deadline: deadline,
    completedAt: completedAt,
    tags: tags,
    progress: progress
  };
  return out;
}

/** 把服务端返回的分享快照转换为本地待办导入格式（数字 Apple epoch、0/1/2 优先级）。 */
export function shareSnapshotToWires(snap: ShareSnapshot): TodoItemWire[] {
  const items: TodoItemWire[] = [];
  if (snap.kind === 'tag') {
    const tasks: ShareTask[] = Array.isArray(snap.tasks) ? snap.tasks : [];
    tasks.forEach((t: ShareTask) => {
      items.push(shareTaskToWire(t));
    });
  } else if (snap.task !== null && snap.task !== undefined) {
    items.push(shareTaskToWire(snap.task));
  }
  return items;
}

export interface InboxItem {
  id: string;
  token: string;
  from: string;
  kind: string;
  title: string;
  tag: string;
  count: number;
  at: number;
  expiresAt: number;
}

export interface ShareResult {
  ok: boolean;
  kind: string;
  token: string;
  path: string;
  expiresInDays: number;
  count: number;
}

export interface ShareSnapshot {
  kind: string;
  tag: string;
  task: ShareTask | null;
  tasks: ShareTask[];
}

export interface RemoteTagRules {
  tagRules: TagRuleWire[];
  updatedAt: number;
}

interface InboxResponse {
  inbox?: InboxItem[];
}

interface ShareSnapshotResponse {
  kind?: string;
  tag?: string;
  task?: ShareTask;
  tasks?: ShareTask[];
}

interface RemoteTagRulesResponse {
  tagRules?: TagRuleWire[];
  updatedAt?: number;
}

function baseEndpoint(baseUrl: string): string {
  let url: string = baseUrl.trim();
  while (url.endsWith('/')) {
    url = url.slice(0, url.length - 1);
  }
  if (url.endsWith('/api/sync')) {
    return url.slice(0, url.length - '/api/sync'.length);
  }
  if (url.endsWith('/api')) {
    return url.slice(0, url.length - '/api'.length);
  }
  return url;
}

function apiUrl(baseUrl: string, path: string): string {
  return `${baseEndpoint(baseUrl)}${path}`;
}

async function requestJson(url: string, method: http.RequestMethod, body?: string): Promise<string> {
  const request: http.HttpRequest = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: method,
      header: { 'Content-Type': 'application/json' },
      body: body ?? '',
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      connectTimeout: 15000,
      readTimeout: 15000
    };
    let resp: http.HttpResponse;
    try {
      resp = await request.request(url, options);
    } catch (e) {
      throw new Error('网络请求失败');
    }
    const text: string = typeof resp.result === 'string' ? resp.result : JSON.stringify(resp.result);
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      throw new Error(`HTTP ${resp.responseCode}`);
    }
    return text;
  } finally {
    request.destroy();
  }
}

export class TodoShareService {
  static shareLink(baseUrl: string, path: string): string {
    return `${baseEndpoint(baseUrl)}${path}`;
  }

  static async createTaskShare(baseUrl: string, task: TodoItem): Promise<ShareResult> {
    const body: string = JSON.stringify({ kind: 'task', task: toShareTask(task), expiresInDays: 7 });
    return JSON.parse(await requestJson(apiUrl(baseUrl, '/api/share'), http.RequestMethod.POST, body)) as ShareResult;
  }

  static async createTagShare(baseUrl: string, tag: string, tasks: TodoItem[]): Promise<ShareResult> {
    const snapshots: ShareTask[] = tasks.map((t: TodoItem) => toShareTask(t));
    const body: string = JSON.stringify({ kind: 'tag', tag: tag, tasks: snapshots, expiresInDays: 7 });
    return JSON.parse(await requestJson(apiUrl(baseUrl, '/api/share'), http.RequestMethod.POST, body)) as ShareResult;
  }

  static async deliverShare(baseUrl: string, from: string, to: string, token: string): Promise<void> {
    const body: string = JSON.stringify({ from: from, to: to, token: token });
    await requestJson(apiUrl(baseUrl, '/api/share/deliver'), http.RequestMethod.POST, body);
  }

  static async fetchInbox(baseUrl: string, user: string): Promise<InboxItem[]> {
    const text: string = await requestJson(apiUrl(baseUrl, `/api/inbox?user=${encodeURIComponent(user)}`), http.RequestMethod.GET);
    const data: InboxResponse = JSON.parse(text) as InboxResponse;
    return Array.isArray(data.inbox) ? data.inbox : [];
  }

  static async dismissInbox(baseUrl: string, user: string, id: string): Promise<void> {
    const body: string = JSON.stringify({ user: user, id: id });
    await requestJson(apiUrl(baseUrl, '/api/inbox/dismiss'), http.RequestMethod.POST, body);
  }

  static async fetchShareSnapshot(baseUrl: string, token: string): Promise<ShareSnapshot> {
    const text: string = await requestJson(apiUrl(baseUrl, `/api/share/${encodeURIComponent(token)}`), http.RequestMethod.GET);
    const data: ShareSnapshotResponse = JSON.parse(text) as ShareSnapshotResponse;
    return {
      kind: data.kind ?? 'task',
      tag: data.tag ?? '',
      task: data.task ?? null,
      tasks: Array.isArray(data.tasks) ? data.tasks : []
    };
  }

  static async fetchRemoteTagRules(baseUrl: string, user: string): Promise<RemoteTagRules> {
    const text: string = await requestJson(apiUrl(baseUrl, `/api/settings?user=${encodeURIComponent(user)}`), http.RequestMethod.GET);
    const data: RemoteTagRulesResponse = JSON.parse(text) as RemoteTagRulesResponse;
    return { tagRules: data.tagRules ?? [], updatedAt: data.updatedAt ?? 0 };
  }

  static async pushTagRules(baseUrl: string, user: string, rules: TagRule[], updatedAt: number): Promise<void> {
    const body: string = JSON.stringify({ user: user, tagRules: rules, updatedAt: updatedAt });
    await requestJson(apiUrl(baseUrl, '/api/settings'), http.RequestMethod.POST, body);
  }
}
