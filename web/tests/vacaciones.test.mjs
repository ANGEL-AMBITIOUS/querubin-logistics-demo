import { test } from 'node:test'
import assert from 'node:assert/strict'
import { validarCalendario, validarPeriodo, mensajeVacaciones } from '../components/vacaciones.ts'

const calendario = {
  desde:'2026-12-21', hasta:'2027-01-28', festivos:['2026-12-25','2027-01-01','2027-01-22'],
}

test('calendario: solo fechas civiles válidas, ordenadas y festivos de la ventana', () => {
  assert.deepEqual(validarCalendario(calendario), calendario)
  const bisiesto = {desde:'2028-02-29', hasta:'2028-02-29', festivos:[]}
  assert.deepEqual(validarCalendario(bisiesto), bisiesto)
  for (const dato of [null, [], 'texto', {}, [calendario], { ...calendario, hasta:undefined },
    { ...calendario, desde:'2026-2-01' }, { ...calendario, hasta:'2027-02-29' },
    { ...calendario, desde:'2027-01-29' }, { ...calendario, festivos:null },
    { ...calendario, festivos:['2026-12-32'] }, { ...calendario, festivos:['2027-01-29'] },
    { ...calendario, festivos:['2027-01-01','2027-01-01'] }, { ...calendario, festivos:[1] }]) {
    assert.equal(validarCalendario(dato), null, JSON.stringify(dato))
  }
})

test('el límite actualizado es inclusivo: se admite el 28 de enero, no el 29', () => {
  for (const dia of ['2026-12-21','2027-01-28']) assert.equal(validarPeriodo(calendario, dia, dia), null)
  for (const [inicio, fin] of [['2026-12-20','2026-12-21'],['2027-01-28','2027-01-29'],
    ['2027-01-26','2027-01-25'],['2026-12-32','2027-01-07'],['','']]) {
    assert.match(validarPeriodo(calendario, inicio, fin), /fecha/i)
  }
  assert.equal(validarPeriodo({...calendario,hasta:'2027-01-29'}, '2027-01-29','2027-01-29'), null)
})

test('un festivo, un fin de semana y sus combinaciones no aportan días hábiles', () => {
  for (const [inicio, fin] of [['2026-12-25','2026-12-25'],['2027-01-01','2027-01-03'],
    ['2027-01-23','2027-01-24'],['2027-01-22','2027-01-24']]) {
    assert.match(validarPeriodo(calendario, inicio, fin), /hábil/)
  }
  assert.equal(validarPeriodo(calendario, '2027-01-22','2027-01-25'), null)
  assert.equal(validarPeriodo({...calendario,festivos:[]}, '2027-01-22','2027-01-22'), null)
})

test('una fecha festiva, un fin de semana y un rango inválido tienen salidas distintas', () => {
  const festivo = validarPeriodo(calendario, '2027-01-22', '2027-01-22')
  const descanso = validarPeriodo(calendario, '2027-01-23', '2027-01-24')
  const invalido = validarPeriodo(calendario, '2027-02-30', '2027-02-30')
  assert.match(festivo, /es (un )?(día )?festivo/i)
  assert.match(descanso, /fin de semana/i)
  assert.doesNotMatch(descanso, /festivo/i)
  assert.match(invalido, /fecha/i)
  assert.doesNotMatch(invalido, /festivo/i)
})

test('solicitar y resolver: el detalle 23514 prevalece, con compatibilidad por mensaje', () => {
  const error = { code:'23514', message:'Revisar fechas' }
  const rango = mensajeVacaciones(error)
  const sinDias = mensajeVacaciones({ ...error, message:'Sin días hábiles' })
  assert.match(rango, /fechas/i)
  assert.doesNotMatch(rango, /202[67]/)
  assert.match(sinDias, /hábil/)
  assert.notEqual(rango, sinDias)
  assert.equal(mensajeVacaciones({ ...error, details:'QL_VAC_NO_WORKDAYS' }), sinDias)
  assert.equal(mensajeVacaciones({ ...error, details:'QL_VAC_RANGE', message:'Sin días hábiles' }), rango)
  assert.match(mensajeVacaciones({ ...error, message:'Sin saldo' }), /saldo/)
  assert.match(mensajeVacaciones({ ...error, message:'Cobertura' }), /cobertura/)
  assert.match(mensajeVacaciones({ ...error, code:'42501', details:'QL_VAC_NO_WORKDAYS' }), /permiso/)
  assert.equal(mensajeVacaciones({ ...error, code:'08006' }), null)
  assert.equal(mensajeVacaciones({ ...error, message:'interno' }), 'No se autorizó el cambio. Revisa los datos.')
})

test('un cambio de días durante la aprobación exige revalidación sin descontar', () => {
  const texto = mensajeVacaciones({code:'23514',details:'QL_VAC_DAYS_CHANGED',message:'calendar changed'})
  assert.match(texto,/cambió el calendario/i)
  assert.match(texto,/pendiente/i)
  assert.match(texto,/sin descontar/i)
})

test('a server denial for a single weekday with no workdays identifies a holiday', () => {
  const error = {code:'23514', details:'QL_VAC_NO_WORKDAYS', message:'Sin días hábiles'}
  assert.match(mensajeVacaciones(error, {inicio:'2027-01-01', fin:'2027-01-01'}), /^Es un día festivo/)
  assert.doesNotMatch(mensajeVacaciones(error, {inicio:'2027-01-02', fin:'2027-01-03'}), /^Es un día festivo/)
})
