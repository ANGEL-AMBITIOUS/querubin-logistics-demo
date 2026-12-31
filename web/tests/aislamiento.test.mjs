import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'

// La demostración pública vive aislada: ningún archivo enlaza a un portal desplegado.
test('ningún archivo publicado enlaza a un portal desplegado', () => {
  const raiz = new URL('../../', import.meta.url)
  const archivos = execFileSync('git', ['ls-files', '-z'], { cwd: raiz, encoding: 'utf8' }).split('\0').filter(Boolean)
  const desplegado = /https?:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)*\.vercel\.app/i
  const enlazan = archivos.filter(f => /\.(?:sql|mjs|js|ts|tsx|md|json|sh|py|ya?ml|toml|css|html)$/.test(f))
    .filter(f => desplegado.test(readFileSync(new URL(f, raiz), 'utf8')))
  assert.deepEqual(enlazan, [])
})
