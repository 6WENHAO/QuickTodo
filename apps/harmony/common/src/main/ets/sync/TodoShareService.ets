import { http } from '@kit.NetworkKit';
import { TodoItem, TodoItemWire, TagRule, TagRuleWire } from '../model/TodoModels';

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
  task: TodoItemWire | null;
  tasks: TodoItemWire[];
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
  task?: TodoItemWire;
  tasks?: TodoItemWire[];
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
    const body: string = JSON.stringify({ kind: 'task', task: task, expiresInDays: 7 });
    return JSON.parse(await requestJson(apiUrl(baseUrl, '/api/share'), http.RequestMethod.POST, body)) as ShareResult;
  }

  static async createTagShare(baseUrl: string, tag: string, tasks: TodoItem[]): Promise<ShareResult> {
    const body: string = JSON.stringify({ kind: 'tag', tag: tag, tasks: tasks, expiresInDays: 7 });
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
