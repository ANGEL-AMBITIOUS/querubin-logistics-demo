import { test } from 'node:test'
import assert from 'node:assert/strict'
import { leerVistas, reciboDe, SinPerfil, vistasPara } from '../components/panel.ts'

const nomina = { emp_id: null, alias: 'Nómina', area: null, rol: 'nomina' }
const ana = { emp_id: 'E01', alias: 'Ana', area: 'Grupo 03', rol: 'supervisor' }
const beto = { emp_id: 'E02', alias: 'Beto', area: 'Grupo 03', rol: 'empleado' }
const rh = { ...ana, rol: 'rh' }
const saldos = [ana, beto].map(p => ({ ...p, saldo: 5 }))
const consultar = (perfil, vistas = {}) =>
  leerVistas(async nombre => nombre === 'mi_perfil' ? [perfil] : vistas[nombre] ?? [])

function par({ emp_id, area }) {
  const base = {
    emp_id, area, sueldo: '12.30', aguinaldo: '0.00', prima: '0.00', vales: '7.00',
    gravado: '12.30', mensual: '24.60', isr_bruto: '2.30', subsidio: '0.10',
    isr: '2.20', sbc: '5.00', cotizados: 15, imss: '0.09'
  }
  return [
    { ...base, periodo_id: '2026-Q23', neto: '10.01' },
    { ...base, periodo_id: '2026-Q24', aguinaldo: '2.20', prima: '0.09', neto: '12.30' }
  ]
}

const recibos = saldos.flatMap(par)
const resumen = { empleados: 2, pendientes: 0, actualizado: null, neto_q23: '20.02', neto_q24: '24.60', deposito: '44.62' }
const personal = (filas, cambios = {}) =>
  consultar(rh, { saldos, recibos: filas, resumen_rh: [{ ...resumen, ...cambios }] })
test('El portal solo navega entre Vacaciones y Nómina para las identidades vigentes', () => {
  for (const rol of ['rh', 'empleado', 'supervisor']) {
    assert.deepEqual(vistasPara(rol).map(v => v.id), ['vacaciones', 'nomina'])
  }
  assert.deepEqual(vistasPara('nomina'), [])
})

test('Un rol histórico de Nómina no obtiene recibos ni abre el portal', async () => {
  assert.equal(reciboDe(nomina, recibos, ana.emp_id, '2026-Q23').estado, 'denegado')
  const consultas = []
  await assert.rejects(leerVistas(async nombre => {
    consultas.push(nombre)
    return nombre === 'mi_perfil' ? [nomina] : recibos
  }), SinPerfil)
  assert.deepEqual(consultas, ['mi_perfil'])
})

test('Una cuenta ambigua o sin rol válido nunca abre un expediente', async () => {
  for (const rol of ['admin', 'nomina', null]) {
    await assert.rejects(consultar({ ...ana, rol }, { saldos }), SinPerfil)
  }
  await assert.rejects(leerVistas(async () => [ana, beto]), SinPerfil)
})

test('La identidad histórica de supervisión solo ve sus saldos, solicitudes y recibos', async () => {
  const propias = [saldos[0]]
  const solicitudAjena = { ...beto, sol_id: 'S2', estado: 'Pendiente' }
  const panel = await consultar(ana, { saldos: propias, recibos: par(ana) })
  assert.deepEqual(panel.saldos, propias)
  assert.deepEqual(panel.recibos, par(ana))
  await assert.rejects(consultar(ana, { saldos, recibos: par(ana) }), SinPerfil)
  await assert.rejects(consultar(ana, { saldos: propias, recibos: par(ana), solicitudes: [solicitudAjena] }), SinPerfil)
  await assert.rejects(consultar(ana, { saldos: propias, recibos }), SinPerfil)
  await assert.rejects(consultar(beto, { saldos, recibos: par(beto) }), SinPerfil)
})

const retencion = { emp_id: ana.emp_id, desde: '2026-12-01', hasta: '2026-12-15', tipo: 'Cuota', retenido: '19.07' }
const conCredito = (perfil, credito) => consultar(perfil, {
  saldos: saldos.filter(s => s.emp_id === perfil.emp_id), recibos: par(perfil), creditos_nomina: [credito],
})

