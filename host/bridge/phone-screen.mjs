import { setTimeout as wait } from 'node:timers/promises';
import { validPromptImage } from './attachments.mjs';

const leaseMs = 10_000;
const maxFrames = 3;

export function createPhoneScreen() {
  let share;
  let expiry;

  function clear() {
    clearTimeout(expiry);
    share = undefined;
  }

  function update({ token, operation, image }) {
    if (typeof token !== 'string' || !/^[a-f0-9-]{36}$/i.test(token) ||
        !['start', 'frame', 'keep', 'clear', 'stop'].includes(operation)) {
      return { status: 400, error: 'invalid_screen_share' };
    }
    if (operation === 'stop') {
      if (share?.token === token) clear();
      return { status: 200 };
    }
    if (operation === 'start') {
      if (share && share.token !== token) return { status: 409, error: 'screen_share_occupied' };
      share ??= { token, frames: [], sequence: 0 };
    }
    if (share?.token !== token) return { status: 409, error: 'screen_share_expired' };
    if (operation === 'frame') {
      if (!validPromptImage(image)) return { status: 400, error: 'invalid_image' };
      share.frames.push({ sequence: ++share.sequence, receivedAt: Date.now(), image });
      if (share.frames.length > maxFrames) share.frames.shift();
    } else if (operation === 'clear') share.frames.length = 0;
    clearTimeout(expiry);
    expiry = setTimeout(clear, leaseMs).unref();
    return { status: 200 };
  }

  async function read(after, signal) {
    const active = share;
    if (!active) return { active: false, frames: [] };
    if (after === undefined) return { active: true, frames: active.frames.slice() };
    const deadline = Date.now() + 8000;
    while (!signal?.aborted && share === active) {
      const frames = active.frames.filter((frame) => frame.sequence > after);
      if (frames.length || Date.now() >= deadline) return { active: true, frames };
      await wait(250, undefined, { signal }).catch(() => {});
    }
    return { active: false, frames: [] };
  }

  return { update, read, clear, active: () => Boolean(share) };
}
