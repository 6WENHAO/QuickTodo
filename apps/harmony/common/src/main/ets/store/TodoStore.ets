import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  TodoItem, TodoItemWire, ProgressStep, cloneTodo, normalizeTodo, parseTitleAndTags, ParsedTitle, emptyTodo,
  TagRule, TagRuleWire, normalizeTagRules, autoTagNames, makeTagRuleId
} from '../model/TodoModels';
import { nowApple, nextTimestamp } from '../util/TimeUtil';

const DOMAIN: number = 0x1001;
const TAG: string = 'TodoStore';
const PREF_NAME: string = 'quicktodo_store_v1';
const KEY_TASKS: string = 'tasks_json';
const KEY_BASE_URL: string = 'base_url';
const KEY_USERNAME: string = 'username';
const KEY_AUTO_SYNC: string = 'auto_sync';
const KEY_FORM_IDS: string = 'card_form_ids';
const KEY_TAG_RULES: string = 'tag_rules_json';
const KEY_TAG_RULES_UPDATED_AT: string = 'tag_rules_updated_at';
const KEY_FORM_DIM_PREFIX: string = 'dim_';
const KEY_THEME_MODE: string = 'theme_mode';
const KEY_ACCENT: string = 'accent';
export const DEFAULT_BASE_URL: string = 'https://quicktodo.askhow.top';


function safePutSync(prefs: preferences.Preferences, key: string, value: preferences.ValueType): void {
  try {
    prefs.putSync(key, value);
  } catch (e) {
    const err = e as BusinessError;
    hilog.error(0x1001, 'TodoStore', 'putSync failed: %{public}d', err.code);
  }
}

function safeFlush(prefs: preferences.Preferences): void {
  try {
    prefs.flush().catch((e: BusinessError) => {
      hilog.error(0x1001, 'TodoStore', 'flush failed: %{public}d', e.code);
    });
  } catch (e) {
    hilog.error(0x1001, 'TodoStore', 'flush threw sync exception');
  }
}

function safeGetString(prefs: preferences.Preferences | null, key: string, fallback: string): string {
  if (prefs === null) {
    return fallback;
  }
  try {
    return prefs.getSync(key, fallback) as string;
  } catch (e) {
    return fallback;
  }
}

function safeGetBool(prefs: preferences.Preferences | null, key: string, fallback: boolean): boolean {
  if (prefs === null) {
    return fallback;
  }
  try {
    return prefs.getSync(key, fallback) as boolean;
  } catch (e) {
    return fallback;
  }
}

/** 'local' for user edits (should trigger sync), 'remote' for server merge or external card edits. */
type ChangeSource = 'local' | 'remote';
type ChangeListener = (source: ChangeSource) => void;

export interface TodoStats {
  active: number;
  high: number;
  done: number;
  archived: number;
}

export class TodoStore {
  private static instance: TodoStore = new TodoStore();
  private prefs: preferences.Preferences | null = null;
  private context: Context | null = null;
  private tasks: TodoItem[] = [];
  private listeners: ChangeListener[] = [];

  static getInstance(): TodoStore {
    return TodoStore.instance;
  }

  private constructor() {
  }