test('Entrega la retención INFONAVIT documentada en su recibo sin cambiar el neto simulado', async () => {
  const { recibos: [primero, segundo] } = await conCredito(ana, retencion)
  assert.deepEqual(primero.infonavit, { estado: 'documentado', retenido: '19.07' })
  assert.equal(primero.neto, '10.01')
  assert.equal(segundo.infonavit, undefined, 'Sin evidencia en la otra quincena')
})

test('No reparte la retención de un rango que abarca dos quincenas', async () => {
  const { recibos: quincenas } = await conCredito(ana, { ...retencion, hasta: '2026-12-31' })
  for (const recibo of quincenas) assert.deepEqual(recibo.infonavit, { estado: 'sin-desglose' })
})

test('Una suspensión documentada no se confunde con ausencia de crédito', async () => {
  const { recibos: [primero] } = await conCredito(ana, { ...retencion, tipo: 'Suspensión', retenido: '0.00' })
  assert.deepEqual(primero.infonavit, { estado: 'suspendido' })
})

test('Nunca devuelve la retención de otro titular aunque ambas cuentas sean empleadas', async () => {
  const solicitante = { ...ana, rol: 'empleado' }
  const otraCuenta = { ...retencion, emp_id: beto.emp_id }
  await assert.rejects(conCredito(solicitante, otraCuenta), SinPerfil)
})

test('Otro corte concilia por primera y segunda quincena, no por el año ni el orden de las filas', async () => {
  const febrero = recibos.map((r, i) => ({ ...r, periodo_id: i % 2 ? '2028-Q04' : '2028-Q03' }))
  const credito = { ...retencion, desde: '2028-02-16', hasta: '2028-02-29' }
  const vistas = { saldos, recibos: [...febrero].reverse(), creditos_nomina: [credito], resumen_rh: [resumen] }
  const panel = await consultar(rh, vistas)
  const segundo = reciboDe(rh, panel.recibos, ana.emp_id, '2028-Q04').recibo
  assert.equal(segundo.infonavit.retenido, '19.07')
  assert.equal(segundo.neto, '12.30')
  assert.equal(reciboDe(rh, panel.recibos, beto.emp_id, '2028-Q04').recibo.infonavit, undefined)
  assert(!('creditos_nomina' in panel))
  await assert.rejects(personal(febrero, { neto_q23: '20.01', neto_q24: '24.61' }))
  await assert.rejects(personal([...febrero.slice(0, 2), ...par(beto)]))
  for (const periodo_id of ['2028-Q00', '2028-Q05', '2028-Q25', '2029-Q04', '2028-Q04x']) {
    await assert.rejects(personal(febrero.map((r, i) => i % 2 ? { ...r, periodo_id } : r)))
  }
})

test('No asigna importes ambiguos ni admite decimales fuera del contrato', async () => {
  const panel = await consultar(ana, { saldos: [saldos[0]], recibos: par(ana), creditos_nomina: [retencion, retencion] })
  assert.deepEqual(panel.recibos[0].infonavit, { estado: 'sin-desglose' })
  await assert.rejects(conCredito(ana, { ...retencion, retenido: '19.071' }))
  await assert.rejects(conCredito(ana, { ...retencion, tipo: 'Suspensión' }))
  await assert.rejects(conCredito(ana, { ...retencion, tipo: 'Desconocido' }))
})

test('Rechaza un saldo ausente y un recibo duplicado aunque el recuento sea correcto', async () => {
  await assert.rejects(consultar(ana, { saldos: [{...ana, saldo: null}], recibos: par(ana) }))
  await assert.rejects(personal([recibos[1], ...recibos.slice(1)]))
})

test('RH exige que la clave y el área de cada recibo correspondan al padrón', async () => {
  for (const cambio of [{emp_id: 'E09'}, {area:'Otra'}]) {
    await assert.rejects(personal([...par(ana), ...par({...beto, ...cambio})]))
  }
  const ok = await personal([...recibos].reverse())
  assert.deepEqual(new Set(ok.recibos), new Set(recibos))
  assert(!('resumen' in ok), 'El resumen de conciliación debe quedarse en el servidor')
})

