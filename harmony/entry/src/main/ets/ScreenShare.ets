import { image } from '@kit.ImageKit';
import { display } from '@kit.ArkUI';
import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { start, stop, frame, status, setBackground } from 'libscreen_share.so';
import { loadPromptPixelMap } from './PromptImage';
import type { PromptImage } from './PromptImage';

@ObservedV2
export class ScreenShare {
  @Trace state: number = -1;
  @Trace sessionKey: string = '';
  private id: number = 0;
  private monitor: number = -1;
  private context?: common.UIAbilityContext = undefined;
  private task: number = -1;

  private readonly onTaskCancelled = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    if (info.id === this.task) this.stop();
  };

  async start(context: common.UIAbilityContext, key: string): Promise<void> {
    if (this.id) return;
    const screen = display.getDefaultDisplaySync();
    const scale = Math.min(1, 1280 / Math.max(screen.width, screen.height));
    const id = start(Math.floor(screen.width * scale / 2) * 2, Math.floor(screen.height * scale / 2) * 2);
    if (!id) throw new Error('capture_start');
    this.id = id;
    this.context = context;
    this.sessionKey = key;
    this.state = status(id);
    this.monitor = setInterval((): void => {
      if (this.id !== id) return;
      this.state = status(id);
      if (this.state < 0) this.stop();
    }, 350);
    try {
      const agent = await wantAgent.getWantAgent({
        wants: [{ bundleName: context.abilityInfo.bundleName, abilityName: 'EntryAbility' }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      if (this.id !== id) return;
      const request = new backgroundTaskManager.ContinuousTaskRequest();
      request.wantAgent = agent;
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_AUDIO_RECORDING];
      request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_SCREEN_RECORD_NORMAL_NOTIFICATION];
      const notification = await backgroundTaskManager.startBackgroundRunning(context, request);
      const taskId = notification.continuousTaskId;
      if (this.id === id) {
        this.task = taskId ?? -1;
        backgroundTaskManager.on('continuousTaskCancel', this.onTaskCancelled);
      } else if (taskId !== undefined) {
        await backgroundTaskManager.stopBackgroundRunning(context, taskId);
      }
    } catch {
      if (this.id === id) {
        this.stop();
        throw new Error('capture_background');
      }
    }
  }

  setBackground(background: boolean): void {
    if (this.id) setBackground(this.id, background);
  }

  stop(): void {
    if (!this.id) return;
    const id = this.id;
    this.id = 0;
    clearInterval(this.monitor);
    this.monitor = -1;
    this.state = -1;
    this.sessionKey = '';
    stop(id);
    if (this.task >= 0 && this.context) {
      backgroundTaskManager.off('continuousTaskCancel', this.onTaskCancelled);
      void backgroundTaskManager.stopBackgroundRunning(this.context, this.task).catch((): void => {});
    }
    this.task = -1;
    this.context = undefined;
  }

  async image(): Promise<PromptImage | undefined> {
    const id = this.id;
    if (!id) return undefined;
    const latest = frame(id);
    if (!latest) return undefined;
    const pixels = await image.createPixelMap(latest.pixels, {
      size: { width: latest.width, height: latest.height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.OPAQUE
    });
    try {
      const result = await loadPromptPixelMap(pixels);
      if (this.id === id && status(id) === 1) return result;
      await result.preview.release();
      return undefined;
    } finally {
      await pixels.release();
    }
  }
}
