// This boundary imports the same pure functions as the form, not a duplicate of the calendar rules.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { validarCalendario, validarPeriodo, mensajeVacaciones } from '../../web/components/vacaciones.ts'

const { calendar, denied } = JSON.parse(readFileSync(0, 'utf8'))
const actual = validarCalendario(calendar)
assert.ok(actual)
assert.equal(denied.length, 2)
const [holiday, outside] = denied
assert.equal(holiday.details, 'QL_VAC_NO_WORKDAYS')
assert.equal(outside.details, 'QL_VAC_RANGE')
for (const error of denied) {
  assert.equal(error.code, '23514')
  const fromForm = validarPeriodo(actual, error.day, error.day)
  const fromServer = mensajeVacaciones(error, { inicio: error.day, fin: error.day })
  assert.ok(fromForm)
  assert.equal(fromServer, fromForm)
}
assert.notEqual(mensajeVacaciones(holiday), mensajeVacaciones(outside))
assert.equal(validarPeriodo(actual, '2026-12-21', '2026-12-22'), null)
console.log('T7: signed API response and portal agree on both denials and a valid period')
