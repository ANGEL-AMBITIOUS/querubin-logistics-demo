import { abrir, leerLlave, nombreCookie, sellar } from './boveda'
import { apiOrigin } from './origin'

// Solo servidor. El navegador nunca recibe tokens ni la dirección de Supabase.
export type Sesion = { a: string, r: string, x: number } // acceso, renovación, vencimiento en segundos
export class Rechazado extends Error {} // Supabase negó la credencial: termina la sesión.
export class Caido extends Error {}     // No se sabe: la sesión se conserva.
export class Limite extends Error {}

export const ahora = () => Math.floor(Date.now() / 1000)
export const destino = () => apiOrigin(process.env.NEXT_PUBLIC_SUPABASE_URL)
export const ipDe = (request: Request) => request.headers.get('x-real-ip') ?? ''

export function publicable() {
  const clave = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY
  if (!clave?.startsWith('sb_publishable_')) throw new Error('Falta la configuración pública.')
  return clave
}

export function galleta(nombre: string, valor: string, segundos: number) {
  return `${nombre}=${valor}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=${segundos}`
}

function galletas(request: Request) {
  return (request.headers.get('cookie') ?? '').split('; ').map(par => {
    const i = par.indexOf('=')
    return [par.slice(0, i), par.slice(i + 1)]
  })
}

export function buscar(request: Request, nombre: string) {
  return galletas(request).find(([n]) => n === nombre)?.[1]
}

// Cada pestaña cerrada sin salir deja su cookie. Node corta la cabecera en 16 KB y Vercel en 32.
export function desalojar(request: Request, propia: string) {
  const otras = galletas(request).map(([n]) => n).filter(n => n.startsWith('__Host-ql-sesion-') && n !== propia)
  return otras.slice(0, Math.max(0, otras.length - 3)).map(n => galleta(n, '', 0))
}

// Otro sitio no puede poner esta cabecera ni falsificar Sec-Fetch-Site.
export function pestana(request: Request) {
  const sitio = request.headers.get('sec-fetch-site')
  return sitio && sitio !== 'same-origin' ? null : leerLlave(request.headers.get('x-ql-pestana'))
}

export async function leerCuerpo(request: Request): Promise<Record<string, unknown> | null> {
  const texto = await request.text()
  try {
    const dato = texto.length <= 4096 && JSON.parse(texto)
    return dato && typeof dato === 'object' ? dato : null
  } catch {
    return null
  }
}

// Supabase cuenta los accesos por IP y desde aquí todos comparten una. Sin este tope, alguien
// probando contraseñas dejaría sin entrar a los demás. Los que van en curso se acotan aparte
// para no castigar a una oficina que entra a la vez.
// shortcut: cuenta por instancia, la regla de límite de Vercel para /sesion cubre varias.
const TOPE = 20, VENTANA = 300
const accesos = new Map<string, { rechazos: number, curso: number, hasta: number }>()
function contar(ip: string) {
  const t = ahora()
  if (accesos.size > 2000) for (const [k, v] of accesos) if (v.hasta <= t && !v.curso) accesos.delete(k)
  let acceso = accesos.get(ip)
  if (!acceso) accesos.set(ip, acceso = { rechazos: 0, curso: 0, hasta: 0 })
  if (acceso.hasta <= t) Object.assign(acceso, { rechazos: 0, hasta: t + VENTANA })
  if (acceso.rechazos >= TOPE || acceso.curso >= TOPE) throw new Limite()
  acceso.curso++
  return acceso
}

export async function abrirSesion(tipo: 'password' | 'pkce' | 'refresh_token', cuerpo: object, ip: string): Promise<Sesion> {
  const acceso = contar(ip)
  const r = await fetch(`${destino()}/auth/v1/token?grant_type=${tipo}`, {
    method: 'POST', headers: { apikey: publicable(), 'content-type': 'application/json' }, body: JSON.stringify(cuerpo),
    cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(8000),
  }).catch(() => null)
  acceso.curso--
  // 409 y 429 son pasajeros. Solo cuenta una credencial negada.
  if (r && [400, 401, 403, 404, 422].includes(r.status)) {
    acceso.rechazos++
    throw new Rechazado()
  }
  const s = r?.ok ? await r.json().catch(() => null) : null
  if (typeof s?.access_token !== 'string' || typeof s.refresh_token !== 'string' || !(s.expires_in > 0)) throw new Caido()
  return { a: s.access_token, r: s.refresh_token, x: ahora() + s.expires_in }
}

