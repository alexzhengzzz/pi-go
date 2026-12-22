import type { image } from '@kit.ImageKit';

const HORIZON = 462;
const FOCAL = 456;
const CAMERA_HEIGHT = 12;
const CRUISE = 9;
const PI = Math.PI;

function clamp(x: number, low: number, high: number): number {
  return Math.max(low, Math.min(x, high));
}

// World distances are in metres. The camera follows the bend, leaving some
// lateral travel visible so steering still feels direct in a narrow viewport.
function channel(z: number): number {
  return 6 * Math.sin(z / 83) + 2.8 * Math.sin(z / 33);
}

export class RiverVoyage {
  time: number = 0;
  distance: number = 0;
  speed: number = 0;
  offset: number = 0;
  turn: number = 0;
  stroke: number = 0;
  held: boolean = false;
  private origin: number = 0;
  private target: number = 0;

  get pan(): number {
    return 7 * Math.sin(this.distance * 0.013) - this.offset * 1.4 - this.turn * 18;
  }

  get bob(): number {
    return Math.sin(this.time * 1.52 + this.distance * 0.21) * 2.3 + Math.cos(this.time * 2.71) * 0.82;
  }

  get power(): number { return this.speed / CRUISE; }

  waterParams(width: number): number[] {
    return [this.time, this.distance, width, this.pan, (this.offset * 5.6 + this.turn * 8) * Math.min(1, width / 405),
      713 + this.bob, this.turn, this.power, this.offset * 0.76 + channel(this.distance + 23)];
  }

  press(x: number): void {
    this.held = true;
    this.origin = x;
    this.target = 0;
  }

  steer(x: number, width: number): void {
    if (!this.held) return;
    const dx = x - this.origin;
    this.target = Math.sign(dx) * clamp((Math.abs(dx) - 4) / Math.max(48, width * 0.26), 0, 1);
  }

  release(): void {
    this.held = false;
    this.target = 0;
  }

  pause(): void {
    this.release();
    this.turn = 0;
    this.speed = 0;
  }

  step(dt: number, drift: boolean = false): void {
    dt = clamp(dt, 0, 0.1);
    this.time += dt;
    this.speed += ((this.held ? CRUISE : (drift ? 1.65 : 0)) - this.speed) * (1 - Math.exp(-dt * (this.held ? 2 : 1.36)));
    if (this.speed < 0.015) this.speed = 0;
    const margin = 1 - Math.max(0, this.offset * Math.sign(this.target)) / 9;
    this.turn += (this.target * clamp(margin * 2, 0, 1) - this.turn) * (1 - Math.exp(-6 * dt));
    const forward = this.speed * dt;
    this.offset = clamp(this.offset + this.turn * forward * 0.51, -9, 9);
    this.distance += forward * (1 - 0.1 * this.turn * this.turn);
    this.stroke = (this.stroke + dt * 2.55 * (this.held ? 1 : this.speed / CRUISE)) % (2 * PI);
  }
}

function line(c: CanvasRenderingContext2D, x: number, y: number, u: number, v: number,
  color: string, width: number): void {
  c.beginPath();
  c.moveTo(x, y);
  c.lineTo(u, v);
  c.strokeStyle = color;
  c.lineWidth = width;
  c.stroke();
}

function oval(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, color: string): void {
  c.fillStyle = color;
  c.beginPath();
  c.ellipse(x, y, w, h, 0, 0, 2 * PI);
  c.fill();
}

// Stable coordinates on the river, independent of frame rate and draw distance.
function noise(index: number): number {
  const a = Math.sin(index * 77.519 + 12.91) * 38217.77;
  return a - Math.floor(a);
}

function bank(c: CanvasRenderingContext2D, assets: image.PixelMap[], side: number, id: number,
  depth: number, width: number, x: number, worldWidth: number, opacity: number): void {
  const scale = FOCAL / depth;
  const left = x * scale;
  if (side * left >= width / 2 + 50) return;
  const w = worldWidth * scale;
  const h = w * ASPECTS[id];
  c.save();
  c.translate(left, HORIZON + scale * CAMERA_HEIGHT);
  c.scale(side, 1);
  c.globalAlpha = opacity;
  c.drawImage(assets[id], 0, -h, w, h);
  c.scale(1, -0.64);
  c.globalAlpha = opacity * 0.27;
  c.drawImage(assets[id], 0, -h, w, h);
  c.restore();
}

