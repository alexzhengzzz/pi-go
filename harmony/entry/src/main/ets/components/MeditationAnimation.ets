import { drawPond, Koi, oval, ripple } from './PondAnimation';
import type { Point } from './PondAnimation';
import type { SoundPreset } from '../model/Meditation';
import { PRESETS } from '../model/Meditation';

export const SCENES: string[] = PRESETS.map((p: SoundPreset): string => p.name);

interface TouchMark extends Point {
  time: number;
}

// Use the same 1000-unit coordinates as the artwork, regardless of screen size.
export class SceneSwipe {
  private start?: TouchMark;
  private vertical: number = 0;
  private dragging: boolean = false;

  begin(x: number, y: number, now: number): void {
    this.start = Math.hypot(x - 500, y - 500) <= 500 ? { x, y, time: now } : undefined;
    this.vertical = 0;
    this.dragging = false;
  }

  // Return a signed fraction of the circle width. Once a horizontal drag
  // starts, keep it attached to the finger even if the user reverses course.
  move(x: number, y: number, now: number): number {
    if (!this.start) return 0;
    this.vertical = Math.max(this.vertical, Math.abs(y - this.start.y));
    const dx = x - this.start.x;
    if (!this.dragging) {
      if (Math.abs(dx) < Math.max(44, this.vertical * 1.6, (now - this.start.time) * .55)) return 0;
      this.dragging = true;
    }
    return Math.sign(dx) * Math.min(.97, Math.max(0, Math.abs(dx) - 44) / 1000);
  }

  cancel(): void {
    this.start = undefined;
  }

  end(x: number, y: number, now: number): number {
    const start = this.start;
    this.cancel();
    if (!start) return 0;
    const dx = x - start.x;
    const distance = Math.abs(dx);
    const elapsed = now - start.time;
    if (distance < 190 || distance < 1.6 * Math.max(this.vertical, Math.abs(y - start.y))) return 0;
    // A deliberate swipe that has crossed halfway can rest before release.
    // A slow stroke that never started sliding still belongs to the scene.
    const crossed = this.dragging && distance >= 544;
    if (!crossed && (elapsed > 650 || distance < elapsed * .55)) return 0;
    return dx < 0 ? 1 : -1;
  }
}

// Recycle only the far panel after each transition. The incoming canvas and
// its live animation stay mounted as they become the new centre.
export function panelOffset(panel: number, center: number): number {
  return (panel - center + 4) % 3 - 1;
}

class Mote {
  x: number = Math.random() * 1000;
  y: number = Math.random() * 1000;
  homeX: number = this.x;
  homeY: number = this.y;
  vx: number = 0;
  vy: number = 0;
  depth: number = .3 + .7 * Math.random();
  phase: number = Math.random() * Math.PI * 2;
}

function petal(c: CanvasRenderingContext2D, x: number, y: number, size: number, angle: number): void {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  c.scale(size, size * (.36 + .64 * Math.abs(Math.cos(angle * 1.3))));
  c.beginPath();
  c.moveTo(-15, 0);
  c.bezierCurveTo(-5, -10, 13, -14, 15, -3);
  c.lineTo(11, 0);
  c.quadraticCurveTo(19, 5, 7, 8);
  c.quadraticCurveTo(-3, 10, -15, 0);
  c.fillStyle = '#FFA5B6';
  c.fill();
  c.strokeStyle = '#D87088';
  c.lineWidth = 1.1;
  c.stroke();
  c.beginPath();
  c.moveTo(-14, 0);
  c.quadraticCurveTo(0, -6, 11, 0);
  c.quadraticCurveTo(3, 7, -14, 0);
  c.fillStyle = '#FFDBDD';
  c.fill();
  c.restore();
}

function glow(c: CanvasRenderingContext2D, x: number, y: number, size: number): void {
  const r = 34 * size;
  const light = c.createRadialGradient(x, y, 0, x, y, r);
  light.addColorStop(0, '#FFFFAE');
  light.addColorStop(.23, 'rgba(222,255,78,0.46)');
  light.addColorStop(1, 'rgba(179,251,55,0)');
  c.fillStyle = light;
  c.fillRect(x - r, y - r, r * 2, r * 2);
  oval(c, x, y, size * 5, size * 4, 0, '#FFFFDC');
}

function leaf(c: CanvasRenderingContext2D, x: number, y: number, size: number, angle: number, maple: boolean): void {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  c.scale(size, size * (.45 + .55 * Math.abs(Math.cos(angle))));
  c.beginPath();
  if (maple) {
    c.moveTo(-9, 0);
    for (let j = -2; j <= 2; j++) {
      const a = j * .91;
      const length = 19 - 3 * Math.abs(j);
      c.lineTo(length * Math.cos(a), length * Math.sin(a));
      c.lineTo(6 * Math.cos(a + .45), 6 * Math.sin(a + .45));
    }
    c.fillStyle = Math.sin(angle) > 0 ? '#D54D26' : '#F48B36';
  } else {
    c.moveTo(-23, 3);
    c.quadraticCurveTo(-1, -11, 23, 0);
    c.quadraticCurveTo(6, 7, -23, 3);
    c.fillStyle = Math.sin(angle) > 0 ? '#789937' : '#356944';
  }
  c.fill();
  c.restore();
}

