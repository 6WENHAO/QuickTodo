import { AbilityConstant, Configuration, ConfigurationConstant, Context, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { resourceManager } from '@kit.LocalizationKit';
import { TodoStore, TodoSyncService } from 'common';

const DOMAIN: number = 0x2001;
const TAG: string = 'EntryAbility';

function routeParams(want: Want): Record<string, Object> | null {
  const p: Record<string, Object> | undefined = want.parameters;
  if (p === undefined || p === null) {
    return null;
  }
  const nested: Object | undefined = p['params'];
  if (typeof nested === 'string') {
    try {
      return JSON.parse(nested as string) as Record<string, Object>;
    } catch (e) {
      return p;
    }
  }
  if (nested !== undefined && nested !== null && typeof nested !== 'string') {
    return nested as Record<string, Object>;
  }
  return p;
}

function decodeShareParam(raw: string): string {
  try {
    return decodeURIComponent(raw.split('+').join(' '));
  } catch (e) {
    return raw;
  }
}

/** Reads quicktodo://import?link=<share page URL> from browser deep links. */
function shareImportLinkFromWant(want: Want): string {
  const rawUri: string = want.uri ?? '';
  let link: string = '';
  if (rawUri.length > 0) {
    const q: number = rawUri.indexOf('?');
    if (q >= 0) {
      const head: string = rawUri.substring(0, q).toLowerCase();
      if (head.startsWith('quicktodo://import')) {
        let query: string = rawUri.substring(q + 1);
        const hash: number = query.indexOf('#');
        if (hash >= 0) {
          query = query.substring(0, hash);
        }
        const pairs: string[] = query.split('&');
        for (let i: number = 0; i < pairs.length; i++) {
          const part: string = pairs[i];
          const eq: number = part.indexOf('=');
          if (eq > 0 && part.substring(0, eq).toLowerCase() === 'link') {
            link = decodeShareParam(part.substring(eq + 1));
            break;
          }
        }
      }
    }
  }
  if (link.length === 0) {
    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined && params !== null) {
      const raw: Object | undefined = params['link'];
      if (typeof raw === 'string') {
        link = raw as string;
      }
    }
  }
  return link.trim();
}

function applyShareImportWant(want: Want): void {
  const link: string = shareImportLinkFromWant(want);
  if (link.length === 0) {
    return;
  }
  AppStorage.setOrCreate('shareImportLink', link);
  const prev: number = (AppStorage.get('shareImportSeq') as number) ?? 0;
  AppStorage.setOrCreate('shareImportSeq', prev + 1);
  hilog.info(DOMAIN, TAG, 'handled share import link');
}

function applyCardRoute(context: Context, want: Want): void {
  const params: Record<string, Object> | null = routeParams(want);
  if (params === null) {
    return;
  }
  const tabRaw: Object | undefined = params['tab'];
  const tagRaw: Object | undefined = params['tag'];
  const taskRaw: Object | undefined = params['taskId'];
  let tab: number = -1;
  if (typeof tabRaw === 'number') {
    tab = tabRaw as number;
  } else if (typeof tabRaw === 'string') {
    const s: string = tabRaw as string;
    if (s === 'todo') tab = 0;
    else if (s === 'tags') tab = 1;
    else if (s === 'done') tab = 2;
    else if (s === 'settings') tab = 3;
  }
  AppStorage.setOrCreate('routerTab', tab);
  AppStorage.setOrCreate('routerTag', typeof tagRaw === 'string' ? tagRaw as string : '');
  AppStorage.setOrCreate('routerTaskId', typeof taskRaw === 'string' ? taskRaw as string : '');
  const prev: number = (AppStorage.get('routerSeq') as number) ?? 0;
  AppStorage.setOrCreate('routerSeq', prev + 1);
  hilog.info(DOMAIN, TAG, 'handled card router');
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate('routerSeq', 0);
    AppStorage.setOrCreate('routerTab', -1);
    AppStorage.setOrCreate('routerTag', '');
    AppStorage.setOrCreate('routerTaskId', '');
    AppStorage.setOrCreate('shareImportSeq', 0);
    AppStorage.setOrCreate('shareImportLink', '');
    TodoStore.getInstance().init(this.context);
    let systemDark: boolean = false;
    try {
      systemDark = this.context.resourceManager.getConfigurationSync().colorMode === resourceManager.ColorMode.DARK;
    } catch (e) {
      systemDark = false;
    }
    AppStorage.setOrCreate('qtSystemDark', systemDark);
    AppStorage.setOrCreate('qtAccent', TodoStore.getInstance().getAccent());
    const mode: number = TodoStore.getInstance().getThemeMode();
    AppStorage.setOrCreate('qtDark', mode === 2 || (mode === 0 && systemDark));
    applyCardRoute(this.context, want);
    applyShareImportWant(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // launchType is singleton: route card taps and quicktodo:// share imports here when the UIAbility already exists.
    applyCardRoute(this.context, want);
    applyShareImportWant(want);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode === undefined) {
      return;
    }
    const dark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('qtSystemDark', dark);
    if (TodoStore.getInstance().getThemeMode() === 0) {
      AppStorage.setOrCreate('qtDark', dark);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Do not force full-screen layout: let the system reserve the status bar safe area,
    // so the Navigation title bar and top content are never covered by the system bar.
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
      }
      // Theme preference (跟随系统/浅色/深色) uses the official application color mode switch.
      try {
        const mode: number = TodoStore.getInstance().getThemeMode();
        this.context.getApplicationContext().setColorMode(
          mode === 1 ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
            : (mode === 2 ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
              : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET));
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'setColorMode skipped');
      }
    });
  }

  onForeground(): void {
    const store: TodoStore = TodoStore.getInstance();
    TodoSyncService.getInstance().startPeriodic(store, (text: string, busy: boolean) => {
      hilog.info(DOMAIN, TAG, '%{public}s %{public}s', text, String(busy));
    });
    if (store.getAutoSync() && store.getUsername().trim().length > 0) {
      TodoSyncService.getInstance().scheduleSync(store, () => {});
    }
  }

  onBackground(): void {
    TodoSyncService.getInstance().stopPeriodic();
  }
}
