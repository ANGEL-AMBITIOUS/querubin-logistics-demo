// Lado del navegador. Habla solo con el portal: no conoce tokens, claves ni la dirección de Supabase.
// La llave vive en esta pestaña. Sin ella, la cookie cifrada de la sesión no se puede abrir.
const LLAVE = "ql-llave", VIAJE = "ql-mapa"

function estrenar() {
  const bytes = crypto.getRandomValues(new Uint8Array(32))
  sessionStorage.setItem(LLAVE, btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace("=", ""))
}

function llamar(ruta: string, method: string, cuerpo?: object, opciones?: RequestInit) {
  return fetch(ruta, {
    ...opciones, method, cache: "no-store", redirect: "error", body: cuerpo && JSON.stringify(cuerpo),
    headers: { "x-ql-pestana": sessionStorage.getItem(LLAVE) ?? "", ...(cuerpo && { "content-type": "application/json" }) },
  })
}

export function dentro() {
  return sessionStorage.getItem(LLAVE) !== null && sessionStorage.getItem(VIAJE) === null
}

export async function entrar(correo: string, clave: string) {
  estrenar()
  const ok = await llamar("/sesion", "POST", { correo, clave }, { signal: AbortSignal.timeout(15000) }).then(r => r.ok, () => false)
  if (!ok) sessionStorage.removeItem(LLAVE)
  return ok
}

// Retirar la llave cierra la sesión en este equipo aunque no haya red. El aviso al servidor la revoca.
export function salir() {
  llamar("/sesion", "DELETE", undefined, { keepalive: true }).catch(() => {})
  sessionStorage.removeItem(LLAVE)
}

export type Falla = { code: string, details: string | null, message: string }
type Respuesta<T> = { data: T, error: null, status: number } | { data: null, error: Falla, status: number }

export async function pedir<T>(nombre: string, signal: AbortSignal, cuerpo?: object): Promise<Respuesta<T>> {
  const llave = sessionStorage.getItem(LLAVE)
  const falla: Falla = { code: "", details: null, message: "" }
  try {
    const r = await llamar("/datos/" + nombre, cuerpo ? "POST" : "GET", cuerpo, { signal })
    // Una respuesta atrasada de la sesión anterior no expulsa a quien acaba de entrar.
    if (r.status === 401 && llave === sessionStorage.getItem(LLAVE)) {
      sessionStorage.removeItem(LLAVE)
      window.dispatchEvent(new Event("ql-salida"))
    }
    if (r.ok) return { data: await r.json(), error: null, status: r.status }
    return { data: null, error: await r.json().catch(() => falla), status: r.status }
  } catch {
    return { data: null, error: falla, status: 0 }
  }
}

export async function abrirAvisos(signal: AbortSignal): Promise<{ pase: string, temas: string[] } | null> {
  const r = await llamar("/avisos", "POST", undefined, { signal })
  return r.ok ? r.json() : null
}

// La pestaña solo recuerda si se pidió el mapa. Nunca conserva una URL de retorno.
export async function iniciarGoogle(mapa: boolean) {
  estrenar()
  sessionStorage.setItem(VIAJE, mapa ? "1" : "0")
  const r = await llamar("/sesion/google", "POST", undefined, { signal: AbortSignal.timeout(15000) })
  if (!r.ok) throw new Error("Google no disponible")
  window.location.assign((await r.json()).url)
}

export function cancelarGoogle() {
  if (sessionStorage.getItem(VIAJE) === null) return false
  sessionStorage.removeItem(VIAJE)
  sessionStorage.removeItem(LLAVE)
  return true
}

export function retorno(query: string, hash: string) {
  const p = new URLSearchParams(query)
  if (p.has("error") || /(?:^#|&)(?:access_token|refresh_token|error)=/.test(hash)) return false
  if (!p.has("code")) return null
  const codigo = p.get("code")
  return p.getAll("code").length === 1 && codigo && codigo.length <= 1024 ? codigo : false
}

// Se consume antes de montar las vistas privadas. El código solo sirve junto con el verificador,
// que está en una cookie que esta página no puede leer.
let intercambio: Promise<boolean> | undefined
export function recibirGoogle() {
  if (intercambio) return intercambio
  sessionStorage.removeItem("ql-session-v1") // Tokens que guardaba la versión anterior.
  const codigo = retorno(location.search, location.hash)
  if (codigo === null) return Promise.resolve(true)
  const mapa = sessionStorage.getItem(VIAJE) === "1"
  window.history.replaceState(window.history.state, "", "/")
  if (!codigo || process.env.NEXT_PUBLIC_GOOGLE_AUTH !== "1") {
    cancelarGoogle()
    return Promise.resolve(false)
  }
  intercambio = llamar("/sesion/google", "PUT", { codigo }, { signal: AbortSignal.timeout(15000) }).then(r => r.ok, () => false).then(ok => {
    if (!ok) cancelarGoogle()
    else {
      sessionStorage.removeItem(VIAJE)
      if (mapa) window.history.replaceState(null, "", "/?vista=control&seccion=libro")
    }
    return ok
  })
  return intercambio
}