function spark(c: CanvasRenderingContext2D, x: number, y: number, size: number): void {
  oval(c, x, y, 6 * size, 9 * size, .2, 'rgba(255,113,24,0.3)');
  oval(c, x, y, 2 * size, 4 * size, .2, '#FFE28D');
}

function moteCount(scene: string): number {
  switch (scene) {
    case '观鱼': return 0;
    case '听雪': return 136;
    case '听雨': return 96;
    case '竹径':
    case '晚寺': return 16;
    case '江上':
    case '观潮': return 64;
    default: return 36;
  }
}

export class MeditationAnimation {
  readonly large: Koi = new Koi(false);
  readonly small: Koi = new Koi(true);
  private readonly scene: string;
  private readonly motes: Mote[] = [];
  private readonly marks: TouchMark[] = [];
  private time: number = 0;
  private finger?: Point;
  private pressedAt: number = 0;
  private followUntil: number = 0;

  constructor(scene: string) {
    this.scene = scene;
    const count = moteCount(scene);
    for (let i = 0; i < count; i++) this.motes.push(new Mote());
  }

  touch(x: number, y: number, down: boolean): void {
    if (Math.hypot(x - 500, y - 500) > 500) {
      this.release();
      return;
    }
    this.finger = { x, y };
    if (down) this.pressedAt = this.time;
    this.followUntil = Infinity;
    const last = this.marks[this.marks.length - 1];
    if (!down && last && (this.time - last.time < .09 || Math.hypot(x - last.x, y - last.y) < 42)) return;
    if (this.marks.length === 8) this.marks.shift();
    this.marks.push({ x, y, time: this.time });
    if (this.falling()) {
      for (const p of this.motes) {
        const dx = p.x - x;
        const dy = p.y - y;
        const force = Math.max(0, 1 - Math.hypot(dx, dy) / 290);
        p.vx = (dx * 2.7 - dy) * force + p.vx * (1 - force);
        p.vy = (dy * 2.7 + dx - 210) * force + p.vy * (1 - force);
      }
    }
  }

  release(cancel: boolean = false): void {
    if (this.followUntil === Infinity) {
      // A brief tap needs time to lure a distant fish. A long press has
      // already brought it close, so let it wander again sooner.
      const linger = this.scene === '观鱼' ? Math.max(1.5, 5 - (this.time - this.pressedAt)) : 1.8;
      this.followUntil = this.time + linger;
    }
    if (cancel) {
      this.finger = undefined;
      this.marks.length = 0;
    }
  }

  private falling(): boolean {
    return this.scene === '落花' || this.scene === '听雪' || this.scene === '竹径' || this.scene === '晚寺';
  }

  step(dt: number): void {
    this.time += dt;
    if (this.time >= this.followUntil) this.finger = undefined;
    while (this.marks.length && this.time - this.marks[0].time > 4) this.marks.shift();
    if (this.scene === '观鱼') {
      this.large.step(dt, this.small, this.finger);
      this.small.step(dt, this.large, this.finger);
      return;
    }
    // Rain, reflections and sparks use cyclic paths evaluated directly at draw time.
    if (!this.falling() && this.scene !== '流萤') return;
    for (const p of this.motes) {
      const phase = this.time * (.55 + p.depth) + p.phase;
      if (this.scene === '流萤') {
        const targetX = this.finger ? this.finger.x + 110 * Math.cos(p.phase * 7) : p.homeX;
        const targetY = this.finger ? this.finger.y + 110 * Math.sin(p.phase * 5) : p.homeY;
        const attraction = this.finger ? .68 : .32;
        const flutter = this.finger ? 42 : 65;
        p.vx += dt * (Math.max(-154, Math.min(154, (targetX - p.x) * attraction)) + flutter * Math.sin(phase) - p.vx);
        p.vy += dt * (Math.max(-154, Math.min(154, (targetY - p.y) * attraction)) + flutter * Math.cos(phase * .73) - p.vy);
        p.x += dt * p.vx;
        p.y += dt * p.vy;
      } else {
        const snow = this.scene === '听雪';
        p.vx *= Math.exp(-dt * 2.2);
        p.vy *= Math.exp(-dt * 2.2);
        p.x += dt * (p.vx + 21 * Math.sin(this.time * .41) + (snow ? 24 : 68) * Math.sin(phase) - 12);
        p.y += dt * (p.vy + p.depth * (snow ? 87 : 62) + 14 * Math.cos(phase));
        p.x = (p.x + 1060) % 1040 - 20;
        p.y = (p.y + 1060) % 1040 - 20;
      }
    }
  }

