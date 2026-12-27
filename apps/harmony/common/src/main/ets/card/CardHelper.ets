import { Context } from '@kit.AbilityKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TodoItem } from '../model/TodoModels';
import { TodoStore } from '../store/TodoStore';

/** Flat string fields keep @LocalStorageProp mapping simple and JSON-safe for cards. */
export interface CardFormData {
  dim: string;
  t0: string;
  t1: string;
  t2: string;
  t3: string;
  t4: string;
  t5: string;
  t6: string;
  t7: string;
  t8: string;
  t9: string;
  t10: string;
  t11: string;
  p0: string;
  p1: string;
  p2: string;
  p3: string;
  p4: string;
  p5: string;
  p6: string;
  p7: string;
  p8: string;
  p9: string;
  p10: string;
  p11: string;
}

function sortActive(tasks: TodoItem[]): TodoItem[] {
  const active: TodoItem[] = tasks.filter((t: TodoItem) => !t.archived && !t.done);
  active.sort((a: TodoItem, b: TodoItem) => {
    if (a.importance !== b.importance) {
      return a.importance - b.importance;
    }
    const ad: number = a.deadline ?? Number.MAX_VALUE;
    const bd: number = b.deadline ?? Number.MAX_VALUE;
    if (ad !== bd) {
      return ad - bd;
    }
    return b.updatedAt - a.updatedAt;
  });
  return active;
}

export class CardHelper {
  /** Maps formInfo.FormDimension enum values back to form_config dimension labels. */
  static dimName(dimension: number): string {
    switch (dimension) {
      case 1:
        return '1*2';
      case 2:
        return '2*2';
      case 3:
        return '2*4';
      case 4:
        return '4*4';
      case 6:
        return '1*1';
      case 7:
        return '6*4';
      case 8:
        return '2*3';
      case 9:
        return '3*3';
      default:
        return '';
    }
  }

  static buildFormData(tasks: TodoItem[], dim: string): CardFormData {
    const active: TodoItem[] = sortActive(tasks);
    const data: CardFormData = {
      dim: dim,
      t0: active.length > 0 ? active[0].title : '',
      t1: active.length > 1 ? active[1].title : '',
      t2: active.length > 2 ? active[2].title : '',
      t3: active.length > 3 ? active[3].title : '',
      t4: active.length > 4 ? active[4].title : '',
      t5: active.length > 5 ? active[5].title : '',
      t6: active.length > 6 ? active[6].title : '',
      t7: active.length > 7 ? active[7].title : '',
      t8: active.length > 8 ? active[8].title : '',
      t9: active.length > 9 ? active[9].title : '',
      t10: active.length > 10 ? active[10].title : '',
      t11: active.length > 11 ? active[11].title : '',
      p0: active.length > 0 ? String(active[0].importance) : '',
      p1: active.length > 1 ? String(active[1].importance) : '',
      p2: active.length > 2 ? String(active[2].importance) : '',
      p3: active.length > 3 ? String(active[3].importance) : '',
      p4: active.length > 4 ? String(active[4].importance) : '',
      p5: active.length > 5 ? String(active[5].importance) : '',
      p6: active.length > 6 ? String(active[6].importance) : '',
      p7: active.length > 7 ? String(active[7].importance) : '',
      p8: active.length > 8 ? String(active[8].importance) : '',
      p9: active.length > 9 ? String(active[9].importance) : '',
      p10: active.length > 10 ? String(active[10].importance) : '',
      p11: active.length > 11 ? String(active[11].importance) : ''
    };
    return data;
  }

  static bindingFor(context: Context, formId: string, dimHint?: string): formBindingData.FormBindingData {
    const store: TodoStore = TodoStore.getInstance();
    store.init(context);
    store.reloadFromDisk();
    const dim: string = dimHint ?? TodoStore.formDim(context, formId);
    return formBindingData.createFormBindingData(CardHelper.buildFormData(store.getAllSnapshot(), dim));
  }

  static refreshForm(context: Context, formId: string): void {
    const store: TodoStore = TodoStore.getInstance();
    store.init(context);
    store.reloadFromDisk();
    const cachedDim: string = TodoStore.formDim(context, formId);
    // 旧版本把穿戴 2*3 / 3*3 误记成 2*2，这里按系统真实尺寸自愈一次。
    formProvider.getPublishedRunningFormInfoById(formId).then((info) => {
      const liveDim: string = CardHelper.dimName(info.dimension);
      if (liveDim.length > 0 && liveDim !== cachedDim) {
        TodoStore.rememberForm(context, formId, liveDim);
        const data: formBindingData.FormBindingData = formBindingData.createFormBindingData(
          CardHelper.buildFormData(store.getAllSnapshot(), liveDim));
        formProvider.updateForm(formId, data).catch((err: BusinessError) => {
          hilog.info(0x1002, 'CardHelper', 'updateForm self-heal skip: %{public}d', err.code);
        });
        return;
      }
      const data: formBindingData.FormBindingData = formBindingData.createFormBindingData(
        CardHelper.buildFormData(store.getAllSnapshot(), liveDim.length > 0 ? liveDim : cachedDim));
      formProvider.updateForm(formId, data).catch((err: BusinessError) => {
        hilog.info(0x1002, 'CardHelper', 'updateForm skip: %{public}d', err.code);
      });
    }).catch(() => {
      const data: formBindingData.FormBindingData = formBindingData.createFormBindingData(
        CardHelper.buildFormData(store.getAllSnapshot(), cachedDim));
      formProvider.updateForm(formId, data).catch((err: BusinessError) => {
        hilog.info(0x1002, 'CardHelper', 'updateForm skip %{public}s: %{public}d', formId, err.code);
      });
    });
  }

  static refreshAllForms(context: Context): void {
    const ids: string[] = TodoStore.knownFormIds(context);
    ids.forEach((formId: string) => {
      CardHelper.refreshForm(context, formId);
    });
  }
}
