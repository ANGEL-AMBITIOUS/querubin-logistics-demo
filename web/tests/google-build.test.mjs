import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'

function loadConfig(target, google) {
  return spawnSync(process.execPath, ['--input-type=module', '-e', `import c from './next.config.ts'; process.stdout.write(c.env?.NEXT_PUBLIC_GOOGLE_AUTH ?? process.env.NEXT_PUBLIC_GOOGLE_AUTH ?? '')`], {
    cwd: new URL('../', import.meta.url), encoding: 'utf8',
    env: { VERCEL_ENV: target, NEXT_PUBLIC_GOOGLE_AUTH: google },
  })
}

test('a public build cannot target a preview or production deployment', () => {
  for (const destination of ['production', 'preview']) {
    for (const flag of [undefined, '0', '1']) {
      const result = loadConfig(destination, flag)
      assert.equal(result.status, 1)
      assert.match(result.stderr, /isolated demo/)
    }
  }
})

test('a synthetic local build stays available', () => {
  assert.equal(loadConfig('development', '0').status, 0)
})
