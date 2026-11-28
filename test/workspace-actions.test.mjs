import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { readWorkspaceActions } from '../host/bridge/workspace-files.mjs';

test('readWorkspaceActions returns empty list when .pi-go/actions.json is absent', () => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-actions-empty-'));
  try {
    assert.deepEqual(readWorkspaceActions(dir), { actions: [] });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('readWorkspaceActions parses and sanitizes valid workspace actions', () => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-actions-valid-'));
  try {
    mkdirSync(join(dir, '.pi-go'), { recursive: true });
    writeFileSync(join(dir, '.pi-go', 'actions.json'), JSON.stringify({
      actions: [
        { id: 'exec', label: ' 回领导口径 ', mode: 'fill', prompt: '先结论后方案：\n' },
        { label: '排期风险', mode: 'send', prompt: '检查本周排期风险' },
        { label: '', prompt: 'ignored' },
        { label: 'invalid-mode', mode: 'other', prompt: 'defaults to fill' }
      ]
    }));
    assert.deepEqual(readWorkspaceActions(dir), {
      actions: [
        { id: 'exec', label: '回领导口径', mode: 'fill', prompt: '先结论后方案：\n' },
        { id: 'action-2', label: '排期风险', mode: 'send', prompt: '检查本周排期风险' },
        { id: 'action-3', label: 'invalid-mode', mode: 'fill', prompt: 'defaults to fill' }
      ]
    });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('readWorkspaceActions returns empty list on malformed JSON', () => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-actions-bad-'));
  try {
    mkdirSync(join(dir, '.pi-go'), { recursive: true });
    writeFileSync(join(dir, '.pi-go', 'actions.json'), '{not-json');
    assert.deepEqual(readWorkspaceActions(dir), { actions: [] });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
