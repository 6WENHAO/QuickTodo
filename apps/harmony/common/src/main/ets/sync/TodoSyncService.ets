import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TodoStore } from '../store/TodoStore';
import { TodoItem, TodoItemWire } from '../model/TodoModels';

interface SyncRequestBody {
  user: string;
  tasks: TodoItem[];
}

interface SyncResponseBody {
  tasks?: TodoItemWire[];
  revision?: number;
}

export function syncEndpoint(baseUrl: string): string {
  let url: string = baseUrl.trim();
  while (url.endsWith('/')) {
    url = url.slice(0, url.length - 1);
  }
  if (url.endsWith('/api/sync')) {
    return url;
  }
  if (url.endsWith('/api')) {
    return `${url}/sync`;
  }
  return `${url}/api/sync`;
}

export type SyncStatusCallback = (text: string, syncing: boolean) => void;

export class TodoSyncService {
  private static instance: TodoSyncService = new TodoSyncService();
  private timerId: number = -1;
  private debounceId: number = -1;
  private inFlight: boolean = false;

  static getInstance(): TodoSyncService {
    return TodoSyncService.instance;
  }

  private constructor() {
  }

  startPeriodic(store: TodoStore, onStatus: SyncStatusCallback): void {
    this.stopPeriodic();
    if (!store.getAutoSync() || store.getUsername().length === 0) {
      return;
    }
    this.timerId = setInterval(() => {
      this.syncNow(store, onStatus);
    }, 60000);
  }

  stopPeriodic(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    if (this.debounceId >= 0) {
      clearTimeout(this.debounceId);
      this.debounceId = -1;
    }
  }

  /** Debounced sync after local edits (350 ms, aligned with desktop client). */
  scheduleSync(store: TodoStore, onStatus: SyncStatusCallback): void {
    if (this.inFlight || !store.getAutoSync() || store.getUsername().length === 0) {
      return;
    }
    if (this.debounceId >= 0) {
      clearTimeout(this.debounceId);
    }
    this.debounceId = setTimeout(() => {
      this.debounceId = -1;
      this.syncNow(store, onStatus);
    }, 350);
  }

  async syncNow(store: TodoStore, onStatus: SyncStatusCallback): Promise<void> {
    if (this.inFlight) {
      return;
    }
    const user: string = store.getUsername().trim();
    if (user.length === 0) {
      onStatus('请先填写同步用户名', false);
      return;
    }
    this.inFlight = true;
    onStatus('正在同步…', true);
    const request: http.HttpRequest = http.createHttp();
    try {
      const payload: SyncRequestBody = { user: user, tasks: store.getAllSnapshot() };
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        connectTimeout: 15000,
        readTimeout: 15000
      };
      const resp: http.HttpResponse = await request.request(syncEndpoint(store.getBaseUrl()), options);
      if (resp.responseCode >= 200 && resp.responseCode < 300) {
        const text: string = typeof resp.result === 'string' ? resp.result : JSON.stringify(resp.result);
        const data: SyncResponseBody = JSON.parse(text) as SyncResponseBody;
        const remoteList: TodoItemWire[] = Array.isArray(data.tasks) ? data.tasks : [];
        store.applyRemote(remoteList);
        onStatus(`同步完成（修订号 ${data.revision ?? 0}）`, false);
      } else {
        onStatus(`同步失败：HTTP ${resp.responseCode}`, false);
      }
    } catch (e) {
      const err = e as BusinessError;
      onStatus(`同步失败：${err.message ?? '网络异常'}`, false);
    } finally {
      request.destroy();
      this.inFlight = false;
    }
  }
}
