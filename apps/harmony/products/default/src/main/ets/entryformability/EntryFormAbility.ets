import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CardHelper, TodoStore, TodoSyncService } from 'common';

const DOMAIN: number = 0x2002;
const TAG: string = 'EntryFormAbility';

function dimensionToString(want: Want): string {
  const params: Record<string, Object> | undefined = want.parameters;
  if (params === undefined || params === null) {
    return '2*2';
  }
  const raw: Object | undefined = params[formInfo.FormParam.DIMENSION_KEY];
  if (raw === undefined || raw === null) {
    return '2*2';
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
    default:
      return '2*2';
  }
}

interface CardMessage {
  op?: string;
  id?: string;
}

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const params: Record<string, Object> | undefined = want.parameters;
    let formId: string = '';
    if (params !== undefined && params !== null) {
      const fid: Object | undefined = params[formInfo.FormParam.IDENTITY_KEY];
      if (fid !== undefined && fid !== null) {
        formId = String(fid);
      }
    }
    const dim: string = dimensionToString(want);
    if (formId.length > 0) {
      TodoStore.rememberForm(this.context, formId, dim);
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
        // Card toggles are local edits: upload once so phone/PC stay consistent.
        if (store.getAutoSync() && store.getUsername().trim().length > 0) {
          TodoSyncService.getInstance().syncNow(store, () => {});
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'onFormEvent message not JSON: %{public}s', message);
    }
    CardHelper.refreshAllForms(this.context);
  }

  onRemoveForm(formId: string): void {
    TodoStore.forgetForm(this.context, formId);
  }
}
