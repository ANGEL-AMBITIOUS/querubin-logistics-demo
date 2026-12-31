import type { NextConfig } from 'next'

if (process.env.VERCEL_ENV === 'production' && process.env.NEXT_PUBLIC_GOOGLE_AUTH !== '1') {
  throw new Error('Production requires NEXT_PUBLIC_GOOGLE_AUTH=1 to keep Google sign-in available.')
}

// Fail before a production artifact can lose its provenance at runtime.
const revision = process.env.VERCEL_GIT_COMMIT_SHA
if (process.env.VERCEL_ENV === 'production' && (!revision || !/^[a-f0-9]{40}$/.test(revision))) {
  throw new Error('Production requires a complete VERCEL_GIT_COMMIT_SHA from Git.')
}

const production = 'demoproduccionaislad'
if (process.env.VERCEL_ENV === 'production') {
  if (process.env.NEXT_PUBLIC_SUPABASE_URL !== `https://${production}.supabase.co` ||
      !/^sb_publishable_[A-Za-z0-9_-]+$/.test(process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ?? '') ||
      process.env.QL_QA_PROJECT_REF || process.env.QL_QA_PUBLISHABLE_KEY) {
    throw new Error('Production requires the approved Supabase project and its public client configuration, without QA overrides.')
  }
}

let previewKey: string | undefined

// Preview inherited the production data URL. Fail before building a client for a live database.
if (process.env.VERCEL_ENV === 'preview') {
  const approved = process.env.QL_QA_PROJECT_REF
  if (!approved || !/^[a-z0-9]{20}$/.test(approved) || approved === production ||
      process.env.NEXT_PUBLIC_SUPABASE_URL !== `https://${approved}.supabase.co`) {
    throw new Error('Preview requires QL_QA_PROJECT_REF and a matching isolated Supabase URL.')
  }
  previewKey = process.env.QL_QA_PUBLISHABLE_KEY
  if (!previewKey || !/^sb_publishable_[A-Za-z0-9_-]+$/.test(previewKey) ||
      previewKey === process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY) {
    throw new Error('Preview requires a dedicated QL_QA_PUBLISHABLE_KEY.')
  }
}

const config: NextConfig = {
  env: {
    ...(process.env.VERCEL_ENV === 'production' ? { QL_BUILD_REVISION: revision } : {}),
    ...(previewKey ? {
      NEXT_PUBLIC_GOOGLE_AUTH: '1',
      NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: previewKey,
    } : {}),
  },
  poweredByHeader: false,
  turbopack: { root: process.cwd() },
  devIndicators: false,
}

export default config