test('Una quincena ausente o un cambio de área bloquea la nómina incompleta', async () => {
  await assert.rejects(personal(recibos.slice(1)))
  await assert.rejects(consultar(ana, { saldos: [saldos[0]], recibos: par(ana).slice(1) }))
  await assert.rejects(consultar(beto, { saldos: [saldos[1]], recibos: [] }))
  assert.equal((await consultar(beto, { saldos: [saldos[1]], recibos: par(beto) })).recibos.length, 2)
})

test('Un centavo de diferencia global o compensado entre quincenas impide conciliar', async () => {
  await assert.rejects(personal(recibos, { deposito: '44.63' }))
  await assert.rejects(personal(recibos, { neto_q23: '20.03', neto_q24: '24.59' }))
  await assert.rejects(personal(recibos, { neto_q23: 20.02 }))
})

test('Un recibo con ISR, depósito o precisión incorrectos no se muestra al titular', async () => {
  for (const cambio of [{isr_bruto: '2.31'}, {neto: '10.02'}, {neto: '17.01'}, {sueldo: '12.300'},
    {vales: '-0.01'}, {sbc: ''}, {imss: null}, {gravado: '12.301'}, {mensual: '24.61'}]) {
    await assert.rejects(consultar(ana, { saldos: [saldos[0]], recibos: [{...recibos[0], ...cambio}, recibos[1]] }))
  }
})

test('RH rechaza lecturas parciales y folios duplicados hasta conciliar con el resumen SQL', async () => {
  const solicitudes = Array.from({ length: 3 }, (_, i) =>
    ({ ...ana, sol_id: 'S'+i, estado: 'Pendiente', actualizado: '2026-12-15T00:00:00Z' }))
  const kpi = { ...resumen, pendientes: 3, actualizado: solicitudes[0].actualizado }
  const leer = cambios => consultar(rh, { saldos, recibos, solicitudes, resumen_rh: [kpi], ...cambios })
  for (const cambio of [
    { solicitudes: [] },
    { solicitudes: [solicitudes[0],solicitudes[0],solicitudes[2]] },
    { solicitudes: [{...solicitudes[0],area:'Otra'},...solicitudes.slice(1)] },
    ...[{pendientes:2},{actualizado:'2026-12-18T00:00:00Z'}]
      .map(diferencia=>({resumen_rh:[{...kpi,...diferencia}]}))
  ]) await assert.rejects(leer(cambio), {name:'DetalleIncompleto'})
  assert.equal((await leer({})).solicitudes.length,3)
})

test('RH exige las dos quincenas de cada clave del padrón disponible', async () => {
  assert.equal((await personal(recibos)).recibos.length, 4)
  await assert.rejects(personal(recibos.slice(2)))
  await assert.rejects(personal([{ ...recibos[0], area:'Otra' }, ...recibos.slice(1)]))
  await assert.rejects(personal([{ ...recibos[0], emp_id:'E11' }, ...recibos.slice(1)]))
})

test('El corte documentado determina la proyección, no la posición del periodo', async () => {
  const { quincena, corteUnico } = await import('../components/panel.ts')
  assert.equal(quincena('2028-Q03', '2028-02-14').tipo, 'Proyección')
  assert.equal(quincena('2028-Q03', '2028-02-15').tipo, 'Simulación')
  assert.equal(quincena('2028-Q04', '2028-02-29').tipo, 'Simulación')
  assert.equal(quincena('2028-Q04', '2028-02-28').tipo, 'Proyección')
  assert.equal(corteUnico([{fecha:'2028-02-29'}]), '2028-02-29')
  for (const rows of [[], [{fecha:null}], [{fecha:'2026-02-29'}], [{fecha:'2026-01-11'},{fecha:'2026-01-12'}]]) {
    assert.throws(() => corteUnico(rows))
  }
})