  init(context: Context): void {
    if (this.prefs !== null) {
      return;
    }
    this.context = context.getApplicationContext();
    try {
      this.prefs = preferences.getPreferencesSync(this.context, { name: PREF_NAME });
      this.reloadFromDisk();
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'getPreferencesSync failed: %{public}d', err.code);
      this.prefs = null;
    }
  }

  isReady(): boolean {
    return this.prefs !== null;
  }

  reloadFromDisk(): void {
    if (this.prefs === null) {
      return;
    }
    const raw: string = safeGetString(this.prefs, KEY_TASKS, '[]');
    try {
      const wires: TodoItemWire[] = JSON.parse(raw) as TodoItemWire[];
      this.tasks = wires.map((w: TodoItemWire) => normalizeTodo(w));
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'load tasks failed: %{public}s', String(err.message));
      this.tasks = [];
    }
  }

  getAllSnapshot(): TodoItem[] {
    return this.tasks.map((t: TodoItem) => cloneTodo(t));
  }

  subscribe(listener: ChangeListener): () => void {
    this.listeners.push(listener);
    return () => {
      const idx: number = this.listeners.indexOf(listener);
      if (idx >= 0) {
        this.listeners.splice(idx, 1);
      }
    };
  }

  private persistAndNotify(notify: boolean, source: ChangeSource = 'local'): void {
    if (this.prefs !== null) {
      safePutSync(this.prefs, KEY_TASKS, JSON.stringify(this.tasks));
      safeFlush(this.prefs);
    }
    if (notify) {
      this.listeners.forEach((fn: ChangeListener) => fn(source));
    }
  }

  /** Called by FormExtensionAbility after it changes data on disk so open UI can reload. */
  notifyExternalChange(): void {
    this.reloadFromDisk();
    this.listeners.forEach((fn: ChangeListener) => fn('remote'));
  }

  getBaseUrl(): string {
    return safeGetString(this.prefs, KEY_BASE_URL, DEFAULT_BASE_URL);
  }

  getUsername(): string {
    return safeGetString(this.prefs, KEY_USERNAME, '');
  }

  getAutoSync(): boolean {
    return safeGetBool(this.prefs, KEY_AUTO_SYNC, true);
  }

  saveSyncSettings(baseUrl: string, username: string, autoSync: boolean): void {
    if (this.prefs === null) {
      return;
    }
    safePutSync(this.prefs, KEY_BASE_URL, baseUrl.trim());
    safePutSync(this.prefs, KEY_USERNAME, username.trim());
    safePutSync(this.prefs, KEY_AUTO_SYNC, autoSync);
    safeFlush(this.prefs);
  }

  private safeGetNumber(key: string, fallback: number): number {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      return this.prefs.getSync(key, fallback) as number;
    } catch (e) {
      return fallback;
    }
  }

  /** 0 = follow system, 1 = light, 2 = dark (aligned with macOS Prefs.theme). */
  getThemeMode(): number {
    const v: number = Math.floor(this.safeGetNumber(KEY_THEME_MODE, 0));
    return v >= 0 && v <= 2 ? v : 0;
  }

  /** 0 = teal, 1 = blue, 2 = purple, 3 = orange (aligned with macOS Prefs.accent). */
  getAccent(): number {
    const v: number = Math.floor(this.safeGetNumber(KEY_ACCENT, 0));
    return v >= 0 && v <= 3 ? v : 0;
  }

  saveAppearance(themeMode: number, accent: number): void {
    if (this.prefs === null) {
      return;
    }
    safePutSync(this.prefs, KEY_THEME_MODE, Math.max(0, Math.min(2, Math.floor(themeMode))));
    safePutSync(this.prefs, KEY_ACCENT, Math.max(0, Math.min(3, Math.floor(accent))));
    safeFlush(this.prefs);
  }

  addTask(rawTitle: string, importance: number, deadline: number | null = null, tags: string[] = []): boolean {
    const parsed: ParsedTitle = parseTitleAndTags(rawTitle);
    if (parsed.title.length === 0) {
      return false;
    }
    const now: number = nowApple();
    const item: TodoItem = emptyTodo();
    item.id = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
    item.title = parsed.title;
    item.importance = importance;
    item.deadline = deadline;
    item.tags = tags.length > 0 ? tags.slice() : parsed.tags;
    this.appendAutoTags(item);
    item.createdAt = now;
    item.updatedAt = now;
    this.tasks.unshift(item);
    this.persistAndNotify(true);
    return true;
  }

  private appendAutoTags(item: TodoItem): void {
    const rules: TagRule[] = this.getTagRules();
    if (rules.length === 0) {
      return;
    }
    autoTagNames(item.title, item.progress, rules).forEach((tag: string) => {
      if (item.tags.indexOf(tag) < 0) {
        item.tags.push(tag);
      }
    });
  }

  private findIndex(id: string): number {
    for (let i: number = 0; i < this.tasks.length; i++) {
      if (this.tasks[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  toggleDone(id: string): void {
    const idx: number = this.findIndex(id);
    if (idx < 0) {
      return;
    }
    const item: TodoItem = this.tasks[idx];
    item.done = !item.done;
    const now: number = nowApple();
    item.completedAt = item.done ? now : null;
    item.updatedAt = nextTimestamp(item.updatedAt);
    this.persistAndNotify(true);
  }

  cycleImportance(id: string): void {
    const idx: number = this.findIndex(id);
    if (idx < 0) {
      return;
    }
    const item: TodoItem = this.tasks[idx];
    item.importance = (item.importance + 1) % 3;
    item.updatedAt = nextTimestamp(item.updatedAt);
    this.persistAndNotify(true);
  }

  toggleArchive(id: string): void {
    const idx: number = this.findIndex(id);
    if (idx < 0) {
      return;
    }
    const item: TodoItem = this.tasks[idx];
    item.archived = !item.archived;
    const now: number = nowApple();
    item.archivedAt = item.archived ? now : null;
    item.updatedAt = nextTimestamp(item.updatedAt);
    this.persistAndNotify(true);
  }

  removeLocal(id: string): void {
    const idx: number = this.findIndex(id);
    if (idx < 0) {
      return;
    }
    this.tasks.splice(idx, 1);
    this.persistAndNotify(true);
  }

  /** Merge rule aligned with desktop: newer updatedAt wins, remote-only ids are added, missing remote ids are kept. */
  applyRemote(remoteWires: TodoItemWire[]): void {
    const merged: Map<string, TodoItem> = new Map();
    this.tasks.forEach((t: TodoItem) => merged.set(t.id, cloneTodo(t)));
    remoteWires.forEach((w: TodoItemWire) => {
      const remote: TodoItem = normalizeTodo(w);
      const local: TodoItem | undefined = merged.get(remote.id);
      if (local === undefined || remote.updatedAt >= local.updatedAt) {
        merged.set(remote.id, remote);
      }
    });
    const next: TodoItem[] = [];
    merged.forEach((v: TodoItem) => next.push(v));
    next.sort((a: TodoItem, b: TodoItem) => b.createdAt - a.createdAt);
    this.tasks = next;
    // Remote merge is NOT a local edit: notify UI to refresh, but never feed back into sync.
    this.persistAndNotify(true, 'remote');
  }

  getTask(id: string): TodoItem | null {
    const idx: number = this.findIndex(id);
    return idx < 0 ? null : cloneTodo(this.tasks[idx]);
  }

  /** Edit title, importance, deadline (#tags in title are still parsed when no explicit tag list is given). */
  updateTask(id: string, title: string, importance: number, deadline: number | null, tags: string[] = []): boolean {
    const idx: number = this.findIndex(id);
    if (idx < 0) {
      return false;
    }
    const parsed: ParsedTitle = parseTitleAndTags(title);
    const finalTitle: string = parsed.title.length > 0 ? parsed.title : title.trim();
    if (finalTitle.length === 0) {
      return false;
    }
    const item: TodoItem = this.tasks[idx];
    item.title = finalTitle;
    item.importance = Math.max(0, Math.min(2, importance));
    item.deadline = deadline;
    item.tags = tags.length > 0 ? tags.slice() : parsed.tags;
    this.appendAutoTags(item);
    item.updatedAt = nextTimestamp(item.updatedAt);
    this.persistAndNotify(true, 'local');
    return true;
  }

  toggleStep(itemId: string, stepId: string): void {
    const idx: number = this.findIndex(itemId);
    if (idx < 0) {
      return;
    }
    const item: TodoItem = this.tasks[idx];
    for (let i: number = 0; i < item.progress.length; i++) {
      if (item.progress[i].id === stepId) {
        item.progress[i].done = !item.progress[i].done;
        item.updatedAt = nextTimestamp(item.updatedAt);
        this.persistAndNotify(true);
        return;
      }
    }
  }

  addStep(itemId: string, rawTitle: string): boolean {
    const title: string = rawTitle.trim();
    if (title.length === 0) {
      return false;
    }
    const idx: number = this.findIndex(itemId);
    if (idx < 0) {
      return false;
    }
    const item: TodoItem = this.tasks[idx];
    item.progress.push({ id: makeTagRuleId(), title: title, done: false });
    this.appendAutoTags(item);
    item.updatedAt = nextTimestamp(item.updatedAt);
    this.persistAndNotify(true);
    return true;
  }

  removeStep(itemId: string, stepId: string): void {
    const idx: number = this.findIndex(itemId);
    if (idx < 0) {
      return;
    }
    const item: TodoItem = this.tasks[idx];
    const before: number = item.progress.length;
    item.progress = item.progress.filter((p: ProgressStep) => p.id !== stepId);
    if (item.progress.length !== before) {
      item.updatedAt = nextTimestamp(item.updatedAt);
      this.persistAndNotify(true);
    }
  }

  archiveDone(): void {
    let changed: boolean = false;
    const now: number = nowApple();
    this.tasks.forEach((t: TodoItem) => {
      if (t.done && !t.archived) {
        t.archived = true;
        t.archivedAt = now;
        t.updatedAt = nextTimestamp(t.updatedAt);
        changed = true;
      }
    });
    if (changed) {
      this.persistAndNotify(true);
    }
  }

  clearDone(): void {
    const before: number = this.tasks.length;
    this.tasks = this.tasks.filter((t: TodoItem) => !t.done);
    if (this.tasks.length !== before) {
      this.persistAndNotify(true);
    }
  }

  /** Imports shared tasks as new local items with fresh ids, keeping progress and tags. */
  importShareTasks(wires: TodoItemWire[]): number {
    let count: number = 0;
    const now: number = nowApple();
    wires.forEach((w: TodoItemWire) => {
      const item: TodoItem = normalizeTodo(w);
      if (item.title.trim().length === 0) {
        return;
      }
      item.id = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
      item.createdAt = now;
      item.updatedAt = now;
      this.appendAutoTags(item);
      this.tasks.unshift(item);
      count++;
    });
    if (count > 0) {
      this.persistAndNotify(true);
    }
    return count;
  }

  getTagRules(): TagRule[] {
    const raw: string = safeGetString(this.prefs, KEY_TAG_RULES, '[]');
    try {
      return normalizeTagRules(JSON.parse(raw) as TagRuleWire[]);
    } catch (e) {
      return [];
    }
  }

  getTagRulesUpdatedAt(): number {
    if (this.prefs === null) {
      return 0;
    }
    try {
      return Number(this.prefs.getSync(KEY_TAG_RULES_UPDATED_AT, 0));
    } catch (e) {
      return 0;
    }
  }

  /** Saves tag rules; pass an older updatedAt only when merging remote settings. */
  saveTagRules(raw: TagRuleWire[], updatedAt: number = Date.now() / 1000): void {
    if (this.prefs === null || updatedAt < this.getTagRulesUpdatedAt()) {
      return;
    }
    const rules: TagRule[] = normalizeTagRules(raw);
    safePutSync(this.prefs, KEY_TAG_RULES, JSON.stringify(rules));
    safePutSync(this.prefs, KEY_TAG_RULES_UPDATED_AT, updatedAt);
    safeFlush(this.prefs);
  }

  /** Adds rule-matched tags to all existing tasks without removing manual tags. Returns changed count. */
  applyTagRules(rules: TagRule[] = this.getTagRules()): number {
    let changed: number = 0;
    this.tasks.forEach((t: TodoItem) => {
      const missing: string[] = autoTagNames(t.title, t.progress, rules).filter((tag: string) => t.tags.indexOf(tag) < 0);
      if (missing.length > 0) {
        missing.forEach((tag: string) => t.tags.push(tag));
        t.updatedAt = nextTimestamp(t.updatedAt);
        changed++;
      }
    });
    if (changed > 0) {
      this.persistAndNotify(true);
    }
    return changed;
  }

  stats(): TodoStats {
    let active: number = 0;
    let high: number = 0;
    let done: number = 0;
    let archived: number = 0;
    this.tasks.forEach((t: TodoItem) => {
      if (t.archived) {
        archived++;
      } else if (t.done) {
        done++;
      } else {
        active++;
        if (t.importance === 0) {
          high++;
        }
      }
    });
    return { active: active, high: high, done: done, archived: archived };
  }

  allTags(): string[] {
    const tags: string[] = [];
    this.tasks.forEach((t: TodoItem) => {
      t.tags.forEach((tag: string) => {
        if (tags.indexOf(tag) < 0) {
          tags.push(tag);
        }
      });
    });
    return tags;
  }

  static rememberForm(context: Context, formId: string, dim: string): void {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context.getApplicationContext(), { name: PREF_NAME });
      safePutSync(prefs, KEY_FORM_DIM_PREFIX + formId, dim);
      const ids: string[] = TodoStore.knownFormIds(context);
      if (ids.indexOf(formId) < 0) {
        ids.push(formId);
        safePutSync(prefs, KEY_FORM_IDS, JSON.stringify(ids));
      }
      safeFlush(prefs);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'rememberForm failed');
    }
  }

  static forgetForm(context: Context, formId: string): void {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context.getApplicationContext(), { name: PREF_NAME });
      const ids: string[] = TodoStore.knownFormIds(context).filter((item: string) => item !== formId);
      safePutSync(prefs, KEY_FORM_IDS, JSON.stringify(ids));
      prefs.deleteSync(KEY_FORM_DIM_PREFIX + formId);
      safeFlush(prefs);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'forgetForm failed');
    }
  }

  static knownFormIds(context: Context): string[] {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context.getApplicationContext(), { name: PREF_NAME });
      const raw: string = safeGetString(prefs, KEY_FORM_IDS, '[]');
      return JSON.parse(raw) as string[];
    } catch (e) {
      return [];
    }
  }

  static formDim(context: Context, formId: string): string {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context.getApplicationContext(), { name: PREF_NAME });
      return safeGetString(prefs, KEY_FORM_DIM_PREFIX + formId, '2*2');
    } catch (e) {
      return '2*2';
    }
  }
}
