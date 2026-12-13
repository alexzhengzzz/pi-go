// 配对码与地址校验:从 pages/Index.ets 外移的无状态纯函数。
// 负责 USB/安全地址格式校验与配对 bundle 解码,不持有任何状态。

import { util } from '@kit.ArkTS';

export interface SecurePairingBundle {
  url: string;
  ticket: string;
  ca?: string;
  pin?: string;
  pinPrefix?: string;
  transport?: string;
}

export function validUsb(address: string): boolean {
  const match = /^http:\/\/127\.0\.0\.1:(\d{1,5})$/.exec(address);
  return match !== null && Number(match[1]) >= 1 && Number(match[1]) <= 65535 && String(Number(match[1])) === match[1];
}

export function validSecureHostUrl(url: string, mode: string): boolean {
  const match = /^https:\/\/(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?::(\d{1,5}))?$/.exec(url);
  if (!match || (mode !== 'remote' && !match[5]) ||
    (match[5] && (Number(match[5]) < 1024 || Number(match[5]) > 65535 || String(Number(match[5])) !== match[5]))) {
    return false;
  }
  if (!match.slice(1, 5).every((part: string): boolean => Number(part) <= 255 && String(Number(part)) === part)) return false;
  const first = Number(match[1]);
  const second = Number(match[2]);
  const third = Number(match[3]);
  const lan = first === 10 || (first === 172 && second >= 16 && second <= 31) || (first === 192 && second === 168);
  const tailscale = first === 100 && second >= 64 && second <= 127;
  if (mode === 'lan') return lan;
  if (mode === 'tailscale') return tailscale;
  if (mode !== 'remote') return false;
  return !lan && first > 0 && first < 224 && first !== 127 &&
    !tailscale &&
    !(first === 169 && second === 254) &&
    !(first === 192 && ((second === 0 && (third === 0 || third === 2)) || (second === 88 && third === 99))) &&
    !(first === 198 && (second === 18 || second === 19 || (second === 51 && third === 100))) &&
    !(first === 203 && second === 0 && third === 113);
}

export function normalizeSecureUrl(raw: string, mode: string): string {
  const trimmed = raw.trim().replace(/\/+$/, '');
  if (!trimmed) return '';
  let candidate = trimmed;
  if (!/^https?:\/\//i.test(candidate)) {
    candidate = `https://${candidate}`;
  } else if (/^http:\/\//i.test(candidate)) {
    candidate = `https://${candidate.substring(7)}`;
  }
  if (mode !== 'remote' && /^https:\/\/\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(candidate)) {
    candidate = `${candidate}:${mode === 'tailscale' ? 18983 : 18981}`;
  }
  return candidate;
}

export function pinMatchesPrefix(pin: string, pinPrefix?: string): boolean {
  if (!pinPrefix) return true;
  const normalized = pin.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return normalized.startsWith(pinPrefix);
}

export function validSecureAddress(url: string, ca: string, pin: string, mode: string): boolean {
  if (!validSecureHostUrl(url, mode) ||
    ca.length > 2000 || !/^-----BEGIN CERTIFICATE-----\n[A-Za-z0-9+/=\n]+-----END CERTIFICATE-----\n?$/.test(ca) ||
    !/^[A-Za-z0-9+/]{43}=$/.test(pin)) return false;
  return true;
}

export function decodePairingBundle(value: string, mode: string): SecurePairingBundle {
  const trimmed = value.trim();
  const transport = mode === 'lan' ? undefined : mode;
  const compact = /^pigo:\/\/([lrt])\/([^\/\s]+)\/(\d{6})(?:\/([A-Za-z0-9_-]{16}))?$/.exec(trimmed);
  if (compact) {
    const qrMode = compact[1] === 'r' ? 'remote' : compact[1] === 't' ? 'tailscale' : 'lan';
    const url = `https://${compact[2]}`;
    if (qrMode !== mode || !validSecureHostUrl(url, mode)) throw new Error('invalid_bundle');
    return {
      url: url,
      ticket: compact[3],
      pinPrefix: compact[4],
      transport: transport
    };
  }
  const encoded = trimmed.replace(/\s/g, '');
  if (!/^[a-zA-Z0-9_-]{100,4096}$/.test(encoded)) throw new Error('invalid_bundle');
  const raw = encoded.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(encoded.length / 4) * 4, '=');
  const bytes = new util.Base64Helper().decodeSync(raw);
  const bundle = JSON.parse(new util.TextDecoder('utf-8').decodeWithStream(bytes)) as SecurePairingBundle;
  if (typeof bundle.url !== 'string' || typeof bundle.ca !== 'string' || typeof bundle.pin !== 'string' ||
    bundle.transport !== transport ||
    typeof bundle.ticket !== 'string' || !validSecureAddress(bundle.url, bundle.ca, bundle.pin, mode) ||
    !/^[a-f0-9]{64}$/.test(bundle.ticket)) throw new Error('invalid_bundle');
  return bundle;
}