// Doce horas sin renovarse cierran la sesión aunque el navegador siga abierto.
const conservar = (nombre: string, sesion: Sesion, llave: Buffer) => galleta(nombre, sellar(sesion, llave, 'sesion'), 12 * 3600)

export function guardar(request: Request, sesion: Sesion, llave: Buffer) {
  const nombre = nombreCookie(llave, 'sesion')
  const r = nada(204)
  for (const g of [...desalojar(request, nombre), conservar(nombre, sesion, llave)]) r.headers.append('set-cookie', g)
  return r
}

// La lectura y el canal de avisos suelen coincidir: comparten una sola renovación.
const renovaciones = new Map<string, Promise<Sesion>>()
function renovar(token: string, ip: string) {
  let turno = renovaciones.get(token)
  if (!turno) {
    turno = abrirSesion('refresh_token', { refresh_token: token }, ip).finally(() => renovaciones.delete(token))
    renovaciones.set(token, turno)
  }
  return turno
}

export async function vigente(request: Request, margen = 60) {
  const llave = pestana(request)
  if (!llave) throw new Rechazado()
  const nombre = nombreCookie(llave, 'sesion')
  const sesion = abrir<Sesion>(buscar(request, nombre), llave, 'sesion')
  if (!sesion) throw new Rechazado()
  if (sesion.x - ahora() > margen) return { sesion, galleta: undefined }
  try {
    const nueva = await renovar(sesion.r, ipDe(request))
    return { sesion: nueva, galleta: conservar(nombre, nueva, llave) }
  } catch (error) {
    if (error instanceof Rechazado || sesion.x <= ahora()) throw error
    return { sesion, galleta: undefined }
  }
}

export function vaciar(request: Request) {
  const llave = pestana(request)
  return llave ? galleta(nombreCookie(llave, 'sesion'), '', 0) : undefined
}

// Sin cuerpo: si el navegador no lo lee, la solicitud queda abierta hasta su tiempo límite.
export const nada = (status: number) => new Response(null, { status })

// Los detalles internos se quedan aquí: el navegador solo recibe el estado. El mensaje de un error
// ajeno puede citar la respuesta de Supabase, así que al registro solo llega su tipo.
export function fallo(error: unknown) {
  if (error instanceof Caido) console.error('portal: Supabase no respondió')
  else if (error instanceof Limite) console.error('portal: tope de accesos por IP')
  else if (!(error instanceof Rechazado)) console.error('portal: ' + (error instanceof Error ? error.name : 'error'))
  return nada(error instanceof Rechazado ? 401 : error instanceof Limite ? 429 : 503)
}

export async function atender(request: Request, accion: (sesion: Sesion) => Promise<Response>, margen?: number) {
  let nueva: string | undefined, r: Response
  try {
    const actual = await vigente(request, margen)
    nueva = actual.galleta
    r = await accion(actual.sesion)
  } catch (error) {
    r = fallo(error)
    if (error instanceof Rechazado) nueva = vaciar(request)
  }
  if (nueva) r.headers.append('set-cookie', nueva)
  return r
}

export function consultar(ruta: string, sesion: Sesion, signal: AbortSignal, cuerpo?: object) {
  return fetch(`${destino()}/rest/v1/${ruta}`, {
    method: cuerpo ? 'POST' : 'GET', body: cuerpo && JSON.stringify(cuerpo),
    headers: { apikey: publicable(), authorization: 'Bearer ' + sesion.a, ...(cuerpo && { 'content-type': 'application/json' }) },
    cache: 'no-store', redirect: 'error', signal,
  })
}
