import { test } from 'node:test'
import assert from 'node:assert/strict'
import { registerHooks } from 'node:module'

// Los módulos importan sin extensión, como los compila el portal.
registerHooks({ resolve: (id, ctx, next) => next(/^\.\.?\//.test(id) && !/\.\w+$/.test(id) ? id + '.ts' : id, ctx) })
const { leerVistas, reciboDe } = await import('../components/panel.ts')
const { mensajeVacaciones, porEstado } = await import('../components/vacaciones.ts')
const { rango } = await import('../components/formato.ts')

const persona = (n, area, rol) => ({ emp_id: 'E' + String(n).padStart(2, '0'), alias: 'Perfil ' + n, area, rol })
const e01 = persona(1, 'Grupo 03', 'empleado'), e02 = persona(2, 'Grupo 03', 'supervisor')
const e10 = persona(10, 'Grupo 07', 'rh')
const saldo = p => ({ ...p, anios: 3, derecho: 12, aprobados: 3, saldo: 9 })
const recibo = (p, periodo_id, neto) => ({ emp_id: p.emp_id, area: p.area, periodo_id, neto })
const solicitud = (p, sol_id, estado, inicio, fin, dias = 2) =>
  ({ ...p, sol_id, estado, inicio, fin, dias, validacion: 'Viable', motivo: null, actualizado: '2026-12-15T10:00:00Z' })

test('los filtros de solicitudes conservan cada estado y la lista completa', () => {
  const filas = [
    solicitud(e01, 'S1', 'Pendiente', '2027-01-20', '2027-01-21'),
    solicitud(e02, 'S2', 'Pendiente', '2027-01-20', '2027-01-21'),
    solicitud(e01, 'S3', 'Pendiente', '2027-01-20', '2027-01-21'),
    solicitud(e10, 'S4', 'Pendiente', '2027-01-20', '2027-01-21'),
    solicitud(e01, 'S5', 'Aprobada', '2027-01-04', '2027-01-05'),
  ]
  assert.deepEqual(porEstado(filas, 'Aprobada').map(s => s.sol_id), ['S5'])
  assert.equal(porEstado(filas, 'Todas').length, 5)
  assert.deepEqual(porEstado(filas, 'Rechazada'), [])
})

test('la cobertura mínima habla a quien decide y a quien solicita, solo al actuar', () => {
  const rechazo = { code: '23514', details: null, message: 'Cobertura' }
  assert.match(mensajeVacaciones(rechazo), /cobertura mínima.*Recházala con motivo/)
  assert.match(mensajeVacaciones(rechazo, { inicio: '2027-01-25', fin: '2027-01-26' }), /Elige otras fechas/)
  // Ángel 30 dic: los avisos hablan de fechas y personal, nunca de áreas del almacén.
  assert.doesNotMatch(mensajeVacaciones(rechazo), /área|almac/i)
  assert.doesNotMatch(mensajeVacaciones(rechazo, { inicio: '2027-01-25', fin: '2027-01-26' }), /área|almac/i)
})

test('un recibo ajeno se deniega a empleados y supervisores; solo RH consulta a cualquiera', () => {
  const recibos = [recibo(e01, '2026-Q23', '1.00'), recibo(e02, '2026-Q23', '2.00')]
  assert.equal(reciboDe(e01, recibos, 'E01', '2026-Q23').recibo.neto, '1.00')
  assert.equal(reciboDe(e01, recibos, 'E02', '2026-Q23').estado, 'denegado')
  assert.equal(reciboDe(e02, recibos, 'E01', '2026-Q23').estado, 'denegado')
  assert.equal(reciboDe(e10, recibos, 'E02', '2026-Q23').recibo.neto, '2.00')
  assert.equal(reciboDe({ rol: 'nomina', emp_id: null, area: null, alias: 'Nómina' }, recibos, 'E01', '2026-Q23').estado, 'denegado')
  assert.equal(reciboDe(e10, recibos, 'E03', '2026-Q23').estado, 'sin-dato')
})

test('el servidor limita las vistas activas y filtra también los créditos por titular', async () => {
  const par = p => [recibo(p, '2026-Q23', '1.00'), recibo(p, '2026-Q24', '2.00')]
    .map(r => ({ ...r, sueldo: r.neto, aguinaldo: '0.00', prima: '0.00', vales: '0.00', gravado: '1.00', mensual: '2.00', isr_bruto: '0.00', subsidio: '0.00', isr: '0.00', sbc: '1.00', cotizados: 15, imss: '0.00' }))
  for (const perfil of [e01, e02, { ...e01, rol: 'rh' }]) {
    const rh = perfil.rol === 'rh'
    const pedidas = []
    const panel = await leerVistas(async (nombre, empId) => {
      pedidas.push([nombre, empId])
      if (nombre === 'mi_perfil') return [perfil]
      if (nombre === 'saldos') return [saldo(perfil)]
      if (nombre === 'recibos') return par(perfil)
      if (nombre === 'resumen_rh') return [{ empleados: 1, pendientes: 0, actualizado: null, neto_q23: '1.00', neto_q24: '2.00', deposito: '3.00' }]
      return []
    })
    assert.equal(panel.propio.emp_id, perfil.emp_id)
    const ambito = rh ? undefined : perfil.emp_id
    assert.deepEqual(pedidas, [
      ['mi_perfil', undefined], ['saldos', ambito], ['recibos', ambito], ['solicitudes', ambito],
      ...(rh ? [['resumen_rh', undefined]] : []),
      ['creditos_nomina', ambito],
    ])
  }
})

test('el servidor rechaza una ruta desconocida y no expone la vista cruda de créditos', async () => {
  const { GET, POST } = await import('../app/datos/[nombre]/route.ts')
  const peticion = new Request('http://127.0.0.1:3279/datos/ruta_inexistente', {
    method: 'POST', headers: { 'content-type': 'application/json', origin: 'http://127.0.0.1:3279' }, body: '{}',
  })
  assert.equal((await POST(peticion, { params: Promise.resolve({ nombre: 'ruta_inexistente' }) })).status, 404)
  const lectura = new Request('http://127.0.0.1:3279/datos/creditos_nomina')
  assert.equal((await GET(lectura, { params: Promise.resolve({ nombre: 'creditos_nomina' }) })).status, 404)
})

test('el período no duplica fechas y conserva ambos años si cruza diciembre', () => {
  assert.equal(rango('2027-01-25', '2027-01-25', true), '25 ene 2027')
  assert.equal(rango('2026-12-30', '2027-01-04', true), '30 dic 2026 – 4 ene 2027')
})
