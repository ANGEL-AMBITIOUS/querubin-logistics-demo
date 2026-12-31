import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'

function loadConfig(target, google, env = {}) {
  return spawnSync(process.execPath, ['--input-type=module', '-e', `import c from './next.config.ts'; process.stdout.write(c.env?.NEXT_PUBLIC_GOOGLE_AUTH ?? process.env.NEXT_PUBLIC_GOOGLE_AUTH ?? '')`], {
    cwd: new URL('../', import.meta.url), encoding: 'utf8',
    env: { VERCEL_ENV: target, NEXT_PUBLIC_GOOGLE_AUTH: google, ...env },
  })
}

test('production rejects missing or disabled Google login before publishing', () => {
  for (const flag of [undefined, '0', 'true']) {
    const result = loadConfig('production', flag)
    assert.equal(result.status, 1, `Accepted invalid Google flag: ${flag}`)
    assert.match(result.stderr, /NEXT_PUBLIC_GOOGLE_AUTH/)
  }
})

const production = {
  VERCEL_GIT_COMMIT_SHA: 'a'.repeat(40),
  NEXT_PUBLIC_SUPABASE_URL: 'https://demoproduccionaislad.supabase.co',
  NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_production_fixture',
}
const independent = 'abcdefghijklmnopqrst'
const qa = { QL_QA_PUBLISHABLE_KEY: "sb_publishable_qa_fixture_only", QL_QA_PROJECT_REF: independent, NEXT_PUBLIC_SUPABASE_URL: `https://${independent}.supabase.co` }

test('rejects inherited production, missing and mismatched preview targets before build', () => {
  const live = 'demoproduccionaislad'
  for (const env of [
    {}, { NEXT_PUBLIC_SUPABASE_URL: qa.NEXT_PUBLIC_SUPABASE_URL },
    { ...qa, QL_QA_PROJECT_REF: 'bbbbbbbbbbbbbbbbbbbb' },
    { ...qa, NEXT_PUBLIC_SUPABASE_URL: qa.NEXT_PUBLIC_SUPABASE_URL + '.invalid' },
    { QL_QA_PROJECT_REF: live, NEXT_PUBLIC_SUPABASE_URL: `https://${live}.supabase.co` },
  ]) {
    const result = loadConfig('preview', '1', env)
    assert.notEqual(result.status, 0, 'shared or unapproved target was accepted')
    assert.match(result.stderr, /QL_QA_PROJECT_REF/)
  }
})

test('production and isolated preview expose Google; local builds can opt out', () => {
  assert.equal(loadConfig('production', '1', production).status, 0)
  assert.equal(loadConfig('preview', undefined, qa).stdout, '1')
  assert.equal(loadConfig('preview', '0', qa).stdout, '1')
  assert.equal(loadConfig('development', '0').stdout, '0')
})

test('preview cannot inherit a shared key or publish a privileged credential', () => {
  for (const key of ['', 'not_public', 'sb_publishable_shared_fixture']) {
    const result = loadConfig('preview', '1', {
      ...qa,
      QL_QA_PUBLISHABLE_KEY: key,
      NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_shared_fixture',
    })
    assert.notEqual(result.status, 0)
    assert.match(result.stderr, /QL_QA_PUBLISHABLE_KEY/)
  }
})

test('preview uses only its dedicated public key, not a default from another environment', () => {
  const result = spawnSync(process.execPath, ['--input-type=module', '-e',
    `import config from './next.config.ts'; if(config.env?.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY !== 'sb_publishable_qa_fixture_only') process.exit(1)`],
    { env: {...qa, VERCEL_ENV:'preview',NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY:'sb_publishable_shared_fixture'} })
  assert.equal(result.status,0)
})

test('production rejects missing, shortened and malformed Git revisions', () => {
  for (const sha of [undefined, 'abcdef123456', 'z'.repeat(40)]) {
    const result = loadConfig('production','1', {VERCEL_GIT_COMMIT_SHA: sha})
    assert.notEqual(result.status, 0, 'Untraceable builds must not be promotable')
    assert.match(result.stderr, /VERCEL_GIT_COMMIT_SHA/)
  }
})

test('production refuses QA, local, unset and non-publishable configuration', () => {
  for (const overrides of [
    { NEXT_PUBLIC_SUPABASE_URL: qa.NEXT_PUBLIC_SUPABASE_URL },
    { NEXT_PUBLIC_SUPABASE_URL: 'http://127.0.0.1:58671' },
    { NEXT_PUBLIC_SUPABASE_URL: undefined },
    { NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: undefined },
    { NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: 'not_public' },
    { QL_QA_PROJECT_REF: independent },
    { QL_QA_PUBLISHABLE_KEY: qa.QL_QA_PUBLISHABLE_KEY },
  ]) {
    const result = loadConfig('production', '1', { ...production, ...overrides })
    assert.equal(result.status, 1, 'invalid production destination accepted')
    assert.match(result.stderr, /Production requires the approved Supabase/)
  }
})
