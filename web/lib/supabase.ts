import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { almacenamiento, retorno } from './sesion'
import { apiOrigin } from './origin'

let client: SupabaseClient | undefined

export function getSupabase(): SupabaseClient {
  if (typeof window === 'undefined') throw new Error('Se requiere el navegador.')
  if (client) return client
  const origin = apiOrigin(process.env.NEXT_PUBLIC_SUPABASE_URL)
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY
  if (!key?.startsWith('sb_publishable_')) {
    throw new Error('Falta la configuración pública.')
  }
  const storageKey = "rh-" + crypto.randomUUID()
  client = createClient(origin, key, {
    auth: {
      flowType: "pkce", detectSessionInUrl: false, persistSession: true,
      autoRefreshToken: true, storageKey, storage: almacenamiento(storageKey, window.sessionStorage),
    },
    global: {
      fetch(input, init) {
        const limit = AbortSignal.timeout(15000)
        const signal = init?.signal ? AbortSignal.any([init.signal, limit]) : limit
        return fetch(input, { ...init, cache: 'no-store', redirect: 'error', signal })
      },
    },
  })
  return client
}

// Se consume antes de montar las vistas privadas. No reenviar la URL ni registrar el código.
let intercambio: Promise<boolean> | undefined
function limpiarVerificadores() {
  for (const key of Object.keys(sessionStorage)) {
    if (key.startsWith("ql-oauth-") && key.endsWith("-code-verifier")) sessionStorage.removeItem(key)
  }
}

// La pestaña solo recuerda si se pidió el mapa. Nunca conserva una URL de retorno.
export function iniciarGoogle(mapa: boolean) {
  sessionStorage.setItem("ql-mapa", mapa ? "1" : "0")
}

export function cancelarGoogle() {
  if (!sessionStorage.getItem("ql-mapa")) return false
  sessionStorage.removeItem("ql-mapa")
  limpiarVerificadores()
  return true
}

export function recibirGoogle() {
  if (intercambio) return intercambio
  const datos = retorno(location.search, location.hash)
  if (datos === null) return Promise.resolve(true)
  const mostrarMapa = sessionStorage.getItem("ql-mapa") === "1"
  sessionStorage.removeItem("ql-mapa")
  window.history.replaceState(window.history.state, "", "/")
  if (!datos || process.env.NEXT_PUBLIC_GOOGLE_AUTH !== "1") {
    limpiarVerificadores()
    return Promise.resolve(false)
  }
  intercambio = getSupabase().auth.exchangeCodeForSession(datos.code,
    datos.flowId ? { flowId: datos.flowId } : undefined).then(r => {
    if (r.error || !r.data.session) return false
    if (mostrarMapa) window.history.replaceState(null, "", "/?vista=control&seccion=libro")
    return true
  }).catch(() => false).finally(limpiarVerificadores)
  return intercambio
}
