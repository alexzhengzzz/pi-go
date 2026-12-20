export const CATEGORIES = [
 {key:"ai-models",label:"窗口机制",tagColor:"indigo",section:"窗口与显示",guide:"系统窗口、焦点、输入路由、遮挡、合成和转场机制"},
 {key:"ai-products",label:"交互",tagColor:"turquoise",section:"竞品交互",guide:"可观察的分屏、折叠、小窗和外接屏行为"},
 {key:"industry",label:"适配",tagColor:"orange",section:"适配与工具",guide:"API、开发框架、工具和第三方适配"},
 {key:"opinion",label:"设计洞察",tagColor:"purple",section:"设计洞察",guide:"有真实交互案例支撑的设计分析与跨平台比较",commentary:true},
 {key:"paper",label:"研究",tagColor:"violet",section:"研究与实践",guide:"可迁移的人机交互实验和研究"},
 {key:"tip",label:"实践",tagColor:"green",section:"研究与实践",guide:"测量、复盘和实测教程",commentary:true}
] as const;
export const RELEASE: { category:string;tag:string;unit:string;leadCategory?:string } | null = null;
export const PLAIN_TERMS: readonly string[] = ['api','sdk','ui','os','app','wm','pip'];
export const ITEM_TYPES = ['implementation','product_launch','research_paper','tutorial_explainer'] as const;
export const CATEGORY_TAGS = ['机制变更','产品更新','论文研究','工程实践','其他'] as const;
export const TOPIC_TAGS = ['折叠连续性','分屏','自由窗口','画中画','多屏','桌面模式','焦点与输入','转场动画','窗口生命周期','避让与布局','刷新与合成','开发接口','窗口适配'] as const;
const names = {openharmony:'OpenHarmony',google:'Google',apple:'Apple',samsung:'Samsung',huawei:'华为',honor:'荣耀',xiaomi:'小米',oppo:'OPPO',vivo:'vivo',grapheneos:'GrapheneOS',lineageos:'LineageOS'};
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
