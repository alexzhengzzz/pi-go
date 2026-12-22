// Positions are in a 1000-unit square shared by the watercolour and the canvas.
const TAU = 2 * Math.PI;

export interface Point {
  x: number;
  y: number;
}

// The illustration is drawn nose first, with the tail along the positive x axis.
export class Koi {
  x: number;
  y: number;
  angle: number;
  bend: number = 0;
  beat: number = 0;
  private speed: number = 38;
  private goal: Point;
  private wanderTime: number = 0;

  private readonly small: boolean;

  constructor(small: boolean) {
    this.small = small;
    this.x = small ? 340 : 655;
    this.y = small ? 644 : 353;
    this.angle = small ? 1.17 : -1.03;
    this.goal = small ? { x: 246, y: 407 } : { x: 483, y: 692 };
  }

  step(dt: number, other: Koi, finger?: Point): void {
    this.wanderTime -= dt;
    if (this.wanderTime <= 0 || Math.hypot(this.goal.x - this.x, this.goal.y - this.y) < 82) {
      const direction = Math.random() * TAU;
      const radius = 345 * Math.sqrt(Math.random());
      this.goal = { x: 500 + radius * Math.cos(direction), y: 500 + radius * Math.sin(direction) };
      this.wanderTime = 4 + 6 * Math.random();
    }

    const target = finger ?? this.goal;
    let dx = target.x - this.x;
    let dy = target.y - this.y;
    const distance = Math.max(1, Math.hypot(dx, dy));
    dx /= distance;
    dy /= distance;
    // Leave space for the other fish, including when both approach one fingertip.
    const sx = this.x - other.x;
    const sy = this.y - other.y;
    const gap = Math.max(1, Math.hypot(sx, sy));
    const separation = Math.max(0, (215 - gap) / 78);
    dx += sx / gap * separation;
    dy += sy / gap * separation;

    // Start turning before reaching the bank. Slow down on a tight turn so
    // the head leads the body back into open water without a visible bounce.
    const bank = Math.hypot(this.x - 500, this.y - 500);
    const inward = Math.max(0, (bank - 320) / 38);
    dx += (500 - this.x) / 350 * inward;
    dy += (500 - this.y) / 350 * inward;
    const delta = Math.atan2(-dy, -dx) - this.angle;
    const error = Math.atan2(Math.sin(delta), Math.cos(delta));
    const turn = Math.max(-1.15, Math.min(1.15, error * 1.5));
    this.angle += dt * turn;
    this.bend += (turn * -.19 - this.bend) * dt * 3;
    const cruise = (this.small ? 51 : 43) + 11 * Math.sin(this.beat * .28);
    const pace = finger ? Math.min(109, Math.max(12, (distance - 50) * .68)) : cruise;
    this.speed += (pace - this.speed) * dt * 1.8;
    const stride = this.speed * Math.max(.24, Math.cos(error));
    this.beat += dt * (1.05 + .028 * stride + Math.abs(turn));
    this.x -= Math.cos(this.angle) * stride * dt;
    this.y -= Math.sin(this.angle) * stride * dt;
  }
}

export function oval(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number,
  angle: number, color: string): void {
  c.fillStyle = color;
  c.beginPath();
  c.ellipse(x, y, w, h, angle, 0, TAU);
  c.fill();
}

function fin(c: CanvasRenderingContext2D, x: number, y: number, side: number,
  angle: number, size: number, gold: boolean): void {
  c.save();
  c.translate(x, y);
  c.scale(size, side * size);
  c.rotate(angle);
  c.beginPath();
  c.moveTo(0, 0);
  c.bezierCurveTo(1, 7, 10, 14, 18, 13);
  c.quadraticCurveTo(19, 3, 0, 0);
  c.fillStyle = gold ? 'rgba(255,181,99,0.78)' : 'rgba(255,248,215,0.79)';
  c.fill();
  c.strokeStyle = 'rgba(255,254,224,0.6)';
  c.lineWidth = .55;
  for (let i = 0; i < 4; i++) {
    c.beginPath();
    c.moveTo(1, 1);
    c.quadraticCurveTo(6, 3 + i * 2, 17 - 2 * i, 9 + i);
    c.stroke();
  }
  c.restore();
}

