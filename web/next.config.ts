import type { NextConfig } from 'next'

if (process.env.VERCEL_ENV === 'production' || process.env.VERCEL_ENV === 'preview' ||
    (process.env.NEXT_PUBLIC_SUPABASE_URL && process.env.NEXT_PUBLIC_SUPABASE_URL !== 'http://127.0.0.1:58671') ||
    (process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY && process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY !== 'sb_publishable_local_fixture_only')) {
  throw new Error('This isolated demo does not accept remote deployments or real service settings.')
}

const config: NextConfig = {
  poweredByHeader: false,
  turbopack: { root: process.cwd() },
  devIndicators: false,
}

export default config
