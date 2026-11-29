import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { inboxFormData, registerInboxForm, setWidgetFormMode, toggleWidgetTaskDone } from './InboxWidget';

interface CardMessagePayload {
  action?: string;
  taskId?: string;
  mode?: string;
}

export default class InboxFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = want.parameters?.[formInfo.FormParam.IDENTITY_KEY];
    const rawDim = want.parameters?.[formInfo.FormParam.DIMENSION_KEY];
    const dimension = typeof rawDim === 'number' ? rawDim : Number(rawDim) || 3;
    if (typeof id === 'string') {
      registerInboxForm(this.context, id, true, dimension);
      return inboxFormData(this.context, id, dimension);
    }
    return inboxFormData(this.context, undefined, dimension);
  }

  onUpdateForm(id: string): void {
    registerInboxForm(this.context, id, true);
    void formProvider.updateForm(id, inboxFormData(this.context, id)).catch((): void => {});
  }

  onFormEvent(id: string, message: string): void {
    registerInboxForm(this.context, id, true);
    try {
      const payload = JSON.parse(message) as CardMessagePayload;
      if (payload.action === 'toggle_done' && typeof payload.taskId === 'string' && payload.taskId) {
        void toggleWidgetTaskDone(this.context, payload.taskId);
      } else if (payload.action === 'set_mode' && typeof payload.mode === 'string') {
        void setWidgetFormMode(this.context, id, payload.mode);
      }
    } catch { /* Ignore malformed card message payloads. */ }
  }

  onRemoveForm(id: string): void {
    registerInboxForm(this.context, id, false);
  }
}
