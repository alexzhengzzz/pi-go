// 试刊参数。上线前用独立标注的窗口样本校准。
export const SELECTION = {
  thresholds: { T1: 66, T1_5: 72, T2: 76 } as Record<string, number>,
  classes: {
    engineering: { label: "基础组件", threshold: 70 },
    mixed: { label: "综合科技", threshold: 80 },
  } as Record<string,{label:string;threshold:number}>,
  understandFloor: 55,
  browseFloor: 45,
} as const;
