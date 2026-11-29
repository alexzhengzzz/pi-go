import { image } from '@kit.ImageKit';
import { display } from '@kit.ArkUI';
import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { start, stop, frame, sequence, status, setBackground } from 'libscreen_share.so';
import { util } from '@kit.ArkTS';
import { BridgeFailure } from './model/PiGoTypes';

export type ScreenPublisher = (operation: string, image?: string) => Promise<void>;


@ObservedV2
export class ScreenShare {
  @Trace state: number = -1;
  @Trace sessionKey: string = '';
  @Trace connected: boolean = false;
  @Trace hasFrame: boolean = false;
  onStop?: () => void = undefined;
  onUnavailable?: () => void = undefined;
  private id: number = 0;
  private monitor: number = -1;
  private context?: common.UIAbilityContext = undefined;
  private task: number = -1;
  private publish?: ScreenPublisher = undefined;
  private pending?: Promise<void> = undefined;
  private sentSequence: number = 0;
  private nextUpdate: number = 0;

  private readonly onTaskCancelled = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    if (info.id === this.task) this.stop();
  };

  async start(context: common.UIAbilityContext, key: string, publish: ScreenPublisher): Promise<void> {
    if (this.id) return;
    const screen = display.getDefaultDisplaySync();
    const scale = Math.min(1, 1280 / Math.max(screen.width, screen.height));
    const id = start(Math.floor(screen.width * scale / 2) * 2, Math.floor(screen.height * scale / 2) * 2);
    if (!id) throw new Error('capture_start');
    this.id = id;
    this.context = context;
    this.sessionKey = key;
    this.publish = publish;
    this.state = status(id);
    this.monitor = setInterval((): void => {
      if (this.id !== id) return;
      this.state = status(id);
      if (this.state < 0) this.stop();
      else if (this.state > 0 && this.task >= 0 && !this.pending && Date.now() >= this.nextUpdate) {
        this.nextUpdate = Date.now() + 1500;
        this.pending = this.push(id, publish).finally((): void => {
          if (this.id === id) this.pending = undefined;
        });
      }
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
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_AV_PLAYBACK_AND_RECORD];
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
    console.info(`[PiGoScreen] stop state=${this.state} connected=${this.connected}`);
    const id = this.id;
    this.id = 0;
    clearInterval(this.monitor);
    this.monitor = -1;
    this.state = -1;
    this.connected = false;
    this.hasFrame = false;
    this.sentSequence = 0;
    this.nextUpdate = 0;
    this.sessionKey = '';
    const publish = this.publish;
    const pending = this.pending;
    this.publish = undefined;
    this.pending = undefined;
    if (publish) void (pending ?? Promise.resolve()).then(() => publish('stop')).catch((): void => {});
    stop(id);
    if (this.task >= 0 && this.context) {
      backgroundTaskManager.off('continuousTaskCancel', this.onTaskCancelled);
      void backgroundTaskManager.stopBackgroundRunning(this.context, this.task).catch((): void => {});
    }
    this.task = -1;
    this.context = undefined;
    this.onStop?.();
  }

  private async push(id: number, publish: ScreenPublisher): Promise<void> {
    try {
      if (!this.connected) {
        await publish('start');
        if (this.id !== id) return;
        this.connected = true;
        this.sentSequence = 0;
      }
      const current = sequence(id);
      if (current === this.sentSequence) {
        await publish('keep');
        return;
      }
      if (!current) {
        await publish('clear');
        if (this.id === id) {
          this.sentSequence = 0;
          this.hasFrame = false;
        }
        return;
      }
      const latest = frame(id);
      if (!latest) return;
      const pixels = await image.createPixelMap(latest.pixels, {
        size: { width: latest.width, height: latest.height },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE
      });
      const packer = image.createImagePacker();
      try {
        let bytes = await packer.packToData(pixels, { format: 'image/jpeg', quality: 65, needsPackProperties: false });
        if (bytes.byteLength > 512 * 1024) {
          bytes = await packer.packToData(pixels, { format: 'image/jpeg', quality: 40, needsPackProperties: false });
        }
        if (this.id !== id || !sequence(id) || !bytes.byteLength || bytes.byteLength > 512 * 1024) return;
        await publish('frame', new util.Base64Helper().encodeToStringSync(new Uint8Array(bytes)));
        if (this.id === id) {
          this.sentSequence = latest.sequence;
          this.hasFrame = true;
        }
      } finally {
        await packer.release().catch((): void => {});
        await pixels.release().catch((): void => {});
      }
    } catch (error) {
      if (this.id !== id) return;
      console.warn(`[PiGoScreen] push failed status=${(error as BridgeFailure).status ?? 'unknown'} msg=${(error as Error).message ?? ''}`);
      this.connected = false;
      this.hasFrame = false;
      if (error instanceof BridgeFailure && error.status === 404) {
        this.stop();
        this.onUnavailable?.();
      }
    }
  }
}
