import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CardHelper, TodoStore, TodoSyncService } from 'common';

const DOMAIN: number = 0x3002;
const TAG: string = 'WearableFormAbility';

function dimensionToString(want: Want, defaultDim: string): string {
  const params: Record<string, Object> | undefined = want.parameters;
  if (params === undefined || params === null) {
    return defaultDim;
  }
  const raw: Object | undefined = params[formInfo.FormParam.DIMENSION_KEY];
  if (raw === undefined || raw === null) {
    return defaultDim;
  }
  const text: string = String(raw);
  if (text.indexOf('*') >= 0) {
    return text;
  }
  switch (Number(text)) {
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
    // 穿戴专属尺寸（formInfo.FormDimension.DIMENSION_2_3 / DIMENSION_3_3）
    case 8:
      return '2*3';
    case 9:
      return '3*3';
    default:
      return defaultDim;
  }
}

function formNameOf(want: Want): string {
  const params: Record<string, Object> | undefined = want.parameters;
  if (params === undefined || params === null) {
    return '';
  }
  const raw: Object | undefined = params[formInfo.FormParam.NAME_KEY];
  return raw !== undefined && raw !== null ? String(raw) : '';
}

interface CardMessage {
  op?: string;
  id?: string;
}

export default class WearableFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const isCircle: boolean = formNameOf(want) === 'WearableCircleCard';
    const dim: string = dimensionToString(want, isCircle ? '1*1' : '2*2');
    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined && params !== null) {
      const fid: Object | undefined = params[formInfo.FormParam.IDENTITY_KEY];
      if (fid !== undefined && fid !== null) {
        TodoStore.rememberForm(this.context, String(fid), dim);
      }
    }
    const store: TodoStore = TodoStore.getInstance();
    store.init(this.context);
    store.reloadFromDisk();
    return formBindingData.createFormBindingData(CardHelper.buildFormData(store.getAllSnapshot(), dim));
  }

  onUpdateForm(formId: string): void {
    CardHelper.refreshForm(this.context, formId);
  }

  onFormEvent(formId: string, message: string): void {
    try {
      const msg: CardMessage = JSON.parse(message) as CardMessage;
      if (msg.op === 'toggle' && typeof msg.id === 'string' && msg.id.length > 0) {
        const store: TodoStore = TodoStore.getInstance();
        store.init(this.context);
        store.reloadFromDisk();
        store.toggleDone(msg.id);
        store.notifyExternalChange();
        if (store.getAutoSync() && store.getUsername().trim().length > 0) {
          TodoSyncService.getInstance().syncNow(store, () => {});
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'onFormEvent message not JSON');
    }
    CardHelper.refreshAllForms(this.context);
  }

  onRemoveForm(formId: string): void {
    TodoStore.forgetForm(this.context, formId);
  }
}
