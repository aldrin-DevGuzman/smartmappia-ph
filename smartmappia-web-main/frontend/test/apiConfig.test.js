import test from 'node:test';
import assert from 'node:assert';
import { PRODUCTION_API_BASE, resolveApiBase } from '../src/portal/lib/apiConfig.js';

test('production defaults to same-origin API requests', () => {
  assert.strictEqual(PRODUCTION_API_BASE, '');
  assert.strictEqual(resolveApiBase({ dev: false, configured: '' }), '');
});

test('staging may explicitly override the API and trailing slashes are normalized', () => {
  assert.strictEqual(
    resolveApiBase({ dev: false, configured: 'https://api.example.ph/' }),
    'https://api.example.ph'
  );
});

test('development uses the Vite same-origin proxy', () => {
  assert.strictEqual(resolveApiBase({ dev: true, configured: 'https://api.example.ph' }), '');
});

test('Docker single-origin builds use the frontend origin for API requests', () => {
  assert.strictEqual(resolveApiBase({ dev: false, configured: '/' }), '');
});