  private drawFalling(c: CanvasRenderingContext2D, x: number, y: number, size: number, angle: number): void {
    if (this.scene === '落花') petal(c, x, y, size, angle);
    else if (this.scene === '听雪') oval(c, x, y, size * 5, size * 5, 0, '#FFFFFF');
    else leaf(c, x, y, size, angle, this.scene === '晚寺');
  }

  private drawMarks(c: CanvasRenderingContext2D): void {
    for (const mark of this.marks) {
      const age = this.time - mark.time;
      if (this.scene === '观鱼') {
        ripple(c, mark.x, mark.y, age);
      } else if (this.scene === '听雨' || this.scene === '江上' || this.scene === '观潮') {
        c.save();
        c.translate(mark.x, mark.y);
        c.scale(this.scene === '观潮' ? 1.6 : 1, .35);
        ripple(c, 0, 0, age);
        c.restore();
      } else if (age < 2) {
        c.globalAlpha = 1 - age / 2;
        if (this.scene === '流萤') {
          glow(c, mark.x, mark.y, 1.6 + age);
        } else {
          for (let i = 0; i < 7; i++) {
            const a = i * 2.4 + mark.time * 3.7 + age * .65;
            const r = (20 + 84 * age) * (1 + i * .11);
            const x = mark.x + Math.cos(a) * r;
            const y = mark.y + Math.sin(a) * r + age * (52 * age - 86);
            const size = .8 + .35 * Math.sin(i * 4.3 + mark.time);
            if (this.scene === '篝火') spark(c, x, y - 105 * age * age, size);
            else this.drawFalling(c, x, y, size, a + age);
          }
        }
        c.globalAlpha = 1;
      }
    }
  }

  private drawRain(c: CanvasRenderingContext2D, p: Mote): void {
    const y = (p.y + this.time * (720 + 580 * p.depth)) % 1050;
    const x = (p.x - y * .12 + 1050) % 1050;
    c.globalAlpha = .22 + p.depth * .4;
    oval(c, x, y, 1.2, 14 * p.depth, .12, '#E8FBFF');
    if (p.depth < .55) {
      const age = (p.phase + this.time) % 2;
      c.globalAlpha = Math.max(0, .7 - age);
      c.strokeStyle = '#EFFDFF';
      c.lineWidth = 1.5;
      c.beginPath();
      c.ellipse(p.x, 610 + .39 * p.y, 3 + age * 48, 1 + age * 9, 0, 0, 2 * Math.PI);
      c.stroke();
    }
  }

  private drawEmber(c: CanvasRenderingContext2D, p: Mote): void {
    const age = (p.depth * this.time * .42 + p.y / 1000) % 1;
    const x = 500 + (p.x - 500) * (.16 + age * .28) + 27 * Math.sin(p.phase + 8 * age);
    c.globalAlpha = Math.sin(Math.PI * age);
    spark(c, x, 664 - age * (240 + 350 * p.depth), p.depth);
  }

  private drawGlint(c: CanvasRenderingContext2D, p: Mote, phase: number): void {
    const tide = this.scene === '观潮';
    const y = (tide ? 460 : 702) + p.y * (tide ? .32 : .29);
    if (tide && p.x > 660 && y > 510 && y < 700) return;
    const shine = Math.max(0, Math.sin(phase + y * .017));
    c.globalAlpha = shine * .82;
    oval(c, p.x + 17 * Math.cos(phase), y + (tide ? 12 : 4) * Math.sin(phase),
      (tide ? 26 : 16) * shine + 1, 1 + 1.5 * p.depth, -.035, tide ? '#FAFFFE' : '#FFF0B9');
  }

  draw(c: CanvasRenderingContext2D): void {
    if (c.width <= 0 || c.height <= 0) return;
    c.clearRect(0, 0, c.width, c.height);
    c.save();
    c.scale(c.width / 1000, c.height / 1000);
    if (this.scene === '观鱼') drawPond(c, this.time, this.large, this.small);
    for (const p of this.motes) {
      const phase = this.time * (.7 + p.depth) + p.phase;
      c.globalAlpha = p.depth;
      if (this.scene === '流萤') {
        c.globalAlpha = .56 + .42 * Math.sin(phase * 1.6);
        glow(c, p.x, p.y, p.depth * 1.5);
      } else if (this.scene === '听雨') {
        this.drawRain(c, p);
      } else if (this.scene === '篝火') {
        this.drawEmber(c, p);
      } else if (this.scene === '观潮' || this.scene === '江上') {
        this.drawGlint(c, p, phase);
      } else {
        this.drawFalling(c, p.x, p.y, this.scene === '听雪' ? p.depth : .4 + p.depth, phase);
      }
    }
    c.globalAlpha = 1;
    this.drawMarks(c);
    c.restore();
  }
}
