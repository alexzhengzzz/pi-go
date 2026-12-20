import type { CATEGORIES } from './taxonomy.ts';
export const CATEGORY_EN: Record<(typeof CATEGORIES)[number]['key'], { label:string;feedLabel:string;section:string }> = {
 'ai-models':{label:'Multitasking',feedLabel:'Window management',section:'Multitasking'},
 'ai-products':{label:'AI tasks',feedLabel:'AI tasks',section:'AI tasks'},
 industry:{label:'Handoff',feedLabel:'Handoff',section:'Device handoff'},
 opinion:{label:'Design',feedLabel:'Interaction design',section:'Design insights'},
 paper:{label:'Research',feedLabel:'Research',section:'Research and practice'},
 tip:{label:'Practice',feedLabel:'Practice',section:'Research and practice'}
};
export const TAG_EN:Record<string,string>={'交互设计':'Interaction','AI 委托':'AI tasks','跨端接续':'Handoff','交互研究':'Research','其他':'Other','折叠连续性':'Fold continuity','分屏':'Split screen','自由窗口':'Freeform','画中画':'PiP','多屏':'Multiple displays','桌面模式':'Desktop mode','焦点与输入':'Input and focus','转场动画':'Transitions','窗口生命周期':'Window lifecycle','避让与布局':'Insets and layout','刷新与合成':'Composition','开发接口':'APIs','任务卡片':'Task cards','并行执行':'Parallel tasks','主动建议':'Suggestions','插话改意图':'Interruptions','屏幕理解':'Screen context','语音':'Voice','空间交互':'Spatial UI','任务接管':'Takeover','跨应用':'Cross-app','华为':'Huawei','小米':'Xiaomi','荣耀':'Honor','三星':'Samsung','苹果':'Apple','谷歌':'Google'};
export const TOPIC_EN:Record<string,{name:string;definition:string}>={
 google:{name:'Google',definition:'Android and Gemini.'},
 fold:{name:'Continuity',definition:'Folding and moving across displays.'},
 tasks:{name:'Multitasking',definition:'Interactions across apps.'},
 agent:{name:'Delegation',definition:'Initiate, redirect, and take over tasks.'},
 innovation:{name:'New capabilities',definition:'New window interactions and mechanisms.'}
};
export const TOPIC_GROUP_EN:Record<string,{name:string;blurb:string}>={
 company:{name:'Platform',blurb:'Platforms and vendors.'},field:{name:'Focus',blurb:'Window behavior.'},genre:{name:'Type',blurb:'Kinds of evidence.'}
};
export const RELEASE_UNIT_EN={one:'release',many:'releases'};
