import { repairLegacyApple } from '../util/TimeUtil';

export interface ProgressStep {
  id: string;
  title: string;
  done: boolean;
}

export interface ProgressStepWire {
  id?: string;
  title?: string;
  done?: boolean;
}

/** Field names and timestamp base match QuickTodo macOS / Windows / server. */
export interface TodoItem {
  id: string;
  title: string;
  deadline: number | null;
  importance: number;
  done: boolean;
  createdAt: number;
  tags: string[];
  completedAt: number | null;
  progress: ProgressStep[];
  archived: boolean;
  archivedAt: number | null;
  updatedAt: number;
}

export interface TodoItemWire {
  id?: string;
  title?: string;
  deadline?: number | null;
  importance?: number;
  done?: boolean;
  createdAt?: number;
  tags?: string[];
  completedAt?: number | null;
  progress?: ProgressStepWire[];
  archived?: boolean;
  archivedAt?: number | null;
  updatedAt?: number;
}

export interface ParsedTitle {
  title: string;
  tags: string[];
}

export interface TagRule {
  id: string;
  tag: string;
  terms: string[];
  fields: string[];
}

export interface TagRuleWire {
  id?: string;
  tag?: string;
  terms?: string[];
  fields?: string[];
}

function makeId(): string {
  const rand: string = Math.random().toString(36).slice(2, 10);
  return `${Date.now().toString(36)}-${rand}`;
}

export function makeTagRuleId(): string {
  return makeId();
}

export function emptyTodo(): TodoItem {
  return {
    id: '',
    title: '',
    deadline: null,
    importance: 1,
    done: false,
    createdAt: 0,
    tags: [],
    completedAt: null,
    progress: [],
    archived: false,
    archivedAt: null,
    updatedAt: 0
  };
}

export function cloneTodo(src: TodoItem): TodoItem {
  const steps: ProgressStep[] = src.progress.map((p: ProgressStep) => {
    const s: ProgressStep = { id: p.id, title: p.title, done: p.done };
    return s;
  });
  return {
    id: src.id,
    title: src.title,
    deadline: src.deadline,
    importance: src.importance,
    done: src.done,
    createdAt: src.createdAt,
    tags: src.tags.slice(),
    completedAt: src.completedAt,
    progress: steps,
    archived: src.archived,
    archivedAt: src.archivedAt,
    updatedAt: src.updatedAt
  };
}

export function normalizeTodo(w: TodoItemWire): TodoItem {
  const now = Date.now() / 1000 - 978307200;
  const steps: ProgressStep[] = (w.progress ?? []).map((p: ProgressStepWire) => {
    const s: ProgressStep = { id: p.id ?? makeId(), title: p.title ?? '', done: p.done ?? false };
    return s;
  });
  const tags: string[] = [];
  (w.tags ?? []).forEach((t: string) => {
    if (t.length > 0 && tags.indexOf(t) < 0) {
      tags.push(t);
    }
  });
  const out: TodoItem = {
    id: w.id ?? makeId(),
    title: w.title ?? '',
    deadline: repairLegacyApple(w.deadline ?? null),
    importance: w.importance ?? 1,
    done: w.done ?? false,
    createdAt: repairLegacyApple(w.createdAt) ?? now,
    tags: tags,
    completedAt: repairLegacyApple(w.completedAt ?? null),
    progress: steps,
    archived: w.archived ?? false,
    archivedAt: repairLegacyApple(w.archivedAt ?? null),
    updatedAt: repairLegacyApple(w.updatedAt ?? w.createdAt) ?? now
  };
  return out;
}

/** Aligned with macOS qtParseTags: supports "#tag" anywhere inside a token and cleans trailing punctuation. */
export function parseTitleAndTags(raw: string): ParsedTitle {
  const parts: string[] = raw.trim().split(/\s+/);
  const titleParts: string[] = [];
  const tags: string[] = [];
  parts.forEach((part: string) => {
    if (part.length === 0) {
      return;
    }
    const chunks: string[] = part.split('#');
    if (chunks.length === 1) {
      titleParts.push(part);
      return;
    }
    const head: string = chunks[0];
    if (head.length > 0) {
      titleParts.push(head);
    }
    for (let i: number = 1; i < chunks.length; i++) {
      const cleaned: string = chunks[i].replace(/[，。！？,.!?;；:：]+$/, '').trim();
      if (cleaned.length > 0 && tags.indexOf(cleaned) < 0) {
        tags.push(cleaned);
      }
    }
  });
  const result: ParsedTitle = {
    title: titleParts.join(' ').trim(),
    tags: tags
  };
  return result;
}

/** Normalize tag rules to match server clean_tag_rules(). */
export function normalizeTagRules(raw: TagRuleWire[]): TagRule[] {
  const out: TagRule[] = [];
  const seen: string[] = [];
  raw.forEach((item: TagRuleWire) => {
    const tag: string = (item.tag ?? '').trim().replace(/^#+/, '').trim().slice(0, 60);
    const terms: string[] = [];
    (item.terms ?? []).forEach((t: string) => {
      const term: string = t.trim().slice(0, 100);
      if (term.length > 0 && terms.indexOf(term) < 0) {
        terms.push(term);
      }
    });
    const fields: string[] = (item.fields ?? ['title', 'progress']).filter((f: string) => f === 'title' || f === 'progress');
    const key: string = tag.toLowerCase();
    if (tag.length === 0 || terms.length === 0 || fields.length === 0 || seen.indexOf(key) >= 0) {
      return;
    }
    seen.push(key);
    out.push({
      id: (item.id ?? makeTagRuleId()).slice(0, 80),
      tag: tag,
      terms: terms,
      fields: fields
    });
  });
  return out;
}

/** Returns tags that should be auto-added for a task, without modifying the task. */
export function autoTagNames(title: string, progress: ProgressStep[], rules: TagRule[]): string[] {
  const out: string[] = [];
  rules.forEach((rule: TagRule) => {
    let text: string = '';
    if (rule.fields.indexOf('title') >= 0) {
      text += title + '\n';
    }
    if (rule.fields.indexOf('progress') >= 0) {
      progress.forEach((p: ProgressStep) => {
        text += p.title + '\n';
      });
    }
    const lower: string = text.toLowerCase();
    const matched: boolean = rule.terms.some((term: string) => lower.indexOf(term.toLowerCase()) >= 0);
    if (matched && out.indexOf(rule.tag) < 0) {
      out.push(rule.tag);
    }
  });
  return out;
}
