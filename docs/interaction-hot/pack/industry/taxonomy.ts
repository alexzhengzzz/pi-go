export const CATEGORIES = [
 {key:"ai-models",label:"多任务",tagColor:"indigo",section:"多窗与任务组织",guide:"分屏、小窗、应用组合和任务收纳"},
 {key:"ai-products",label:"AI 助手",tagColor:"turquoise",section:"AI 任务交互",guide:"理解当前上下文、并行执行、进度、授权与接管"},
 {key:"industry",label:"接续",tagColor:"orange",section:"跨端接续",guide:"任务在手机、穿戴设备、外接屏之间转移"},
 {key:"opinion",label:"设计洞察",tagColor:"purple",section:"设计洞察",guide:"有真实交互案例支撑的设计分析与跨平台比较",commentary:true},
 {key:"paper",label:"研究",tagColor:"violet",section:"研究与实践",guide:"可迁移的人机交互实验和研究"},
 {key:"tip",label:"实践",tagColor:"green",section:"研究与实践",guide:"测量、复盘和实测教程",commentary:true}
] as const;
export const RELEASE: { category:string;tag:string;unit:string;leadCategory?:string } | null = null;
export const PLAIN_TERMS: readonly string[] = ['api','sdk','ui','os','app','wm','pip'];
export const ITEM_TYPES = ['mobile','ai_task','handoff','study'] as const;
export const CATEGORY_TAGS = ['交互设计','AI 委托','跨端接续','交互研究','其他'] as const;
export const TOPIC_TAGS = ['折叠连续性','分屏','自由窗口','画中画','多屏','桌面模式','焦点与输入','转场动画','窗口生命周期','避让与布局','刷新与合成','开发接口','任务卡片','并行执行','主动建议','插话改意图','屏幕理解','语音','空间交互','任务接管','跨应用'] as const;
const names = {openai:'OpenAI',meta:'Meta',anthropic:'Anthropic',openharmony:'OpenHarmony',google:'Google',apple:'Apple',samsung:'Samsung',huawei:'华为',honor:'荣耀',xiaomi:'小米',oppo:'OPPO',vivo:'vivo',grapheneos:'GrapheneOS',lineageos:'LineageOS'};
export const ENTITY_TAGS = Object.values(names);
export const ENTITIES: Record<string,{name:string;displayTag:string|null;aliases:string[];orgNames?:string[];otherNames?:string[];ownerOnly?:true}> =
 Object.fromEntries(Object.entries(names).map(([id,name])=>[id,{name,displayTag:name,aliases:[name]}]));
export const TAG_SYNONYMS:Readonly<Record<string,string>>={PiP:'画中画',pip:'画中画',三星:'Samsung',苹果:'Apple',谷歌:'Google'};
export const TAG_DISPLAY:Readonly<Record<string,string|null>>={Samsung:'三星',Apple:'苹果',Google:'谷歌'};
export const IDENTITY_LEXICON:ReadonlyArray<{id:string;name:string;patterns:RegExp[]}>=[];
export const PUBLISHER_DOMAINS:ReadonlyArray<{entityId:string;domains:readonly string[]}>=[];
export const IDENTITY_CONTEXT_ALIASES:ReadonlyArray<{entityId:string;pattern:RegExp}>=[];
export const GROUPING_PACK = {
 entities:Object.entries(names).map(([id,name])=>({id,pattern:new RegExp(name,'i')})),
 productFamilies:['android','androidx','openharmony','harmonyos','ipados','ios','one ui','coloros','magicos','originos','hyperos'],
 hostSurfaces:[/\b(?:iPadOS|Android|OpenHarmony|HarmonyOS|iOS)\b/i],
 benchmarks:[] as {id:string;pattern:RegExp}[],researchOrgs:[] as string[],rollingUrlPrefixes:[] as string[]
};
