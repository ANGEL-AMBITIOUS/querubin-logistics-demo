import test from 'node:test';
import assert from 'node:assert/strict';
import { apiOrigin } from '../lib/origin.ts';

test('public build refuses hosted backends even for a valid Supabase host', () => {
  assert.throws(() => apiOrigin('https://abcdefghijklmnopqrst.supabase.co'));
  assert.equal(apiOrigin('http://127.0.0.1:58671'), 'http://127.0.0.1:58671');
});