function koi(c: CanvasRenderingContext2D, pose: Koi, small: boolean): void {
  const beat = pose.beat;
  const size = small ? 1.51 : 1.91;
  const waist = 2.6 * Math.sin(beat) + 12 * pose.bend;
  const tail = 7 * Math.sin(beat - 1.12) + 53 * pose.bend;
  c.save();
  c.translate(pose.x, pose.y);
  c.rotate(pose.angle);
  c.scale(size, size);
  c.translate(-34, 0);

  // Taper and fork the caudal fin. The tip trails the bend in the body.
  c.save();
  c.translate(73, tail);
  c.rotate(.46 * Math.sin(beat - 1.94) + 2 * pose.bend);
  c.fillStyle = small ? 'rgba(238,125,47,0.83)' : 'rgba(255,248,218,0.88)';
  c.beginPath();
  c.moveTo(-3, -2);
  c.bezierCurveTo(9, -4, 14, -14, 29, -14);
  c.quadraticCurveTo(25, -7, 17, 0);
  c.quadraticCurveTo(26, 4, 30, 13);
  c.bezierCurveTo(16, 14, 8, 5, -3, 2);
  c.fill();
  c.strokeStyle = 'rgba(255,243,197,0.72)';
  c.lineWidth = .7;
  for (let i = -3; i <= 3; i++) {
    c.beginPath();
    c.moveTo(1, i * .46);
    c.quadraticCurveTo(11, i * 1.65, 16 + Math.abs(i) * 4, i * 4);
    c.stroke();
  }
  c.restore();
  for (let side = -1; side <= 1; side += 2) {
    fin(c, 43, waist + side * 5, side, -.32, .57, small);
    fin(c, 19, side * 6, side, .22 * Math.sin(beat * .73), .91, small);
  }

  c.beginPath();
  c.moveTo(0, 0);
  c.bezierCurveTo(1, -8, 14, -12, 27, -11);
  c.bezierCurveTo(49, waist - 10, 59, tail - 2, 74, tail - 2.6);
  c.lineTo(74, tail + 2.6);
  c.bezierCurveTo(59, tail + 2, 49, waist + 10, 27, 11);
  c.bezierCurveTo(14, 12, 1, 8, 0, 0);
  const wash = c.createLinearGradient(0, -11, 0, 11);
  wash.addColorStop(0, small ? '#C05424' : '#DDC5A1');
  wash.addColorStop(.55, small ? '#FFAD42' : '#FFFDE9');
  wash.addColorStop(1, small ? '#EE6325' : '#F2DBBD');
  c.fillStyle = wash;
  c.fill();
  c.save();
  c.clip();
  const mark = small ? '#D4411D' : '#E9502D';
  oval(c, 11, 0, 7, 6.1, -.27, mark);
  oval(c, 15, -2, 4, 5.5, .3, mark);
  oval(c, 30, -5, 10, 9, .26, mark);
  oval(c, 35, 3, 9, 6, .46, '#F07131');
  oval(c, 49, waist + 5, 6, 4, -.32, mark);
  oval(c, 58, (tail + waist) * .5 - 2, 7, 4, tail * .025, '#EC6022');
  oval(c, 32, .7, 14, 1.1, waist * .022, 'rgba(255,246,193,0.47)');
  oval(c, 9, 2, 4, 1.4, .4, 'rgba(255,241,185,0.49)');
  c.restore();
  for (let side = -1; side <= 1; side += 2) {
    oval(c, 9, side * 7.75, 1.56, 1.16, side * .35, '#533622');
    oval(c, 8.6, side * 7.75, .43, .43, 0, '#FFFCE7');
  }
  c.restore();
}

export function ripple(c: CanvasRenderingContext2D, x: number, y: number, age: number): void {
  if (age < 0 || age >= 4) return;
  c.save();
  for (let i = 0; i < 3; i++) {
    const p = (age - i * .41) / 3;
    if (p < 0 || p > 1) continue;
    const radius = 6 + 117 * p;
    c.globalAlpha = (1 - p) * .8;
    c.lineWidth = 2.4 - p;
    c.strokeStyle = '#FFFEDE';
    c.beginPath();
    c.arc(x, y, radius, .6 + p, 5.9 + p);
    c.stroke();
    c.strokeStyle = 'rgba(37,114,98,0.55)';
    c.beginPath();
    c.arc(x, y, radius + 2, 3.1 + p, 7.5 + p);
    c.stroke();
  }
  c.restore();
}

export function drawPond(c: CanvasRenderingContext2D, time: number, large: Koi, small: Koi): void {
  for (let i = 0; i < 2; i++) {
    const pose = i === 1 ? small : large;
    const size = i === 1 ? .8 : 1;
    oval(c, pose.x + 12, pose.y + 23, size * 73, size * 22, pose.angle, 'rgba(26,93,76,0.12)');
    oval(c, pose.x + 12, pose.y + 23, size * 59, size * 16, pose.angle, 'rgba(21,85,76,0.09)');
  }
  koi(c, small, true);
  koi(c, large, false);
  for (let j = 0; j < 16; j++) {
    const shine = Math.max(0, Math.sin(time * .79 + j * 4.1));
    const y = 160 + j * 43;
    c.globalAlpha = shine * .69;
    oval(c, 715 - .72 * y + Math.cos(j * 7) * 62, y + 6 * shine, 2 + 4 * shine, 2, -.4, '#FFFAD6');
  }
  c.globalAlpha = 1;
  ripple(c, 690, 345, (time + 1.6) % 17);
  ripple(c, 297, 627, (time + 9) % 17);
}
