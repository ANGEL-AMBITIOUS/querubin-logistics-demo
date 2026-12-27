#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:58671
export NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_fixture_only
export NEXT_TELEMETRY_DISABLED=1
export NEXT_PUBLIC_GOOGLE_AUTH=1
npm run build
node node_modules/next/dist/bin/next start --hostname 127.0.0.1 --port 3279 &
server=$!
trap 'kill "$server" 2>/dev/null || true; wait "$server" || true' EXIT
for _ in {1..40}; do
  kill -0 "$server" || exit 1
  if curl -fsS -o /dev/null http://127.0.0.1:3279/ 2>/dev/null; then
    node tests/portal-ci.mjs
    exit 0
  fi
  sleep 1
done
exit 1
