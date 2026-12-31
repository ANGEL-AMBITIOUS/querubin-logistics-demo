import test from 'node:test'
import assert from 'node:assert/strict'
import { dentro, entrar, pedir, retorno, salir } from '../lib/portal.ts'

// Cada pestaña tiene su propio almacenamiento. La red se sustituye; la lógica es la real.
function pestaña(t, responder) {
  const datos = new Map(), solicitudes = []
  globalThis.sessionStorage = {
    getItem: k => datos.get(k) ?? null, setItem: (k, v) => datos.set(k, String(v)), removeItem: k => datos.delete(k),
  }
  globalThis.window = new EventTarget()
  t.mock.method(globalThis, 'fetch', async (ruta, init) => {
    solicitudes.push({ ruta, ...init })
    return responder(ruta, init)
  })
  return { datos, solicitudes }
}
const ok = () => new Response(null, { status: 204 })
const signal = new AbortController().signal

test('la llave nace al entrar, viaja solo en la cabecera y desaparece al salir', async t => {
  const { datos, solicitudes } = pestaña(t, ok)
  assert.equal(dentro(), false)
  assert.equal(await entrar('a@example.invalid', 'secreta'), true)
  assert.equal(dentro(), true)
  const [llave] = datos.values()
  assert.match(llave, /^[\w-]{43}$/)
  assert.equal(solicitudes[0].headers['x-ql-pestana'], llave)
  assert(!solicitudes[0].ruta.includes(llave) && !solicitudes[0].body.includes(llave))
  salir()
  assert.equal(datos.size, 0, 'sin red, esta pestaña ya no puede abrir la cookie')
  assert.equal(solicitudes[1].method, 'DELETE')
  assert.equal(solicitudes[1].headers['x-ql-pestana'], llave)
  assert.equal(solicitudes[1].keepalive, true)
})

test('cada ingreso estrena llave y uno fallido no deja ninguna', async t => {
  const { datos } = pestaña(t, ok)
  await entrar('a', 'b')
  const [primera] = datos.values()
  await entrar('a', 'b')
  assert.notEqual([...datos.values()][0], primera)
  for (const falla of [() => new Response(null, { status: 401 }), () => { throw new TypeError('sin red') }]) {
    const { datos } = pestaña(t, falla)
    assert.equal(await entrar('a', 'b'), false)
    assert.equal(datos.size, 0)
  }
})

test('sin sesión en el servidor la pestaña vuelve al acceso', async t => {
  const { datos } = pestaña(t, ruta => ruta === '/sesion' ? ok() : Response.json(null, { status: 401 }))
  await entrar('a', 'b')
  let avisos = 0
  window.addEventListener('ql-salida', () => avisos++)
  assert.equal((await pedir('panel', signal)).status, 401)
  assert.equal(avisos, 1)
  assert.equal(datos.size, 0)
})

test('un 401 atrasado de la sesión anterior no expulsa a quien acaba de entrar', async t => {
  let soltar
  const espera = new Promise(r => { soltar = r })
  const { datos } = pestaña(t, async ruta => ruta === '/sesion' ? ok() : (await espera, Response.json(null, { status: 401 })))
  await entrar('a', 'b')
  let avisos = 0
  window.addEventListener('ql-salida', () => avisos++)
  const atrasada = pedir('panel', signal)
  await entrar('otra', 'persona')
  soltar()
  await atrasada
  assert.equal(avisos, 0)
  assert.equal(datos.size, 1)
})

test('una falla de red es un estado 0, nunca un resultado vacío', async t => {
  pestaña(t, () => { throw new TypeError('sin red') })
  const r = await pedir('panel', signal)
  assert.equal(r.status, 0)
  assert.equal(r.data, null)
  assert(r.error)
})

test('OAuth acepta un único código y descarta enlaces ambiguos o implícitos', () => {
  assert.equal(retorno('?code=abc', ''), 'abc')
  assert.equal(retorno('?vista=personal', ''), null)
  for (const [q, h] of [['?code=a&code=b', ''], ['?error=denegado', ''], ['', '#access_token=test'], ['?code=', ''], ['?code=' + 'a'.repeat(1025), '']]) {
    assert.equal(retorno(q, h), false)
  }
})
