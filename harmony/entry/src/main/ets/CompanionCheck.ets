// 电脑条目校验与标签:从 pages/Index.ets 外移的无状态纯函数。

import type { Companion } from './CredentialVault';
import { validSecureAddress, validSecureHostUrl, validUsb } from './PairingCode';

export function validCompanion(record: Companion): boolean {
  return !!record && typeof record.address === 'string' && typeof record.token === 'string' && /^[a-f0-9]{64}$/.test(record.token) &&
    (validUsb(record.address) || (typeof record.ca === 'string' && typeof record.pin === 'string' &&
      validSecureAddress(record.address, record.ca, record.pin, connectionMode(record.address))));
}

export function connectionMode(address: string): string {
  if (validUsb(address)) return 'usb';
  if (validSecureHostUrl(address, 'tailscale')) return 'tailscale';
  return validSecureHostUrl(address, 'remote') ? 'remote' : 'lan';
}

export function connectionLabel(record: Companion): string {
  switch (connectionMode(record.address)) {
    case 'usb': return 'USB';
    case 'tailscale': return 'Tailscale';
    case 'remote': return '公网';
    default: return 'Wi-Fi';
  }
}

// Order a copy of one computer's connections. Never change the saved order
// or transfer an endpoint's authentication material to another address.
export function preferredConnections(records: Companion[], previous: string = ''): Companion[] {
  const rank = (record: Companion): number => {
    const mode = connectionMode(record.address);
    if (mode === 'tailscale') return 0;
    if (record.address === previous) return 1;
    if (mode === 'lan') return 2;
    if (mode === 'remote') return 3;
    return 4;
  };
  return records.slice().sort((a: Companion, b: Companion): number => rank(a) - rank(b));
}
