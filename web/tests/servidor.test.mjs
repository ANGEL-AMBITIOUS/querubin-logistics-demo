import test from 'node:test'
import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import { registerHooks } from 'node:module'
import vm from 'node:vm'

// Node no completa la extensión de los imports internos; el compilador del portal sí.
registerHooks({ resolve: (id, ctx, next) => next(/^\.\.?\//.test(id) && !/\.\w+$/.test(id) ? id + '.ts' : id, ctx) })
process.env.NEXT_PUBLIC_SUPABASE_URL = 'http://127.0.0.1:58671'
process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_local_fixture_only'

const { abrir, nombreCookie, sellar } = await import('../lib/boveda.ts')
const avisos = await import('../app/avisos/route.ts')
const google = await import('../app/sesion/google/route.ts')
const { Caido, Limite, Rechazado, abrirSesion, atender, desalojar, pestana, vigente } = await import('../lib/servidor.ts')

const ahora = () => Math.floor(Date.now() / 1000)
let ip = 0

// Solo se sustituye la red: el cifrado, el tope y las decisiones son los reales.
function auth(t, responder) {
  const llamadas = []
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    llamadas.push({ url: String(url), cuerpo: init.body && JSON.parse(init.body), init })
    return responder(llamadas.length)
  })
  return llamadas
}
const nueva = () => Response.json({ access_token: 'acceso-2', refresh_token: 'renovacion-2', expires_in: 3600 })
const negar = estado => () => Response.json({ error_code: 'x', msg: 'DETALLE_PRIVADO' }, { status: estado })

function solicitud(vence, cabeceras = {}, renovacion = 'renovacion-1') {
  const llave = randomBytes(32), nombre = nombreCookie(llave, 'sesion')
  const sello = sellar({ a: 'acceso-1', r: renovacion, x: ahora() + vence }, llave, 'sesion')
  return { llave, nombre, request: new Request('http://127.0.0.1:3279/datos/panel', { headers: {
    cookie: `otra=1; ${nombre}=${sello}`, 'x-ql-pestana': llave.toString('base64url'),
    'sec-fetch-site': 'same-origin', 'x-real-ip': '10.0.0.' + ++ip, ...cabeceras,
  } }) }
}

test('un token vigente se usa sin llamar a Supabase Auth', async t => {
  const llamadas = auth(t, nueva)
  const { sesion, galleta } = await vigente(solicitud(600).request)
  assert.equal(sesion.a, 'acceso-1')
  assert.equal(galleta, undefined)
  assert.equal(llamadas.length, 0)
})

test('un token por vencer se renueva y vuelve cifrado en una cookie que JavaScript no lee', async t => {
  const llamadas = auth(t, nueva)
  const { llave, nombre, request } = solicitud(30)
  const { sesion, galleta } = await vigente(request)
  assert.equal(sesion.a, 'acceso-2')
  assert.match(llamadas[0].url, /\/auth\/v1\/token\?grant_type=refresh_token$/)
  assert.deepEqual(llamadas[0].cuerpo, { refresh_token: 'renovacion-1' })
  const [par, ...atributos] = galleta.split('; ')
  assert.equal(par.slice(0, par.indexOf('=')), nombre)
  assert.equal(abrir(par.slice(par.indexOf('=') + 1), llave, 'sesion').r, 'renovacion-2')
  for (const a of ['HttpOnly', 'Secure', 'SameSite=Lax', 'Path=/']) assert(atributos.includes(a), a)
  assert(!atributos.some(a => a.startsWith('Domain')))
})

test('una renovación rechazada termina la sesión', async t => {
  for (const estado of [400, 401, 403]) {
    auth(t, negar(estado))
    await assert.rejects(vigente(solicitud(-5).request), Rechazado)
    t.mock.restoreAll()
  }
})

test('una falla pasajera de Auth no expulsa a nadie', async t => {
  for (const falla of [negar(409), negar(429), negar(503), () => { throw new TypeError('sin red') }]) {
    auth(t, falla)
    assert.equal((await vigente(solicitud(30).request)).sesion.a, 'acceso-1', 'aún vigente: se sigue usando')
    await assert.rejects(vigente(solicitud(-5).request), Caido)
    t.mock.restoreAll()
  }
})

test('otro sitio, una llave ausente o ajena se rechazan sin tocar Supabase', async t => {
  const llamadas = auth(t, nueva)
  for (const cabeceras of [{ 'sec-fetch-site': 'cross-site' }, { 'sec-fetch-site': 'same-site' }, { 'sec-fetch-site': 'none' },
    { 'x-ql-pestana': '' }, { 'x-ql-pestana': randomBytes(32).toString('base64url') }]) {
    await assert.rejects(vigente(solicitud(-5, cabeceras).request), Rechazado)
  }
  assert.equal(pestana(solicitud(600, { 'sec-fetch-site': 'cross-site' }).request), null)
  assert.equal(llamadas.length, 0)
})

test('probar contraseñas desde una IP no agota el límite que comparten los demás', async t => {
  const llamadas = auth(t, negar(400))
  const intentos = await Promise.allSettled(Array.from({ length: 60 }, () =>
    abrirSesion('password', { email: 'a', password: 'b' }, '203.0.113.7')))
  assert.equal(llamadas.length, 20)
  assert.equal(intentos.filter(i => i.reason instanceof Limite).length, 40)
  t.mock.restoreAll()
  auth(t, nueva)
  assert.equal((await abrirSesion('password', {}, '203.0.113.8')).a, 'acceso-2')
  await assert.rejects(abrirSesion('password', {}, '203.0.113.7'), Limite)
})

test('una oficina completa detrás de una IP entra y renueva a la vez, aunque ya haya errores de dedo', async t => {
  const ip = '203.0.113.20'
  auth(t, negar(400))
  for (let i = 0; i < 19; i++) await assert.rejects(abrirSesion('password', {}, ip), Rechazado)
  t.mock.restoreAll()
  const llamadas = auth(t, async () => { await new Promise(r => setTimeout(r, 20)); return nueva() })
  assert.equal((await Promise.allSettled(Array.from({ length: 20 }, () => abrirSesion('password', {}, ip)))).filter(r => r.status === 'rejected').length, 0)
  // Cada pestaña lee y pide su canal de avisos al mismo tiempo: comparten una sola renovación.
  llamadas.length = 0
  const personas = Array.from({ length: 12 }, (_, i) => solicitud(-5, { 'x-real-ip': ip }, 'persona-' + i).request)
  const r = await Promise.all(personas.flatMap(p => [vigente(p), vigente(p)]))
  assert(r.every(x => x.sesion.a === 'acceso-2' && x.galleta))
  assert.equal(llamadas.length, 12)
})

test('el regreso de Google solo apunta al portal que hizo la solicitud', async () => {
  const pedir = origin => google.POST(new Request('http://127.0.0.1:3279/sesion/google', { method: 'POST',
    headers: { host: '127.0.0.1:3279', origin, 'x-ql-pestana': randomBytes(32).toString('base64url') } }))
  const { url } = await (await pedir('http://127.0.0.1:3279')).json()
  assert.equal(new URL(url).searchParams.get('redirect_to'), 'http://127.0.0.1:3279/')
  for (const ajeno of ['https://ladron.example', 'null', 'http://127.0.0.1:3279.ladron.example']) {
    assert.equal((await pedir(ajeno)).status, 400, ajeno)
  }
})

test('entrar bien no consume intentos', async t => {
  const llamadas = auth(t, nueva)
  for (let i = 0; i < 30; i++) await abrirSesion('password', {}, '203.0.113.9')
  assert.equal(llamadas.length, 30)
})

test('un fallo deja rastro para operar sin escribir el detalle ni la credencial', async t => {
  const rastro = t.mock.method(console, 'error', () => {})
  auth(t, negar(503))
  const r = await atender(solicitud(-5).request, async () => Response.json({}))
  assert.equal(r.status, 503)
  auth(t, nueva)
  await atender(solicitud(600).request, async () => { JSON.parse('acceso-1 no es JSON') })
  const escrito = rastro.mock.calls.map(c => c.arguments.join(' '))
  assert.deepEqual(escrito, ['portal: Supabase no respondió', 'portal: SyntaxError'])
  auth(t, negar(400))
  assert.equal((await atender(solicitud(-5).request, async () => Response.json({}))).status, 401)
  assert.equal(rastro.mock.callCount(), 2, 'una credencial vencida es normal, no una falla')
})

test('las pestañas viejas se desalojan antes de llenar la cabecera de cookies', () => {
  const nombres = Array.from({ length: 5 }, () => nombreCookie(randomBytes(32), 'sesion'))
  const request = new Request('http://127.0.0.1:3279/', { headers: { cookie: ['tema=1', ...nombres.map(n => n + '=x')].join('; ') } })
  // El navegador envía primero las más antiguas (RFC 6265 §5.4).
  const borradas = desalojar(request, nombres[4])
  assert.deepEqual(borradas.map(g => g.split('=')[0]), nombres.slice(0, 1))
  assert(borradas.every(g => g.includes('Max-Age=0')))
})

test('el token de avisos solo se entrega a un Worker, una vez, y no compila como módulo de la página', async t => {
  auth(t, () => Response.json(['emp:E10', 'rh']))
  const alta = await avisos.POST(solicitud(3600).request)
  const cuerpo = await alta.text(), { pase, temas } = JSON.parse(cuerpo)
  assert.deepEqual(temas, ['emp:E10', 'rh'])
  assert(!cuerpo.includes('acceso-1'))
  const cookie = alta.headers.get('set-cookie').split(';')[0]
  const pedir = (destino, extra = {}) => avisos.GET(new Request('http://127.0.0.1:3279/avisos?pase=' + pase, {
    headers: { cookie, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'same-origin', 'sec-fetch-dest': destino, ...extra } }))
  for (const destino of ['empty', 'script', 'document', 'iframe', 'sharedworker', 'serviceworker', 'audioworklet', 'json', 'text']) {
    assert.equal(pedir(destino).status, 403, destino)
  }
  assert.equal(pedir('worker', { 'sec-fetch-site': 'cross-site' }).status, 403)
  // Safari pide así un «import … with { type: "text" }» desde un Worker módulo: entregaría el token como texto.
  assert.equal(pedir('worker', { 'sec-fetch-mode': 'cors' }).status, 403)
  assert.equal(pedir('worker', { cookie: '' }).status, 403)
  const r = pedir('worker'), script = await r.text()
  assert.match(r.headers.get('set-cookie'), /Max-Age=0$/)
  const worker = vm.createContext({ importScripts() {} })
  worker.self = worker
  vm.runInContext(script, worker)
  assert.equal(worker.canal.token, 'acceso-1')
  await assert.rejects(import('data:text/javascript,' + encodeURIComponent(script)), SyntaxError)
})