export const RIVER_ART: string[] = ['fisher', 'pagoda', 'grove', 'village', 'karst', 'raft', 'foam', 'dusk'];
const ASPECTS: number[] = [1.5, 0.366, 0.333, 0.347, 1];

function shores(c: CanvasRenderingContext2D, assets: image.PixelMap[], v: RiverVoyage, w: number): void {
  const eye = channel(v.distance + 23) + v.offset * 0.76;
  const first = Math.floor(v.distance / 31);
  for (let i = first + 14; i >= first; i--) {
    for (let side = -1; side <= 1; side += 2) {
      const key = i * 2 + (side > 0 ? 1 : 0);
      const z = i * 31 + noise(key) * 21;
      const depth = z - v.distance;
      if (depth < 10 || depth > 403) continue;
      const bend = channel(z) - eye;
      const dist = 16 + 4 * Math.sin(z / 46) + 5 * noise(key + 27);
      const alpha = clamp((403 - depth) / 300, 0, 1) * clamp((depth - 10) / 10, 0, 1);
      const kind = noise(key + 16);
      if (kind > 0.35 && kind < 0.55) continue;
      if (kind < 0.37) {
        bank(c, assets, side, 4, depth, w, bend + side * (dist + 11), 62 + 47 * noise(key + 11), alpha * 0.85);
      } else {
        const id = kind > 0.92 ? 1 : (kind > 0.78 ? 3 : 2);
        const size = (id === 2 ? 17 : 45) * (0.78 + 0.5 * noise(key + 7));
        bank(c, assets, side, id, depth, w, bend + side * dist, size, alpha);
      }
    }
  }
}

// Water contacts follow the bow and stern in screen perspective. The wake
// widens and lengthens as the raft accelerates, then disperses after release.
function wake(c: CanvasRenderingContext2D, v: RiverVoyage): void {
  const speed = v.speed / CRUISE;
  for (let side = -1; side <= 1; side += 2) {
    for (let i = 0; i < 108; i++) {
      const k = (noise(i) + v.distance * 0.039 + v.time * 0.035) % 1;
      const fuzz = noise(i + 40) - 0.5;
      const width = 26 + k * (51 + 106 * speed) + fuzz * (6 + k * 34);
      const x = side * width + v.turn * (22 - 131 * k);
      const y = -53 + 319 * k + noise(i + 10) * 8;
      c.globalAlpha = (0.23 + 0.66 * speed) * Math.min(1, k * 9) * (1 - k) * noise(i + 60);
      oval(c, x, y, 1.5 + noise(i + 13) * (6 + k * 9), 0.3 + noise(i + 4) * 1.2, '#fff1cd');
    }
  }
  c.globalAlpha = 1;
}

function fisherman(c: CanvasRenderingContext2D, figure: image.PixelMap, v: RiverVoyage): void {
  const power = v.speed / CRUISE;
  const push = Math.sin(v.stroke) * power;
  const lift = Math.max(0, -Math.cos(v.stroke)) * power;
  const lean = 0.046 * push + 0.011 * Math.sin(v.time * 1.16);
  const handX = 24 + lean * 111;
  const handY = -110 + 3.7 * push;
  // The pole pivots at the grip. The lower end sweeps aft while immersed,
  // then travels forward clear of the water for the recovery stroke.
  const tipX = 96 + 14 * push + 14 * lift - v.turn * 13;
  const tipY = 5 + 47 * push - 42 * lift;
  const topX = handX - (tipX - handX) * 0.15;
  const topY = handY - (tipY - handY) * 0.15;
  if (lift < 0.22) {
    c.strokeStyle = 'rgba(255,232,183,0.67)';
    for (let i = 0; i < 3; i++) {
      const k = (i / 3 + v.time * 0.73) % 1;
      c.globalAlpha = (1 - k) * (1 - lift / 0.22);
      c.lineWidth = 1.2 - k;
      c.beginPath();
      c.ellipse(tipX, tipY + k * 8, 3 + k * 24, 1 + k * 6, 0, 0, 2 * PI);
      c.stroke();
    }
    c.globalAlpha = 1;
  }
  line(c, topX, topY, tipX, tipY, '#302418', 3);
  line(c, topX - 0.55, topY, tipX - 0.55, tipY, '#c79456', 1);
  for (let i = 1; i < 10; i++) {
    const x = topX + (tipX - topX) * i / 10;
    const y = topY + (tipY - topY) * i / 10;
    line(c, x - 1.3, y + 0.6, x + 1.3, y - 0.6, '#413120', 1.7);
  }
  c.save();
  c.rotate(lean);
  c.drawImage(figure, -41, -142 + 3.7 * push, 94, 144 - 3.7 * push);
  c.restore();
}

