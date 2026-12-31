import test from 'node:test'
import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import { abrir, leerLlave, nombreCookie, sellar } from '../lib/boveda.ts'

const llave = () => randomBytes(32)
const sesion = { a: 'acceso-sintetico', r: 'renovacion-sintetica', x: 1 }

test('ni la cookie sola ni otra llave abren la sesión', () => {
  const mia = llave(), sello = sellar(sesion, mia, 'sesion')
  assert.deepEqual(abrir(sello, mia, 'sesion'), sesion)
  assert.equal(abrir(sello, llave(), 'sesion'), null)
  assert.equal(abrir(undefined, mia, 'sesion'), null)
  assert.doesNotMatch(Buffer.from(sello, 'base64url').toString('latin1'), /sintetic/)
})

test('un solo bit alterado invalida la cookie', () => {
  const mia = llave(), datos = Buffer.from(sellar(sesion, mia, 'sesion'), 'base64url')
  for (const i of [0, 12, 28, datos.length - 1]) {
    const otra = Buffer.from(datos)
    otra[i] ^= 1
    assert.equal(abrir(otra.toString('base64url'), mia, 'sesion'), null)
  }
})

test('un sello de Google o de avisos no sirve como sesión', () => {
  const mia = llave()
  for (const uso of ['google', 'avisos']) {
    assert.equal(abrir(sellar(sesion, mia, uso), mia, 'sesion'), null)
    assert.notEqual(nombreCookie(mia, uso), nombreCookie(mia, 'sesion'))
  }
})

test('el nombre de la cookie no revela la llave y exige el prefijo __Host-', () => {
  const mia = llave(), nombre = nombreCookie(mia, 'sesion')
  assert.match(nombre, /^__Host-ql-sesion-[0-9a-f]{16}$/)
  assert(!nombre.includes(mia.toString('hex').slice(0, 16)))
  assert.notEqual(nombre, nombreCookie(llave(), 'sesion'))
})

test('solo se aceptan llaves completas de 256 bits', () => {
  assert.equal(leerLlave(llave().toString('base64url')).length, 32)
  for (const mala of [null, '', 'a'.repeat(42), 'a'.repeat(44), 'a'.repeat(42) + '=', ' '.repeat(43)]) {
    assert.equal(leerLlave(mala), null)
  }
})

test('la sesión de una cuenta de Google con datos largos cabe en una cookie', () => {
  // El navegador descarta cookies de más de 4096 bytes contando nombre y atributos.
  const mia = llave()
  const valor = sellar({ a: 'x'.repeat(2400), r: 'y'.repeat(64), x: 1798509600 }, mia, 'sesion')
  assert(nombreCookie(mia, 'sesion').length + valor.length + 80 < 4096)
})
