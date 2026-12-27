import { test } from 'node:test'
import assert from 'node:assert/strict'
import { leerVistas, SinPerfil } from '../components/panel.ts'

const nomina = { emp_id: null, alias: 'Nómina', area: null, rol: 'nomina' }
const ana = { emp_id: 'E01', alias: 'Ana', area: 'Sector C', rol: 'supervisor' }
const beto = { emp_id: 'E02', alias: 'Beto', area: 'Sector C', rol: 'empleado' }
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
const resumen = { empleados: 2, horas: null, pendientes: 0, alertas: 0, actualizado: null, neto_q23: '20.02', neto_q24: '24.60', deposito: '44.62' }
const personal = (filas, cambios = {}) =>
  consultar(rh, { saldos, recibos: filas, resumen_rh: [{ ...resumen, ...cambios }] })
const lote = Array.from({ length: 10 }, (_, i) =>
  par({ emp_id: 'E' + String(i+1).padStart(2,'0'), area: 'Sector C' })).flat()

const basesDelLote=lote.filter((_,i)=>i%2===0).map(({emp_id})=>({emp_id}))

test('Nómina coteja recibos con claves autorizadas, sin expediente propio', async () => {
  const consultas = []
  const panel = await leerVistas(async nombre => {
    consultas.push(nombre)
    return nombre === 'mi_perfil' ? [nomina] : nombre === 'recibos' ? lote : basesDelLote
  })
  assert.deepEqual(consultas, ['mi_perfil', 'recibos', 'bases_nomina'])
  assert.equal(panel.recibos.length, 20)
  assert(!('propio' in panel) && !('solicitudes' in panel) && !('saldos' in panel))
})

test('Una cuenta ambigua o sin rol válido nunca abre un expediente', async () => {
  for (const rol of ['admin', 'nomina', null]) {
    await assert.rejects(consultar({ ...ana, rol }, { saldos }), SinPerfil)
  }
  await assert.rejects(leerVistas(async () => [ana, beto]), SinPerfil)
})

test('Supervisión consulta saldos de su área y únicamente sus dos recibos', async () => {
  const panel = await consultar(ana, { saldos, recibos: par(ana) })
  assert.equal(panel.saldos.length, 2)
  assert.deepEqual(panel.recibos, par(ana))
  await assert.rejects(consultar(ana, { saldos, recibos }), SinPerfil)
  await assert.rejects(consultar(beto, { saldos, recibos: par(beto) }), SinPerfil)
})

test('Rechaza un saldo ausente y un recibo duplicado aunque el recuento sea correcto', async () => {
  await assert.rejects(consultar(ana, { saldos: [{...ana, saldo: null}], recibos: par(ana) }))
  await assert.rejects(consultar(nomina, { bases_nomina: basesDelLote, recibos: [lote[1], ...lote.slice(1)] }))
})

test('RH exige que la clave y el área de cada recibo correspondan al padrón', async () => {
  for (const cambio of [{emp_id: 'E09'}, {area:'Otra'}]) {
    await assert.rejects(personal([...par(ana), ...par({...beto, ...cambio})]))
  }
  const ok = await personal([...recibos].reverse())
  assert.equal(ok.resumen.deposito, '44.62')
})

test('Una quincena ausente o un cambio de área bloquea la nómina incompleta', async () => {
  await assert.rejects(consultar(nomina, { bases_nomina: basesDelLote, recibos: lote.slice(2) }))
  await assert.rejects(consultar(nomina, { bases_nomina: basesDelLote, recibos: [{ ...lote[0], area: 'Otra' }, ...lote.slice(1)] }))
  await assert.rejects(consultar(nomina, { bases_nomina: basesDelLote, recibos: [{ ...lote[0], emp_id: 'E11' }, ...lote.slice(1)] }))
  await assert.rejects(personal(recibos.slice(1)))
  await assert.rejects(consultar(ana, { saldos, recibos: par(ana).slice(1) }))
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
    await assert.rejects(consultar(ana, { saldos, recibos: [{...recibos[0], ...cambio}, recibos[1]] }))
  }
})

test('RH rechaza lecturas parciales y folios duplicados hasta conciliar con el resumen SQL', async () => {
  const solicitudes = Array.from({ length: 3 }, (_, i) =>
    ({ ...ana, sol_id: 'S'+i, estado: 'Pendiente', actualizado: '2026-12-15T00:00:00Z' }))
  const certificados = [-1,0,1,29,30,31].map((restan, i) =>
    ({ ...beto, folio: 'F'+i, horas: i===0 ? 12 : 15, restan,
       alerta: restan<0 ? 'Vencida' : restan<=30 ? 'Por vencer' : 'Vigente' }))
  const kpi = { ...resumen, horas: 87, pendientes: 3, alertas: 5, actualizado: solicitudes[0].actualizado }
  const leer = cambios => consultar(rh, { saldos, recibos, solicitudes, certificados, resumen_rh: [kpi], ...cambios })
  for (const cambio of [
    { solicitudes: [] }, { certificados: [] },
    { certificados: [certificados[0],certificados[1],...certificados.slice(1,2),...certificados.slice(3)] },
    { solicitudes: [solicitudes[0],solicitudes[0],solicitudes[2]] },
    { certificados: [{...certificados[0],area:'Otra'},...certificados.slice(1)] },
    ...[{horas:86},{alertas:4},{pendientes:2},{actualizado:'2026-12-18T00:00:00Z'}]
      .map(diferencia=>({resumen_rh:[{...kpi,...diferencia}]}))
  ]) await assert.rejects(leer(cambio), {name:'DetalleIncompleto'})
  assert.equal((await leer({})).resumen.horas,87)
})

test('Nómina valida el padrón disponible, no una cuota fija de diez', async () => {
  const nueve = lote.slice(2)
  const bases_nomina = nueve.filter((_,i)=>i%2===0).map(({emp_id})=>({emp_id}))
  const result = await consultar(nomina, {recibos:nueve,bases_nomina})
  assert.equal(result.recibos.length,18)
  await assert.rejects(consultar(nomina,{recibos:nueve.slice(2),bases_nomina}))
  await assert.rejects(consultar(nomina,{recibos:nueve,bases_nomina:[{emp_id:'ajena'},...bases_nomina.slice(1)]}))
  await assert.rejects(consultar(nomina,{recibos:nueve,bases_nomina:[...bases_nomina,bases_nomina[0]]}))
  await assert.rejects(consultar(nomina,{recibos:lote,bases_nomina:[]}))
  const once=[...lote,...par({emp_id:'E11',area:'Patio'})]
  await assert.rejects(consultar(nomina,{recibos:once,bases_nomina:once.filter((_,i)=>i%2===0).map(({emp_id})=>({emp_id}))}))
})
