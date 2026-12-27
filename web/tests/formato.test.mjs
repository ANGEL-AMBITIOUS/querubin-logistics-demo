import { test } from 'node:test'
import assert from 'node:assert/strict'
import { fecha, pesos, normalizar } from '../components/formato.ts'

test('los depósitos viajan en texto decimal y nunca sustituyen un dato faltante', () => {
  assert.equal(pesos('999999999999.99'), '$999,999,999,999.99')
  assert.equal(pesos('0.00'), '$0.00')
  assert.equal(pesos('-10.01'), '$-10.01')
  for (const input of [null, undefined, '', '0', '0.000', NaN, 0, '1e2', '0,00']) {
    assert.equal(pesos(input), 'Sin dato')
  }
})

test('la búsqueda admite acentos y las fechas conservan el día de CDMX', () => {
  assert.equal(normalizar('  ADMINISTRACIÓN '), 'administracion')
  assert.match(fecha('2027-01-01'), /^1\s.*ene/i)
})
