export interface ScreenFrame {
  sequence: number;
  width: number;
  height: number;
  pixels: ArrayBuffer;
}

export function start(width: number, height: number): number;
export function stop(id: number): void;
export function setBackground(id: number, background: boolean): void;
export function status(id: number): number;
export function sequence(id: number): number;
export function frame(id: number): ScreenFrame | undefined;
