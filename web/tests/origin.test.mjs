import { test } from 'node:test'
import assert from 'node:assert/strict'
import { apiOrigin } from '../lib/origin.ts'

test('permite solo la API de desarrollo y HTTPS de Supabase', () => {
  const local = 'http://127.0.0.1:58671'
  const synthetic = 'https://abcdefghijklmnopqrst.supabase.co'
  assert.equal(apiOrigin(local), local)
  assert.equal(apiOrigin(synthetic), synthetic)
  for (const value of [
    undefined, '', 'https://example.invalid', synthetic + '/admin',
    synthetic + '@example.invalid', 'http://localhost:80',
    synthetic + '?param=usuario', local + '/rest', synthetic + ':443',
  ]) {
    assert.throws(() => apiOrigin(value))
  }
})
