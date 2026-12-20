// 试刊参数。上线前用独立标注的交互样本校准。
export const SELECTION = {
  thresholds: { T1: 70, T1_5: 74, T2: 76 } as Record<string, number>,
  classes: {
    engineering: { label: "技术研究", threshold: 70 },
    mixed: { label: "综合科技", threshold: 80 },
  } as Record<string,{label:string;threshold:number}>,
  understandFloor: 55,
  browseFloor: 45,
} as const;