function raft(c: CanvasRenderingContext2D, assets: image.PixelMap[], v: RiverVoyage, width: number): void {
  const phase = v.time * 1.52 + v.distance * 0.21;
  const bob = v.bob;
  const x = v.offset * 5.6 + v.turn * 8;
  const size = Math.min(1, width / 405);
  c.save();
  c.translate(x * size, 713 + bob);
  c.scale(size, size);
  wake(c, v);
  // The standing figure reflects below the stern. Each strip samples a
  // different phase to break up the silhouette as ripples pass.
  for (let i = 0; i < 17; i++) {
    const k = i / 17;
    const dx = Math.sin(i * 2.3 + phase) * (4 + 11 * k);
    c.save();
    c.beginPath();
    c.rect(-108, 35 + i * 5, 216, 4.8 - k * 1.6);
    c.clip();
    c.globalAlpha = (1 - k) * 0.58;
    c.translate(dx - v.turn * 24, 38);
    c.scale(1, -0.62);
    c.drawImage(assets[0], -44, -145, 98, 145);
    c.restore();
  }
  c.rotate(0.013 * Math.sin(phase * 0.78) + 0.021 * v.turn);
  c.save();
  c.transform(1, v.turn * 0.13, -v.turn * 0.55, 1, 0, 0);
  oval(c, 0, 28, 74, 14, 'rgba(18,31,27,0.59)');
  // The ends of the bamboos sit a little below the river surface.
  c.save();
  c.beginPath();
  c.rect(-78, -64, 156, 99 + 1.2 * Math.sin(phase));
  c.clip();
  c.drawImage(assets[5], -73, -61, 146, 100);
  c.restore();
  oval(c, -4, 8, 23, 23, 'rgba(20,19,15,0.36)');
  oval(c, -13, 1, 8, 3, 'rgba(10,14,17,0.78)');
  oval(c, 13, -7, 9, 3.4, 'rgba(10,14,17,0.74)');
  for (let i = 0; i < 39; i++) {
    const level = Math.sin(v.time * 2.3 + i);
    oval(c, 142 * noise(i) - 71, 35 + 4 * noise(i + 11) + level, 1.8 + 1.6 * level, 0.56, 'rgba(254,237,200,0.63)');
  }
  c.restore();
  c.save();
  c.transform(1, v.turn * 0.13, -v.turn * 0.5, 1, 0, 0);
  const speed = v.speed / CRUISE;
  c.globalAlpha = 0.31 + speed * 0.38;
  c.drawImage(assets[6], -170, -55 + Math.sin(phase), 340, 320);
  for (let i = 0; i < 2; i++) {
    const age = (i * 0.5 + v.distance * 0.22) % 1;
    c.globalAlpha = Math.sin(age * PI) * 0.55 * speed;
    c.drawImage(assets[6], -170 - 18 * age, -55 + 54 * age, 340 + 36 * age, 320);
  }
  c.restore();
  fisherman(c, assets[0], v);
  c.restore();
}

export function drawRiver(c: CanvasRenderingContext2D, assets: image.PixelMap[], w: number, h: number,
  v: RiverVoyage, water: image.PixelMap): void {
  if (w <= 0 || h <= 0 || assets.length < RIVER_ART.length) return;
  c.clearRect(0, 0, w, h);
  c.save();
  c.translate(w / 2, 0);
  const s = h / 1000;
  c.scale(s, s);
  const width = w / s;
  const pan = v.pan;
  // The chase camera follows the heading more slowly than the pole.
  const zoom = 1 + 0.035 * v.speed / CRUISE;
  const farWidth = Math.max(530, width + 80) * zoom;
  c.save();
  c.translate(pan, 0);
  c.drawImage(assets[7], -farWidth / 2, HORIZON * (1 - zoom), farWidth, 1000 * zoom);
  c.drawImage(water, -width / 2 - pan, HORIZON, width, 1000 - HORIZON);
  shores(c, assets, v, width);
  c.restore();
  raft(c, assets, v, w / s);
  c.restore();
}
