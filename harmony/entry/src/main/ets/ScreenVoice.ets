import { audio } from '@kit.AudioKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { ensureMicrophone, voiceInputSupported } from './VoiceInput';
import { ReplySpeech, replySpeechSupported } from './ReplySpeech';

type VoiceTurn = (text: string, current: () => boolean) => Promise<string>;

@ObservedV2
export class ScreenVoice {
  @Trace state: string = '';
  private revision: number = 0;
  private recorder?: audio.AudioCapturer = undefined;
  private engine?: speechRecognizer.SpeechRecognitionEngine = undefined;
  private readonly speaker: ReplySpeech = new ReplySpeech(true);
  private sessionId: string = '';
  private ready: boolean = false;
  private text: string = '';
  private retry: number = -1;
  private errors: number = 0;
  private buffer: Uint8Array = new Uint8Array(640);
  private used: number = 0;

  async start(context: common.UIAbilityContext, turn: VoiceTurn): Promise<void> {
    if (this.state) return;
    if (!voiceInputSupported() || !replySpeechSupported()) throw new Error('voice_unsupported');
    const revision = ++this.revision;
    const current = (): boolean => this.revision === revision;
    this.state = '正在开启语音';
    this.errors = 0;
    try {
      if (!await ensureMicrophone(context)) throw new Error('microphone_permission');
      if (!current()) return;
      const engine = await speechRecognizer.createEngine({
        language: 'zh-CN', online: 1, extraParams: { 'recognizerMode': 'short' }
      });
      if (!current()) { engine.shutdown(); return; }
      this.engine = engine;
      engine.setListener({
        onStart: (id: string, _message: string): void => {
          if (id === this.sessionId && current()) this.ready = true;
        },
        onEvent: (_id: string, _code: number, _message: string): void => {},
        onResult: (id: string, result: speechRecognizer.SpeechRecognitionResult): void => {
          if (id === this.sessionId && current() && result.result.trim()) this.text = result.result.trim();
        },
        onComplete: (id: string, _message: string): void => {
          if (id === this.sessionId && current()) void this.complete(turn, current);
        },
        onError: (id: string, _code: number, _message: string): void => {
          if (id === this.sessionId && current()) {
            this.errors += 1;
            console.warn(`[PiGoVoice] recognizer error code=${_code} msg=${_message} count=${this.errors}`);
            this.text = '';
            this.sessionId = '';
            this.ready = false;
            if (this.errors > 4) this.stop();
            else this.rearm(current, 600);
          }
        }
      });
      const recorder = await audio.createAudioCapturer({
        streamInfo: { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000, channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW },
        capturerInfo: { source: audio.SourceType.SOURCE_TYPE_VOICE_RECOGNITION, capturerFlags: 0 }
      });
      if (!current()) { await recorder.release(); return; }
      this.recorder = recorder;
      recorder.on('readData', (chunk: ArrayBuffer): void => {
        if (current()) this.feed(new Uint8Array(chunk));
      });
      await recorder.start();
      if (current()) this.listen();
    } catch (error) {
      console.warn(`[PiGoVoice] start failed: ${(error as Error).message ?? error}`);
      if (current()) {
        this.stop();
        throw new Error('voice_start');
      }
    }
  }

  stop(): void {
    console.info(`[PiGoVoice] stop state=${this.state} errors=${this.errors}`);
    this.revision += 1;
    clearTimeout(this.retry);
    this.retry = -1;
    this.state = '';
    this.ready = false;
    this.sessionId = '';
    this.used = 0;
    const engine = this.engine;
    this.engine = undefined;
    try { engine?.shutdown(); } catch {}
    this.speaker.dispose();
    const recorder = this.recorder;
    this.recorder = undefined;
    if (recorder) void recorder.release().catch((): void => {});
  }

  private listen(): void {
    this.sessionId = util.generateRandomUUID();
    this.text = '';
    this.used = 0;
    this.ready = false;
    this.state = '正在听';
    this.engine?.startListening({
      sessionId: this.sessionId,
      audioInfo: { audioType: 'pcm', sampleRate: 16000, soundChannel: 1, sampleBit: 16 },
      extraParams: { 'recognitionMode': 1, 'vadBegin': 9000, 'vadEnd': 650, 'maxAudioDuration': 20000 }
    });
  }

  private feed(input: Uint8Array): void {
    const engine = this.engine;
    if (!this.ready || !this.sessionId || !engine) return;
    for (let offset = 0; offset < input.length && this.ready;) {
      const length = Math.min(input.length - offset, this.buffer.length - this.used);
      this.buffer.set(input.subarray(offset, offset + length), this.used);
      offset += length;
      this.used += length;
      if (this.used === this.buffer.length) {
        this.used = 0;
        try {
          engine.writeAudio(this.sessionId, this.buffer);
        } catch {
          console.warn('[PiGoVoice] writeAudio failed');
          this.ready = false;
          try { engine.finish(this.sessionId); } catch { this.stop(); }
        }
      }
    }
  }

  private rearm(current: () => boolean, delay: number): void {
    this.retry = setTimeout((): void => {
      if (!current()) return;
      try { this.listen(); } catch { this.stop(); }
    }, delay);
  }

  private async complete(turn: VoiceTurn, current: () => boolean): Promise<void> {
    this.sessionId = '';
    this.ready = false;
    this.errors = 0;
    if (!this.text) {
      this.rearm(current, 120);
      return;
    }
    this.state = 'Pi 正在回答';
    let reply = '';
    try { reply = await turn(this.text, current); } catch {}
    if (!current()) return;
    if (!reply) {
      this.rearm(current, 300);
      return;
    }
    this.state = 'Pi 正在说话';
    await this.speaker.play(reply, (): void => {
      if (current()) this.rearm(current, 350);
    });
  }
}
