import { existsSync, readFileSync } from 'node:fs';
import { registerHooks, stripTypeScriptTypes } from 'node:module';

const root = new URL('../harmony/entry/src/main/ets/', import.meta.url).href;

// ArkTS logic modules are TypeScript. Resolve their extensionless imports as
// ArkTS does, and substitute only the system APIs used by these tests.
const systemMocks = new Map([
  ['@kit.ArkTS', `class ArkTextEncoder {
    constructor() { this.encoder = new TextEncoder(); }
    encode(text) { return this.encoder.encode(text); }
    encodeInto(text) { return this.encoder.encode(text); }
  }
  export const util = {
    TextEncoder: ArkTextEncoder, Base64Helper: class {
      encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
    },
    generateRandomUUID: () => globalThis.crypto.randomUUID(),
    TextDecoder: class {
      constructor(encoding) { this.decoder = new TextDecoder(encoding); }
      decodeWithStream(bytes, options) { return this.decoder.decode(bytes, options); }
      static create(encoding, options) {
        const decoder = new TextDecoder(encoding, options);
        return { decodeToString: (bytes, decodeOptions) => decoder.decode(bytes, decodeOptions) };
      }
    }
  };`],
  ['@kit.NetworkKit', `export const http = {
    RequestMethod: { GET: 'GET', POST: 'POST' },
    HttpDataType: { STRING: 'string' },
    createHttp: () => globalThis.pigoTestHttp.createHttp()
  }; export const socket = {};
  export const connection = { createNetConnection: () => globalThis.pigoTestNetwork.createNetConnection() };`],
  ['@kit.CoreFileKit', `export const fileIo = new Proxy({}, {
    get(_target, key) {
      const api = globalThis.pigoTestFiles;
      const member = api[key];
      return typeof member === 'function' ? member.bind(api) : member;
    }
  });
  export const picker = {
    DocumentSaveOptions: class {},
    DocumentViewPicker: class { save(options) { return globalThis.pigoTestSavePicker(options); } }
  };
  export const fileUri = {
    getUriFromPath: (path) => globalThis.pigoTestFileUri ? globalThis.pigoTestFileUri(path) : 'file://com.example.pigo' + path
  };`],
  ['@kit.ArkData', `export const preferences = {};
  export const relationalStore = {
    SecurityLevel: { S3: 'S3' },
    getRdbStore: (context, options) => context.getRdbStore(options)
  };
  const types = {
    TEXT: 'general.text',
    PLAIN_TEXT: 'general.plain-text',
    HYPERLINK: 'general.hyperlink',
    IMAGE: 'general.image',
    MARKDOWN: 'general.markdown',
    OPENHARMONY_PIXEL_MAP: 'openharmony.pixel-map'
  };
  export const uniformTypeDescriptor = {
    UniformDataType: types,
    getTypeDescriptor: (id) => ({
      belongsTo: (type) => id === type ||
        (type === types.TEXT && [types.TEXT, types.PLAIN_TEXT, types.HYPERLINK, types.MARKDOWN].includes(id))
    })
  };
  class UnifiedRecord {
    constructor(type = '', value) { this.type = type; this.value = value; }
    getType() { return this.type; }
    getValue() { return this.value; }
  }
  class PlainText extends UnifiedRecord {
    constructor() { super(types.PLAIN_TEXT); this.textContent = ''; }
  }
  class Hyperlink extends UnifiedRecord {
    constructor() { super(types.HYPERLINK); this.url = ''; }
  }
  class Image extends UnifiedRecord {
    constructor() { super(types.IMAGE); this.imageUri = ''; }
  }
  class UnifiedData {
    constructor(record) { this.records = record ? [record] : []; }
    addRecord(record) { this.records.push(record); }
    getRecords() { return this.records; }
  }
  export const unifiedDataChannel = { UnifiedRecord, PlainText, Hyperlink, Image, UnifiedData };`],
  ['@kit.ArkUI', `export const window = {
    Orientation: { LANDSCAPE: 2 },
    WindowStatusType: {
      UNDEFINED: 0,
      FULL_SCREEN: 1,
      MAXIMIZE: 2,
      MINIMIZE: 3,
      FLOATING: 4,
      SPLIT_SCREEN: 5
    },
    getLastWindow: (context) => globalThis.pigoTestLastWindow(context)
  };`],
  ['@kit.PreviewKit', `export const filePreview = {
    canPreview: (...args) => globalThis.pigoTestPreview.canPreview(...args),
    openPreview: (...args) => globalThis.pigoTestPreview.openPreview(...args)
  };`],
  ['@kit.AbilityKit', `export const common = {};
  export const Want = {};
  export const WantAgent = {};
  export const wantAgent = {};
  export const abilityAccessCtrl = {
    createAtManager: () => ({ requestPermissionsFromUser: async () => ({ authResults: [0, 0] }) })
  };`],
  ['@kit.SensorServiceKit', `export const vibrator = {
    startVibration: async () => {}
  };`],
  ['@kit.CoreSpeechKit', 'export const textToSpeech = {};'],
  ['@kit.AudioKit', 'export const audio = {};'],
  ['@kit.LiveViewKit', 'export const liveViewManager = {};'],
  ['@kit.CalendarKit', `export const calendarManager = {
    getCalendarManager: () => ({
      getCalendar: async () => globalThis.pigoTestCalendar,
      getAllCalendars: async () => globalThis.pigoTestCalendars ?? [globalThis.pigoTestCalendar]
    }),
    EventType: { NORMAL: 0 }
  };`],
  ['@kit.BasicServicesKit', 'export class BusinessError extends Error {} export const pasteboard = {};'],
  ['@kit.FormKit', `export const formBindingData = {};
  export const formProvider = {};
  export const formInfo = { FormParam: { IDENTITY_KEY: 'ohos.extra.param.key.form_identity' } };`],
  ['@kit.ImageKit', `export const image = new Proxy({}, {
    get(_target, key) {
      const api = globalThis.pigoTestImage;
      const member = api[key];
      return typeof member === 'function' ? member.bind(api) : member;
    }
  });`],
  ['@kit.MediaLibraryKit', 'export const photoAccessHelper = {};'],
  ['@kit.CameraKit', 'export const camera = {}; export const cameraPicker = {};'],
  ['@kit.ShareKit', `export const systemShare = {
    SelectionMode: { SINGLE: 0, BATCH: 1 },
    SharePreviewMode: { DEFAULT: 0, DETAIL: 1 },
    SharedData: class {
      constructor(record) { this.records = [record]; }
      addRecord(record) { this.records.push(record); }
      getRecords() { return this.records; }
    },
    ShareController: class {
      constructor(data) { this.data = data; }
      async show(context, options) {
        if (globalThis.pigoTestShareShow) {
          return await globalThis.pigoTestShareShow(this.data, context, options);
        }
      }
    }
  };`],
  ['@kit.CryptoArchitectureKit', `import { createHash } from 'node:crypto';
  export const cryptoFramework = {
    createMd() {
      const hash = createHash('sha256');
      return {
        updateSync: ({ data }) => hash.update(data),
        digestSync: () => ({ data: hash.digest() })
      };
    }
  };`],
  ['@kit.NotificationKit', `export const notificationManager = {
    isNotificationEnabled: async () => true
  };`],
  ['@kit.PushKit', 'export const pushService = {};'],
  ['@kit.UniversalKeystoreKit', 'export const huks = {};'],
]);

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (context.parentURL?.startsWith(root)) {
      if (context.parentURL.endsWith('/model/FeedController.ets') && specifier === '../ChatContent') {
        return {
          url: 'data:text/javascript,' + encodeURIComponent('export const replySpeechText = (text) => text;'),
          shortCircuit: true
        };
      }
      if (systemMocks.has(specifier)) {
        return { url: 'data:text/javascript,' + encodeURIComponent(systemMocks.get(specifier)), shortCircuit: true };
      }
      if (specifier.startsWith('.') && !specifier.endsWith('.ets')) {
        const candidate = new URL(specifier + '.ets', context.parentURL);
        if (existsSync(candidate)) return { url: candidate.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if (url.startsWith(root) && url.endsWith('.ets')) {
      const source = readFileSync(new URL(url), 'utf8')
      .replace(/^@ObservedV2\r?\n/gm, '')
      .replace(/^(\s*)@Trace /gm, '$1');
      return { format: 'module', source: stripTypeScriptTypes(source), shortCircuit: true };
    }
    return nextLoad(url, context);
  },
});
