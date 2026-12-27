import { NextResponse, type NextRequest } from 'next/server'
import { apiOrigin } from './lib/origin'

export function proxy(request: NextRequest) {
  const origin = apiOrigin(process.env.NEXT_PUBLIC_SUPABASE_URL)
  const socket = origin.replace(/^http/, "ws")
  const nonce = btoa(crypto.randomUUID())
  const dev = process.env.NODE_ENV === 'development'
  const policy = [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}' 'strict-dynamic'${dev ? " 'unsafe-eval'" : ''}`,
    "style-src 'self' 'unsafe-inline'",
    `connect-src 'self' ${origin} ${socket}${dev ? ' ws://localhost:* ws://127.0.0.1:*' : ''}`,
    "img-src 'self' data:",
    "object-src 'none'",
    "frame-ancestors 'none'",
    "base-uri 'none'",
    "form-action 'self'",
  ].join('; ')
  const headers = new Headers(request.headers)
  headers.set('x-nonce', nonce)
  headers.set('Content-Security-Policy', policy)
  const response = NextResponse.next({ request: { headers } })
  const revision = process.env.VERCEL_GIT_COMMIT_SHA
  if (revision && /^[a-f0-9]{40}$/.test(revision)) {
    response.headers.set('X-QL-Revision', revision.slice(0, 12))
  }
  response.headers.set('Content-Security-Policy', policy)
  response.headers.set('Cache-Control', 'private, no-store')
  response.headers.set('X-Content-Type-Options', 'nosniff')
  response.headers.set('X-Frame-Options', 'DENY')
  response.headers.set('Referrer-Policy', 'no-referrer')
  response.headers.set('Permissions-Policy', 'camera=(), microphone=(), geolocation=()')
  response.headers.set('Strict-Transport-Security', 'max-age=31536000; includeSubDomains')
  return response
}

export const config = { matcher: ['/((?!_next/static|_next/image|favicon.ico).*)'] }
